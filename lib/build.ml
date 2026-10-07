(* Macro identities, _rule install, pattern helpers — see docs/architecture.md, "Meta value building".
   Since T-026 the Pratt parser (parse.ml) is the ONLY reader of a unit — this module runs no
   cursor over a whole meta unit any more. Since P2 (T-007, ADR 0077) a pattern body is read as
   element EXPRESSIONS too, so even the pattern-reading cursor is gone: [eval.ml]'s [Pattern]/
   [Opt]/[Rep]/[Quote] arms assemble a [Pat] from already-evaluated element values. What is left
   here is exactly what neither [parse.ml] nor [eval.ml] owns: building the one value form whose
   construction still needs raw tokens ([Macro], via [make_macro]), the pattern's static shape
   checks shared by more than one caller ([check_follow], [check_dst_sorts], [pattern_has_slot]),
   the sole source of a slot's sort ([bind_kw_typ], [mk_slot]), and installing a grammar rule
   ([install_rule], over already-evaluated values). This module also owns the global program state
   that §12 leaves no other home for: the dict [mem] and the body-id counter (§12 keeps [current]
   in grammar.ml). *)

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

(* The sole source of a slot's sort (ADR 0065): the binding keyword IS the sort, so this one
   mapping is the whole grammar. Shared by the scalar and the `_collect` path (below) so the two
   can never drift — `_collect <kw>` composes with any of these five, the keyword still giving
   the *element* sort. *)
let bind_kws =
  [ ("_bind", (TNil, Plain)); ("_bindkey", (TKey, Plain)); ("_bindmacro", (TMacro, Plain));
    ("_bindchar", (TChar, Plain)); ("_binddefer", (TMacro, Defer)); ("_bindbody", (TMacro, Body)) ]

let bind_kw_typ w = List.assoc_opt w bind_kws

(* The inverse, for messages and dumps. A nested `_collect` sort ([TSeq _]) has no keyword of its
   own, hence the fallback. *)
let bind_kw_of sort =
  match List.find_opt (fun (_, s) -> s = sort) bind_kws with Some (w, _) -> w | None -> "_bind*"

let mk_slot ~collect (typ, mode) k = { typ; dst = k; collect; mode }

(* Any slot reachable in a pelem sequence — used to keep an `_opt` inside `_rep` slot-free so the
   rep body stays flat (walk_rep binds one value per iteration, konzept §3.4). *)
let rec pattern_has_slot = function
  | [] -> false
  | PSlot _ :: _ | PQuote _ :: _ -> true
  | (POpt sub | PRep sub) :: rest -> pattern_has_slot sub || pattern_has_slot rest
  | PTerm _ :: rest -> pattern_has_slot rest

(* --- value building + rule install ----------------------------------------- *)

(* `_macro … _end`: assign a fresh body_id, freeze the capture grammar, defer the body parse (§5,
   §7c). Since P2 this is the only value [Parse.capture_build] ever hands here — the pattern heads
   build straight to [Pat] in [eval.ml] now — so [toks] is exactly the balanced `_macro … _end`
   span [capture_build] captured: strip the wrapper, no cursor needed to find where it ends. The
   raw body slice keeps its internal TNL for lazy segmentation at first activation. *)
let make_macro ~(cap : grammar) (toks : tok list) : value =
  match toks with
  | { k = TWord "_macro"; _ } :: _ ->
      let arr = Array.of_list toks in
      let body = Array.sub arr 1 (Array.length arr - 2) (* drop the `_macro` head, the `_end` tail *) in
      Macro { id = fresh_body_id (); toks = Array.to_list body; cap; parse = None }
  | _ -> raise (BuildError "inline meta value must begin with _macro")

(* LL(1) gating (spec_follow-gate.md): validate every `_opt`/`_rep` in a pattern has a decidable
   FOLLOW, and recurse into each sub-pattern with its inherited FOLLOW ([outer] for the whole
   [pels] list is what a trailing element resolves to — [None] only at the very top). Two
   adjacent `_rep`s have no gate between them (T-021, explicitly out of scope) so they are
   rejected directly rather than through [follow_of]. *)
