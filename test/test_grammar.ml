(* Suite "grammar". *)

open Protos
open Types

(* --- grammar: install, lookup, slot precedence ----------------------------- *)

let mk_rule ?(prec = 50) ?(right = false) ~role ~head () : rule =
  { prec; right; role; head; pattern = [ PTerm head ]; is_unit = false; rv = 0; macro = Nil }

let t_install_bumps_version () =
  Alcotest.(check int) "empty is v0" 0 Grammar.empty.v;
  let g = Grammar.install Grammar.empty (mk_rule ~role:Led ~head:"+" ()) in
  Alcotest.(check int) "install ⇒ v+1" 1 g.v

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

(* --- grammar: follow_of (spec_follow-gate.md) ------------------------------- *)

let a_slot = PSlot { typ = TNil; dst = "S"; collect = false; mode = Plain }

let t_follow_of_decidable () =
  Alcotest.(check (option string)) "terminal ⇒ itself" (Some "+")
    (Grammar.follow_of ~outer:None [ PTerm "+"; a_slot ]);
  Alcotest.(check (option string)) "_quote ⇒ its opener" (Some "\"")
    (Grammar.follow_of ~outer:None
       [ PQuote ("\"", { typ = TSeq TChar; dst = "Q"; collect = false; mode = Plain }, "\"") ]);
  Alcotest.(check (option string)) "_rep is transparent ⇒ recurse into what follows it" (Some ";")
    (Grammar.follow_of ~outer:None [ PRep [ a_slot ]; PTerm ";" ]);
  Alcotest.(check (option string)) "a _rep at the tail ⇒ outer" (Some "$")
    (Grammar.follow_of ~outer:(Some "$") [ PRep [ a_slot ] ]);
  Alcotest.(check (option string)) "empty tail ⇒ outer, Some" (Some "$")
    (Grammar.follow_of ~outer:(Some "$") []);
  Alcotest.(check (option string)) "empty tail ⇒ outer, None (end of unit)" None
    (Grammar.follow_of ~outer:None [])

let t_follow_of_undecidable () =
  let raises f = try ignore (f ()); false with BuildError _ -> true in
  Alcotest.(check bool) "a slot tail is undecidable" true
    (raises (fun () -> Grammar.follow_of ~outer:None [ a_slot ]));
  Alcotest.(check bool) "an _opt tail is undecidable" true
    (raises (fun () -> Grammar.follow_of ~outer:None [ POpt [ PTerm "x" ] ]))

(* --- grammar: anchoring terminals (ADR 0126) ---------------------------------- *)

let check_anchor msg terms closed (a : Grammar.anchor) =
  Alcotest.(check (list string)) (msg ^ ": terms") terms a.terms;
  Alcotest.(check bool) (msg ^ ": closed") closed a.closed

let t_slot_anchor () =
  let anchor = Grammar.slot_anchor ~outer:None ~enclosing:[ "do" ] in
  check_anchor "a terminal behind the slot is mandatory" [ "=" ] true (anchor [ PTerm "="; a_slot ]);
  check_anchor "a terminal-led _opt adds its lead to what follows it" [ "="; "do" ] false
    (anchor [ POpt [ PTerm "="; a_slot ] ]);
  check_anchor "the pattern end inherits the enclosing slot's terminals" [ "do" ] false (anchor []);
  check_anchor "the pattern end of an _opt body is its FOLLOW" [ ";" ] true
    (Grammar.slot_anchor ~outer:(Some ";") ~enclosing:[ "do" ] []);
  check_anchor "another slot anchors nothing" [] false (anchor [ a_slot ])

let t_shared_anchor () =
  let r = mk_rule ~role:Nud ~head:"local" () in
  let next_is_term, a =
    Grammar.shared_anchor ~end_is_term:false ~outer:None ~enclosing:[ "do" ]
      [ (r, []); (r, [ PTerm "="; a_slot ]) ]
  in
  Alcotest.(check bool) "a terminal-led divergence counts as a terminal" true next_is_term;
  check_anchor "every branch's lead, optionally" [ "="; "do" ] false a;
  let next_is_term, a =
    Grammar.shared_anchor ~end_is_term:false ~outer:None ~enclosing:[ "do" ]
      [ (r, [ a_slot ]); (r, [ PTerm "="; a_slot ]) ]
  in
  Alcotest.(check bool) "a slot-led branch is no terminal" false next_is_term;
  check_anchor "and anchors nothing" [] false a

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

(* [install] and [remove] stay the stamping, +1 forms of the two. *)

