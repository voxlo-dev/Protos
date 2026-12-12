(* Suite "grammar". *)

open Protos
open Types

(* --- grammar: install, lookup, slot precedence ----------------------------- *)

let mk_rule ?(prec = 50) ?(right = false) ~role ~head () : rule =
  { prec; right; role; head; pattern = [ PTerm head ]; rv = Grammar.tick (); macro = Nil }

let t_install_bumps_version () =
  Alcotest.(check int) "empty is v0" 0 Grammar.empty.v;
  let r = mk_rule ~role:Led ~head:"+" () in
  let g = Grammar.install Grammar.empty r in
  Alcotest.(check bool) "install takes a fresh tick" true (g.v > r.rv)

(* One clock: identities and versions never repeat, and a reset starts it over. *)
let t_clock_is_monotonic () =
  let a = Grammar.tick () in
  let b = Grammar.tick () in
  Alcotest.(check bool) "ticks increase" true (b > a);
  Grammar.reset_clock ();
  Alcotest.(check int) "reset restarts the clock" 1 (Grammar.tick ())

(* A rule keeps its identity through install, remove and a second install; age in the live
   grammar is the order of activation. *)
let t_activation_keeps_identity_and_orders_age () =
  let older = mk_rule ~role:Led ~head:"+" ~prec:60 () in
  let younger = mk_rule ~role:Led ~head:"+" ~prec:99 () in
  let g = Grammar.install (Grammar.install Grammar.empty younger) older in
  (match Grammar.find_led g "+" with
   | [ top ] -> Alcotest.(check int) "the last activated shadows, whatever its identity" older.rv top.rv
   | _ -> Alcotest.fail "expected one active rule");
  Alcotest.(check bool) "is_active sees an installed rule" true (Grammar.is_active g (Syntax younger));
  match Grammar.remove g older with
  | Some g' ->
      Alcotest.(check bool) "withdrawn: not active" false (Grammar.is_active g' (Syntax older));
      let g'' = Grammar.install g' older in
      Alcotest.(check bool) "re-activation keeps the identity" true (Grammar.is_active g'' (Syntax older))
  | None -> Alcotest.fail "the rule is installed"

let t_redefine_prepends () =
  let r1 = mk_rule ~role:Led ~head:"+" ~prec:60 () in
  let r2 = mk_rule ~role:Led ~head:"+" ~prec:99 () in
  let g = Grammar.install (Grammar.install Grammar.empty r1) r2 in
  match Grammar.find_led g "+" with
  | first :: _ -> Alcotest.(check int) "youngest wins (prepended)" 99 first.prec
  | [] -> Alcotest.fail "expected a led rule for +"

let t_lookup_miss () =
  Alcotest.(check int) "no nud for unknown head" 0
    (List.length (Grammar.find_nud Grammar.empty "nope"))

let t_nud_led_separate () =
  let g = Grammar.install Grammar.empty (mk_rule ~role:Nud ~head:"-" ()) in
  Alcotest.(check int) "nud has it" 1 (List.length (Grammar.find_nud g "-"));
  Alcotest.(check int) "led does not" 0 (List.length (Grammar.find_led g "-"))

let t_slot_prec () =
  (* a terminal re-anchors the slot, so it parses at the loosest floor — low enough that even a
     precedence-0 operator (`=`) folds inside it, e.g. `( x = 1 )` (ADR 0020) *)
  Alcotest.(check int) "followed by terminal ⇒ loosest" Grammar.loosest
    (Grammar.slot_prec ~prec:60 ~right:false ~next_is_term:true ~atom:false);
  Alcotest.(check bool) "loosest is below every installable precedence" true (Grammar.loosest < 0);
  Alcotest.(check int) "left-assoc ⇒ prec" 60
    (Grammar.slot_prec ~prec:60 ~right:false ~next_is_term:false ~atom:false);
  Alcotest.(check int) "right-assoc ⇒ prec-1" 59
    (Grammar.slot_prec ~prec:60 ~right:true ~next_is_term:false ~atom:false);
  (* an unseparated `_rep` element has no anchor at all and parses as one atom (ADR 0069) *)
  Alcotest.(check int) "atom ⇒ tightest" Grammar.tightest
    (Grammar.slot_prec ~prec:2 ~right:false ~next_is_term:false ~atom:true);
  Alcotest.(check bool) "tightest is above every installable precedence" true
    (Grammar.tightest > 1_000_000)

(* A terminal-led `_rep` behind a slot anchors it as a terminal-led `_opt` does, so the first element
   of a `[ X , X … ]` list is a full expression; a slot-led one does not. *)
let t_next_is_term_rep () =
  let sl = PSlot { sort = Sort TNil; dst = "X"; collect = false; mode = Plain } in
  Alcotest.(check bool) "terminal-led _rep" true
    (Grammar.next_is_term ~end_is_term:false [ PRep [ PTerm ","; sl ] ]);
  Alcotest.(check bool) "slot-led _rep" false (Grammar.next_is_term ~end_is_term:false [ PRep [ sl ] ])

(* --- grammar: follow_of (spec_follow-gate.md) ------------------------------- *)

let a_slot = PSlot { sort = Sort TNil; dst = "S"; collect = false; mode = Plain }

(* token sets (ADR 0137) *)
let none = Grammar.tset_none
let only l = Grammar.Only l
let except l = Grammar.Except l

let tset_t =
  Alcotest.testable
    (fun ppf -> function
      | Grammar.Only l -> Format.fprintf ppf "Only [%s]" (String.concat "; " l)
      | Grammar.Except l -> Format.fprintf ppf "Except [%s]" (String.concat "; " l))
    ( = )

let check_tset msg expected actual = Alcotest.check tset_t msg expected actual

let t_follow_of_decidable () =
  check_tset "terminal ⇒ itself" (only [ "+" ]) (Grammar.follow_of ~outer:none [ PTerm "+"; a_slot ]);
  check_tset "_rep is transparent ⇒ recurse into what follows it" (only [ ";" ])
    (Grammar.follow_of ~outer:none [ PRep [ a_slot ]; PTerm ";" ]);
  check_tset "a _rep at the tail ⇒ outer" (only [ "$" ])
    (Grammar.follow_of ~outer:(only [ "$" ]) [ PRep [ a_slot ] ]);
  check_tset "empty tail ⇒ outer, non-empty" (only [ "$" ]) (Grammar.follow_of ~outer:(only [ "$" ]) []);
  check_tset "empty tail ⇒ outer, empty (end of unit)" none (Grammar.follow_of ~outer:none [])

let t_follow_of_undecidable () =
  let raises f = try ignore (f ()); false with BuildError _ -> true in
  Alcotest.(check bool) "a slot tail is undecidable" true
    (raises (fun () -> Grammar.follow_of ~outer:none [ a_slot ]));
  Alcotest.(check bool) "an _opt tail is undecidable" true
    (raises (fun () -> Grammar.follow_of ~outer:none [ POpt [ PTerm "x" ] ]))

(* --- grammar: anchoring terminals (ADR 0126) ---------------------------------- *)

let check_anchor msg terms closed (a : Grammar.anchor) =
  check_tset (msg ^ ": terms") (only (List.sort_uniq String.compare terms)) a.terms;
  Alcotest.(check bool) (msg ^ ": closed") closed a.closed

let t_slot_anchor () =
  let anchor = Grammar.slot_anchor ~outer:none ~enclosing:(only [ "do" ]) in
  check_anchor "a terminal behind the slot is mandatory" [ "=" ] true (anchor [ PTerm "="; a_slot ]);
  check_anchor "a terminal-led _opt adds its lead to what follows it" [ "="; "do" ] false
    (anchor [ POpt [ PTerm "="; a_slot ] ]);
  check_anchor "the pattern end inherits the enclosing slot's terminals" [ "do" ] false (anchor []);
  check_anchor "the pattern end of an _opt body is its FOLLOW" [ ";" ] true
    (Grammar.slot_anchor ~outer:(only [ ";" ]) ~enclosing:(only [ "do" ]) []);
  check_anchor "another slot anchors nothing" [] false (anchor [ a_slot ])

let t_shared_anchor () =
  let r = mk_rule ~role:Nud ~head:"local" () in
  let next_is_term, a =
    Grammar.shared_anchor ~end_is_term:false ~outer:none ~enclosing:(only [ "do" ])
      [ (r, []); (r, [ PTerm "="; a_slot ]) ]
  in
  Alcotest.(check bool) "a terminal-led divergence counts as a terminal" true next_is_term;
  check_anchor "every branch's lead, optionally" [ "="; "do" ] false a;
  let next_is_term, a =
    Grammar.shared_anchor ~end_is_term:false ~outer:none ~enclosing:(only [ "do" ])
      [ (r, [ a_slot ]); (r, [ PTerm "="; a_slot ]) ]
  in
  Alcotest.(check bool) "a slot-led branch is no terminal" false next_is_term;
  check_anchor "and anchors nothing" [] false a

(* --- grammar: _alt (T-044) ---------------------------------------------------- *)

let term_slot t dst = [ PTerm t; PSlot { sort = Sort TNil; dst; collect = false; mode = Plain } ]
let sorted l = List.sort_uniq String.compare l
let check_set msg expected actual = check_tset msg (only (sorted expected)) actual

let t_alt_leads () =
  let leads, slot_led, empty = Grammar.alt_leads [ [ PTerm "a" ]; term_slot "b" "X" ] in
  check_set "terminal leads" [ "a"; "b" ] leads;
  Alcotest.(check bool) "no slot-led branch" false slot_led;
  Alcotest.(check bool) "no empty branch" false empty;
  let leads, slot_led, empty = Grammar.alt_leads [ [ PTerm "a" ]; [ a_slot ]; [] ] in
  check_set "a slot-led and an empty branch add no lead" [ "a" ] leads;
  Alcotest.(check bool) "slot-led branch seen" true slot_led;
  Alcotest.(check bool) "empty branch seen" true empty

let t_follow_of_alt () =
  let two = PAlt [ [ PTerm "a" ]; term_slot "b" "X" ] and with_empty = PAlt [ [ PTerm "a" ]; [] ] in
  check_set "an _alt behind an _opt: every branch lead" [ "a"; "b" ] (Grammar.follow_of ~outer:none [ two ]);
  check_set "no empty branch: the rest is not in the set" [ "a"; "b" ]
    (Grammar.follow_of ~outer:(only [ "$" ]) [ two; PTerm ";" ]);
  check_set "an empty branch adds what follows the _alt" [ "a"; ";" ]
    (Grammar.follow_of ~outer:none [ with_empty; PTerm ";" ]);
  check_set "an empty branch at the pattern end adds the enclosing FOLLOW" [ "a"; "$" ]
    (Grammar.follow_of ~outer:(only [ "$" ]) [ with_empty ]);
  check_set "a _rep in front of an _alt is transparent" [ "a"; "b" ]
    (Grammar.follow_of ~outer:none [ PRep [ a_slot ]; two ]);
  let raises f = try ignore (f ()); false with BuildError _ -> true in
  Alcotest.(check bool) "a slot-led _alt tail is undecidable" true
    (raises (fun () -> Grammar.follow_of ~outer:none [ PAlt [ [ PTerm "a" ]; [ a_slot ] ] ]))

let t_slot_anchor_alt () =
  let anchor = Grammar.slot_anchor ~outer:(only [ "$" ]) ~enclosing:(only [ "do" ]) in
  let check msg terms closed (a : Grammar.anchor) =
    check_anchor msg terms closed a
  in
  check "a slot in front of an _alt waits for every lead, and the anchor is closed" [ "a"; "b" ] true
    (anchor [ PAlt [ [ PTerm "a" ]; term_slot "b" "X" ] ]);
  check "with an empty branch it also waits for what follows, and the anchor is open"
    [ "a"; ";" ] false
    (anchor [ PAlt [ [ PTerm "a" ]; [] ]; PTerm ";" ]);
  check "an empty branch at the end waits for the enclosing FOLLOW" [ "a"; "$" ] false
    (anchor [ PAlt [ [ PTerm "a" ]; [] ] ]);
  check "a slot-led branch gives no anchor" [] false (anchor [ PAlt [ [ PTerm "a" ]; [ a_slot ] ] ])

(* --- grammar: a terminal-led _rep in the tail (T-044, nested _rep) --------------- *)

let t_follow_of_terminal_led_rep () =
  check_set "a terminal-led _rep gives its lead and what follows it" [ "|"; ";" ]
    (Grammar.follow_of ~outer:none [ PRep (term_slot "|" "X"); PTerm ";" ]);
  check_set "at the pattern end the enclosing FOLLOW follows" [ "|"; "$" ]
    (Grammar.follow_of ~outer:(only [ "$" ]) [ PRep (term_slot "|" "X") ]);
  check_set "an _alt-led _rep gives every branch lead" [ "a"; "b"; ";" ]
    (Grammar.follow_of ~outer:none [ PRep [ PAlt [ [ PTerm "a" ]; term_slot "b" "X" ] ]; PTerm ";" ]);
  check_set "a slot-led _rep stays transparent" [ ";" ]
    (Grammar.follow_of ~outer:none [ PRep [ a_slot ]; PTerm ";" ])

let t_slot_anchor_terminal_led_rep () =
  let anchor = Grammar.slot_anchor ~outer:(only [ "$" ]) ~enclosing:(only [ "do" ]) in
  let check msg terms closed (a : Grammar.anchor) =
    check_anchor msg terms closed a
  in
  check "a slot in front of a terminal-led _rep waits for its lead and what follows, closed by the ';'"
    [ "|"; ";" ] true
    (anchor [ PRep (term_slot "|" "X"); PTerm ";" ]);
  check "at the pattern end, the enclosing FOLLOW" [ "|"; "$" ] true
    (anchor [ PRep (term_slot "|" "X") ]);
  check "a slot-led _rep stays transparent" [ ";" ] true (anchor [ PRep [ a_slot ]; PTerm ";" ])

let t_next_is_term_alt () =
  Alcotest.(check bool) "an _alt of terminal-led branches counts as a terminal" true
    (Grammar.next_is_term ~end_is_term:false [ PAlt [ [ PTerm "a" ]; term_slot "b" "X" ] ]);
  Alcotest.(check bool) "an empty branch counts like a terminal-led _opt" true
    (Grammar.next_is_term ~end_is_term:false [ PAlt [ [ PTerm "a" ]; [] ] ]);
  Alcotest.(check bool) "a slot-led branch does not" false
    (Grammar.next_is_term ~end_is_term:false [ PAlt [ [ PTerm "a" ]; [ a_slot ] ] ])

let t_same_pelem_alt () =
  Alcotest.(check bool) "equal branches in order" true
    (Grammar.same_pelem
       (PAlt [ [ PTerm "a" ]; term_slot "b" "X" ])
       (PAlt [ [ PTerm "a" ]; term_slot "b" "Y" ]));
  Alcotest.(check bool) "branch order counts" false
    (Grammar.same_pelem (PAlt [ [ PTerm "a" ]; [ PTerm "b" ] ]) (PAlt [ [ PTerm "b" ]; [ PTerm "a" ] ]));
  Alcotest.(check bool) "a different branch count" false
    (Grammar.same_pelem (PAlt [ [ PTerm "a" ]; [ PTerm "b" ] ])
       (PAlt [ [ PTerm "a" ]; [ PTerm "b" ]; [] ]));
  Alcotest.(check bool) "an _alt is not an _opt" false
    (Grammar.same_pelem (PAlt [ [ PTerm "a" ] ]) (POpt [ PTerm "a" ]))

let t_conflicts_alt () =
  let rule pattern = { (mk_rule ~role:Nud ~head:"f" ()) with pattern = PTerm "f" :: pattern } in
  let alt = PAlt [ [ PTerm "a" ]; [ PTerm "b" ] ] in
  Alcotest.(check bool) "two rules diverging on an _alt conflict, as on an _opt" true
    (Grammar.conflicts (rule [ alt ]) (rule [ PTerm "c" ]));
  Alcotest.(check bool) "an _alt against an _opt conflicts" true
    (Grammar.conflicts (rule [ alt ]) (rule [ POpt [ PTerm "a" ] ]));
  Alcotest.(check bool) "parser-equal _alts are one shape, not a conflict" false
    (Grammar.conflicts (rule [ alt; PTerm ";" ]) (rule [ alt; PTerm ";" ]))

(* --- grammar: token sets and `_notword` (ADR 0137, T-063) ------------------------------ *)

let t_tset_ops () =
  check_tset "Only ∪ Only" (only [ "a"; "b"; "c" ]) (Grammar.tset_union (only [ "c"; "a" ]) (only [ "b"; "a" ]));
  check_tset "Only a ∪ Except b = Except (b \ a)" (except [ "y" ])
    (Grammar.tset_union (only [ "x" ]) (except [ "x"; "y" ]));
  check_tset "Except b ∪ Only a is symmetric" (except [ "y" ])
    (Grammar.tset_union (except [ "x"; "y" ]) (only [ "x" ]));
  check_tset "Except a ∪ Except b = Except (a ∩ b)" (except [ "y" ])
    (Grammar.tset_union (except [ "x"; "y" ]) (except [ "y"; "z" ]));
  check_tset "Only [] is the unit of union" (except [ "x" ]) (Grammar.tset_union none (except [ "x" ]));
  Alcotest.(check bool) "tset_none holds nothing" false (Grammar.tset_mem none "x");
  Alcotest.(check bool) "Only holds its members" true (Grammar.tset_mem (only [ "x" ]) "x");
  Alcotest.(check bool) "Only holds no other" false (Grammar.tset_mem (only [ "x" ]) "y");
  Alcotest.(check bool) "Except holds every other token" true (Grammar.tset_mem (except [ "x" ]) "y");
  Alcotest.(check bool) "Except misses its own" false (Grammar.tset_mem (except [ "x" ]) "x");
  Alcotest.(check bool) "two Onlys: disjoint" true (Grammar.tset_disjoint (only [ "a" ]) (only [ "b" ]));
  Alcotest.(check bool) "two Onlys: overlapping" false
    (Grammar.tset_disjoint (only [ "a"; "b" ]) (only [ "b" ]));
  Alcotest.(check bool) "Only a, Except b: disjoint iff a ⊆ b" true
    (Grammar.tset_disjoint (only [ "a" ]) (except [ "a"; "b" ]));
  Alcotest.(check bool) "Only a, Except b: a ⊄ b is overlap" false
    (Grammar.tset_disjoint (only [ "a"; "c" ]) (except [ "a"; "b" ]));
  Alcotest.(check bool) "Except b, Only a is symmetric" true
    (Grammar.tset_disjoint (except [ "a"; "b" ]) (only [ "a" ]));
  Alcotest.(check bool) "two Excepts are never disjoint" false
    (Grammar.tset_disjoint (except [ "a" ]) (except [ "b" ]))

let nw l = PNotword l

let t_leads_notword () =
  let leads, slot_led, empty = Grammar.alt_leads [ [ PTerm "a" ]; [ nw [ "a"; "b" ] ] ] in
  check_tset "a _notword branch leads Except W; the union with a terminal in W" (except [ "b" ]) leads;
  Alcotest.(check bool) "no slot-led branch" false slot_led;
  Alcotest.(check bool) "no empty branch" false empty;
  check_tset "rep_leads of a _notword-led body" (except [ "EOL" ]) (Grammar.rep_leads [ nw [ "EOL" ]; a_slot ])

let t_follow_of_notword () =
  check_tset "a _notword-led _rep in a FOLLOW contributes Except W" (except [ "EOL" ])
    (Grammar.follow_of ~outer:(only [ "$" ]) [ PRep [ nw [ "EOL" ]; a_slot ] ]);
  check_tset "and what follows it joins the union" (except [ "EOL" ])
    (Grammar.follow_of ~outer:none [ PRep [ nw [ "EOL" ]; a_slot ]; PTerm "$" ]);
  check_tset "a _notword element itself is Except W" (except [ "a"; "b" ])
    (Grammar.follow_of ~outer:none [ nw [ "a"; "b" ]; a_slot ])

let t_slot_anchor_notword () =
  let anchor = Grammar.slot_anchor ~outer:none ~enclosing:(only [ "do" ]) in
  let a = anchor [ nw [ "a"; "b" ] ] in
  check_tset "a slot behind _notword is anchored by Except W" (except [ "a"; "b" ]) a.terms;
  Alcotest.(check bool) "and the anchor is closed" true a.closed;
  let a = anchor [ PCap ("X", [ PTerm "=" ]); a_slot ] in
  check_tset "a _cap is transparent: its sub-pattern inlined" (only [ "=" ]) a.terms;
  Alcotest.(check bool) "closed like the inlined terminal" true a.closed

let t_next_is_term_notword () =
  Alcotest.(check bool) "_notword anchors a slot like a terminal" true
    (Grammar.next_is_term ~end_is_term:false [ nw [ "a" ] ]);
  Alcotest.(check bool) "a _cap of a terminal does too" true
    (Grammar.next_is_term ~end_is_term:false [ PCap ("X", [ PTerm "a" ]) ])

let t_shared_anchor_notword () =
  let r = mk_rule ~role:Nud ~head:"local" () in
  let next_is_term, a =
    Grammar.shared_anchor ~end_is_term:false ~outer:none ~enclosing:(only [ "do" ])
      [ (r, [ nw [ "a" ] ]); (r, [ nw [ "a" ] ]) ]
  in
  Alcotest.(check bool) "a shared _notword counts as a terminal" true next_is_term;
  check_tset "and anchors by Except W" (except [ "a" ]) a.terms;
  Alcotest.(check bool) "closed" true a.closed

let t_same_pelem_notword_cap () =
  Alcotest.(check bool) "_notword: equal sets" true (Grammar.same_pelem (nw [ "a"; "b" ]) (nw [ "a"; "b" ]));
  Alcotest.(check bool) "_notword: different sets" false (Grammar.same_pelem (nw [ "a" ]) (nw [ "a"; "b" ]));
  Alcotest.(check bool) "_notword is no terminal" false (Grammar.same_pelem (nw [ "a" ]) (PTerm "a"));
  Alcotest.(check bool) "_cap: the name steers nothing" true
    (Grammar.same_pelem (PCap ("A", [ PTerm "x" ])) (PCap ("B", [ PTerm "x" ])));
  Alcotest.(check bool) "_cap: sub-patterns count" false
    (Grammar.same_pelem (PCap ("A", [ PTerm "x" ])) (PCap ("A", [ PTerm "y" ])));
  Alcotest.(check bool) "_cap is no bare sub-pattern" false
    (Grammar.same_pelem (PCap ("A", [ PTerm "x" ])) (PTerm "x"))

let t_conflicts_notword () =
  let rule pattern = { (mk_rule ~role:Nud ~head:"f" ()) with pattern = PTerm "f" :: pattern } in
  Alcotest.(check bool) "a terminal lead inside W against a _notword branch: told apart" false
    (Grammar.conflicts (rule [ PTerm "a" ]) (rule [ nw [ "a"; "b" ] ]));
  Alcotest.(check bool) "a terminal lead outside W overlaps the _notword" true
    (Grammar.conflicts (rule [ PTerm "c" ]) (rule [ nw [ "a"; "b" ] ]));
  Alcotest.(check bool) "two _notword-led tails conflict" true
    (Grammar.conflicts (rule [ nw [ "a" ] ]) (rule [ nw [ "b" ] ]));
  Alcotest.(check bool) "a _notword against a slot-led tail conflicts" true
    (Grammar.conflicts (rule [ nw [ "a" ] ]) (rule [ a_slot ]));
  Alcotest.(check bool) "a _cap is transparent to the divergence" false
    (Grammar.conflicts (rule [ PCap ("X", [ PTerm "a" ]) ]) (rule [ PTerm "b" ]))

(* --- grammar: add_at / remove_at (ADR 0112) ----------------------------------- *)

(* [add_at] inserts a rule as stamped: it keeps its [rv], and the grammar takes the given [v]. *)

let t_add_at_keeps_rv_sets_v () =
  let r = { (mk_rule ~role:Led ~head:"+" ()) with rv = 42 } in
  let g = Grammar.add_at Grammar.empty r ~v:7 in
  Alcotest.(check int) "the grammar takes the given v" 7 g.v;
  match Grammar.find_led g "+" with
  | [ found ] -> Alcotest.(check int) "the rule keeps its rv" 42 found.rv
  | _ -> Alcotest.fail "expected exactly the added rule"

let t_remove_at_sets_v () =
  let r = { (mk_rule ~role:Led ~head:"+" ()) with rv = 42 } in
  let g = Grammar.add_at Grammar.empty r ~v:7 in
  match Grammar.remove_at g r ~v:9 with
  | Some g' ->
      Alcotest.(check int) "the grammar takes the given v" 9 g'.v;
      Alcotest.(check int) "the rule is gone" 0 (List.length (Grammar.find_led g' "+"))
  | None -> Alcotest.fail "the rule is held, so remove_at must succeed"

let t_remove_at_matches_rv () =
  let r = { (mk_rule ~role:Led ~head:"+" ()) with rv = 42 } in
  let other = { r with rv = 43 } in
  let g = Grammar.add_at Grammar.empty r ~v:7 in
  Alcotest.(check bool) "a rule with another rv is not held" true
    (Grammar.remove_at g other ~v:9 = None)

(* [install] and [remove] keep the rule's identity and take a fresh tick for the version. *)

let t_install_remove_unchanged () =
  let old = mk_rule ~role:Led ~head:"+" () in
  let young = mk_rule ~role:Led ~head:"+" ~prec:99 () in
  let g2 = Grammar.install (Grammar.install Grammar.empty old) young in
  (match Grammar.find_led g2 "+" with
   | [ top ] -> Alcotest.(check int) "install keeps the identity" young.rv top.rv
   | _ -> Alcotest.fail "expected the younger rule alone (it shadows the older)");
  match Grammar.remove g2 young with
  | Some g3 ->
      Alcotest.(check bool) "remove takes a fresh version" true (g3.v > g2.v);
      (match Grammar.find_led g3 "+" with
       | [ back ] -> Alcotest.(check int) "the older, shadowed rule is back" old.rv back.rv
       | _ -> Alcotest.fail "expected the older rule alone")
  | None -> Alcotest.fail "the rule is installed"

(* --- grammar: lexical rules (ADR 0129) --------------------------------------- *)

let lx ?(kind = Chunk) s : lexrule = Helpers.lrule ~kind (Helpers.lrun s)

let t_add_lex_stamps_and_bumps () =
  let g1 = Grammar.install Grammar.empty (mk_rule ~role:Led ~head:"+" ()) in
  let a = lx "+-" in
  let g2 = Grammar.add_lex g1 a in
  Alcotest.(check bool) "add_lex takes a fresh version" true (g2.v > g1.v);
  (match g2.lex with
   | [ r ] -> Alcotest.(check int) "lv is kept" a.lv r.lv
   | _ -> Alcotest.fail "expected one lexical rule");
  let b = lx ~kind:Split "()" in
  let g3 = Grammar.add_lex g2 b in
  Alcotest.(check (list int)) "youngest first" [ b.lv; a.lv ] (List.map (fun r -> r.lv) g3.lex);
  Alcotest.(check bool) "the claim flag is kept" true ((List.hd g3.lex).lkind = Split);
  Alcotest.(check int) "syntactic rules are untouched" 1 (List.length (Grammar.find_led g3 "+"))

let t_remove_lex () =
  let g1 = Grammar.add_lex Grammar.empty (lx "+") in
  let r = List.hd g1.lex in
  (match Grammar.remove_lex g1 r with
   | Some g2 ->
       Alcotest.(check bool) "remove_lex takes a fresh version" true (g2.v > g1.v);
       Alcotest.(check int) "the rule is gone" 0 (List.length g2.lex)
   | None -> Alcotest.fail "the rule is installed");
  Alcotest.(check bool) "an absent rule gives None" true (Grammar.remove_lex Grammar.empty r = None)

let t_remove_lex_uncovers_older () =
  let g1 = Grammar.add_lex Grammar.empty (lx "+-") in
  let older = List.hd g1.lex in
  let g2 = Grammar.add_lex g1 (lx ~kind:Split "-") in
  Alcotest.(check (list string)) "the younger claiming rule owns the `-`" [ "+"; "-" ]
    (Array.to_list (Lex.tokenize ~rules:g2.lex "+-") |> List.map (fun t -> t.raw));
  match Grammar.remove_lex g2 (List.hd g2.lex) with
  | Some g3 ->
      Alcotest.(check (list int)) "only the older rule is left" [ older.lv ]
        (List.map (fun r -> r.lv) g3.lex);
      Alcotest.(check (list string)) "withdrawing the younger uncovers the older" [ "+-" ]
        (Array.to_list (Lex.tokenize ~rules:g3.lex "+-") |> List.map (fun t -> t.raw))
  | None -> Alcotest.fail "the younger rule is installed"

(* --- grammar values: of_rules, with_rules, the _bindin group conflict (T-045) ----------- *)

let stamped ~rv ~head ?(pattern = [ PTerm head ]) () : rule =
  { (mk_rule ~role:Nud ~head ()) with rv; pattern }

let rv_of = function Syntax r -> r.rv | Lexical l -> l.lv
let heads_rv g head = List.map (fun (r : rule) -> r.rv) (Grammar.find_nud g head)

let t_of_rules_keeps_identity () =
  let g =
    Grammar.of_rules
      [ Syntax (stamped ~rv:3 ~head:"a" ()); Lexical (Helpers.lrule ~lv:2 [ Helpers.lchars "+" ])
      ; Lexical (Helpers.lrule ~lv:7 [ Helpers.lchars "-" ]) ]
  in
  Alcotest.(check (list int)) "a syntax rule keeps its rv" [ 3 ] (heads_rv g "a");
  Alcotest.(check (list int)) "lexical rules keep their lv, youngest first" [ 7; 2 ]
    (List.map (fun (l : lexrule) -> l.lv) g.lex)

let t_of_rules_empty_and_isolated () =
  Grammar.current := Grammar.install Grammar.empty (mk_rule ~role:Nud ~head:"z" ());
  let g = Grammar.of_rules [] in
  Alcotest.(check int) "no rules, no nud" 0 (List.length (Grammar.find_nud g "z"));
  Alcotest.(check int) "no rules, no lexical rule" 0 (List.length g.lex);
  Grammar.current := Grammar.empty

let t_of_rules_youngest_shadows () =
  (* same shape: only the highest rv stays active, whatever order the list gives *)
  let old_r = stamped ~rv:2 ~head:"a" () and new_r = stamped ~rv:5 ~head:"a" () in
  Alcotest.(check (list int)) "youngest first in the list" [ 5 ]
    (heads_rv (Grammar.of_rules [ Syntax new_r; Syntax old_r ]) "a");
  Alcotest.(check (list int)) "youngest last in the list" [ 5 ]
    (heads_rv (Grammar.of_rules [ Syntax old_r; Syntax new_r ]) "a")

let t_of_rules_group_activity () =
  (* a younger rule that cannot be told apart from an older one shadows it, exactly as installed *)
  let sl_x = PSlot { sort = Sort TNil; dst = "X"; collect = false; mode = Plain } in
  let old_r = stamped ~rv:2 ~head:"k" ~pattern:[ PTerm "k"; sl_x; PTerm "e" ] () in
  let new_r = stamped ~rv:4 ~head:"k" ~pattern:[ PTerm "k"; sl_x; PTerm "e" ] () in
  let other = stamped ~rv:3 ~head:"k" ~pattern:[ PTerm "k"; PTerm "z" ] () in
  let want = heads_rv (List.fold_left (fun g r -> Grammar.add_at g r ~v:(g.v + 1)) Grammar.empty [ old_r; other; new_r ]) "k" in
  Alcotest.(check (list int)) "same activity as installing those rules alone" want
    (heads_rv (Grammar.of_rules [ Syntax new_r; Syntax old_r; Syntax other ]) "k")

let t_with_rules_adds_and_keeps_rv () =
  let g = Grammar.of_rules [ Syntax (stamped ~rv:3 ~head:"a" ()) ] in
  let g2 = Grammar.with_rules g [ stamped ~rv:9 ~head:"b" () ] in
  Alcotest.(check (list int)) "the own rule keeps its rv" [ 9 ] (heads_rv g2 "b");
  Alcotest.(check (list int)) "the grammar's rules stay" [ 3 ] (heads_rv g2 "a");
  Alcotest.(check (list int)) "the original grammar is untouched" [] (heads_rv g "b")

let bindin_rule ~tail ~g head =
  stamped ~rv:0 ~head
    ~pattern:[ PTerm head; PSlot { sort = Raw; dst = "B"; collect = true; mode = Body (Some g) };
               PTerm "end"; PTerm tail ] ()

let t_bindin_group_conflict () =
  let g = Grammar.of_rules [ Syntax (stamped ~rv:1 ~head:"in" ()) ] in
  let h = Grammar.of_rules [ Syntax (stamped ~rv:1 ~head:"in" ()) ] in
  let active_with g1 g2 =
    let gr = Grammar.install (Grammar.install Grammar.empty (bindin_rule ~tail:"a" ~g:g1 "x"))
        (bindin_rule ~tail:"b" ~g:g2 "x") in
    List.length (Grammar.find_nud gr "x")
  in
  Alcotest.(check int) "the same G and the same FOLLOW: both rules stay" 2 (active_with g g);
  Alcotest.(check int) "different G: the body-slot conflict, the younger shadows" 1 (active_with g h)

(* --- incremental active group (ADR 0163) ------------------------------------- *)

(* After every step of a seeded run of installs and removals over one head, the kept active group
   equals [Grammar.active] over the head's whole history: the incremental update is exact. The
   pool mixes distinct terminals (no shadowing), repeated shapes, slot-led tails that conflict
   across shapes, and a `_notword` tail that conflicts with `a` where a slot-led one does not —
   the case where an evicted rule held back one that revives. *)
let t_incremental_active_matches_full_walk () =
  let slot d = PSlot { sort = Sort TNil; dst = d; collect = false; mode = Plain } in
  let shapes =
    [| [ PTerm "k"; PTerm "a" ]; [ PTerm "k"; PTerm "b" ]; [ PTerm "k"; slot "X"; PTerm "e" ];
       [ PTerm "k"; slot "Y" ]; [ PTerm "k"; PTerm "a"; slot "Z" ]; [ PTerm "k"; slot "X"; PTerm "f" ];
       [ PTerm "k"; PNotword [ "b" ] ] |]
  in
  let rvs l = List.map (fun (r : rule) -> r.rv) l in
  let check g step =
    let hist = match StrMap.find_opt "k" g.nud with Some l -> l | None -> [] in
    Alcotest.(check (list int)) (Printf.sprintf "step %d" step) (rvs (Grammar.active hist))
      (rvs (Grammar.find_nud g "k"))
  in
  let st = Random.State.make [| 70 |] in
  let g = ref Grammar.empty and installed = ref [] in
  for step = 1 to 400 do
    (match !installed with
     | _ :: _ when Random.State.int st 3 = 0 ->
         let r = List.nth !installed (Random.State.int st (List.length !installed)) in
         installed := List.filter (fun (x : rule) -> x.rv <> r.rv) !installed;
         g := Option.get (Grammar.remove !g r)
     | _ ->
         let pattern = shapes.(Random.State.int st (Array.length shapes)) in
         let r = stamped ~rv:(Grammar.tick ()) ~head:"k" ~pattern () in
         installed := r :: !installed;
         g := Grammar.install !g r);
    check !g step
  done

(* Re-installing one shape keeps the group at one rule of it, and removing the youngest brings the
   one it shadowed back. *)
let t_same_shape_reinstall_and_revival () =
  let r1 = stamped ~rv:(Grammar.tick ()) ~head:"q" () in
  let r2 = stamped ~rv:(Grammar.tick ()) ~head:"q" () in
  let g = Grammar.install (Grammar.install Grammar.empty r1) r2 in
  Alcotest.(check (list int)) "the younger shadows" [ r2.rv ] (heads_rv g "q");
  let g = Option.get (Grammar.remove g r2) in
  Alcotest.(check (list int)) "the older is back" [ r1.rv ] (heads_rv g "q");
  let g = Grammar.install g r2 in
  let g' = Option.get (Grammar.remove g r1) in
  Alcotest.(check (list int)) "removing a shadowed rule keeps the group" [ r2.rv ] (heads_rv g' "q")

let suite =
  [ Alcotest.test_case "add_at keeps rv, sets v" `Quick t_add_at_keeps_rv_sets_v
  ; Alcotest.test_case "incremental active group equals the full walk" `Quick t_incremental_active_matches_full_walk
  ; Alcotest.test_case "same-shape reinstall and revival" `Quick t_same_shape_reinstall_and_revival
  ; Alcotest.test_case "remove_at sets v" `Quick t_remove_at_sets_v
  ; Alcotest.test_case "remove_at matches by rv" `Quick t_remove_at_matches_rv
  ; Alcotest.test_case "install/remove unchanged" `Quick t_install_remove_unchanged
  ; Alcotest.test_case "install bumps version" `Quick t_install_bumps_version
  ; Alcotest.test_case "the clock is monotonic and resets" `Quick t_clock_is_monotonic
  ; Alcotest.test_case "activation keeps identity, age by activation" `Quick t_activation_keeps_identity_and_orders_age
  ; Alcotest.test_case "redefine prepends" `Quick t_redefine_prepends
  ; Alcotest.test_case "lookup miss" `Quick t_lookup_miss
  ; Alcotest.test_case "nud/led separate" `Quick t_nud_led_separate
  ; Alcotest.test_case "slot precedence" `Quick t_slot_prec
  ; Alcotest.test_case "a terminal-led _rep anchors a slot" `Quick t_next_is_term_rep
  ; Alcotest.test_case "add_lex stamps lv and bumps version" `Quick t_add_lex_stamps_and_bumps
  ; Alcotest.test_case "remove_lex bumps version, absent gives None" `Quick t_remove_lex
  ; Alcotest.test_case "remove_lex uncovers the older rule" `Quick t_remove_lex_uncovers_older
  ; Alcotest.test_case "slot_anchor: every shape" `Quick t_slot_anchor
  ; Alcotest.test_case "shared_anchor: a group's divergence" `Quick t_shared_anchor
  ; Alcotest.test_case "follow_of: every decidable shape" `Quick t_follow_of_decidable
  ; Alcotest.test_case "follow_of: slot tail and _opt tail are BuildError" `Quick
      t_follow_of_undecidable
  ; Alcotest.test_case "alt_leads: leads, slot-led, empty" `Quick t_alt_leads
  ; Alcotest.test_case "follow_of: an _alt behind an _opt/_rep" `Quick t_follow_of_alt
  ; Alcotest.test_case "slot_anchor: in front of an _alt" `Quick t_slot_anchor_alt
  ; Alcotest.test_case "follow_of: through a terminal-led _rep" `Quick t_follow_of_terminal_led_rep
  ; Alcotest.test_case "slot_anchor: in front of a terminal-led _rep" `Quick
      t_slot_anchor_terminal_led_rep
  ; Alcotest.test_case "next_is_term: in front of an _alt" `Quick t_next_is_term_alt
  ; Alcotest.test_case "same_pelem: _alt" `Quick t_same_pelem_alt
  ; Alcotest.test_case "conflicts: a divergence on an _alt" `Quick t_conflicts_alt
  ; Alcotest.test_case "tset: union, mem, disjoint" `Quick t_tset_ops
  ; Alcotest.test_case "alt_leads/rep_leads: _notword" `Quick t_leads_notword
  ; Alcotest.test_case "follow_of: _notword and Except" `Quick t_follow_of_notword
  ; Alcotest.test_case "slot_anchor: behind _notword, through _cap" `Quick t_slot_anchor_notword
  ; Alcotest.test_case "next_is_term: _notword and _cap" `Quick t_next_is_term_notword
  ; Alcotest.test_case "shared_anchor: _notword" `Quick t_shared_anchor_notword
  ; Alcotest.test_case "same_pelem: _notword and _cap" `Quick t_same_pelem_notword_cap
  ; Alcotest.test_case "conflicts: _notword-led tails" `Quick t_conflicts_notword
  ; Alcotest.test_case "of_rules: rv and lv are kept, lex youngest first" `Quick t_of_rules_keeps_identity
  ; Alcotest.test_case "of_rules: empty, independent of the live grammar" `Quick t_of_rules_empty_and_isolated
  ; Alcotest.test_case "of_rules: the youngest rule shadows" `Quick t_of_rules_youngest_shadows
  ; Alcotest.test_case "of_rules: group activity as if installed" `Quick t_of_rules_group_activity
  ; Alcotest.test_case "with_rules: adds the own rule, keeps rv" `Quick t_with_rules_adds_and_keeps_rv
  ; Alcotest.test_case "conflicts: a _bindin slot shared by rules" `Quick t_bindin_group_conflict
  ]
