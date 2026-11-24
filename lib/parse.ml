(* Pratt parser and side-effect-free pattern match — see docs/architecture.md, "Parser".
   A unit's parse is pure: the pattern match binds nothing in the dict, evaluates nothing, and
   touches no discarded branch (§4.1 invariant). Bare identifiers become NKey atoms with no
   lookup (§4.2, §7.1) — the type behind a key is a runtime question, resolved at bind
   coercion (§6.2), so the parse cannot know it. *)

open Types

(* --- Pratt parser + side-effect-free pattern match (§4.2) ------------------ *)

(* Parser state; the three context fields are explained in docs/architecture.md, "Unit boundary". *)
type pstate = {
  toks : tok array;
  mutable pos : int;
  g : grammar;
  mutable pending : Grammar.anchor list;  (* every slot being parsed, innermost first *)
  mutable body_floor : int;       (* depth of [pending] when the current unit began (ADR 0085) *)
}

(* Where a [walk] sits relative to a `_rep`, which decides two unrelated things: whether a
   collect slot binds here or is collected by [walk_rep]'s own loop, and what anchors the end of
   a body-final slot (ADR 0069). [Separated] is a terminal-led body (`_rep _word , _bind X _end`):
   every iteration boundary is a terminal, so the element may be a full expression. [Adjacent] is
   a slot-led one (`_rep _collect _binddefer X _end`): the next token is the next element and
   nothing stops a fold, so the element can only be an atom. *)
type rep_pos = Outside | Separated | Adjacent

(* --- the syntax prims (ADR 0071, 0170) ------------------------------------ *)

(* The prims the parser builds a node for, by kernel-layer word, filled by [Native] at
   initialisation (ADR 0159) — this module sits below it. They are the syntax inventory's ops:
   `__bootstrap__`, `__rule__`/`__ruleright__`/`__activate__`, the pattern blocks, `_bind _get X`,
   `_bindin`, `_bindtype` and `_collect`. Every other op is a rule of the prelude, found through the grammar. Each operand is
   one nud atom ([Grammar.tightest], ADR 0075). *)
let prim_tbl : (string, prim) Hashtbl.t = Hashtbl.create 16

let register (p : prim) = Hashtbl.replace prim_tbl p.word p

let prim_of w =
  match Hashtbl.find_opt prim_tbl w with
  | Some p -> p
  | None -> failwith (Printf.sprintf "no prim registered for %s (Native not linked)" w)

(* peeks the token KIND: the Pratt parser dispatches on it and never on a source span *)
let peek st = if st.pos < Array.length st.toks then Some st.toks.(st.pos).k else None
let advance st = st.pos <- st.pos + 1

(* The head a [TNL] token dispatches on (ADR 0081). Not a reserved word but a reserved
   *character*: [Lex.tokenize] splits chunks on whitespace, so no source chunk can spell it and
   nothing else can ever match this terminal. `EOL` is the dict default that writes it. *)
let nl_head = "\n"

(* --- the EOL default (ADR 0079) -------------------------------------------- *)