let t_install_remove_unchanged () =
  let g1 = Grammar.install Grammar.empty (mk_rule ~role:Led ~head:"+" ()) in
  let g2 = Grammar.install g1 (mk_rule ~role:Led ~head:"+" ~prec:99 ()) in
  match Grammar.find_led g2 "+" with
  | [ young ] -> (
      Alcotest.(check int) "install stamps v+1" 2 young.rv;
      match Grammar.remove g2 young with
      | Some g3 ->
          Alcotest.(check int) "remove yields v+1" 3 g3.v;
          (match Grammar.find_led g3 "+" with
           | [ back ] -> Alcotest.(check int) "the older, shadowed rule is back" 1 back.rv
           | _ -> Alcotest.fail "expected the older rule alone")
      | None -> Alcotest.fail "the rule is installed")
  | _ -> Alcotest.fail "expected the younger rule alone (it shadows the older)"

(* --- grammar: token groups (T-056) ------------------------------------------ *)

let grp ?(single = false) s : tokgroup =
  { chars = List.map Char.code (List.init (String.length s) (String.get s)); single; gv = 0 }

let t_add_group_stamps_and_bumps () =
  let g1 = Grammar.install Grammar.empty (mk_rule ~role:Led ~head:"+" ()) in
  let g2 = Grammar.add_group g1 (grp "+-") in
  Alcotest.(check int) "add_group ⇒ v+1" 2 g2.v;
  (match g2.groups with
   | [ t ] -> Alcotest.(check int) "gv is the version it created" 2 t.gv
   | _ -> Alcotest.fail "expected one group");
  let g3 = Grammar.add_group g2 (grp ~single:true "()") in
  Alcotest.(check (list int)) "youngest first" [ 3; 2 ] (List.map (fun t -> t.gv) g3.groups)

let t_remove_group () =
  let g1 = Grammar.add_group Grammar.empty (grp "+") in
  let t = List.hd g1.groups in
  (match Grammar.remove_group g1 t with
   | Some g2 ->
       Alcotest.(check int) "remove_group ⇒ v+1" 2 g2.v;
       Alcotest.(check int) "the group is gone" 0 (List.length g2.groups)
   | None -> Alcotest.fail "the group is installed");
  Alcotest.(check bool) "an absent group ⇒ None" true
    (Grammar.remove_group Grammar.empty t = None)

let t_char_class () =
  let plus = Char.code '+' and minus = Char.code '-' in
  Alcotest.(check bool) "undeclared ⇒ CWord" true (Grammar.char_class Grammar.empty plus = CWord);
  let g1 = Grammar.add_group Grammar.empty (grp "+-") in
  let older = List.hd g1.groups in
  Alcotest.(check bool) "a join group ⇒ CJoin of its gv" true
    (Grammar.char_class g1 plus = CJoin older.gv);
  let g2 = Grammar.add_group g1 (grp ~single:true "-") in
  Alcotest.(check bool) "the youngest group wins" true (Grammar.char_class g2 minus = CSingle);
  Alcotest.(check bool) "the other char keeps the older" true
    (Grammar.char_class g2 plus = CJoin older.gv);
  match Grammar.remove_group g2 (List.hd g2.groups) with
  | Some g3 ->
      Alcotest.(check bool) "withdrawing the younger uncovers the older" true
        (Grammar.char_class g3 minus = CJoin older.gv)
  | None -> Alcotest.fail "the younger group is installed"

let suite =
  [ Alcotest.test_case "add_at keeps rv, sets v" `Quick t_add_at_keeps_rv_sets_v
  ; Alcotest.test_case "remove_at sets v" `Quick t_remove_at_sets_v
  ; Alcotest.test_case "remove_at matches by rv" `Quick t_remove_at_matches_rv
  ; Alcotest.test_case "install/remove unchanged" `Quick t_install_remove_unchanged
  ; Alcotest.test_case "install bumps version" `Quick t_install_bumps_version
  ; Alcotest.test_case "redefine prepends" `Quick t_redefine_prepends
  ; Alcotest.test_case "lookup miss" `Quick t_lookup_miss
  ; Alcotest.test_case "nud/led separate" `Quick t_nud_led_separate
  ; Alcotest.test_case "slot precedence" `Quick t_slot_prec
  ; Alcotest.test_case "add_group stamps gv and bumps version" `Quick t_add_group_stamps_and_bumps
  ; Alcotest.test_case "remove_group bumps version, absent ⇒ None" `Quick t_remove_group
  ; Alcotest.test_case "char_class: youngest wins, removal uncovers" `Quick t_char_class
  ; Alcotest.test_case "slot_anchor: every shape" `Quick t_slot_anchor
  ; Alcotest.test_case "shared_anchor: a group's divergence" `Quick t_shared_anchor
  ; Alcotest.test_case "follow_of: every decidable shape" `Quick t_follow_of_decidable
  ; Alcotest.test_case "follow_of: slot tail and _opt tail are BuildError" `Quick
      t_follow_of_undecidable
  ]
