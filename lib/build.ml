(* Macro identities, _rule install, pattern helpers — see docs/architecture.md, "Meta value building".
   What neither parse.ml nor eval.ml owns: building a [Macro] from raw tokens, a pattern's static
   shape checks, the sole source of a slot's sort, and installing a rule from evaluated values.
   Also the global program state §12 leaves no other home for: the dict and the body-id counter. *)

open Types

(* --- global program state -------------------------------------------------- *)

let mem : (string, value) Hashtbl.t = Hashtbl.create 256
let next_body_id = ref 1 (* 0 is reserved for the top-level frame *)
let fresh_body_id () = let i = !next_body_id in incr next_body_id; i

(* Where a key's string came from: set by `_read`, read only by `_exec` when it names the stream
   it is about to drive (ADR 0061). Diagnostics, not program state — nothing can observe it, the
   same standing `macro.dline` has (ADR 0050). It is NOT a handle table (ADR 0051): it holds no
   resource, and losing an entry costs a good error message, never a semantics. *)
let origin : (string, string) Hashtbl.t = Hashtbl.create 16

(* Every dict write goes through these two, so a key that is overwritten by anything other than a
   `_read` loses its origin rather than keeping a stale one. *)
let set_mem k v = Hashtbl.remove origin k; Hashtbl.replace mem k v
let del_mem k = Hashtbl.remove origin k; Hashtbl.remove mem k

(* clear program state (dict + body-id counter) — fresh run / test isolation *)
let reset () = Hashtbl.reset mem; Hashtbl.reset origin; next_body_id := 1

(* The sole source of a slot's sort and mode (ADR 0065): the binding keyword IS the sort. Shared
   by the scalar and the `_collect` path, where the keyword gives the *element* sort. *)
let bind_kws =
  [ ("_bind", (TNil, Plain)); ("_bindplace", (TPlace, Plain)); ("_bindmacro", (TMacro, Plain));
    ("_bindchar", (TChar, Plain)); ("_binddefer", (TMacro, Defer)); ("_bindbody", (TMacro, Body None));
    ("_bindraw", (TNil, Raw)) ]

let bind_kw_typ w = List.assoc_opt w bind_kws

(* The inverse, for messages and dumps. A nested `_collect` sort ([TSeq _]) has no keyword of its
   own, hence the fallback. *)
let bind_kw_of sort =
  match List.find_opt (fun (_, (t, m)) -> t = fst sort && Grammar.same_mode m (snd sort)) bind_kws with Some (w, _) -> w | None -> "_bind*"

let mk_slot ~collect (typ, mode) k = { typ; dst = k; collect; mode }

(* Any slot reachable in a pelem sequence — used to keep an `_opt` inside `_rep` slot-free so the
   rep body stays flat (walk_rep binds one value per iteration, konzept §3.4). *)
let rec pattern_has_slot = function
  | [] -> false
  | PAlt bs :: rest -> List.exists pattern_has_slot bs || pattern_has_slot rest
  | PSlot _ :: _ | PQuote _ :: _ -> true
  | (POpt sub | PRep sub) :: rest -> pattern_has_slot sub || pattern_has_slot rest
  | (PTerm _ | PNotword _ | PGlued) :: rest -> pattern_has_slot rest
  | PCap (_, sub) :: rest -> pattern_has_slot sub || pattern_has_slot rest

(* --- value building + rule install ----------------------------------------- *)

(* `_macro … _end`: assign a fresh body_id, freeze the capture grammar, defer the body parse (§5,
   §7c). [toks] is exactly the balanced span [Parse] captured, so stripping the wrapper is all
   it takes; the body keeps its [TNL]s for the parse at first activation. *)
let make_macro ~(cap : grammar) (toks : tok list) : value =
  match toks with
  | { k = TWord "_macro"; _ } :: _ ->
      let arr = Array.of_list toks in
      let body = Array.sub arr 1 (Array.length arr - 2) (* drop the `_macro` head, the `_end` tail *) in
      Macro { id = fresh_body_id (); toks = Array.to_list body; cap;
               cache = Hashtbl.create 8; site = None; scoped = false }
  | _ -> raise (BuildError "inline meta value must begin with _macro")

(* LL(1) gating (spec_follow-gate.md): validate every `_opt`/`_rep` in a pattern has a decidable
   FOLLOW, and recurse into each sub-pattern with its inherited FOLLOW ([outer] for the whole
   [pels] list is what a trailing element resolves to — [None] only at the very top). Two
   adjacent `_rep`s have no gate between them, so they are rejected directly. *)