(* A newline is skipped wherever a construct is still open: an operand position, a pattern's
   next terminal, a `_pattern` block's element list. Only [led_loop] treats it as a stop, which
   ends a unit on body level — Python's implicit line joining. *)

(* The anchors pushed since the current unit began (see [body_floor]), innermost first. *)
let above_floor st =
  let rec take n l = match l with a :: rest when n > 0 -> a :: take (n - 1) rest | _ -> [] in
  take (List.length st.pending - st.body_floor) st.pending

(* Is anything open ABOVE the unit being read? Only a closed anchor holds it open: an optional
   one leaves the newline a unit boundary. *)
let nothing_open st = not (List.exists (fun (a : Grammar.anchor) -> a.closed) (above_floor st))

(* The terminals the innermost slot ends at, which a nested slot without its own inherits. *)
let inherited st = match above_floor st with a :: _ -> a.terms | [] -> Grammar.tset_none

(* [w] stops the innermost slot's led fold even when it is a led itself (ADR 0126). *)
let awaited st w = Grammar.tset_mem (inherited st) w

(* A newline ends the innermost slot's fold when a `_notword` anchoring it matches newlines: the
   newline is left as that `_notword`'s token (ADR 0137). Only an [Except] anchor: a terminal set
   holding the newline keeps line joining. *)
let newline_awaited st =
  match inherited st with Grammar.Except ws -> not (List.mem nl_head ws) | Grammar.Only _ -> false

let rec skip_nl st =
  match peek st with Some TNL -> advance st; skip_nl st | Some (TWord _ | TNum _) | None -> ()

(* Does this token match a pattern terminal? The newline is a terminal like any other
   (ADR 0081), it just arrives as its own token kind rather than as a chunk. *)
let tok_is_term k t =
  match k with
  | TWord w -> String.equal w t
  | TNL -> String.equal nl_head t
  | TNum _ -> false

(* Does the very next token match `_notword ws` (ADR 0137): one token, a newline included, that
   matches no terminal of [ws]? End of input matches nothing. *)
let notword_ahead st ws =
  match peek st with
  | Some k -> not (List.exists (tok_is_term k) ws)
  | None -> false

(* Look PAST newlines without consuming them — for a terminal-led gate, whose one FIRST word on
   the next line can only be a continuation. A slot-led gate uses plain [peek] and stops at the
   newline: every token could start a value, the next unit included. Neither consumes it, so an
   absent `_opt` leaves the unit boundary in place. *)
let peek_nl st =
  let n = Array.length st.toks in
  let rec go i =
    if i >= n then None
    else match st.toks.(i).k with TNL -> go (i + 1) | (TWord _ | TNum _) as k -> Some k
  in
  go st.pos

(* Runs a lexical rule's action on a word token's captures and text (ADR 0124/0133): set by [Eval],
   which owns activation. The parser stays side-effect-free by contract — an action must be pure. *)
(* The message [reading] last tagged with a reader's head, compared physically. *)
let reader_tagged = ref ""

let literal_hook : (lexhit -> string -> value) ref =
  ref (fun _ _ -> raise (parse_error "internal: no literal hook installed"))

(* A word with no nud rule of its own: if a lexical rule with an action chunked it, the action
   folds it into a value, or it stays a bare identifier atom. The action declines by handing its
   text back unchanged (or [Nil]) — a multi-unit body cannot yield [Nil] (ADR 0073), so the text
   is the signal. *)
let literal_or_key (t : tok) (w : string) : node =
  match t.hit with
  | None -> NKey w
  | Some h -> (
      match !literal_hook h w with
      | Nil -> NKey w
      | VSeq (TChar, s) when String.equal (string_of_seq s) w -> NKey w
      | (Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | RuleV _ | VSeq _) as v -> NLit v)

(* The source text of the tokens in [first, last) (ADR 0138): the first one's raw text, then each
   further one's separator and raw text, so no edge separator. *)
let span_text (toks : tok array) first last =
  let b = Buffer.create 32 in
  for i = first to last - 1 do
    if i > first then Buffer.add_string b toks.(i).sep;
    Buffer.add_string b toks.(i).raw
  done;
  Buffer.contents b

(* The tokens of [slice] chunked again under [rules] alone, from the text (sep ^ raw) as
   [Eval.rechunk_rest] does: the first token's line and source carry on, so errors still point
   into the file. *)
let rechunk ?(bol = true) (rules : lexrule list) (slice : tok array) : tok array =
  if Array.length slice = 0 then slice
  else begin
    let b = Buffer.create 64 in
    Array.iter (fun t -> Buffer.add_string b t.sep; Buffer.add_string b t.raw) slice;
    Lex.tokenize ~src:slice.(0).src ~line:slice.(0).line ~bol ~rules (Buffer.contents b)
  end

(* Whether token [i] of [toks] starts a line: it opens its stream or follows a [TNL]. What is
   known is all there is: a trivia newline inside a sep is not seen. *)
let starts_line (toks : tok array) (i : int) : bool =
  i <= 0 || (match toks.(i - 1).k with TNL -> true | TWord _ | TNum _ -> false)

(* The precedence a led group folds by: its highest (an empty group never folds). *)
let group_prec (group : rule list) = List.fold_left (fun m r -> max m r.prec) min_int group

(* A pattern element with its slot types erased: a shared prefix is parsed before the rule is
   chosen, so no candidate's types may judge it; [reslot] re-judges it against the chosen rule. *)
let rec erase_typ = function
  | PTerm _ as t -> t
  | PSlot s -> PSlot { s with sort = Sort TNil }
  | PNotword _ as n -> n
  | PCap (x, sub) -> PCap (x, List.map erase_typ sub)
  | POpt sub -> POpt (List.map erase_typ sub)
  | PRep sub -> PRep (List.map erase_typ sub)
  | PAlt bs -> PAlt (List.map (List.map erase_typ) bs)

(* The terminals a rule is written with, first to last — its name in diagnostics. *)
let operator_name (r : rule) =
  let terms =
    List.filter_map
      (function PTerm t -> Some t | PSlot _ | POpt _ | PRep _ | PAlt _ | PNotword _ | PCap _ -> None)
      r.pattern
  in
  match (terms, List.rev terms) with
  | first :: _, last :: _ when not (String.equal first last) -> first ^ " … " ^ last
  | first :: _, _ -> first
  | [], _ -> r.head

(* parse a sub-expression binding no looser than [min_prec]; then greedily fold led operators
   whose precedence exceeds [min_prec]. Top-level starts at [Grammar.loosest] so the loosest
   operators (the statement separator `:`, prec 0) still bind. *)
let rec parse st min_prec =
  led_loop st min_prec (nud st)

and led_loop st min_prec left =
  match peek st with
  | Some (TWord w) when awaited st w -> left
  | Some (TWord w) -> (
      match Grammar.find_led st.g w with
      | group when group_prec group > min_prec ->
          led_loop st min_prec (apply_led st ~min_prec group left)
      | [] | _ :: _ -> left)
  (* Nothing open above this unit: the unit ends here — at top level and inside a `{ … }` body
     alike, since a body's stop terminal sits below [body_floor] (ADR 0085). *)
  | Some TNL when nothing_open st || newline_awaited st -> left
  | Some TNL -> (
      (* Inside an open construct, in order: a continuation operator on the next line folds
         across; the terminal an enclosing pattern awaits ends the fold; otherwise the newline
         dispatches on [nl_head] like any terminal (ADR 0081). A newline nothing can use is left
         in place for whichever enclosing construct it belongs to. *)
      let binds w = group_prec (Grammar.find_led st.g w) > min_prec in
      match peek_nl st with
      (* the terminal the innermost enclosing pattern is waiting for stands on the next line:
         the newline is layout between the two, and belongs to neither *)
      | Some (TWord w) when awaited st w -> left
      | Some (TWord w) when binds w -> skip_nl st; led_loop st min_prec left
      | Some (TWord _ | TNum _) | Some TNL | None -> (
          match Grammar.find_led st.g nl_head with
          | group when group_prec group > min_prec ->
              led_loop st min_prec (apply_led st ~min_prec group left)
          | [] | _ :: _ -> left))
  | Some (TNum _) | None -> left

(* nud position: a number is a value literal; a word with a nud rule applies it; any other word
   is folded by the action of the lexical rule that chunked it, else is a bare identifier atom (NKey),
   coerced only at bind time. *)
and nud st =
  (* Reaching [nud] at all means an operand is still missing, so the EOL default skips a
     newline here — unless a nud rule claims the newline head, which gets first refusal
     (ADR 0079/0081). *)
  (match peek st with
   | Some TNL -> (match Grammar.find_nud st.g nl_head with [] -> skip_nl st | _ :: _ -> ())
   | Some (TWord _ | TNum _) | None -> ());
  match peek st with
  | Some TNL -> (
      match Grammar.find_nud st.g nl_head with
      | _ :: _ as group -> apply_nud st group
      | [] -> raise (parse_error "internal: [skip_nl] above rules this out"))
  | Some (TNum n) -> advance st; NLit (Val n)
  (* An `_end` in operand position closes nothing: [capture_build] and [parse_pattern_block]
     consume their own, so this one is stray. Reported at the token, not wherever the next unit
     happens to fail. *)
  | Some (TWord "_end") ->
      raise
        (parse_error ?at:(tok_at st.toks.(st.pos))
           (Printf.sprintf "unexpected %s: no _macro/_pattern/_opt/_rep/_alt is open here"
              (describe_tok st.toks.(st.pos))))
  (* `__bootstrap__ K N` (ADR 0173) is the one word the parser knows: K one token taken raw, N
     one nud atom. Every other reader form is a rule installed through it. *)
  | Some (TWord "__bootstrap__") ->
      advance st;
      let k =
        match peek st with
        | Some (TWord w) -> advance st; w
        | Some (TNum _ | TNL) | None -> raise (parse_error "__bootstrap__ expects a word and a native")
      in
      let n = parse st Grammar.tightest in
      NCore (prim_of "__bootstrap__", [ NLit (seq_of_string k); n ])
  | Some (TWord "_macro") -> capture_build st
  (* A pattern block reads its elements as nodes right here (ADR 0077), unlike `_macro`'s raw
     captured slice. *)
  | Some (TWord ("_pattern" | "_opt" | "_rep" | "_alt" as w)) -> parse_pattern_block st w
  (* `_word <token>` is a string literal (ADR 0056), the value a pattern element turns into
     [PTerm]. Built in: it must work before any grammar is loaded. *)
  | Some (TWord "_word") ->
      advance st;
      (match peek st with
       | Some (TWord w) -> advance st; NLit (seq_of_string w)
       | Some (TNum _) -> let raw = st.toks.(st.pos).raw in advance st; NLit (seq_of_string raw)
       | Some TNL | None -> raise (parse_error "_word expects one token"))
  (* A `_bind*` element is a literal: sort from the keyword (ADR 0065), name from the very next
     token — never an expression, which would let an installed nud rule shadow a slot name. The
     one exception is `_get`, built in ahead of the grammar: `_bind _get X` names the slot at eval
     time by the key X holds. *)
  | Some (TWord w) when Build.bind_kw_typ w <> None ->
      advance st;
      slot_literal st (Option.get (Build.bind_kw_typ w)) w
  | Some (TWord "_bindin") -> advance st; bindin_literal st
  | Some (TWord "_bindtype") -> advance st; bindtype_literal st
  (* `__rule__`/`__ruleright__`/`__activate__` are the three words the prelude's first rule is
     written in, built in ahead of the grammar lookup, so no installed rule can shadow how a rule
     is written. Each operand is one nud atom (ADR 0075). *)
  | Some (TWord ("__rule__" | "__ruleright__" as w)) ->
      let op = prim_of (match w with "__rule__" -> "_rule" | _ -> "_ruleright") in
      advance st;
      let prec = parse st Grammar.tightest in
      let pattern = parse st Grammar.tightest in
      let macro = parse st Grammar.tightest in
      NCore (op, [ prec; pattern; macro ])
  | Some (TWord "__activate__") ->
      advance st;
      NCore (prim_of "_activate", [ parse st Grammar.tightest ])
  (* `_collect S` marks the slot literal S (a pattern element) *)
  | Some (TWord "_collect") ->
      advance st;
      NCore (prim_of "_collect", [ parse st Grammar.tightest ])
  | Some (TWord w) -> (
      match Grammar.find_nud st.g w with
      | _ :: _ as group -> apply_nud st group
      | [] -> let t = st.toks.(st.pos) in advance st; literal_or_key t w)
  | None -> raise (parse_error "unexpected end of expression unit")

(* Inline `_macro … _end` operand (§7c, ADR 0010): capture the raw slice balancing `_end`, and
   keep the body without the wrapper. Nothing is built here — building allocates a body_id, so [eval_node] does it
   once. [st.g] rides along as the built macro's [cap] (ADR 0031); snapshotting a persistent
   grammar is pure (§4.1). *)
and capture_build st =
  let start = st.pos in
  advance st (* past the _macro opener *);
  let bal = ref 1 in
  while !bal > 0 do
    match peek st with
    | None -> raise (parse_error "unterminated inline _macro/_pattern (missing _end)")
    | Some (TWord w) when Lex.is_end_opener w -> advance st; incr bal
    | Some (TWord "_end") -> advance st; decr bal
    | Some _ -> advance st
  done;
  NBuild (Array.sub st.toks (start + 1) (st.pos - start - 2), st.g, ref None)

(* The name half of a `_bind*` literal: a plain word is the slot name, `_bind _get X` leaves it to
   eval ([Mkslot]); [kw] only names the keyword in the error. `_collect` and `_bindin` are ops over
   the slot this yields (ADR 0164). *)
and slot_literal st sort kw =
  match peek st with
  | Some (TWord "_get") ->
      advance st;
      let key = NCore (prim_of "_get", [ parse st Grammar.tightest ]) in
      NCore (prim_of "_bind*", [ NLit (NT (Build.mk_slot sort "")); key ])
  | Some (TWord name) -> advance st; NLit (NT (Build.mk_slot sort name))
  | Some (TNum _) | Some TNL | None -> raise (parse_error (Printf.sprintf "%s expects one name" kw))

(* `_bindin G X` after its keyword: G is one nud atom, X the slot name as in `_bind X`. The node
   yields the slot once G is evaluated ([Eval]'s [Bindin]). *)
and bindin_literal st =
  let g = parse st Grammar.tightest in
  NCore (prim_of "_bindin", [ g; slot_literal st (Sort TMacro, Body None) "_bindin" ])

(* `_bindtype T X` after its keyword: T is one nud atom evaluated to a type id, X the slot name as
   in `_bind X`. The node yields the slot once T is evaluated ([Native]'s `_bindtype`). *)
and bindtype_literal st =
  let t = parse st Grammar.tightest in
  NCore (prim_of "_bindtype", [ t; slot_literal st (Sort TNil, Plain) "_bindtype" ])

(* `_pattern`/`_opt`/`_rep`/`_alt … _end` (ADR 0077): element operands up to `_end`, each one nud
   atom (ADR 0075). Newlines between elements are layout, skipped before the `_end` check.
   Turning the element values into a [Pat] is [Native]'s pattern blocks' job (§4.1). *)
and parse_pattern_block st w =
  let op =
    match w with
    | "_pattern" | "_opt" | "_rep" | "_alt" -> prim_of w
    | w -> raise (parse_error (Printf.sprintf "not a pattern-block opener: %S" w))
  in
  advance st (* past the block's own opener *);
  let elems = ref [] and stop = ref false in
  while not !stop do
    skip_nl st;
    match peek st with
    | Some (TWord "_end") -> advance st; stop := true
    | None -> raise (parse_error (Printf.sprintf "unterminated %s (missing _end)" w))
    | Some _ -> elems := parse st Grammar.tightest :: !elems
  done;
  NCore (op, List.rev !elems)

(* A rule is chosen from its head's active group by walking the group's patterns in lockstep
   ([lockstep]); a single-rule group is the degenerate walk. Top level: FOLLOW is end-of-unit
   (spec_follow-gate.md). Several rules that reach the pattern end together are a dispatch group
   (ADR 0176): one node, the choice made at eval. *)
and apply_nud st group =
  let cands = lockstep st ~veto:None ~finish:(fun _ bs -> bs) (List.map (fun r -> (r, r.pattern)) group) [] in
  rule_node cands

(* The leading slot is the already-parsed [left], shared by every candidate; the rest starts with
   the head terminal (the operator token peeked by led_loop, not yet consumed). A group folds by
   its maximum precedence, so the chosen rule may still bind looser than [min_prec]: that is a
   ParseError, never a silent re-parse. Each candidate judges [left] by its own leading slot. *)
and apply_led st ~min_prec group left =
  let tail r =
    match r.pattern with
    | PSlot _ :: rest -> (r, rest)
    | _ -> raise (parse_error "led rule pattern must begin with a slot")
  in
  let finish r bindings =
    match r.pattern with
    | PSlot lead :: _ ->
        guard lead left;
        BVal (lead, left) :: bindings
    | _ -> raise (parse_error "led rule pattern must begin with a slot")
  in
  rule_node (lockstep st ~veto:(Some min_prec) ~finish (List.map tail group) [])

(* One candidate is a plain rule node; several share their operand nodes in a dispatch. *)
and rule_node = function
  | [ (r, bindings) ] -> NRule (r, bindings)
  | cands -> NDispatch cands

(* Walk the candidates' unconsumed patterns together. While their next element is the same for
   the parser it is parsed once ([prefix], reversed, keeps the bindings); where they diverge one
   token selects the branch (spec_rule-groups.md). One candidate left → its own [walk]. Several
   that end together (parser-equal, differing in sorts) each re-slot the shared bindings; one
   whose static guard rejects an operand drops out, the first one's error standing when none is
   left. [finish] completes a candidate's bindings (a led rule's leading slot). Candidates come
   back youngest first. *)
and lockstep st ~veto ~finish (cands : Grammar.cand list) prefix : (rule * binding list) list =
  let check_veto r =
    match veto with
    | Some min_prec when r.prec <= min_prec ->
        raise
          (parse_error
             (Printf.sprintf "\"%s\" binds looser than the enclosing operator" (operator_name r)))
    | Some _ | None -> ()
  in
  match cands with
  | [] -> raise (parse_error "internal: empty rule group")
  | [ (r, rest) ] ->
      check_veto r;
      let shared = reslot r (List.rev prefix) in
      let walked = reading r (fun () -> walk st r rest ~rep:Outside ~outer:Grammar.tset_none []) in
      [ (r, finish r (shared @ walked)) ]
  | (r0, rest0) :: _ -> (
      match Grammar.partition cands with
      | [ _ ] -> (
          match rest0 with
          | [] ->
              check_veto r0;
              let shared = List.rev prefix in
              let judged =
                List.map
                  (fun (r, _) ->
                    try Ok (r, finish r (reslot r shared)) with ParseError _ as e -> Error e)
                  cands
              in
              (match List.filter_map (function Ok c -> Some c | Error _ -> None) judged with
               | [] -> (
                   match judged with
                   | Error e :: _ -> raise e
                   | Ok _ :: _ | [] -> raise (parse_error "internal: empty rule group"))
               | survivors -> survivors)
          | el :: after ->
              let advance_cand (r, rest) = (r, match rest with _ :: t -> t | [] -> []) in
              let tails = List.map advance_cand cands in
              let anchor =
                match el with
                | PSlot _ ->
                    Some (Grammar.shared_anchor ~end_is_term:false ~outer:Grammar.tset_none ~enclosing:(inherited st) tails)
                | PTerm _ | POpt _ | PRep _ | PAlt _ | PNotword _ | PCap _ -> None
              in
              let bs = step ?anchor ~own:(List.map fst cands) st r0 (erase_typ el) after ~rep:Outside ~outer:Grammar.tset_none in
              lockstep st ~veto ~finish tails (List.rev_append bs prefix))
      | parts -> lockstep st ~veto ~finish (diverge st parts) prefix)

(* A rule whose body is a native is a reader (ADR 0173): a ParseError raised while it reads says
   which one, `_macro: expected terminal "_end"`. The innermost reader names it, once: the message
   it tagged is the one an outer reader finds unchanged. *)
and reading r f =
  match r.macro with
  | Native _ -> (
      try f ()
      with ParseError (msg, at) when not (msg == !reader_tagged) ->
        let tagged = r.head ^ ": " ^ msg in
        reader_tagged := tagged;
        raise (ParseError (tagged, at)))
  | Macro _ | Nil | Val _ | Place _ | NT _ | Pat _ | RuleV _ | VSeq _ -> f ()

(* Is terminal [t] next? The newline terminal is the line end itself; any other is seen across a
   newline, like [walk_opt]'s gate. Shared by [diverge] and [walk_alt]. *)
and terminal_seen st t =
  if String.equal t nl_head then (match peek st with Some TNL | None -> true | Some _ -> false)
  else match peek_nl st with Some (TWord w) -> String.equal w t | Some (TNum _) | Some TNL | None -> false

(* The part of a diverging group that the next token selects: terminals first (seen across a
   newline), then the `_notword`-led part (on the very next token), then the slot-led rest under
   [walk_opt]'s slot gate, then the pattern end. *)
and diverge st (parts : Grammar.cand list list) =
  let branches =
    List.filter_map
      (function [] -> None | (_, rest) :: _ as part -> Some (Grammar.branch_of rest, part))
      parts
  in
  let terminal_seen = terminal_seen st in
  let find p = List.find_map (fun (br, part) -> if p br then Some part else None) branches in
  let by_terminal = find (function Grammar.Starts t -> terminal_seen t | Ends | SlotLed | Gated | Excludes _ -> false) in
  let by_notword = find (function Grammar.Excludes ws -> notword_ahead st ws | Ends | Starts _ | SlotLed | Gated -> false) in
  let by_slot = find (function Grammar.SlotLed -> slot_gate st ~follow:Grammar.tset_none | Ends | Starts _ | Gated | Excludes _ -> false) in
  let at_end = find (function Grammar.Ends -> true | Starts _ | SlotLed | Gated | Excludes _ -> false) in
  match Option.join (List.find_opt Option.is_some [ by_terminal; by_notword; by_slot; at_end ]) with
  | Some part -> part
  | None ->
      let expected =
        List.filter_map
          (fun (br, _) ->
            match br with
            | Grammar.Starts t -> Some (Printf.sprintf "%S" t)
            | Ends | SlotLed | Gated | Excludes _ -> None)
          branches
      in
      raise (parse_error ("expected " ^ String.concat " or " expected))

(* Rebind the shared prefix's bindings to the chosen rule's own slots, position by position, and
   judge them by its types. *)
and reslot r bindings =
  let pels = match r.role with Nud -> r.pattern | Led -> (match r.pattern with _ :: t -> t | [] -> []) in
  let rec go bs slots =
    match (bs, slots) with
    | [], _ -> []
    | b :: bs', s :: ss ->
        (match b with
         | BVal (_, n) -> guard s n; BVal (s, n)
         | BNil _ -> BNil s
         | BCollect (_, ns) -> List.iter (guard s) ns; BCollect (s, ns))
        :: go bs' ss
    | _ :: _, [] -> raise (parse_error "internal: more shared bindings than slots")
  in
  go bindings (opt_slots pels)

(* Walk the remaining pelems into one binding per slot (§6.3): match terminals literally, parse
   slots at their slot precedence (§2) and type-guard each, descend into `_opt` (FOLLOW-gated,
   spec_follow-gate.md). [~outer] is what follows the *whole* [pels] list — inherited from the
   enclosing `_opt`/`_rep`, [None] at top level — threaded through so a nested `_opt`/`_rep`'s own
   FOLLOW ([Grammar.follow_of]) matches exactly what [Build.check_follow] validated at install
   time. [acc] is reverse-accumulated.
   [~rep] is [Separated]/[Adjacent] only for [walk_rep]'s call over its body, whose loop does the
   collecting, so a collect slot there comes back as a plain [BVal]. Reached any other way
   ([Outside]) a collect slot binds a one-element sequence.
   [~after] is what follows [pels] in the enclosing pattern when a `_cap` walks it inlined. *)
and walk ?(after = []) st r pels ~rep ~outer acc =
  match pels with
  | [] -> List.rev acc
  | el :: rest ->
      let rest_after = match after with [] -> rest | _ :: _ -> rest @ after in
      walk ~after st r rest ~rep ~outer (List.rev_append (step st r el rest_after ~rep ~outer) acc)

(* One pattern element, [rest] being what follows it: the bindings it produces, in order. A slot
   shared by a rule group gets its [anchor] from the whole group ([Grammar.shared_anchor]). *)
and step ?anchor ?own st r el rest ~rep ~outer =
  match el with
  (* The newline terminal matches a [TNL] and nothing else (ADR 0081) — and must not be skipped
     over on the way, which is why the skip below is conditional. *)
  | PTerm t when String.equal t nl_head -> (
      match peek st with
      | Some TNL -> advance st; []
      (* end of input is a line end too, and there is nothing to consume *)
      | None -> []
      | Some (TWord _ | TNum _) -> raise (parse_error "expected end of line"))
  | PTerm t -> (
      (* the pattern is open, so a newline before its next terminal is skipped (ADR 0079) *)
      skip_nl st;
      match peek st with
      | Some (TWord w) when String.equal w t -> advance st; []
      | Some (TWord _ | TNum _) | Some TNL | None ->
          raise (parse_error (Printf.sprintf "expected terminal %S" t)))
  (* A body slot reads UNITS, not one expression, so none of the precedence machinery below
     applies to it — its extent is the terminal that follows it ([Build.check_body_slots]
     guarantees there is one). *)
  | PSlot ({ mode = Body mode_g; _ } as slot) ->
      let stop = match Grammar.uncap rest with PTerm t :: _ -> Some t | _ -> None in
      (* [rest] is a suffix of [r.pattern] (a body slot never sits inside `_opt`/`_rep`), so the
         element before the slot sits at the index just ahead of it *)
      let at = List.length r.pattern - List.length rest - 1 in
      let opener = match List.nth_opt r.pattern (at - 1) with Some (PTerm t) when at > 0 -> Some t | _ -> None in
      let slice = body_slice st ~opener ~stop in
      (* a reader's body, or the body of a `_macro` rule, is the content itself: a whole inner
         `_macro ... _end` is part of it, never the body *)
      let literal = (match r.macro with Native _ -> true | Macro _ | Nil | Val _ | Place _ | NT _ | Pat _ | RuleV _ | VSeq _ -> false)
                    || opener = Some "_macro" in
      (* `_bindin`: the slice chunked again under G's lexical rules, read under G plus the rule(s)
         holding the slot, and no host rule *)
      let g, toks =
        match mode_g with
        | None -> (st.g, slice)
        | Some g ->
            let own = match own with Some l -> l | None -> [ r ] in
            let bol =
              let rec at i = if i >= Array.length st.toks then true
                else if Array.length slice > 0 && st.toks.(i) == slice.(0) then starts_line st.toks i
                else at (i + 1) in
              at 0
            in
            (Grammar.with_rules g own, rechunk ~bol g.lex slice)
      in
      if slot.collect then [ BCollect (slot, parse_seq g toks) ]
      else begin
        let node = wrap_body ~literal g toks in
        guard slot node;
        [ BVal (slot, node) ]
      end
  | PSlot slot ->
      (* A terminal-led
         `_opt` counts, for the same reason — its raw terminal, if present, has no led rule
         and stops the fold regardless ([Grammar.next_is_term]). A slot-led `_opt` does NOT:
         its content (if present) is itself an expression with no fixed anchor. *)
      let next_is_term =
        (* end of this pattern list: what follows is the enclosing `_opt`'s FOLLOW, or — inside a
           `_rep` — the next iteration's separator or the stop, both terminals (ADR 0069) *)
        let end_is_term =
          match rep with
          | Separated -> true
          | Adjacent -> false
          | Outside -> outer <> Grammar.tset_none
        in
        match anchor with
        | Some (next_is_term, _) -> next_is_term
        | None -> Grammar.next_is_term ~end_is_term rest
      in
      (* nothing anchors this slot's end: it is an element of an unseparated `_rep` with no
         terminal after it, so it must be a single atom (ADR 0069) *)
      let atom = (match rep with Adjacent -> not next_is_term | Separated | Outside -> false) in
      let sp = Grammar.slot_prec ~prec:r.prec ~right:r.right ~next_is_term ~atom in
      (* This slot's anchoring terminals, inherited by whatever rule ends up parsing it (P1b):
         they stop its led fold (ADR 0126), and a nested rule's trailing `_opt`/`_rep` cannot see
         past its own pattern otherwise. A slot with none pushes nothing, so it inherits the
         enclosing slot's. *)
      let own =
        match anchor with
        | Some (_, own) -> own
        | None -> Grammar.slot_anchor ~outer ~enclosing:(inherited st) rest
      in
      let pushed = own.terms <> Grammar.tset_none in
      if pushed then st.pending <- own :: st.pending;
      let start = st.pos in
      let node =
        match parse st sp with
        | node -> node
        | exception e ->
            if pushed then st.pending <- List.tl st.pending;
            raise e
      in
      if pushed then st.pending <- List.tl st.pending;
      let node = match slot.mode with
        | Defer -> defer_wrap st start node
        | Plain | Body _ -> node
      in
      guard slot node;
      [ (match rep with
         | Outside when slot.collect -> BCollect (slot, [ node ])
         | Outside | Separated | Adjacent -> BVal (slot, node)) ]
  (* one token outside the set, read without skipping a newline: the newline may be that token *)
  | PNotword ws ->
      if notword_ahead st ws then (advance st; [])
      else raise (parse_error (Printf.sprintf "expected a token other than %s" (String.concat ", " (List.map (Printf.sprintf "%S") ws))))
  (* A cap walks its sub-pattern as if inlined, and binds the text of the tokens that walk consumed
     ahead of the sub-pattern's own bindings (ADR 0138). A newline skipped on the way in is layout,
     not part of the text. *)
  | PCap (x, sub) ->
      let start = st.pos in
      let inner = walk st r sub ~after:rest ~rep ~outer [] in
      let first =
        if takes_nl_first st sub then start
        else
          let i = ref start in
          while !i < st.pos && (match st.toks.(!i).k with TNL -> true | TWord _ | TNum _ -> false) do incr i done;
          !i
      in
      BVal (Grammar.cap_slot x, NLit (seq_of_string (span_text st.toks first st.pos))) :: inner
  | POpt sub -> walk_opt st r sub ~follow:(Grammar.follow_of ~outer rest)
  | PRep sub ->
      walk_rep st r sub ~nested:(rep <> Outside) ~stop:(Grammar.follow_of ~outer rest)
        ~closed:(Grammar.slot_anchor ~outer ~enclosing:Grammar.tset_none rest).closed
  | PAlt bs -> walk_alt st r bs ~rep ~follow:(Grammar.follow_of ~outer rest)

(* The tokens of a `_bindbody`/`_bindin` slot. Its extent is a token balance, with no parse
   (ADR 0110): [opener] (the terminal before the slot) raises the depth, [stop] lowers it, and
   [stop] at depth 0 ends the slot, left for the pattern's own terminal. A stop of newline is a
   [TNL]. *)
and body_slice st ~opener ~stop =
  let start = st.pos in
  let is_stop k =
    match stop, k with
    | Some t, TNL -> String.equal t nl_head
    | Some t, TWord w -> String.equal t w
    | Some _, TNum _ | None, (TWord _ | TNum _ | TNL) -> false
  in
  (* a body that ends at `_end` balances every `_end` opener, not only the terminal before the
     slot: a nested `_pattern ... _end` must not cut it short *)
  let ends_at_end = (match stop with Some t -> String.equal t "_end" | None -> false) in
  let is_opener k =
    match k with
    | TWord w ->
        (match opener with Some t -> String.equal t w | None -> false)
        || (ends_at_end && Lex.is_end_opener w)
    | TNum _ | TNL -> false
  in
  let depth = ref 0 and fin = ref false in
  while not !fin do
    match peek st with
    | None ->
        (match stop with
         | Some t when not (String.equal t nl_head) ->
             raise (parse_error (Printf.sprintf "expected terminal %S" t))
         | Some _ | None -> fin := true)
    | Some k when is_stop k -> if !depth = 0 then fin := true else (decr depth; advance st)
    | Some k -> if is_opener k then incr depth; advance st
  done;
  (* the newlines around the body are layout, so they must not decide whether it passes through *)
  let is_nl i = match st.toks.(i).k with TNL -> true | TWord _ | TNum _ -> false in
  let first = ref start and last = ref st.pos in
  while !first < !last && is_nl !first do incr first done;
  while !last > !first && is_nl (!last - 1) do decr last done;
  Array.sub st.toks !first (!last - !first)

(* A body slice as a macro body like a deferred slot's (ADR 0085), parsed under [g] when it
   runs, one unit at a time. An explicit inline `_macro ... _end` as the whole body passes through
   as itself, same as a deferred slot accepts both forms — unless the slot is [literal]. *)
and wrap_body ~literal g slice =
  let n = Array.length slice in
  match (if n > 0 then Some slice.(0).k else None) with
  | Some (TWord "_macro") when (not literal) && is_whole_macro slice ->
      NBuild (Array.sub slice 1 (n - 2), g, ref None)
  | Some _ | None -> NBuild (slice, g, ref None)

(* The expressions of [toks] under [g], in sequence: each a maximal parse at the loosest
   precedence, newlines between them skipped (what a `_collect` body's contents are). *)
and parse_seq (g : grammar) (toks : tok array) : node list =
  let st = { toks; pos = 0; g; pending = []; body_floor = 0 } in
  let out = ref [] in
  skip_nl st;
  while st.pos < Array.length toks do
    let n = parse st Grammar.loosest in
    out := n :: !out;
    skip_nl st
  done;
  List.rev !out

(* Is this slice exactly ONE `_macro … _end`, wrapper included? Only then does it pass through
   as itself — `_macro … _end _macro … _end` is two units, a body of its own. *)
and is_whole_macro slice =
  let n = Array.length slice in
  n >= 2
  && (match slice.(n - 1).k with TWord "_end" -> true | TWord _ | TNum _ | TNL -> false)
  && (let bal = ref 0 and ok = ref true in
      Array.iteri
        (fun i t ->
          (match t.k with
           | TWord w when Lex.is_end_opener w -> incr bal
           | TWord "_end" -> decr bal
           | TWord _ | TNum _ | TNL -> ());
          if !bal = 0 && i < n - 1 then ok := false)
        slice;
      !ok && !bal = 0)

(* Read ONE unit on body level: [body_floor] is raised to the current [pending], so a newline has
   nothing open above it and closes the unit (ADR 0079/0083). Shared by [parse_unit] and
   [read_body], so a body and a source file segment by one rule. A leftover token is legal only
   where the body's own terminal stands; anything else is a trailing-token error, so `print X Y`
   never silently becomes two units (ADR 0151). *)
and body_unit st ~stop =
  let saved = st.body_floor in
  st.body_floor <- List.length st.pending;
  let node = try parse st Grammar.loosest with e -> st.body_floor <- saved; raise e in
  st.body_floor <- saved;
  (match peek st with
   | None | Some TNL -> ()
   | Some (TWord w) when (match stop with Some t -> String.equal w t | None -> false) -> ()
   | Some (TWord _ | TNum _) ->
       raise
         (parse_error ?at:(tok_at st.toks.(st.pos))
            (Printf.sprintf "trailing token %s after expression unit"
               (describe_tok st.toks.(st.pos)))));
  node

(* `_binddefer` (§4.5): the slot was parsed normally, so precedence decided its extent; the node
   is discarded and the consumed slice becomes a macro body, which the rule macro `_exec`s when
   and as often as it likes. An explicit inline macro passes through. *)
and defer_wrap st start node =
  match node with
  | NBuild _ -> node
  | NCore _ | NLit _ | NKey _ | NRule _ | NDispatch _ | NSeq _ ->
      NBuild (Array.sub st.toks start (st.pos - start), st.g, ref None)

(* An `_alt` (T-044): the branch the next token selects, in [diverge]'s order; absent branches
   bind as a skipped `_opt` does. Leads are read through leading caps. *)
and walk_alt st r branches ~rep ~(follow : Grammar.tset) =
  let pick p = List.find_opt (fun b -> p (Grammar.uncap b)) branches in
  let by_terminal = pick (function PTerm t :: _ -> terminal_seen st t | _ -> false) in
  let by_notword = pick (function PNotword ws :: _ -> notword_ahead st ws | _ -> false) in
  let by_slot =
    match pick (function (PSlot _ | POpt _ | PRep _ | PAlt _) :: _ -> true | _ -> false) with
    | Some _ as b when slot_gate st ~follow -> b
    | Some _ | None -> None
  in
  let taken =
    match List.find_opt Option.is_some [ by_terminal; by_notword; by_slot ] with
    | Some b -> b
    | None -> pick (fun b -> b = [])
  in
  match taken with
  | None ->
      let leads, _, _ = Grammar.alt_leads branches in
      raise
        (parse_error
           (match leads with
            | Grammar.Only l -> "expected " ^ String.concat " or " (List.map (Printf.sprintf "%S") l)
            | Except l -> "expected a token other than " ^ String.concat ", " (List.map (Printf.sprintf "%S") l)))
  | Some taken ->
      List.concat_map
        (fun b ->
          if b != taken then absent_bindings b
          else begin
            (* a terminal lead was seen across a newline; a `_notword` lead may be the newline *)
            (match Grammar.uncap b with
             | [] | PNotword _ :: _ -> ()
             | PTerm t :: _ when String.equal t nl_head -> ()
             | _ -> skip_nl st);
            walk st r b ~rep ~outer:follow []
          end)
        branches

(* An `_opt` sub-pattern, gated LL(1) (ADR 0066/0067): terminal-led enters iff
   the next token is its lead terminal; `_notword`-led iff the very next token matches it;
   slot-led iff [slot_gate] says so; an `_opt`/`_rep`-led one is out of scope. Absent, it consumes
   nothing and binds every inner slot absent ([absent_bindings]). *)
and walk_opt st r sub ~follow =
  (* the gates look past a newline ([peek_nl]) without consuming it; only entering skips it *)
  let enter_sub () = skip_nl st; walk st r sub ~rep:Outside ~outer:follow [] in
  match Grammar.uncap sub with
  | PNotword ws :: _ ->
      if notword_ahead st ws then walk st r sub ~rep:Outside ~outer:follow [] else absent_bindings sub
  | PTerm t :: _ -> (
      match peek_nl st with
      | Some (TWord w) when String.equal w t -> enter_sub ()
      | Some (TWord _ | TNum _) | Some TNL | None -> absent_bindings sub)
  | PSlot _ :: _ -> if slot_gate st ~follow then enter_sub () else absent_bindings sub
  | PAlt _ :: _ -> raise (parse_error "an _opt sub-pattern led by _alt is out of scope")
  | (POpt _ | PRep _) :: _ ->
      raise (parse_error "an _opt sub-pattern led by _opt/_rep is out of scope")
  | PCap _ :: _ -> raise (parse_error "internal: [uncap] leaves no leading _cap")
  | [] -> absent_bindings sub

(* Does a slot-led alternative start here? Only a negative test is possible, since a value's
   FIRST is effectively every token: yes iff a token is left on the line and it is not the
   FOLLOW. [peek], not [peek_nl]: a slot-led gate cannot tell a continuation from the next unit,
   so end of line ends it. Shared by [walk_opt] and the group divergence [diverge]. *)
and slot_gate st ~follow =
  match peek st with
  | None | Some TNL -> false
  | Some (TNum _) -> true
  | Some (TWord w) -> (
      if follow <> Grammar.tset_none then not (Grammar.tset_mem follow w)
      (* no FOLLOW of our own: inherit the enclosing slot's terminals from [st.pending]; with
         nothing pending, any token left enters *)
      else (match st.pending with (a : Grammar.anchor) :: _ -> not (Grammar.tset_mem a.terms w) | [] -> true))

(* All slots reachable inside a sub-pattern, bound absent: Nil for a scalar slot, the empty
   sequence for a collect slot (ADR 0066). *)
and absent_bindings pels =
  List.map
    (fun s -> if s.collect then BCollect (s, []) else BNil s)
    (opt_slots pels)

and opt_slots pels =
  List.concat_map
    (function
      | PSlot s -> [ s ]
      | POpt sub | PRep sub -> opt_slots sub
      | PAlt bs -> List.concat_map opt_slots bs
      | PNotword _ -> []
      | PCap (x, sub) -> Grammar.cap_slot x :: opt_slots sub
      | PTerm _ -> [])
    pels

(* Whether a newline ahead of [pels] can be its first matched token rather than skipped: only a
   newline terminal, a `_notword` outside whose set it lies, or a nud rule on the newline head
   take it in place. Gated and alternative leads count if any of them can. *)
and takes_nl_first st pels =
  match Grammar.uncap pels with
  | [] -> false
  | PTerm t :: _ -> String.equal t nl_head
  | PNotword ws :: _ -> not (List.mem nl_head ws)
  | PSlot _ :: _ -> Grammar.find_nud st.g nl_head <> []
  | (POpt sub | PRep sub) :: rest -> takes_nl_first st sub || takes_nl_first st rest
  | PAlt bs :: rest -> List.exists (takes_nl_first st) bs || takes_nl_first st rest
  | PCap _ :: _ -> raise (parse_error "internal: [uncap] leaves no leading _cap")

(* A `_rep … _end` block ([Native]'s pattern blocks guarantee ≥1 collect slot and a flat body). Match
   the sub-pattern until the next token is [stop], its FOLLOW, or the line or input ends ([closed]:
   whether a terminal of [stop] must follow); each
   dst gathers its per-iteration nodes into one [BCollect], bound by the first slot of that dst, the others bind empty (bindings stay positional). Zero iterations bind empty
   sequences. LL(1), no backtracking. *)
and walk_rep st r sub ~nested ~stop ~closed =
  let leads = Grammar.rep_leads sub in
  let body_pos = if leads = Grammar.tset_none then Adjacent else Separated in
  let cslots = opt_slots sub in
  (* one buffer per distinct dst, so slots sharing it keep the iteration order *)
  let bufs : (string, node list) Hashtbl.t = Hashtbl.create 4 in
  let push dst ns =
    Hashtbl.replace bufs dst (List.rev_append ns (Option.value ~default:[] (Hashtbl.find_opt bufs dst)))
  in
  (* Same split as [walk_opt]'s gate: a [Separated] body's next iteration is announced by a
     terminal, so it may be seen across a newline; an [Adjacent] one is slot-led, so the newline
     stops the repetition — unless [closed]: a terminal must still follow, so the unit cannot end
     here and the next line holds either it or another element (ADR 0147). A body that a
     `_notword` may lead ([Except] leads) iterates iff the very next token, a newline included,
     is one of them. *)
  let iterates () =
    match leads with
    | Grammar.Except ws -> (
        match peek st with
        | Some (TWord w) when Grammar.tset_mem stop w -> false
        | Some k -> not (List.exists (tok_is_term k) ws)
        | None -> false)
    | Only _ -> (
        match (match body_pos with Separated -> peek_nl st | Adjacent when closed -> peek_nl st | Adjacent | Outside -> peek st) with
        (* an [Except] stop holds the leads too: prefer taking, as the gates do *)
        | Some (TWord w) when (match stop with Grammar.Except _ -> Grammar.tset_mem leads w | Only _ -> false) -> true
        | Some (TWord w) when Grammar.tset_mem stop w -> false
        (* a terminal-led body gates positively, like [walk_opt]: anything but its lead ends the
           repetition, so a `_rep` at the pattern's end does not swallow the next line *)
        | Some (TWord w) when leads <> Grammar.tset_none && not (Grammar.tset_mem leads w) -> false
        | Some (TNum _) when leads <> Grammar.tset_none -> false
        | None | Some TNL -> false
        | Some (TWord _) | Some (TNum _) -> true)
  in
  let go = ref true in
  while !go do
    match iterates () with
    | false -> go := false
    | true ->
        List.iter
          (function
            | BVal (s, n) -> push s.dst [ n ]
            | BCollect (s, ns) -> push s.dst ns
            | BNil _ -> ())
          (walk st r sub ~rep:body_pos ~outer:(Grammar.tset_union leads stop) [])
  done;
  let seen = Hashtbl.create 4 in
  List.map
    (fun s ->
      if Hashtbl.mem seen s.dst then BCollect (s, [])
      else begin
        Hashtbl.add seen s.dst ();
        let ns = List.rev (Option.value ~default:[] (Hashtbl.find_opt bufs s.dst)) in
        (* inside an outer `_rep` the iteration's matches are one element of its buffer *)
        if nested then BVal (s, NSeq ns) else BCollect (s, ns)
      end)
    cslots

(* Static type guard (§4.2): only what is checkable without eval — a literal's sort and an inline
   macro's. A key, rule or core-op result is a runtime question for [Eval.coerce] (ADR 0064/0070).
   [TPattern]/[TNT]/[TRule] are value tags no binding keyword yields; their arms are unreachable
   but spelled out, so a new sort is a compile error here. *)
and guard slot node =
  match node with
  | NKey _ -> ()
  (* a string literal (`_word x`) is statically a
     sequence of chars, so it binds where that type is wanted — nil or the matching string slot *)
  | NLit (VSeq (TChar, _)) -> (
      match slot.sort with
      | Raw | Sort (TNil | TSeq (TChar | TNil)) -> ()
      | Sort (TPlace | TMacro | TPattern | TNT | TRule | TChar | TInt | TFloat | TSeq _) ->
          raise (parse_error "type guard: a string literal binds only to a string/nil slot"))
  (* a rule may yield any value form, a key included, so `1 + 1 = 5` is a RunError, not a
     ParseError (ADR 0064/0070) *)
  | NRule _ | NDispatch _ -> ()
  | NSeq _ -> ()
  (* `_get X` yields a key, `_nth` whatever the element is *)
  | NCore _ -> ()
  | NLit v -> (
      (* TChar is value-like: a literal may be a codepoint; [coerce] converts it to a char *)
      match slot.sort with
      | Raw | Sort (TNil | TChar) -> ()
      | Sort TInt -> (
          match v with
          | Val (Int _) -> ()
          | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | RuleV _ | VSeq _ ->
              raise (parse_error "type guard: an int slot takes only an int"))
      | Sort TFloat -> (
          match v with
          | Val (Flt _) -> ()
          | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | RuleV _ | VSeq _ ->
              raise (parse_error "type guard: a float slot takes only a float"))
      | Sort (TSeq TNil) -> (
          match v with
          | VSeq _ -> ()
          | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | RuleV _ ->
              raise (parse_error "type guard: a seq slot takes only a sequence"))
      | Sort (TPlace | TMacro | TPattern | TNT | TRule | TSeq _) ->
          raise (parse_error "type guard: a value expression cannot bind to a non-value slot"))
  | NBuild _ -> (
      (* an [NBuild] is always a macro body (§7c) *)
      match slot.sort with
      | Raw | Sort (TMacro | TNil) -> ()
      | Sort (TPlace | TPattern | TNT | TRule | TChar | TInt | TFloat | TSeq _) ->
          raise (parse_error "type guard: an inline _macro binds only to a macro/nil slot"))

(* Read ONE unit out of [toks] at [pos] — the entry point for the top-level driver and a macro
   body alike (ADR 0079): a unit is a maximal Pratt parse. Leading newlines are skipped; [None]
   means only newlines are left. Returns the node and the position after it. *)
let parse_unit (g : grammar) (toks : tok array) (pos : int) : (node * int) option =
  let n = Array.length toks in
  let i = ref pos in
  while !i < n && (match toks.(!i).k with TNL -> true | TWord _ | TNum _ -> false) do incr i done;
  if !i >= n then None
  else begin
    let st = { toks; pos = !i; g; pending = []; body_floor = 0 } in
    (* [stop:None] — frame 0's body is the whole stream, so nothing but the end ends it.
       [node] in its own [let]: tuple element order is unspecified in OCaml, and [st.pos] read
       first would report the position BEFORE the parse (docs/dev.md, OCaml gotchas). *)
    let node = body_unit st ~stop:None in
    Some (node, st.pos)
  end

(* One unit and nothing else — the contract the tests assert on, and the only form that catches
   a *second* unit in the same slice. *)
let parse_expr (g : grammar) (u : tok array) : node =
  match parse_unit g u 0 with
  | None -> raise (parse_error "empty expression unit")
  | Some (node, endp) ->
      let n = Array.length u in
      let rec only_sep i =
        i >= n || (match u.(i).k with TNL -> only_sep (i + 1) | TWord _ | TNum _ -> false)
      in
      if not (only_sep endp) then
        raise
          (parse_error ?at:(tok_at u.(endp))
             (Printf.sprintf "trailing token %s after expression unit" (describe_tok u.(endp))));
      node

(* `_parse`'s entry point: [s] chunked under the lexical rules of [g], then [parse_seq]. *)
let parse_text (g : grammar) (s : string) : node list = parse_seq g (Lex.tokenize ~rules:g.lex s)
