(* eval_build, _macro-Identitaeten, _rule — spec-interpreter1.md §7.
   The meta layer: a small recursive-descent evaluator over the bootstrap sub-language. It
   builds first-class meta values (_macro/_pattern/_word/_bind), handles the binding forms
   (`_store KEY V`, `KEY = V`) and installs grammar rules (`_rule`/`_ruleright`). Lookups go
   against the one dict (no B/D split, §7a). This module also owns the global program state that
   §12 leaves no other home for: the dict [mem] and the body-id counter (§12 keeps [current] in
   grammar.ml). *)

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

(* Every dict write goes through here, so a key that is overwritten by anything other than a
   `_read` loses its origin rather than keeping a stale one. *)
let set_mem k v = Hashtbl.remove origin k; Hashtbl.replace mem k v

(* clear program state (dict + body-id counter) — fresh run / test isolation *)
let reset () = Hashtbl.reset mem; Hashtbl.reset origin; next_body_id := 1

(* The sole source of a slot's sort (ADR 0065): the binding keyword IS the sort, so this one
   mapping is the whole grammar. Shared by the scalar and the `_collect` path (below) so the two
   can never drift — `_collect <kw>` composes with any of these five, the keyword still giving
   the *element* sort. *)
let bind_kw_typ = function
  | "_bind" -> Some (TNil, false)
  | "_bindkey" -> Some (TKey, false)
  | "_bindmacro" -> Some (TMacro, false)
  | "_bindchar" -> Some (TChar, false)
  | "_binddefer" -> Some (TMacro, true)
  | _ -> None

let mk_slot ~collect (typ, defer) k = { typ; dst = k; collect; defer }

(* --- cursor over a meta token stream --------------------------------------- *)

(* [cap] is the grammar every `_macro` built by this cursor freezes (ADR 0031). For a UMeta unit
   it is the grammar current at execution — an executed definition captures where it runs. For an
   inline slice it is the grammar the enclosing unit was parsed under, threaded in by [build_one].
   A nested `_macro` inside the slice runs on the same cursor and therefore inherits it. *)
type bstate = { toks : tok array; mutable pos : int; cap : grammar }