(* An `_alt`'s branches (T-044), read through leading caps: distinct terminal leads, at most one
   slot-led and one empty branch, none led by `_opt`/`_rep`/`_alt`/`_quote`. A `_notword`-led
   branch (ADR 0137) is the only default: no slot-led one beside it, every terminal lead in its
   set. Its empty-branch FOLLOW check is [check_follow]'s, which knows the FOLLOW. *)
let check_alt (branches : pelem list list) : unit =
  if List.length branches < 2 then raise (BuildError "_alt takes at least two branches");
  let branches = List.map Grammar.uncap branches in
  List.iter
    (function
      | (PQuote _ | POpt _ | PRep _ | PAlt _) :: _ ->
          raise (BuildError "an _alt branch cannot be led by _quote, _opt, _rep or _alt")
      | PGlued :: _ -> raise (BuildError "_glued cannot lead an _alt branch")
      | [] | (PTerm _ | PSlot _ | PNotword _ | PCap _) :: _ -> ())
    branches;
  let leads = List.filter_map (function PTerm t :: _ -> Some t | _ -> None) branches in
  if List.length (List.sort_uniq String.compare leads) <> List.length leads then
    raise (BuildError "two _alt branches share a lead terminal");
  let slot_led = List.length (List.filter (function PSlot _ :: _ -> true | _ -> false) branches) in
  if slot_led > 1 then raise (BuildError "an _alt takes at most one slot-led branch");
  if List.length (List.filter (fun b -> b = []) branches) > 1 then
    raise (BuildError "an _alt takes at most one empty branch");
  match List.filter_map (function PNotword ws :: _ -> Some ws | _ -> None) branches with
  | [] -> ()
  | _ :: _ :: _ -> raise (BuildError "an _alt takes at most one _notword-led branch")
  | [ ws ] ->
      if slot_led > 0 then
        raise (BuildError "an _alt cannot hold both a _notword-led and a slot-led branch");
      List.iter
        (fun t ->
          if not (List.mem t ws) then
            raise
              (BuildError
                 (Printf.sprintf "the _alt lead %S is not in the _notword set of another branch" t)))
        leads

(* Whether a gate (`_opt`/`_rep`) sits anywhere in a sub-pattern, i.e. whether it reads a FOLLOW. *)
let rec has_gate = function
  | [] -> false
  | (POpt _ | PRep _) :: _ -> true
  | PAlt bs :: rest -> List.exists has_gate bs || has_gate rest
  | PCap (_, sub) :: rest -> has_gate sub || has_gate rest
  | (PTerm _ | PSlot _ | PQuote _ | PNotword _ | PGlued) :: rest -> has_gate rest

(* A `_notword W`-led gate decides on the very next token, so the FOLLOW behind it must lie in W
   (ADR 0137): a token of both would be ambiguous. *)
let check_notword_gate ~(follow : Grammar.tset) sub =
  match Grammar.uncap sub with
  | PNotword ws :: _ when not (Grammar.tset_disjoint (Grammar.Except ws) follow) ->
      raise (BuildError "the FOLLOW of a _notword-led _opt/_rep/_alt must lie in its _notword set")
  | [] | (PTerm _ | PSlot _ | PQuote _ | PNotword _ | POpt _ | PRep _ | PAlt _ | PCap _ | PGlued) :: _ -> ()

let rec check_follow ~(outer : Grammar.tset) = function
  | [] -> ()
  | PAlt bs :: rest ->
      (* the branches inherit what follows the _alt; a gate inside them reads it, and so does the
         choice between a `_notword`-led branch and an empty one *)
      let empty_vs_notword =
        List.mem [] (List.map Grammar.uncap bs)
        && List.exists (fun b -> match Grammar.uncap b with PNotword _ :: _ -> true | _ -> false) bs
      in
      (match Grammar.follow_of ~outer rest with
       | sub_outer ->
           if empty_vs_notword then List.iter (check_notword_gate ~follow:sub_outer) bs;
           List.iter (check_follow ~outer:sub_outer) bs
       | exception (BuildError _ as e) ->
           if empty_vs_notword || List.exists has_gate bs then raise e
           else List.iter (check_follow ~outer:Grammar.tset_none) bs);
      check_follow ~outer rest
  | PRep _ :: PRep second :: _ when Grammar.rep_leads second = Grammar.tset_none ->
      raise (BuildError "two adjacent _rep blocks have no gate between them")
  | (POpt sub | PRep sub) :: rest ->
      let sub_outer = Grammar.follow_of ~outer rest in
      check_notword_gate ~follow:sub_outer sub;
      check_follow ~outer:sub_outer sub;
      check_follow ~outer rest
  | PCap (_, sub) :: rest -> check_follow ~outer (sub @ rest)
  | (PTerm _ | PSlot _ | PQuote _ | PNotword _ | PGlued) :: rest -> check_follow ~outer rest

(* Every slot reachable in a pattern, sub-patterns included (P2, spec_follow-gate.md §6); a `_cap`
   counts as a scalar slot. *)
and all_slots = function
  | [] -> []
  | PAlt bs :: rest -> List.concat_map all_slots bs @ all_slots rest
  | PSlot s :: rest -> s :: all_slots rest
  | PQuote (_, s, _) :: rest -> s :: all_slots rest
  | (POpt sub | PRep sub) :: rest -> all_slots sub @ all_slots rest
  | PCap (x, sub) :: rest -> (Grammar.cap_slot x :: all_slots sub) @ all_slots rest
  | (PTerm _ | PNotword _ | PGlued) :: rest -> all_slots rest

(* A `dst` bound by both a collect and a scalar slot is undecidable at the binder, which either
   concatenates or stores last, never both. Two collect slots (concatenation) or two scalar slots
   (last one wins) sharing a `dst` are fine. *)
and check_dst_sorts pels =
  let seen : (string, bool) Hashtbl.t = Hashtbl.create 8 in
  List.iter
    (fun s ->
      match Hashtbl.find_opt seen s.dst with
      | None -> Hashtbl.add seen s.dst s.collect
      | Some collect when collect <> s.collect ->
          raise
            (BuildError
               (Printf.sprintf "%s is bound by both a collect slot and a scalar slot" s.dst))
      | Some _ -> ())
    (all_slots pels)

(* A grammar value (a rule value or a flat list of them) as its rules; anything else is a RunError.
   Used by `_bindin` and `_parse`. *)
let rules_of_value (v : value) : rulev list =
  let sort = function
    | Nil -> "nil" | Val _ -> "number" | Place _ -> "key" | NT _ -> "slot" | Pat _ -> "pattern"
    | Macro _ -> "macro" | RuleV _ -> "rule" | VSeq _ -> "list"
  in
  let one = function
    | RuleV r -> r
    | (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | VSeq _) as x ->
        raise (RunError (Printf.sprintf "a grammar holds rules, got a %s" (sort x)))
  in
  match v with
  | RuleV r -> [ r ]
  | VSeq (_, s) -> List.init s.len (fun i -> one (IntMap.find i s.elems))
  | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ ->
      raise (RunError (Printf.sprintf "a grammar is a rule or a list of rules, got a %s" (sort v)))

(* A `_bindbody`/`_bindin` slot is anchored by the terminal that follows it, not by precedence — so that
   terminal has to exist, and the slot has to be somewhere a fixed FOLLOW is meaningful. Neither
   holds inside `_opt`/`_rep`, where the sub-pattern may be absent or repeat. *)
let rec check_body_slots ~top pels =
  match pels with
  | [] -> ()
  | PSlot { mode = Body _; _ } :: rest ->
      if not top then
        raise (BuildError "a _bindbody slot cannot sit inside _opt/_rep — its FOLLOW is not fixed");
      (match Grammar.uncap rest with
       | PTerm _ :: _ -> ()
       | PNotword _ :: _ | PCap _ :: _ | PGlued :: _
       | PQuote _ :: _ | PSlot _ :: _ | POpt _ :: _ | PRep _ :: _ | PAlt _ :: _ | [] ->
           raise
             (BuildError
                "a _bindbody slot must be followed by a terminal — that terminal is what ends \
                 the body"));
      check_body_slots ~top rest
  | PAlt bs :: rest -> List.iter (check_body_slots ~top:false) bs; check_body_slots ~top rest
  | (POpt sub | PRep sub | PCap (_, sub)) :: rest ->
      check_body_slots ~top:false sub; check_body_slots ~top rest
  | (PSlot _ | PTerm _ | PQuote _ | PNotword _ | PGlued) :: rest -> check_body_slots ~top rest

(* What a `_rep` body may hold: slots are `_collect`, and an `_opt`/`_alt`/`_rep` may carry
   collect slots. *)
let rec check_rep_elem = function
  | PSlot s when not s.collect ->
      let kw = bind_kw_of (s.typ, s.mode) in
      raise (BuildError (Printf.sprintf "a plain %s inside _rep must be _collect %s" kw kw))
  | PQuote _ -> raise (BuildError "_quote inside _opt/_rep is out of scope")
  | PRep sub | POpt sub -> List.iter check_rep_elem sub
  | PAlt bs -> List.iter (List.iter check_rep_elem) bs
  | PCap _ -> raise (BuildError "a _cap cannot sit inside _rep")
  | PTerm _ | PSlot _ | PNotword _ | PGlued -> ()

(* A `_quote` directly in an `_opt`/`_alt` sub-pattern, or in a `_cap` there, is out of scope. *)
let rec check_no_quote ~(block : string) = function
  | PQuote _ -> raise (BuildError (Printf.sprintf "_quote inside %s is out of scope" block))
  | PCap (_, sub) -> List.iter (check_no_quote ~block) sub
  | PTerm _ | PSlot _ | POpt _ | PRep _ | PAlt _ | PNotword _ | PGlued -> ()

(* The placement checks of the `_opt`/`_rep`/`_alt` blocks anywhere in a translated pattern. *)
let rec check_blocks pels = List.iter check_block pels

and check_block = function
  | POpt sub ->
      List.iter (check_no_quote ~block:"_opt/_rep") sub;
      (match Grammar.uncap sub with
       | PAlt _ :: _ -> raise (BuildError "an _opt cannot be led by an _alt")
       | [] | (PTerm _ | PSlot _ | PQuote _ | POpt _ | PRep _ | PNotword _ | PCap _ | PGlued) :: _ -> ());
      check_blocks sub
  | PRep sub ->
      List.iter check_rep_elem sub;
      (* a slot or a terminal ⇒ each iteration consumes ≥1 token ⇒ the loop makes progress; a
         terminal-only body binds nothing. An `_alt` lead counts unless a branch can be empty. *)
      let consumes =
        match sub with
        | PAlt bs :: _ ->
            let _, _, empty = Grammar.alt_leads bs in
            if empty then raise (BuildError "a _rep body led by an _alt cannot have an empty branch");
            true
        | [] | (PSlot _ | PTerm _ | PQuote _ | POpt _ | PRep _ | PNotword _ | PCap _ | PGlued) :: _ ->
            List.exists (function PSlot _ | PTerm _ | PNotword _ -> true | _ -> false) sub
      in
      if not consumes then raise (BuildError "_rep body must contain a _collect slot or a terminal");
      check_blocks sub
  | PAlt bs ->
      check_alt bs;
      List.iter (List.iter (check_no_quote ~block:"_alt")) bs;
      List.iter check_blocks bs
  | PCap (_, sub) -> check_blocks sub
  | PTerm _ | PSlot _ | PQuote _ | PNotword _ | PGlued -> ()

(* Where `_glued` may stand (ADR 0145): right before a token it can see, i.e. a terminal other
   than the newline, a `_quote`, a `_notword` or a slot, with a token before it. [~lead]: this
   list opens a pattern or a gated sub-pattern, so nothing of its own precedes its first element;
   a led rule's leading slot is that token, so the top level checks its pattern behind it. *)
let rec check_glued ~lead pels =
  (match (lead, Grammar.uncap pels) with
   | true, PGlued :: _ -> raise (BuildError "_glued needs a token before it: it cannot open a pattern, _opt, _rep or _alt")
   | _ -> ());
  let rec go = function
    | [] -> ()
    | PGlued :: rest ->
        (match Grammar.uncap rest with
         | PTerm "\n" :: _ -> raise (BuildError "_glued cannot stand before the newline terminal")
         | (PTerm _ | PQuote _ | PNotword _ | PSlot _) :: _ -> ()
         | (POpt _ | PRep _ | PAlt _) :: _ -> raise (BuildError "_glued cannot stand before an _opt, _rep or _alt")
         | PGlued :: _ -> raise (BuildError "_glued twice in a row")
         | [] -> raise (BuildError "_glued needs a token after it: it cannot end a pattern")
         | PCap _ :: _ -> raise (BuildError "internal: [uncap] leaves no leading _cap"));
        go rest
    | (POpt sub | PRep sub) :: rest -> check_glued ~lead:true sub; go rest
    | PAlt bs :: rest -> List.iter (check_glued ~lead:true) bs; go rest
    | PCap (_, sub) :: rest -> check_glued ~lead:false sub; go rest
    | (PTerm _ | PSlot _ | PQuote _ | PNotword _) :: rest -> go rest
  in
  go pels

(* Translate a pattern's neutral elements for `_rule` (ADR 0136): the parser checks that ran at
   `_pattern` (opt/rep/alt/quote placement, FOLLOW, dst sorts, body slots), the `_notword` and `_cap`
   checks, and the rejection of `_chars`/`_notchars`. *)
(* The reserved one-character string `BOL` holds: a line-start anchor in a lexical pattern. *)
let bol_string = "\002"

let pelems_of (els : pel list) : pelem list =
  let rec tr = function
    | EStr t when t = bol_string -> raise (BuildError "BOL is lexical only: use it under _lexrule, not _rule")
    | EStr t -> PTerm t
    | EChars _ -> raise (BuildError "_chars/_notchars are lexical: use them under _lexrule, not _rule")
    | ENotword ws -> PNotword ws
    | EGlued -> PGlued
    | ESlot s -> PSlot s
    | EOpt sub -> POpt (List.map tr sub)
    | ERep sub -> PRep (List.map tr sub)
    | EAlt bs -> PAlt (List.map (List.map tr) bs)
    | ECap (x, sub) -> PCap (x, List.map tr sub)
    | EQuote (o, s, c) -> PQuote (o, s, c)
    | ETill _ -> raise (BuildError "_till is lexical only: use it under _lexrule/_lexskip")
  in
  let pels = List.map tr els in
  check_blocks pels;
  (match Grammar.uncap pels with
   | PSlot _ :: rest -> check_glued ~lead:false rest
   | _ -> check_glued ~lead:true pels);
  check_follow ~outer:Grammar.tset_none pels;
  check_dst_sorts pels;
  check_body_slots ~top:true pels;
  pels

(* Install a grammar rule (§7) from operand values [Eval.eval_rule] has already evaluated and
   coerced: derive nud/led and the head from the pattern's first elements, and return the rule
   as stored. *)
let install_rule ~right ~prec (pattern_val : value) (macro_val : value) : rule =
  let { els; unitlevel } =
    match pattern_val with
    | Pat p -> p
    | Nil | Val _ | Place _ | NT _ | Macro _ | RuleV _ | VSeq _ ->
        raise (BuildError "_rule argument is not a pattern")
  in
  let pattern = pelems_of els in
  (* role and head are read through caps (ADR 0138); a led rule's leading slot is parsed before
     the rule is known, so no cap can open ahead of it *)
  (match pattern with
   | PCap _ :: _ when (match Grammar.uncap pattern with PSlot _ :: _ -> true | _ -> false) ->
       raise (BuildError "a led rule's leading slot cannot sit inside a _cap")
   | [] | (PTerm _ | PSlot _ | PQuote _ | POpt _ | PRep _ | PAlt _ | PNotword _ | PCap _ | PGlued) :: _ -> ());
  (* a led head may be glued to the leading slot (ADR 0145): the head is the terminal behind it *)
  let unglued pels = match Grammar.uncap pels with PGlued :: rest -> Grammar.uncap rest | rest -> rest in
  let role, head =
    match (match Grammar.uncap pattern with PSlot s :: rest -> PSlot s :: unglued rest | pels -> pels) with
    | PTerm t :: _ -> (Nud, t)
    (* a quote is terminal-led by construction, so its opening delimiter is the head *)
    | PQuote (opening, _, _) :: _ -> (Nud, opening)
    | PSlot _ :: PQuote _ :: _ ->
        raise (BuildError "a led rule's head must be a terminal, not a _quote")
    | PSlot s :: PTerm t :: _ ->
        (* a led rule's lead slot is parsed before the rule is known, so it cannot be deferred *)
        (match s.mode with
         | Defer -> raise (BuildError "a led rule's leading slot cannot be _binddefer")
         | Body _ -> raise (BuildError "a led rule's leading slot cannot be _bindbody/_bindin")
         | Plain | Raw -> ());
        (Led, t)
    (* rules are keyed by head terminal, so a _rep/_opt/_notword-led pattern has nothing to key on *)
    | PCap _ :: _ -> raise (BuildError "internal: [uncap] leaves no leading _cap")
    | (PRep _ | POpt _ | PAlt _ | PNotword _ | PGlued) :: _ ->
        raise
          (BuildError
             "a rule needs a head terminal: give each token its own _unit rule, or put a head terminal before a _bindbody")
    | _ -> raise (BuildError "invalid rule pattern: need a leading terminal (nud) or slot+terminal (led)")
  in
  (* Self-sight (ADR 0113): the rule runs a private copy whose grammar is its cap plus the rule
     itself, so the body parses calls to its own rule. Like a `_scope` copy it keeps the source's
     id; its cache is its own because its cap differs. *)
  let own =
    match macro_val with
    | Macro m -> { m with cache = Hashtbl.create 8 }
    | Nil | Val _ | Place _ | NT _ | Pat _ | RuleV _ | VSeq _ ->
        raise (BuildError "_rule argument is not a macro")
  in
  let r = { prec; right; role; head; pattern; is_unit = unitlevel; rv = 0; macro = Macro own } in
  let g = !Grammar.current in
  Grammar.current := Grammar.install g r;
  let stamped = Grammar.stamp g r in
  own.cap <- Grammar.add_at own.cap stamped ~v:stamped.rv;
  Frame.propagate (GAdd stamped) ~v:!Grammar.current.v;
  stamped

(* --- lexical patterns (ADR 0129/0133) ---------------------------------------- *)

(* Whether a lexical sequence can match the empty string / some non-empty one. *)
let rec lex_nullable els = List.for_all lexel_nullable els
and lexel_nullable = function
  | LChars _ -> false
  | LBol | LEol | LTill _ -> true
  | LSeq s -> s = ""
  | LOpt _ | LRep _ -> true
  | LAlt bs -> List.exists lex_nullable bs
  | LCap (_, sub) -> lex_nullable sub

let rec lex_nonempty els = List.exists lexel_nonempty els
and lexel_nonempty = function
  | LChars _ -> true
  | LBol | LEol | LTill _ -> false
  | LSeq s -> s <> ""
  | LOpt sub | LRep sub | LCap (_, sub) -> lex_nonempty sub
  | LAlt bs -> List.exists lex_nonempty bs

let rec lex_has_cap els = List.exists lexel_has_cap els
and lexel_has_cap = function
  | LCap _ -> true
  | LChars _ | LSeq _ | LBol | LEol -> false
  | LOpt sub | LRep sub | LTill sub -> lex_has_cap sub
  | LAlt bs -> List.exists lex_has_cap bs

(* The shape checks of a lexical pattern (ADR 0133): a [BuildError] on an empty class, a `_cap`
   inside `_rep`, a `_rep` body that can match empty, or a pattern that can only match empty. *)
let check_lex (pat : lexel list) : unit =
  let rec el = function
    | LChars { cs = []; _ } -> raise (BuildError "_chars/_notchars take at least one character")
    | LChars _ | LSeq _ | LBol | LEol -> ()
    | LOpt sub | LCap (_, sub) -> List.iter el sub
    | LTill sub ->
        if lex_has_cap sub then raise (BuildError "a _cap cannot sit inside _till");
        List.iter el sub
    | LAlt bs -> List.iter (List.iter el) bs
    | LRep sub ->
        if lex_has_cap sub then raise (BuildError "a _cap cannot sit inside _rep");
        if lex_nullable sub then raise (BuildError "a _rep body must consume at least one character");
        List.iter el sub
  in
  List.iter el pat;
  if not (lex_nonempty pat) then raise (BuildError "a lexical pattern cannot match only the empty string")

(* Translate a pattern's neutral elements for `_lexrule`/`_lexsplit` (ADR 0136): a string becomes a
   character sequence, a slot, `_quote` or `_notword` is rejected, and [check_lex] runs. *)
let lexels_of (els : pel list) : lexel list =
  let rec tr = function
    | EStr t when t = bol_string -> LBol
    | EStr "\n" -> LEol
    | EStr t -> LSeq t
    | ETill sub -> LTill (List.map tr sub)
    | EChars { cs; neg } -> LChars { cs; neg }
    | ESlot _ -> raise (BuildError "a slot cannot sit in a lexical rule: it matches characters, not tokens")
    | EQuote _ -> raise (BuildError "_quote cannot sit in a lexical rule")
    | ENotword _ -> raise (BuildError "_notword cannot sit in a lexical rule: use _notchars")
    | EGlued -> raise (BuildError "_glued cannot sit in a lexical rule: it matches characters, which always touch")
    | EOpt sub -> LOpt (List.map tr sub)
    | ERep sub -> LRep (List.map tr sub)
    | EAlt bs -> LAlt (List.map (List.map tr) bs)
    | ECap (x, sub) -> LCap (x, List.map tr sub)
  in
  let pat = List.map tr els in
  check_lex pat;
  pat