let rec check_follow ~outer = function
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

(* Install a grammar rule from already-EVALUATED operand values (T-026): the rule's operands are
   ordinary expressions now, so [Eval.eval_core]'s Rule/Ruleright arm resolves and [coerce]s them
   before this ever runs — a sort mismatch is a RunError raised there, not here. What is left is
   exactly the static part that was always about the pattern's own shape: derive nud/led + head
   from pattern[0], and install (§7). Role/head derivation and every error message are unchanged
   from the old token-cursor version — only where the pattern and macro come from moved. *)
(* A `_bindbody` slot is anchored by the terminal that follows it, not by precedence — so that
   terminal has to exist, and the slot has to be somewhere a fixed FOLLOW is meaningful. Neither
   holds inside `_opt`/`_rep`, where the sub-pattern may be absent or repeat. *)
let rec check_body_slots ~top pels =
  match pels with
  | [] -> ()
  | PSlot ({ mode = Body; _ } as s) :: rest ->
      if not top then
        raise (BuildError "a _bindbody slot cannot sit inside _opt/_rep — its FOLLOW is not fixed");
      if s.collect then raise (BuildError "_collect _bindbody is out of scope");
      (match rest with
       | PTerm _ :: _ -> ()
       | PQuote _ :: _ | PSlot _ :: _ | POpt _ :: _ | PRep _ :: _ | [] ->
           raise
             (BuildError
                "a _bindbody slot must be followed by a terminal — that terminal is what ends \
                 the body"));
      check_body_slots ~top rest
  | (POpt sub | PRep sub) :: rest -> check_body_slots ~top:false sub; check_body_slots ~top rest
  | (PSlot _ | PTerm _ | PQuote _) :: rest -> check_body_slots ~top rest