(* peeks the token KIND — nothing in the meta layer needs a token's source span *)
let bpeek st = if st.pos < Array.length st.toks then Some st.toks.(st.pos).k else None
let badv st = st.pos <- st.pos + 1
let skip_nl st = while (match bpeek st with Some TNL -> true | _ -> false) do badv st done

let read_name st =
  skip_nl st;
  match bpeek st with
  | Some (TWord w) -> badv st; w
  | _ -> raise (BuildError "expected a name")

let read_int st =
  skip_nl st;
  match bpeek st with
  | Some (TNum (Int i)) -> badv st; i
  | _ -> raise (BuildError "expected an integer precedence")

let expect st w =
  skip_nl st;
  match bpeek st with
  | Some (TWord x) when String.equal x w -> badv st
  | _ -> raise (BuildError (Printf.sprintf "expected %S" w))

(* Any slot reachable in a pelem sequence — used to keep an `_opt` inside `_rep` slot-free so the
   rep body stays flat (walk_rep binds one value per iteration, konzept §3.4). *)
let rec pattern_has_slot = function
  | [] -> false
  | PSlot _ :: _ | PQuote _ :: _ -> true
  | (POpt sub | PRep sub) :: rest -> pattern_has_slot sub || pattern_has_slot rest
  | PTerm _ :: rest -> pattern_has_slot rest

(* --- value building + rule install ----------------------------------------- *)

let rec build st : value =
  skip_nl st;
  match bpeek st with
  | Some (TNum n) -> badv st; Val n
  | Some (TWord "_macro") -> build_macro st
  | Some (TWord "_pattern") -> Pat (build_pattern st)
  (* value position: a terminal IS its name, i.e. a string (ADR 0056) *)
  | Some (TWord "_word") -> badv st; seq_of_string (read_name st)
  | Some (TWord w) when bind_kw_typ w <> None ->
      badv st; NT (mk_slot ~collect:false (Option.get (bind_kw_typ w)) (read_name st))
  | Some (TWord "_get") ->
      (* value position ⇒ two derefs, mem[mem[X]] (§1.4) *)
      badv st;
      let k = read_name st in
      (match Hashtbl.find_opt mem k with
       | Some (Key k2) -> (
           match Hashtbl.find_opt mem k2 with
           | Some v -> v
           | None -> raise (BuildError (Printf.sprintf "_get %s: %s is undefined" k k2)))
       | Some _ -> raise (BuildError (Printf.sprintf "_get %s: not a key" k))
       | None -> raise (BuildError (Printf.sprintf "_get %s: undefined" k)))
  | Some (TWord name) ->
      badv st;
      (match Hashtbl.find_opt mem name with
       | Some v -> v
       | None -> raise (BuildError (Printf.sprintf "%s: undefined key" name)))
  | Some TNL -> raise (BuildError "unexpected newline building a value")
  | None -> raise (BuildError "unexpected end of meta unit")

(* `_macro`: assign a fresh body_id, freeze the capture grammar, defer the body parse (§5, §7c).
   The raw body slice keeps its internal TNL for lazy segmentation at first activation. *)
and build_macro st =
  badv st (* past _macro *);
  let start = st.pos in
  let bal = ref 1 in
  while !bal > 0 do
    match bpeek st with
    | None -> raise (BuildError "unterminated _macro")
    | Some (TWord w) when Lex.is_end_opener w -> incr bal; badv st
    | Some (TWord "_end") -> decr bal; badv st
    | Some _ -> badv st
  done;
  let body = Array.sub st.toks start (st.pos - 1 - start) (* excludes the closing _end *) in
  Macro { id = fresh_body_id (); toks = Array.to_list body; cap = st.cap; parse = None }

and build_pattern st =
  badv st (* past _pattern *);
  let pels = read_pelems st ~in_rep:false ~top:true in
  check_follow ~outer:None pels;
  check_dst_sorts pels;
  pels

(* `_quote _word <open> _bind <key> _word <close> _end` (ADR 0044). The shape is read literally — any
   deviation is a BuildError, so [PQuote]'s triple can never be built from something else. The
   slot is structurally [TSeq TChar] regardless of the key — nothing to declare, nothing to
   check; [Parse] skips the bind guard entirely because that structural type is a static fact. *)
and read_quote st =
  badv st (* past _quote *);
  expect st "_word";
  let opening = read_name st in
  expect st "_bind";
  let key = read_name st in
  expect st "_word";
  let closing = read_name st in
  expect st "_end";
  PQuote (opening, { typ = TSeq TChar; dst = key; collect = false; defer = false }, closing)

(* Read one `_quote`/`_opt`/`_rep` sub-pattern element (each consumes its own `_end`). Shared by
   [read_pelems]'s loop and by [install_rule]'s P4 sugar (`_rule <prec> _opt/_rep/_quote … _end`,
   spec_follow-gate.md) — one reader, two call sites. [top] and [in_rep] carry the same meaning
   they have in [read_pelems]. *)
and read_subpattern st ~in_rep ~top =
  match bpeek st with
  | Some (TWord "_quote") ->
      (* v1: no nesting — walk_opt expects a PTerm-led sub-pattern and walk_rep a flat body *)
      if not top then raise (BuildError "_quote inside _opt/_rep is out of scope");
      read_quote st
  | Some (TWord "_opt") ->
      badv st;
      let sub = read_pelems st ~in_rep:false ~top:false in
      (* inside _rep an _opt may only gate terminals (e.g. an optional separator), else its
         slot bindings would break walk_rep's flat one-value-per-iteration contract *)
      if in_rep && pattern_has_slot sub then
        raise (BuildError "_opt inside _rep may only contain terminals (no slots)");
      POpt sub
  | Some (TWord "_rep") ->
      badv st;
      if in_rep then raise (BuildError "nested _rep is out of scope");
      let sub = read_pelems st ~in_rep:true ~top:false in
      (* ≥1 collect slot ⇒ each iteration consumes ≥1 token ⇒ the loop makes progress *)
      if not (List.exists (function PSlot _ -> true | _ -> false) sub) then
        raise (BuildError "_rep body must contain at least one _collect slot");
      PRep sub
  | _ -> raise (BuildError "expected _quote, _opt or _rep")

(* Read a pelem sequence up to its `_end`. `_opt`/`_rep` are `_end`-closed sub-patterns, read by
   recursion (each consumes its own `_end`), analogous to `_pattern … _end` — keeping `[`/`]`
   free as surface terminals. Gating (§ spec, LL(1)): `_opt`'s FOLLOW is checked separately by
   [check_follow] once the whole pattern is assembled (spec_follow-gate.md); `_collect <kw>`
   only inside `_rep`; a plain `_bind*` keyword (including `_binddefer`) not inside `_rep`. [top]
   is false inside an `_opt`/`_rep` sub-pattern — `_quote` is barred there (v1). *)
and read_pelems st ~in_rep ~top =
  let pels = ref [] and stop = ref false in
  while not !stop do
    skip_nl st;
    match bpeek st with
    | Some (TWord "_end") -> badv st; stop := true
    | Some (TWord "_word") -> badv st; pels := PTerm (read_name st) :: !pels
    | Some (TWord w) when bind_kw_typ w <> None ->
        badv st;
        if in_rep then
          raise (BuildError (Printf.sprintf "a plain %s inside _rep must be _collect %s" w w));
        pels := PSlot (mk_slot ~collect:false (Option.get (bind_kw_typ w)) (read_name st)) :: !pels
    | Some (TWord "_collect") ->
        badv st;
        (* P2 (spec_follow-gate.md): `_collect` is no longer confined to `_rep` — a scalar-position
           collect slot binds a one-element sequence when present, the empty one when absent inside
           an `_opt` (parse.ml). `_collect` nests: each further `_collect` before the terminal
           `_bind*` keyword adds one more `TSeq` around the element sort (spec_slot-sorts.md,
           "_collect nests instead"). Only the outermost occurrence marks the slot rep-collect —
           [collect] stays [true] regardless of depth, [defer] comes from the keyword unchanged. *)
        let rec read_collect () =
          match bpeek st with
          | Some (TWord "_collect") -> badv st; let typ, defer = read_collect () in (TSeq typ, defer)
          | Some (TWord w) when bind_kw_typ w <> None -> badv st; Option.get (bind_kw_typ w)
          | Some (TWord w) ->
              raise (BuildError (Printf.sprintf "_collect must be followed by a _bind* keyword, not %s" w))
          | Some (TNum _) | Some TNL | None ->
              raise (BuildError "_collect must be followed by a _bind* keyword")
        in
        let sort = read_collect () in
        pels := PSlot (mk_slot ~collect:true sort (read_name st)) :: !pels
    | Some (TWord ("_quote" | "_opt" | "_rep")) ->
        pels := read_subpattern st ~in_rep ~top :: !pels
    | Some _ -> raise (BuildError "unexpected token in _pattern")
    | None -> raise (BuildError "unterminated _pattern/_opt/_rep (missing _end)")
  done;
  List.rev !pels

(* LL(1) gating (spec_follow-gate.md): validate every `_opt`/`_rep` in a pattern has a decidable
   FOLLOW, and recurse into each sub-pattern with its inherited FOLLOW ([outer] for the whole
   [pels] list is what a trailing element resolves to — [None] only at the very top). Two
   adjacent `_rep`s have no gate between them (T-021, explicitly out of scope) so they are
   rejected directly rather than through [follow_of]. *)
and check_follow ~outer = function
  | [] -> ()
  | PRep _ :: PRep _ :: _ ->
      raise (BuildError "two adjacent _rep blocks have no gate between them")
  | (POpt sub | PRep sub) :: rest ->
      let sub_outer = Grammar.follow_of ~outer rest in
      check_follow ~outer:sub_outer sub;
      check_follow ~outer rest
  | (PTerm _ | PSlot _ | PQuote _) :: rest -> check_follow ~outer rest

(* Every slot reachable in a pattern, sub-patterns included (P2, spec_follow-gate.md §6). *)
and all_slots = function
  | [] -> []
  | PSlot s :: rest -> s :: all_slots rest
  | PQuote (_, s, _) :: rest -> s :: all_slots rest
  | (POpt sub | PRep sub) :: rest -> all_slots sub @ all_slots rest
  | PTerm _ :: rest -> all_slots rest

(* A `dst` bound by both a collect slot and a scalar slot in the same pattern is undecidable at
   the binder (eval.ml phase 2 either concatenates or stores-last, never both) — reject it here,
   where every slot of the pattern is in hand. Two collect slots (concatenation) or two scalar
   slots (today's last-one-wins) sharing a `dst` are both left alone. *)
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

(* `_rule <prec> _pattern … _end <macro>`: resolve the macro argument NOW (snapshot into the
   rule, §3.2), derive nud/led + head from pattern[0], and install (§7). *)
and install_rule st ~right =
  badv st (* past _rule/_ruleright *);
  let prec = read_int st in
  let pattern =
    skip_nl st;
    match bpeek st with
    | Some (TWord "_pattern") -> build_pattern st
    (* P4 sugar (spec_follow-gate.md, T-022): a rule's whole pattern may itself be one bare
       `_opt`/`_rep`/`_quote` — the `_pattern … _end` wrapper carries no information when there
       is exactly one top-level element, so skip it and read that element directly. *)
    | Some (TWord ("_opt" | "_rep" | "_quote")) ->
        let pels = [ read_subpattern st ~in_rep:false ~top:true ] in
        check_follow ~outer:None pels;
        check_dst_sorts pels;
        pels
    | _ -> raise (BuildError "_rule expects a _pattern, _opt, _rep or _quote")
  in
  let macro_val = build st in
  (match macro_val with Macro _ -> () | _ -> raise (BuildError "_rule argument is not a macro"));
  let role, head =
    match pattern with
    | PTerm t :: _ -> (Nud, t)
    (* a quote is terminal-led by construction, so its opening delimiter is the head *)
    | PQuote (opening, _, _) :: _ -> (Nud, opening)
    | PSlot _ :: PQuote _ :: _ ->
        raise (BuildError "a led rule's head must be a terminal, not a _quote")
    | PSlot s :: PTerm t :: _ ->
        (* a led rule's lead slot is already parsed by [led_loop] before the rule is even known,
           so its token extent is unrecoverable — it cannot be deferred *)
        if s.defer then raise (BuildError "a led rule's leading slot cannot be _binddefer");
        (Led, t)
    (* the nud table is a StrMap keyed by head terminal; a _rep/_opt-led pattern offers none to
       key on — "this rule matches the whole unit" needs a dispatch mode beside Nud/Led, which
       T-023 has open. Not fixed here. *)
    | (PRep _ | POpt _) :: _ ->
        raise
          (BuildError
             "a _rep/_opt-led rule has no head terminal to key the nud table on (see T-023)")
    | _ -> raise (BuildError "invalid rule pattern: need a leading terminal (nud) or slot+terminal (led)")
  in
  Grammar.current :=
    Grammar.install !Grammar.current { prec; right; role; head; pattern; macro = macro_val }

(* Build one first-class value from a raw token slice (an inline `_macro … _end` / `_pattern … _end`
   captured by the Pratt parser, §7c). A fresh cursor reuses [build] verbatim, so the inline form
   allocates its body_id exactly like a named one — at first eval, not at install. [cap] is passed
   in rather than read from [Grammar.current]: the node froze it at parse time (ADR 0031). *)
let build_one ~(cap : grammar) (toks : tok list) : value =
  let st = { toks = Array.of_list toks; pos = 0; cap } in
  let v = build st in
  skip_nl st;
  if st.pos <> Array.length st.toks then
    raise
      (BuildError
         (Printf.sprintf "trailing token %s after inline meta value"
            (describe_tok st.toks.(st.pos))));
  v

(* Evaluate one UMeta unit's tokens: perform its side effect (bind / install), return its value
   (Nil for bindings and installs, §6.1; the built value for a bare value form). *)
let eval_build (toks : tok list) : value =
  let st = { toks = Array.of_list toks; pos = 0; cap = !Grammar.current } in
  skip_nl st;
  match bpeek st with
  | None -> raise (BuildError "empty meta unit")
  | Some (TWord "_store") ->
      badv st; let k = read_name st in let v = build st in set_mem k v; Nil
  | Some (TWord "_del") -> badv st; let k = read_name st in Hashtbl.remove mem k; Hashtbl.remove origin k; Nil
  | Some (TWord "_rule") -> install_rule st ~right:false; Nil
  | Some (TWord "_ruleright") -> install_rule st ~right:true; Nil
  | Some (TWord ("_macro" | "_pattern" | "_word" | "_bind" | "_bindkey" | "_bindmacro"
                | "_bindchar" | "_binddefer" | "_get")) -> build st
  | Some (TNum _) -> build st
  | Some (TWord _) ->
      (* KEY = VALUE binding form *)
      let k = read_name st in expect st "="; let v = build st in set_mem k v; Nil
  | Some TNL -> raise (BuildError "unreachable: leading newlines already skipped")
