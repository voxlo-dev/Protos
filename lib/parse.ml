(* Pratt parser and side-effect-free pattern match — see docs/architecture.md, "Parser".
   A unit's parse is pure: the pattern match binds nothing in the dict, evaluates nothing, and
   touches no discarded branch (§4.1 invariant). Bare identifiers become NKey atoms with no
   lookup (§4.2, §7.1) — the type behind a key is a runtime question, resolved at bind
   coercion (§6.2), so the parse cannot know it. *)

open Types

(* --- Pratt parser + side-effect-free pattern match (§4.2) ------------------ *)

(* [pending] carries the FOLLOW of every slot currently being parsed, innermost first — the
   enclosing rules' terminals a nested rule's own pattern cannot see (spec_follow-gate.md P1b).
   Pushed/popped in [walk]'s [PSlot] branch around the recursive [parse] call; a slot whose own
   FOLLOW is undecidable (the next element is itself a slot/`_opt`) pushes nothing, same as a
   slot with no FOLLOW at all. *)
(* [body_floor] is how deep [pending] was when the current UNIT started (ADR 0085). It splits
   two questions that used to share one stack: *which* terminal an enclosing rule is waiting for
   (that is [pending], for the `_opt` gate), and *whether anything above this unit is open at all*
   (that is [pending] being no deeper than the floor, for the EOL default). A body's own stop
   terminal sits on [pending] so nested `_opt`s still inherit it, yet does not count as "open" for
   the newline — which is exactly what makes a line break close a statement inside `{ … }`. *)
type pstate = {
  toks : tok array;
  mutable pos : int;
  g : grammar;
  mutable pending : string list;
  mutable body_floor : int;
  (* Did the nud just taken come from a `_unit`-marked rule (ADR 0086)? Set by [nud] on the way
     out, read and cleared by its caller [parse] — a nested slot parse clears it before the
     enclosing rule gets to set its own, so it always describes the innermost completed nud. *)
  mutable unit_head : bool;
}

(* Where a [walk] sits relative to a `_rep`, which decides two unrelated things: whether a
   collect slot binds here or is collected by [walk_rep]'s own loop, and what anchors the end of
   a body-final slot (ADR 0069). [Separated] is a terminal-led body (`_rep _word , _bind X _end`):
   every iteration boundary is a terminal, so the element may be a full expression. [Adjacent] is
   a slot-led one (`_rep _collect _binddefer X _end`): the next token is the next element and
   nothing stops a fold, so the element can only be an atom. *)
type rep_pos = Outside | Separated | Adjacent

(* --- core ops as nuds (ADR 0071) ------------------------------------------- *)