(* Group conflict check: [r_new] joins the rules in force under its head only if a parser can
   always tell them apart. The candidates (those it does not shadow, plus itself) are walked in
   lockstep over their patterns; elements the parser sees as equal are shared, and at a point where
   they differ the choice has to be made by one token — distinct terminals, at most one pattern
   end, at most one slot-led rest. A led rule's leading slot is parsed before the rule is known, so
   the walk starts behind it. [Grammar.partition]/[Grammar.branch_of] are the classification the
   parser's lockstep walk uses too. *)
let check_group (r_new : rule) (group : rule list) : unit =
  let others = List.filter (fun r -> not (Grammar.same_shape r r_new)) group in
  let fail ~after what =
    raise
      (BuildError
         (Printf.sprintf "rules on %S cannot be told apart: %s after %S" r_new.head what after))
  in
  let body (r : rule) =
    match r.role with
    | Nud -> r.pattern
    | Led -> (match r.pattern with _ :: rest -> rest | [] -> [])
  in
  let show_follow = function Some t -> Printf.sprintf "%S" t | None -> "the end of the unit" in
  (* what a candidate demands of the slot at the head of [rest] *)
  let slot_demand ((r : rule), rest) =
    match rest with
    | PSlot s :: tail ->
        let prec =
          match s.mode with
          | Body -> 0 (* a body slot's extent is its terminal, not a precedence *)
          | Plain | Defer ->
              Grammar.slot_prec ~prec:r.prec ~right:r.right
                ~next_is_term:(Grammar.next_is_term ~end_is_term:false tail) ~atom:false
        in
        (prec, (try Grammar.slot_follow ~outer:None tail with BuildError _ -> None))
    | [] | (PTerm _ | PQuote _ | POpt _ | PRep _) :: _ -> (0, None)
  in
  let check_shared_slot ~after group =
    match List.map slot_demand group with
    | [] -> ()
    | (prec, follow) :: more ->
        List.iter
          (fun (p, f) ->
            if p <> prec then
              fail ~after
                (Printf.sprintf "a shared slot parses at precedence %d in one rule and %d in another" prec p);
            if f <> follow then
              fail ~after
                (Printf.sprintf "a shared slot is followed by %s in one rule and %s in another"
                   (show_follow follow) (show_follow f)))
          more
  in
  (* a shared `_opt`/`_rep` gates on its FOLLOW unless it is a terminal-led `_opt` *)
  let check_shared_gate ~after group =
    let follows =
      List.map
        (fun (_, rest) ->
          match rest with
          | (POpt (PTerm _ :: _) | POpt (PQuote _ :: _)) :: _ -> None
          | (POpt _ | PRep _) :: tail -> (try Some (Grammar.follow_of ~outer:None tail) with BuildError _ -> None)
          | [] | (PTerm _ | PSlot _ | PQuote _) :: _ -> None)
        group
    in
    match follows with
    | [] -> ()
    | f :: more ->
        List.iter
          (fun f' ->
            if f' <> f then
              fail ~after "a shared _opt/_rep is followed by different terminals in the two rules")
          more
  in
  let rec walk ~after (cands : Grammar.cand list) =
    match Grammar.partition cands with
    | [] -> ()
    | [ ((_, []) :: _) ] -> ()
    | [ ((_, el :: _) :: _ as group) ] ->
        let after =
          match el with
          | PTerm t -> t
          | PQuote (_, _, closing) -> closing
          | PSlot _ -> check_shared_slot ~after group; after
          | POpt _ | PRep _ -> check_shared_gate ~after group; after
        in
        walk ~after
          (List.map (fun (r, rest) -> (r, match rest with _ :: tail -> tail | [] -> [])) group)
    | [ [] ] -> ()
    | parts ->
        let branches =
          List.filter_map
            (function [] -> None | (_, rest) :: _ as part -> Some (Grammar.branch_of rest, part))
            parts
        in
        if List.exists (fun (b, _) -> b = Grammar.Gated) branches then
          fail ~after "an _opt/_rep stands where the rules differ";
        (match List.filter (fun (b, _) -> b = Grammar.SlotLed) branches with
         | _ :: _ :: _ -> fail ~after "two slot-led alternatives"
         | [] | [ _ ] -> ());
        let rec dup_terms = function
          | [] -> ()
          | (Grammar.Starts t, _) :: more ->
              if List.exists (fun (b, _) -> b = Grammar.Starts t) more then
                fail ~after (Printf.sprintf "two different elements both begin with %S" t);
              dup_terms more
          | (Grammar.(Ends | SlotLed | Gated), _) :: more -> dup_terms more
        in
        dup_terms branches;
        List.iter (function _ :: _ :: _ as part -> walk ~after part | [] | [ _ ] -> ()) parts
  in
  match others with
  | [] -> ()
  | _ :: _ ->
      if r_new.role = Nud && List.exists (fun r -> r.is_unit <> r_new.is_unit) others then
        raise
          (BuildError
             (Printf.sprintf "rules on %S cannot be told apart: only some of them are marked _unit"
                r_new.head));
      walk ~after:r_new.head (List.map (fun r -> (r, body r)) (r_new :: others))

let install_rule ~right ~prec (pattern_val : value) (macro_val : value) : rule =
  let { pels = pattern; unitlevel } =
    match pattern_val with
    | Pat p -> p
    | Nil | Val _ | Key _ | NT _ | Macro _ | VSeq _ ->
        raise (BuildError "_rule argument is not a pattern")
  in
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
        (match s.mode with
         | Defer -> raise (BuildError "a led rule's leading slot cannot be _binddefer")
         | Body -> raise (BuildError "a led rule's leading slot cannot be _bindbody")
         | Plain -> ());
        (Led, t)
    (* rules are keyed by head terminal, so a _rep/_opt-led pattern has nothing to key on *)
    | (PRep _ | POpt _) :: _ ->
        raise
          (BuildError
             "a rule needs a head terminal: give each token its own _unit rule, or put a head terminal before a _bindbody")
    | _ -> raise (BuildError "invalid rule pattern: need a leading terminal (nud) or slot+terminal (led)")
  in
  let r = { prec; right; role; head; pattern; is_unit = unitlevel; rv = 0; macro = macro_val } in
  let g = !Grammar.current in
  check_group r (match role with Nud -> Grammar.find_nud g head | Led -> Grammar.find_led g head);
  Grammar.current := Grammar.install g r;
  Grammar.stamp g r