(* The fixed-arity core ops: keyword, opcode, and how many operands the nud reads — the one
   table both directions ([core_op], [Oracle.opcode_str]'s round-trip test) are checked against.
   Every operand is read at [Grammar.tightest], so exactly one nud atom (ADR 0075). Nesting is
   unaffected — a nud is entered regardless of [min_prec] — so `_store K _add A B` still parses
   without brackets; only a surface led operator in operand position needs `( )`. *)
let core_ops =
  [ ("_store", Store, 2); ("_del", Delete, 1);
    ("_add", Add, 2); ("_sub", Sub, 2); ("_mul", Mul, 2); ("_div", Div, 2); ("_mod", Mod, 2);
    ("_and", And, 2); ("_or", Or, 2); ("_xor", Xor, 2);
    ("_whilenot0", Whilenz, 2); ("_whileneg", Whilelz, 2);
    ("_exec", Exec, 1); ("_print", Print, 1); ("_input", Input, 0);
    ("_read", Read, 2); ("_write", Write, 2);
    ("_len", Len, 1); ("_nth", Nth, 2); ("_setnth", Setnth, 3); ("_append", Append, 2);
    ("_typeof", Typeof, 1); ("_unrule", Unrule, 1);
    ("_get", Get, 1);
    ("_float", Cast ToFloat, 1); ("_int", Cast ToInt, 1); ("_char", Cast ToChar, 1) ]

let core_op_tbl =
  let t = Hashtbl.create 32 in
  List.iter (fun (w, op, a) -> Hashtbl.replace t w (op, a)) core_ops;
  t

let core_op w = Hashtbl.find_opt core_op_tbl w

(* peeks the token KIND: the Pratt parser dispatches on it and never on a source span *)
let peek st = if st.pos < Array.length st.toks then Some st.toks.(st.pos).k else None
let advance st = st.pos <- st.pos + 1

(* The head a [TNL] token dispatches on (ADR 0081). Not a reserved word but a reserved
   *character*: [Lex.tokenize] splits chunks on whitespace, so no source chunk can spell it and
   nothing else can ever match this terminal. `EOL` is the dict default that writes it. *)
let nl_head = "\n"

(* --- the EOL default (ADR 0079) -------------------------------------------- *)

(* A newline is skipped wherever a construct is still open: an operand position, a pattern's
   next terminal, a `_pattern` block's element list. Only [led_loop] treats it as a stop — and
   that is what ends a unit on body level, since a *completed* parse folds no further. An
   expression therefore runs on across lines exactly as long as something is unfinished, which
   is Python's implicit line joining. *)
(* Is anything open ABOVE the unit being read? See [body_floor]. *)
let nothing_open st = List.length st.pending <= st.body_floor

let rec skip_nl st =
  match peek st with Some TNL -> advance st; skip_nl st | Some (TWord _ | TNum _) | None -> ()

(* Does this token match a pattern terminal? The newline is a terminal like any other
   (ADR 0081), it just arrives as its own token kind rather than as a chunk. *)
let tok_is_term k t =
  match k with
  | TWord w -> String.equal w t
  | TNL -> String.equal nl_head t
  | TNum _ -> false

(* Look PAST newlines without consuming them — for a gate that may decline. Two rules meet
   here, and the split is what keeps the EOL default honest:
   - A gate led by a TERMINAL uses this. Its FIRST is one specific word, so seeing that word on
     the next line is unambiguously a continuation of this construct (`… then { … }` / newline /
     `else { … }`), never the start of a new unit.
   - A gate led by a SLOT uses plain [peek] instead and stops at the newline. A value's FIRST is
     effectively every token, so looking past would swallow whatever follows — the next unit
     included. Nothing is open there, and an optional continuation is not a reason to join lines.
   Either way the newline is not consumed: an absent `_opt` that had eaten it would take the
   unit boundary with it. *)
let peek_nl st =
  let n = Array.length st.toks in
  let rec go i =
    if i >= n then None
    else match st.toks.(i).k with TNL -> go (i + 1) | (TWord _ | TNum _) as k -> Some k
  in
  go st.pos

(* The precedence a led group folds by: its highest (an empty group never folds). *)
let group_prec (group : rule list) = List.fold_left (fun m r -> max m r.prec) min_int group

(* A pattern element with its slot types erased: a shared prefix is parsed before the rule is
   chosen, so no candidate's types may judge it; [reslot] re-judges it against the chosen rule. *)
let rec erase_typ = function
  | PTerm _ as t -> t
  | PSlot s -> PSlot { s with typ = TNil }
  | PQuote (o, s, c) -> PQuote (o, { s with typ = TNil }, c)
  | POpt sub -> POpt (List.map erase_typ sub)
  | PRep sub -> PRep (List.map erase_typ sub)

(* The terminals a rule is written with, first to last — its name in diagnostics. *)
let operator_name (r : rule) =
  let terms =
    List.filter_map
      (function PTerm t -> Some t | PQuote (o, _, _) -> Some o | PSlot _ | POpt _ | PRep _ -> None)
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
  st.unit_head <- false;
  let left = nud st in
  let stmt = st.unit_head in
  st.unit_head <- false;
  (* A `_unit`-marked rule declares itself a STATEMENT, and a statement is not an operand
     (ADR 0086). Folding it into a led would consume the value the mark says nothing consumes —
     and would make the mark hold only as long as no operator happens to follow. *)
  if stmt then left else led_loop st min_prec left

and led_loop st min_prec left =
  match peek st with
  | Some (TWord w) -> (
      match Grammar.find_led st.g w with
      | group when group_prec group > min_prec ->
          led_loop st min_prec (apply_led st ~min_prec group left)
      | [] | _ :: _ -> left)
  (* The two halves of the EOL default meet here, and [st.pending] is what tells them apart: it
     holds the terminals the enclosing slots are still waiting for. Something still open means
     the fold goes on across the line (`( 1` / newline / `+ 2 )`); nothing open means the fold
     stops, and that is where a unit ends on body level. *)
  (* Nothing open above this unit ⇒ the unit closes here. Since `_bindbody` (ADR 0085) that is a
     structural fact rather than a guess: a body's stop terminal is on [pending] but below
     [body_floor], so a `{ … }` interior answers this exactly as the top level does. *)
  | Some TNL when nothing_open st -> left
  | Some TNL -> (
      (* Inside an open construct, two things could want this newline, and CONTINUATION wins:
         if the next line begins with an operator that binds here, the expression was never
         finished (`( 1` / newline / `+ 2 )`). Only when nothing folds across it does the
         newline dispatch on [nl_head] as an ordinary terminal (ADR 0081) — which is how a
         line-separated block gets its statements.
         Either way, a newline nothing can use is left WHERE IT IS: consuming it would take the
         boundary away from whichever enclosing construct it actually belongs to. *)
      let binds w =
        group_prec (Grammar.find_led st.g w) > min_prec
      in
      let awaited w = match st.pending with t :: _ -> String.equal w t | [] -> false in
      match peek_nl st with
      | Some (TWord w) when binds w -> skip_nl st; led_loop st min_prec left
      (* the terminal the innermost enclosing pattern is waiting for stands on the next line:
         the newline is layout between the two, and belongs to neither *)
      | Some (TWord w) when awaited w -> left
      | Some (TWord _ | TNum _) | Some TNL | None -> (
          match Grammar.find_led st.g nl_head with
          | group when group_prec group > min_prec ->
              led_loop st min_prec (apply_led st ~min_prec group left)
          | [] | _ :: _ -> left))
  | Some (TNum _) | None -> left

(* nud position: a number is a value literal; a word with a nud rule applies it; any other word
   is a bare identifier atom (NKey), coerced only at bind time. *)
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
      | r :: _ as group ->
          let n = apply_nud st group in
          st.unit_head <- r.is_unit;
          n
      | [] -> raise (ParseError "internal: [skip_nl] above rules this out"))
  | Some (TNum n) -> advance st; NLit (Val n)
  (* An `_end` in operand position closes nothing: [capture_build] and [parse_pattern_block]
     consume their own, so anything reaching here is stray. Reported at the token — the
     diagnostic the old balance-counting segmenter gave, and worth keeping: otherwise the error
     surfaces wherever the next unit happens to fail. *)
  | Some (TWord "_end") ->
      raise
        (ParseError
           (Printf.sprintf "unexpected %s: no _macro/_pattern/_opt/_rep/_quote is open here"
              (describe_tok st.toks.(st.pos))))
  | Some (TWord "_macro") -> capture_build st
  (* A pattern body is a sequence of element expressions (P2, ADR 0077, T-007): unlike `_macro`,
     which stays a raw captured slice built once at first eval, these four read their elements
     right here at parse time — each one nud atom (ADR 0075) — and build an [NCore] with the
     element nodes, exactly the shape every other core op already has. *)
  | Some (TWord ("_pattern" | "_opt" | "_rep" | "_quote" as w)) -> parse_pattern_block st w
  (* `_word <token>` is a string literal in expression position (ADR 0056) — the same value the
     pattern element [PTerm] stands for, so a terminal reads the same
     everywhere. Built in, not a grammar rule: it must work before any grammar is loaded. *)
  | Some (TWord "_word") ->
      advance st;
      (match peek st with
       | Some (TWord w) -> advance st; NLit (seq_of_string w)
       | Some (TNum _) -> let raw = st.toks.(st.pos).raw in advance st; NLit (seq_of_string raw)
       | Some TNL | None -> raise (ParseError "_word expects one token"))
  (* A `_bind*` element is a literal, not a computation (T-026): its sort comes from the keyword
     (ADR 0065) and its name from the very next token — one literal, like `_word` — never an
     expression (that would let an installed nud rule shadow a slot name). *)
  | Some (TWord w) when Build.bind_kw_typ w <> None ->
      advance st;
      let typ, mode = Option.get (Build.bind_kw_typ w) in
      (match peek st with
       | Some (TWord name) -> advance st; NLit (NT (Build.mk_slot ~collect:false (typ, mode) name))
       | Some (TNum _) | Some TNL | None ->
           raise (ParseError (Printf.sprintf "%s expects one name" w)))
  (* `_collect` nests around a `_bind*` keyword (ADR 0065/spec_follow-gate.md): each further
     `_collect` adds one more [TSeq] around the element sort. Still a literal — the whole slot is
     known once the keyword chain and the name are read. *)
  | Some (TWord "_collect") ->
      advance st;
      let rec read_collect () =
        match peek st with
        | Some (TWord "_collect") -> advance st; let typ, mode = read_collect () in (TSeq typ, mode)
        | Some (TWord w) when Build.bind_kw_typ w <> None -> advance st; Option.get (Build.bind_kw_typ w)
        | Some (TWord w) ->
            raise (ParseError (Printf.sprintf "_collect must be followed by a _bind* keyword, not %s" w))
        | Some (TNum _) | Some TNL | None ->
            raise (ParseError "_collect must be followed by a _bind* keyword")
      in
      let sort = read_collect () in
      (match peek st with
       | Some (TWord name) -> advance st; NLit (NT (Build.mk_slot ~collect:true sort name))
       | Some (TNum _) | Some TNL | None -> raise (ParseError "_collect expects a name"))
  (* Built in, ahead of the grammar lookup: `_rule`/`_ruleright` install a rule, so no installed
     rule can ever shadow them. Three operands, each one nud atom (ADR 0075) — same law, same
     reading, as every other core op. *)
  (* Built in, ahead of the grammar lookup, for the same reason `_rule` is: it is part of how a
     rule is written. One operand, one nud atom (ADR 0075/0082). *)
  | Some (TWord "_unit") -> advance st; NCore (Unitmark, [ parse st Grammar.tightest ])
  | Some (TWord ("_rule" | "_ruleright" as w)) ->
      let op = if String.equal w "_rule" then Rule else Ruleright in
      advance st;
      let prec = parse st Grammar.tightest in
      let pattern = parse st Grammar.tightest in
      let macro = parse st Grammar.tightest in
      NCore (op, [ prec; pattern; macro ])
  (* Built in, ahead of the grammar lookup: a core op is not installable, so no `_rule` can
     shadow one. Operands are read left to right — an explicit loop, because [List.init]'s
     evaluation order is unspecified and these calls consume the token stream. *)
  | Some (TWord w) when core_op w <> None ->
      let op, a = Option.get (core_op w) in
      advance st;
      let ops = ref [] in
      for _ = 1 to a do ops := parse st Grammar.tightest :: !ops done;
      NCore (op, List.rev !ops)
  | Some (TWord w) -> (
      match Grammar.find_nud st.g w with
      | r :: _ as group ->
          let n = apply_nud st group in
          st.unit_head <- r.is_unit;
          n
      | [] -> advance st; NKey w)
  | None -> raise (ParseError "unexpected end of expression unit")

(* Inline `_macro … _end` operand (§7c, ADR 0010, T-026): capture the raw `… _end` slice
   *including* the wrapper tokens, balancing `_end` via [Lex.is_end_opener]. Parse stays pure —
   nothing is built here (building allocates a body_id); [eval_node] builds it once (memoised).
   The grammar [st.g] is snapshotted into the node and becomes the built macro's [cap] (ADR 0031)
   — taking a persistent grammar's value is pure, so the §4.1 invariant holds. Since P2 this is
   `_macro`'s alone: the pattern heads (`_pattern`/`_opt`/`_rep`/`_quote`) no longer capture a raw
   slice, they read their elements directly ([parse_pattern_block], T-007). *)
and capture_build st =
  let start = st.pos in
  advance st (* past the _macro/_pattern opener *);
  let bal = ref 1 in
  while !bal > 0 do
    match peek st with
    | None -> raise (ParseError "unterminated inline _macro/_pattern (missing _end)")
    | Some (TWord w) when Lex.is_end_opener w -> advance st; incr bal
    | Some (TWord "_end") -> advance st; decr bal
    | Some _ -> advance st
  done;
  NBuild (Array.to_list (Array.sub st.toks start (st.pos - start)), st.g, ref None)

(* `_pattern`/`_opt`/`_rep`/`_quote … _end` (P2, ADR 0077, T-007): read a variable number of
   ELEMENT operands, each one nud atom (ADR 0075) — no different from a core op's fixed-arity
   operand list except in count. The block keeps its internal newlines (the segmenter retains
   [TNL] at `_end`-balance > 0, same as a captured `_macro`), and [nud] raises on [TNL], so each
   iteration must skip it explicitly before deciding whether the next token is `_end` or another
   element. Building the actual [Pat] value — turning each element's VALUE into a [pelem], the
   `_quote` triple, the `_rep`/`_opt` structural checks — is [eval_core]'s job (eval.ml): parsing
   stays pure, nothing here evaluates anything (§4.1). *)
and parse_pattern_block st w =
  let op =
    match w with
    | "_pattern" -> Pattern | "_opt" -> Opt | "_rep" -> Rep | "_quote" -> Quote
    | w -> raise (ParseError (Printf.sprintf "not a pattern-block opener: %S" w))
  in
  advance st (* past the block's own opener *);
  let elems = ref [] and stop = ref false in
  while not !stop do
    skip_nl st;
    match peek st with
    | Some (TWord "_end") -> advance st; stop := true
    | None -> raise (ParseError (Printf.sprintf "unterminated %s (missing _end)" w))
    | Some _ -> elems := parse st Grammar.tightest :: !elems
  done;
  NCore (op, List.rev !elems)

(* A rule is chosen from its head's active group by walking the group's patterns in lockstep
   ([lockstep]); a single-rule group is the degenerate walk. Top level: FOLLOW is end-of-unit
   (spec_follow-gate.md). *)
and apply_nud st group =
  let r, bindings = lockstep st ~veto:None (List.map (fun r -> (r, r.pattern)) group) [] in
  NRule (r, bindings)

(* The leading slot is the already-parsed [left], shared by every candidate; the rest starts with
   the head terminal (the operator token peeked by led_loop, not yet consumed). A group folds by
   its maximum precedence, so the chosen rule may still bind looser than [min_prec]: that is a
   ParseError, never a silent re-parse. *)
and apply_led st ~min_prec group left =
  let tail r =
    match r.pattern with
    | PSlot _ :: rest -> (r, rest)
    | _ -> raise (ParseError "led rule pattern must begin with a slot")
  in
  let r, bindings = lockstep st ~veto:(Some min_prec) (List.map tail group) [] in
  match r.pattern with
  | PSlot lead :: _ ->
      guard lead left;
      NRule (r, BVal (lead, left) :: bindings)
  | _ -> raise (ParseError "led rule pattern must begin with a slot")

(* Walk the candidates' unconsumed patterns together. While their next element is the same for
   the parser it is parsed once ([prefix], reversed, keeps the bindings); where they diverge one
   token selects the branch (spec_rule-groups.md). One candidate left → its own [walk]. *)
and lockstep st ~veto (cands : Grammar.cand list) prefix =
  match cands with
  | [] -> raise (ParseError "internal: empty rule group")
  | [ (r, rest) ] ->
      (match veto with
       | Some min_prec when r.prec <= min_prec ->
           raise
             (ParseError
                (Printf.sprintf "\"%s\" binds looser than the enclosing operator" (operator_name r)))
       | Some _ | None -> ());
      let shared = reslot r (List.rev prefix) in
      (r, shared @ walk st r rest ~rep:Outside ~outer:None [])
  | (r0, rest0) :: _ -> (
      match Grammar.partition cands with
      | [ _ ] -> (
          match rest0 with
          | [] -> lockstep st ~veto [ (r0, rest0) ] prefix
          | el :: after ->
              let advance_cand (r, rest) = (r, match rest with _ :: t -> t | [] -> []) in
              let tails = List.map advance_cand cands in
              let anchor =
                match el with
                | PSlot _ -> Some (Grammar.shared_anchor ~end_is_term:false ~outer:None tails)
                | PTerm _ | PQuote _ | POpt _ | PRep _ -> None
              in
              let bs = step ?anchor st r0 (erase_typ el) after ~rep:Outside ~outer:None in
              lockstep st ~veto tails (List.rev_append bs prefix))
      | parts -> lockstep st ~veto (diverge st parts) prefix)

(* The part of a diverging group that the next token selects: terminals first, then the slot-led
   rest under [walk_opt]'s slot gate, then the pattern end. *)
and diverge st (parts : Grammar.cand list list) =
  let branches =
    List.filter_map
      (function [] -> None | (_, rest) :: _ as part -> Some (Grammar.branch_of rest, part))
      parts
  in
  let terminal_seen t =
    if String.equal t nl_head then (match peek st with Some TNL | None -> true | Some _ -> false)
    else match peek_nl st with Some (TWord w) -> String.equal w t | Some (TNum _) | Some TNL | None -> false
  in
  let find p = List.find_map (fun (br, part) -> if p br then Some part else None) branches in
  let by_terminal = find (function Grammar.Starts t -> terminal_seen t | Ends | SlotLed | Gated -> false) in
  let by_slot = find (function Grammar.SlotLed -> slot_gate st ~follow:None | Ends | Starts _ | Gated -> false) in
  let at_end = find (function Grammar.Ends -> true | Starts _ | SlotLed | Gated -> false) in
  match (by_terminal, by_slot, at_end) with
  | Some part, _, _ | None, Some part, _ | None, None, Some part -> part
  | None, None, None ->
      let expected =
        List.filter_map
          (fun (br, _) -> match br with Grammar.Starts t -> Some (Printf.sprintf "%S" t) | Ends | SlotLed | Gated -> None)
          branches
      in
      raise (ParseError ("expected " ^ String.concat " or " expected))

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
    | _ :: _, [] -> raise (ParseError "internal: more shared bindings than slots")
  in
  go bindings (opt_slots pels)

(* Walk the remaining pelems into one binding per slot (§6.3): match terminals literally, parse
   slots at their slot precedence (§2) and type-guard each, descend into `_opt` (FOLLOW-gated,
   spec_follow-gate.md). [~outer] is what follows the *whole* [pels] list — inherited from the
   enclosing `_opt`/`_rep`, [None] at top level — threaded through so a nested `_opt`/`_rep`'s own
   FOLLOW ([Grammar.follow_of]) matches exactly what [Build.check_follow] validated at install
   time. [acc] is reverse-accumulated. *)
(* [~rep] is [Separated]/[Adjacent] only for the direct call [walk_rep] makes over its body:
   that call's own loop does the per-iteration collecting into a VList, so a collect slot inside
   it must still come back as a plain [BVal] (spec_follow-gate.md P2) — [walk_rep] raises on
   anything else. A collect slot reached any other way ([Outside]: top level, inside an `_opt`)
   is a *scalar-position* collect and binds a one-element sequence, [BCollect (slot, [node])]. *)
and walk st r pels ~rep ~outer acc =
  match pels with
  | [] -> List.rev acc
  | el :: rest ->
      walk st r rest ~rep ~outer (List.rev_append (step st r el rest ~rep ~outer) acc)

(* One pattern element, [rest] being what follows it: the bindings it produces, in order. A slot
   shared by a rule group gets its [anchor] from the whole group ([Grammar.shared_anchor]). *)
and step ?anchor st r el rest ~rep ~outer =
  match el with
  (* The newline terminal matches a [TNL] and nothing else (ADR 0081) — and must not be skipped
     over on the way, which is why the skip below is conditional. *)
  | PTerm t when String.equal t nl_head -> (
      match peek st with
      | Some TNL -> advance st; []
      (* end of input is a line end too, and there is nothing to consume *)
      | None -> []
      | Some (TWord _ | TNum _) -> raise (ParseError "expected end of line"))
  | PTerm t -> (
      (* the pattern is open, so a newline before its next terminal is skipped (ADR 0079) *)
      skip_nl st;
      match peek st with
      | Some (TWord w) when String.equal w t -> advance st; []
      | Some (TWord _ | TNum _) | Some TNL | None ->
          raise (ParseError (Printf.sprintf "expected terminal %S" t)))
  (* A body slot reads UNITS, not one expression, so none of the precedence machinery below
     applies to it — its extent is the terminal that follows it ([Build.check_body_slots]
     guarantees there is one). *)
  | PSlot ({ mode = Body; _ } as slot) ->
      let stop = match rest with PTerm t :: _ -> Some t | _ -> None in
      let node = read_body st ~stop in
      guard slot node;
      [ BVal (slot, node) ]
  | PSlot slot ->
      (* a PQuote counts as a terminal here: it is terminal-led by construction. A terminal-led
         `_opt` counts too, for the same reason — its raw terminal, if present, has no led rule
         and stops the fold regardless (grammar.ml's [slot_prec] doc). A slot-led `_opt` does NOT:
         its content (if present) is itself an expression with no fixed anchor. *)
      let next_is_term =
        (* end of this pattern list: what follows is the enclosing `_opt`'s FOLLOW, or — inside a
           `_rep` — the next iteration's separator or the stop, both terminals (ADR 0069) *)
        let end_is_term =
          match rep with
          | Separated -> true
          | Adjacent -> false
          | Outside -> (match outer with Some _ -> true | None -> false)
        in
        match anchor with
        | Some (next_is_term, _) -> next_is_term
        | None -> Grammar.next_is_term ~end_is_term rest
      in
      (* nothing anchors this slot's end: it is an element of an unseparated `_rep` with no
         terminal after it, so it must be a single atom (ADR 0069) *)
      let atom = (match rep with Adjacent -> not next_is_term | Separated | Outside -> false) in
      let sp = Grammar.slot_prec ~prec:r.prec ~right:r.right ~next_is_term ~atom in
      (* This slot's own FOLLOW, inherited by whatever rule ends up parsing it (P1b): a nested
         rule's trailing `_opt`/`_rep` cannot see past its own pattern otherwise. Undecidable
         shapes (another slot or `_opt` right after) push nothing — [Grammar.follow_of] would
         raise on them, and there is nothing sound to hand down anyway. *)
      let slot_follow =
        match anchor with Some (_, follow) -> follow | None -> Grammar.slot_follow ~outer rest
      in
      (match slot_follow with Some t -> st.pending <- t :: st.pending | None -> ());
      let start = st.pos in
      let node =
        match parse st sp with
        | node -> node
        | exception e ->
            (match slot_follow with Some _ -> st.pending <- List.tl st.pending | None -> ());
            raise e
      in
      (match slot_follow with Some _ -> st.pending <- List.tl st.pending | None -> ());
      let node = match slot.mode with
        | Defer -> defer_wrap st start node
        | Plain | Body -> node
      in
      guard slot node;
      [ (match rep with
         | Outside when slot.collect -> BCollect (slot, [ node ])
         | Outside | Separated | Adjacent -> BVal (slot, node)) ]
  | POpt sub -> walk_opt st r sub ~follow:(Grammar.follow_of ~outer rest)
  | PRep sub -> walk_rep st r sub ~stop:(Grammar.follow_of ~outer rest)
  | PQuote (opening, slot, closing) ->
      let node = NLit (quote_literal st ~opening ~closing) in
      (* no [guard]: the produced type is structurally TSeq TChar, forced at [PQuote]'s
         construction ([eval_core]'s [Quote] arm) regardless of which `_bind*` keyword the
         pattern used for the middle element *)
      [ BVal (slot, node) ]

(* Scan a `_quote` literal: opening terminal, verbatim text, closing terminal (ADR 0044). The
   match stays side-effect-free (§4.1) — an immutable literal value is constructed, exactly as
   [NLit (Val n)] has always done for numbers; a string literal is a literal. *)
and quote_literal st ~opening ~closing =
  skip_nl st;
  (match peek st with
   | Some k when tok_is_term k opening -> advance st
   | Some (TWord _ | TNum _ | TNL) | None ->
       raise (ParseError (Printf.sprintf "expected quote opener %S" opening)));
  let n = Array.length st.toks in
  let start = st.pos in
  (* stop at the FIRST closing delimiter — no escaping, no backtracking (LL(1)) *)
  (* A quote may span lines (ADR 0079) — [TNL.raw] is a newline, so it reaches the content
     through the same Σ (sep ^ raw) below that reconstructs everything else. Unless the newline
     IS the closing terminal, which is what makes a line comment expressible (T-008). *)
  while st.pos < n && not (tok_is_term st.toks.(st.pos).k closing) do advance st done;
  (* end of input is a line end: a line comment on the last line needs no trailing newline *)
  let at_eof = st.pos >= n in
  if at_eof && not (String.equal closing nl_head) then
    raise (ParseError (Printf.sprintf "unterminated quote: no closing %S" closing));
  (* Content = Σ (sep ^ raw) over the inner tokens, plus the closing delimiter's own [sep] —
     that reconstructs the source between the delimiters exactly. *)
  let b = Buffer.create 32 in
  for i = start to st.pos - 1 do
    Buffer.add_string b st.toks.(i).sep;
    Buffer.add_string b st.toks.(i).raw
  done;
  if not at_eof then Buffer.add_string b st.toks.(st.pos).sep;
  (* Past the closing delimiter — unless it is the newline, which is a BOUNDARY and not a
     delimiter the text owns. Eating it would take the unit boundary with it, and a line comment
     (`_quote _word // _bind C EOL _end`) would swallow the first token of the next line. *)
  if not (String.equal closing nl_head) then advance st;
  seq_of_string (trim_one (Buffer.contents b))

(* Drop AT MOST one whitespace character at each end — that whitespace is the separator which
   makes the delimiters their own tokens. "At most", not "exactly": in `" "` a single space
   serves both ends, which is what makes that literal the empty string. *)
and trim_one s =
  let is_ws c = c = ' ' || c = '\t' || c = '\r' || c = '\n' in
  let n = String.length s in
  let i = if n > 0 && is_ws s.[0] then 1 else 0 in
  let j = if n > i && is_ws s.[n - 1] then n - 1 else n in
  String.sub s i (j - i)

(* Read a `_bindbody` slot: units until [stop], wrapped as an inline `_macro … _end` exactly as
   a deferred slot is (ADR 0085). What makes this a BODY rather than a long expression is
   [body_unit]: it parses with an empty [st.pending], so a newline inside has nothing open above
   it and closes the unit — the same law the top-level driver runs under, which is what finally
   makes "I am on body level" structural instead of a coincidence of [min_prec].

   The extent scan parses but does not evaluate, so the grammar cannot grow *inside* a body yet
   (the enclosing `_rule` has not run when its own body is read). ADR 0080's law still stands;
   this only opens the door. *)
and read_body st ~stop =
  let start = st.pos in
  (* The stop goes on [pending] so a nested trailing `_opt` inherits it (spec_follow-gate.md P1b)
     — a body is a slot like any other in that respect. [body_floor] below is what stops it from
     also counting as "something is open" for the newline. *)
  (match stop with Some t -> st.pending <- t :: st.pending | None -> ());
  let pop () = match stop with Some _ -> st.pending <- List.tl st.pending | None -> () in
  let fin = ref false in
  (try
     while not !fin do
       skip_nl st;
       match peek st with
       | None -> fin := true
       | Some (TWord w) when (match stop with Some t -> String.equal w t | None -> false) ->
           fin := true
       | Some (TWord _ | TNum _) -> ignore (body_unit st ~stop)
       | Some TNL -> fin := true (* unreachable: [skip_nl] above *)
     done
   with e -> pop (); raise e);
  pop ();
  (* the newlines around the body are layout, so they must not decide whether it passes through *)
  let is_nl i = match st.toks.(i).k with TNL -> true | TWord _ | TNum _ -> false in
  let first = ref start and last = ref st.pos in
  while !first < !last && is_nl !first do incr first done;
  while !last > !first && is_nl (!last - 1) do decr last done;
  let slice = Array.sub st.toks !first (!last - !first) in
  match Array.to_list slice with
  (* an explicit inline `_macro … _end` as the whole body passes through, same as a deferred
     slot accepts both forms *)
  | ({ k = TWord "_macro"; _ } :: _) as l when is_whole_macro slice ->
      NBuild (l, st.g, ref None)
  | l -> NBuild ((tw "_macro" :: l) @ [ tw "_end" ], st.g, ref None)

(* Is this slice exactly ONE `_macro … _end`, wrapper included? Only then may it pass through
   unwrapped — `_macro … _end _macro … _end` is two units and needs its own wrapper. *)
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

(* Read ONE unit at the current position, ON BODY LEVEL. An empty [pending] is what says so: a
   newline then has no enclosing pattern waiting for a terminal, so it closes the unit
   (ADR 0079/0083). Shared by the top-level driver (through [parse_unit], with no [stop]) and by
   [read_body] — one reader, so a body and a source file segment by exactly one rule.

   Then the unit-level policy (ADR 0082): a leftover position is legal where a `_unit`-marked nud
   rule opens, or where the enclosing body's own terminal stands. Anything else is a trailing
   token — `print X Y` stays a mistake instead of silently becoming two units. *)
and body_unit st ~stop =
  let saved = st.body_floor in
  st.body_floor <- List.length st.pending;
  let node = try parse st Grammar.loosest with e -> st.body_floor <- saved; raise e in
  st.body_floor <- saved;
  (match peek st with
   | None | Some TNL -> ()
   | Some (TWord w) when (match stop with Some t -> String.equal w t | None -> false) -> ()
   | Some (TWord w) when (match Grammar.find_nud st.g w with r :: _ -> r.is_unit | [] -> false)
     -> ()
   | Some (TWord _ | TNum _) ->
       raise
         (ParseError
            (Printf.sprintf "trailing token %s after expression unit"
               (describe_tok st.toks.(st.pos)))));
  node

(* `_binddefer` (§4.5): the slot was parsed normally — so precedence, not a raw token scan, decided
   its extent — but the resulting node is discarded and the consumed slice [start, st.pos) is
   re-wrapped as an inline `_macro … _end`. The existing NBuild machinery then builds it once
   (memoised, §7c) and the rule macro `_exec`s it when and as often as it likes. An explicit
   inline `_macro … _end` passes through untouched, so a deferred slot accepts both forms. *)
and defer_wrap st start node =
  match node with
  | NBuild ({ k = TWord "_macro"; _ } :: _, _, _) -> node
  | NCore _ | NLit _ | NKey _ | NRule _ | NBuild _ ->
      let slice = Array.to_list (Array.sub st.toks start (st.pos - start)) in
      NBuild ((tw "_macro" :: slice) @ [ tw "_end" ], st.g, ref None)

(* An `_opt[ … ]` sub-pattern, gated on its FOLLOW (spec_follow-gate.md, ADR 0066/0067).
   Terminal-led (incl. `_quote`) → unchanged: enter iff the next token is the lead terminal
   (FIRST is decisive). Slot-led → the gate can only be negative, since a value's FIRST is
   effectively every token: enter iff a next token exists AND it is not [follow]; [follow = None]
   degenerates to "enter iff the unit is not exhausted". An `_opt`/`_rep`-led sub is out of scope
   (v1) — nothing in [eval_core]'s pattern arms restricts the shape either, but nothing builds one
   yet. Absent →
   each inner slot binds Nil (BNil) for a scalar slot, or the empty sequence (BCollect (s, []))
   for a collect slot (ADR 0066), consuming nothing. No backtracking (LL(1)). *)
and walk_opt st r sub ~follow =
  (* [peek_nl], not [peek]: the gate looks past a newline but must not consume it — an absent
     `_opt` would otherwise eat the unit boundary and glue the next line on (ADR 0079). Only the
     entering branch skips. *)
  let enter_sub () = skip_nl st; walk st r sub ~rep:Outside ~outer:follow [] in
  match sub with
  | PTerm t :: _ -> (
      match peek_nl st with
      | Some (TWord w) when String.equal w t -> enter_sub ()
      | Some (TWord _ | TNum _) | Some TNL | None -> absent_bindings sub)
  | PQuote (opening, _, _) :: _ -> (
      match peek_nl st with
      | Some (TWord w) when String.equal w opening -> enter_sub ()
      | Some (TWord _ | TNum _) | Some TNL | None -> absent_bindings sub)
  | PSlot _ :: _ -> if slot_gate st ~follow then enter_sub () else absent_bindings sub
  | (POpt _ | PRep _) :: _ ->
      raise (ParseError "an _opt sub-pattern led by _opt/_rep is out of scope")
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
      match follow with
      | Some t -> not (String.equal w t)
      (* No FOLLOW of our own (end-of-*pattern*, spec_follow-gate.md): a rule parsed inside
         another rule's slot inherits that enclosing terminal via [st.pending] (P1b) instead of
         degenerating to "always enter". True top level has nothing pending, so this reduces to
         P1's "enter iff a token is left". *)
      | None -> (match st.pending with t :: _ -> not (String.equal w t) | [] -> true))

(* All slots reachable inside a sub-pattern, bound absent: Nil for a scalar slot, the empty
   sequence for a collect slot (ADR 0066). *)
and absent_bindings pels =
  List.map
    (fun s -> if s.collect then BCollect (s, []) else BNil s)
    (opt_slots pels)

and opt_slots pels =
  List.concat_map
    (function
      | PSlot s | PQuote (_, s, _) -> [ s ]
      | POpt sub | PRep sub -> opt_slots sub
      | PTerm _ -> [])
    pels

(* A `_rep … _end` block (build_pattern guarantees ≥1 collect slot and a flat body). [stop] is
   its FOLLOW (spec_follow-gate.md): [Some t] behaves exactly as the old fixed stop terminal did;
   [None] means end-of-unit is itself the stop, which the [peek st = None] arm already handled.
   Match the sub-pattern repeatedly until the next token is [stop] (or end-of-unit), each collect
   slot gathering its per-iteration node across iterations into a VList (BCollect). Zero
   iterations ⇒ every collect slot binds an empty list. LL(1), no backtracking. *)
and walk_rep st r sub ~stop =
  let body_pos =
    match sub with
    | (PTerm _ | PQuote _) :: _ -> Separated
    | (PSlot _ | POpt _ | PRep _) :: _ | [] -> Adjacent
  in
  let cslots = Array.of_list (opt_slots sub) in
  let bufs = Array.make (Array.length cslots) [] in
  let go = ref true in
  while !go do
    (* Same split as [walk_opt]'s gate: a [Separated] body's next iteration is announced by a
       terminal, so it may be seen across a newline; an [Adjacent] one is slot-led, so the
       newline stops the repetition instead. *)
    match (match body_pos with Separated -> peek_nl st | Adjacent | Outside -> peek st) with
    | Some (TWord w) when (match stop with Some t -> String.equal w t | None -> false) ->
        go := false
    | None -> go := false
    | Some TNL -> go := false
    | Some (TWord _) | Some (TNum _) ->
        List.iteri
          (fun i b ->
            match b with
            | BVal (_, n) -> bufs.(i) <- n :: bufs.(i)
            | BNil _ | BCollect _ -> raise (ParseError "unexpected nested binding inside _rep"))
          (walk st r sub ~rep:body_pos ~outer:stop [])
  done;
  Array.to_list (Array.mapi (fun i s -> BCollect (s, List.rev bufs.(i))) cslots)

(* Static type guard (§4.2): only what is checkable without eval — a literal's sort, and an
   inline build's, which its leading keyword fixes (§7c). NKey and NRule always match: their sort
   is a runtime question (→ [Eval.coerce], §6.2), and after ADR 0064/0070 that is not a
   concession but the truth — a rule may yield any value form, a key included (`exec K = 7`
   assigns through a computed lvalue).

   The reachable slot sorts are exactly what [Build.bind_kw_typ] can produce — [TNil] (`_bind`,
   unconstrained), [TKey], [TMacro], [TChar] — plus [TSeq _] from `_collect`/`_quote`.
   [TPattern], [TNT] and [TRule] are value tags only: no binding keyword yields them, so the arms naming
   them below are unreachable, and are spelled out rather than folded into a wildcard because
   that is what makes a new sort a compile error here (AGENTS.md). *)
and guard slot node =
  match node with
  | NKey _ -> ()
  (* a string literal (`_word x`, or a `_quote` match reaching the guard) is statically a
     sequence of chars, so it binds where that type is wanted — nil or the matching string slot *)
  | NLit (VSeq (TChar, _)) -> (
      match slot.typ with
      | TNil | TSeq TChar -> ()
      | TKey | TMacro | TPattern | TNT | TRule | TChar | TSeq _ ->
          raise (ParseError "type guard: a string literal binds only to a string/nil slot"))
  (* ADR 0064, ratified by ADR 0070 (T-009): a rule's result sort stopped being static at
     ADR 0036 — a rule may yield a sequence, and `{ … }` reduces to a macro-typed slot. Treated
     like NKey; [coerce] decides at runtime. The cost is diagnosis (`1 + 1 = 5` is a RunError,
     not a ParseError) and it is not buyable back: not even "a rule never yields a key" holds. *)
  | NRule _ -> ()
  (* same reasoning, same verdict: a core op's result sort is a runtime question (`_get X` yields
     a key, `_nth` whatever the element is), so the guard has nothing static to judge and
     [coerce] decides at bind time. *)
  | NCore _ -> ()
  | NLit _ -> (
      (* TChar is value-like: a literal may be a codepoint; [coerce] converts it to a char *)
      match slot.typ with
      | TNil | TChar -> ()
      | TKey | TMacro | TPattern | TNT | TRule | TSeq _ ->
          raise (ParseError "type guard: a value expression cannot bind to a non-value slot"))
  | NBuild (toks, _, _) -> (
      (* produced type is static: the leading token decides it (§7c). Since P2 an [NBuild] is
         always an inline `_macro … _end` capture — the pattern heads build straight to [NCore]
         now ([Parse.parse_pattern_block]) and never reach here. *)
      match toks with
      | { k = TWord "_macro"; _ } :: _ -> (
          match slot.typ with
          | TMacro | TNil -> ()
          | TKey | TPattern | TNT | TRule | TChar | TSeq _ ->
              raise (ParseError "type guard: an inline _macro binds only to a macro/nil slot"))
      | _ -> raise (ParseError "inline build node must begin with _macro"))

(* The only entry point (T-026): every top-level unit and every macro-body unit goes through this
   one Pratt parse. The old unit dispatch ([is_meta_head]/[has_meta_block]/[is_assign_bootstrap]
   choosing between this and [Build.eval_build]) is gone with the second reader that needed it —
   the bootstrap assignment `KEY = <meta-block>` falls with it (ADR 0076): binding a name before
   `=` is installed is `_store NAME _macro … _end`. *)
(* Read ONE unit out of [toks], starting at [pos] — the entry point for both the top-level
   driver and a macro body (T-026, ADR 0079). A unit is a maximal Pratt parse, not a lexical
   slice: [Lex] no longer knows where one ends. Newlines ahead of the unit are separators and
   are skipped; [None] means only separators are left.

   Returns the node and the position after it. A leftover token that is NOT a newline is the
   error — `print X Y` stays a mistake rather than silently becoming two units. *)
let parse_unit (g : grammar) (toks : tok array) (pos : int) : (node * int) option =
  let n = Array.length toks in
  let i = ref pos in
  while !i < n && (match toks.(!i).k with TNL -> true | TWord _ | TNum _ -> false) do incr i done;
  if !i >= n then None
  else begin
    let st = { toks; pos = !i; g; pending = []; body_floor = 0; unit_head = false } in
    (* [stop:None] — frame 0's body is the whole stream, so nothing but the end ends it.
       [node] in its own [let]: tuple element order is unspecified in OCaml, and [st.pos] read
       first would report the position BEFORE the parse (docs/dev.md, OCaml gotchas). *)
    let node = body_unit st ~stop:None in
    Some (node, st.pos)
  end

(* One unit and nothing else — the narrow contract the tests assert on, and the only form that
   can catch a *second* unit in the same slice. Kept beside [parse_unit] rather than folded into
   it: "this slice is exactly one unit" is a different question from "read the next one". *)
let parse_expr (g : grammar) (u : tok array) : node =
  match parse_unit g u 0 with
  | None -> raise (ParseError "empty expression unit")
  | Some (node, endp) ->
      let n = Array.length u in
      let rec only_sep i =
        i >= n || (match u.(i).k with TNL -> only_sep (i + 1) | TWord _ | TNum _ -> false)
      in
      if not (only_sep endp) then
        raise
          (ParseError
             (Printf.sprintf "trailing token %s after expression unit" (describe_tok u.(endp))));
      node
