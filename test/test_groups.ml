(* Suite "groups". *)

open Protos
open Types
open Helpers

(* --- rule groups: shape, active group, install-time conflicts ---------------- *)

let gslot ?(mode = Plain) ?(collect = false) ?(typ = TNil) dst = PSlot { sort = Sort typ; dst; collect; mode }

let grule ?(prec = 50) ?(role = Nud) head pattern : rule =
  { prec; right = false; role; head; pattern; rv = Grammar.tick (); macro = Nil }

let t_same_shape () =
  let base = grule "f" [ PTerm "f"; gslot "A"; PTerm ")" ] in
  Alcotest.(check bool) "dst and typ are ignored" true
    (Grammar.same_shape base (grule "f" [ PTerm "f"; gslot ~typ:TPlace "Z"; PTerm ")" ]));
  Alcotest.(check bool) "prec is ignored" true (Grammar.same_shape base { base with prec = 7 });
  Alcotest.(check bool) "mode counts" false
    (Grammar.same_shape base (grule "f" [ PTerm "f"; gslot ~mode:Defer "A"; PTerm ")" ]));
  Alcotest.(check bool) "collect counts" false
    (Grammar.same_shape base (grule "f" [ PTerm "f"; gslot ~collect:true "A"; PTerm ")" ]));
  Alcotest.(check bool) "terminals count" false
    (Grammar.same_shape base (grule "f" [ PTerm "f"; gslot "A"; PTerm "]" ]));
  Alcotest.(check bool) "structure counts" false
    (Grammar.same_shape base (grule "f" [ PTerm "f"; POpt [ gslot "A" ]; PTerm ")" ]));
  Alcotest.(check bool) "role counts" false (Grammar.same_shape base { base with role = Led });
  Alcotest.(check bool) "_opt bodies are compared" false
    (Grammar.same_shape (grule "f" [ PTerm "f"; POpt [ PTerm "x" ] ])
       (grule "f" [ PTerm "f"; POpt [ PTerm "y" ] ]))

let t_active () =
  let a = grule ~prec:1 "f" [ PTerm "f" ] and a' = grule ~prec:2 "f" [ PTerm "f" ] in
  let b = grule "f" [ PTerm "f"; gslot "X" ] in
  Alcotest.(check (list int)) "youngest of a shape wins, others join, order kept" [ 2; 50 ]
    (List.map (fun r -> r.prec) (Grammar.active [ a'; b; a ]));
  Alcotest.(check int) "empty" 0 (List.length (Grammar.active []))

let t_install_keeps_rv () =
  let rf = grule "f" [ PTerm "f" ] and rg = grule "g" [ PTerm "g" ] in
  let g = Grammar.install (Grammar.install Grammar.empty rf) rg in
  match (Grammar.find_nud g "f", Grammar.find_nud g "g") with
  | [ f ], [ g' ] ->
      Alcotest.(check (pair int int)) "install keeps the rule's rv" (rf.rv, rg.rv) (f.rv, g'.rv)
  | _ -> Alcotest.fail "expected one rule per head"

let t_shadow_and_join_in_grammar () =
  let g = Grammar.install Grammar.empty (grule ~prec:1 "f" [ PTerm "f" ]) in
  let g = Grammar.install g (grule ~prec:2 "f" [ PTerm "f" ]) in
  Alcotest.(check int) "same shape: one active rule" 1 (List.length (Grammar.find_nud g "f"));
  let g = Grammar.install g (grule "f" [ PTerm "f"; gslot "X" ]) in
  Alcotest.(check int) "different shape joins" 2 (List.length (Grammar.find_nud g "f"))

(* --- conflicts: the younger rule wins, through `_rule` ------------------------ *)

let rule_src ?(prec = 10) src = ignore (eb (Printf.sprintf "_activate _rule %d %s M" prec src))

let groups_fresh () = fresh (); ignore (eb "_store M _macro _end")

(* [first] is installed, then [second]: the younger wins the conflict and is the only active rule *)

let younger_only ?(head = "[") name first second =
  groups_fresh ();
  rule_src ~prec:10 first;
  rule_src ~prec:11 second;
  Alcotest.(check (list int)) (name ^ ": only the younger rule is active") [ 11 ]
    (List.map (fun r -> r.prec) (Grammar.find_nud !Grammar.current head))

let t_group_getter_setter_joins () =
  groups_fresh ();
  rule_src ~prec:92 "_pattern _bind L _word [ _bind I _word ] _end";
  rule_src ~prec:45 "_pattern _bind L _word [ _bind I _word ] _word = _bind V _end";
  Alcotest.(check int) "led getter and setter coexist" 2
    (List.length (Grammar.find_led !Grammar.current "["));
  rule_src "_pattern _word ( _bind A _word ) _end";
  rule_src "_pattern _word ( _bind A _word ) _word , _bind B _end";
  Alcotest.(check int) "so do nud rules" 2 (List.length (Grammar.find_nud !Grammar.current "("))

let t_group_redefinition_shadows () =
  groups_fresh ();
  rule_src ~prec:60 "_pattern _bind A _word + _bind B _end";
  rule_src ~prec:99 "_pattern _bind X _word + _bind Y _end";
  match Grammar.find_led !Grammar.current "+" with
  | [ r ] -> Alcotest.(check int) "the younger rule is the group" 99 r.prec
  | l -> Alcotest.failf "expected one active rule, got %d" (List.length l)

let t_build_rule_returns_stamped () =
  groups_fresh ();
  let g = !Grammar.current in
  let build () =
    Build.build_rule ~right:false ~prec:5 (eb "_pattern _word w _end") (eb "_store M2 _macro _end")
  in
  let r1 = build () in
  let r2 = build () in
  Alcotest.(check bool) "each built rule has its own identity" true (r1.rv > 0 && r2.rv > r1.rv);
  Alcotest.(check bool) "building installs nothing" true (!Grammar.current == g)

let t_conflict_two_slot_rests () =
  younger_only "slot-led rests" "_pattern _word [ _bind A _end" "_pattern _word [ _binddefer B _end"

let t_conflict_opt_at_divergence () =
  younger_only "_opt" "_pattern _word [ _bind A _word ] _end" "_pattern _word [ _opt _word x _end _end";
  younger_only "_rep" "_pattern _word [ _word a _end" "_pattern _word [ _rep _collect _bind A _end _end"

let t_conflict_shared_slot_prec () =
  younger_only ~head:"f" "precedence" "_pattern _word f _bind X _bind Y _end"
    "_pattern _word f _bind X _bind Y _word z _end";
  younger_only ~head:"f" "unanchored before a slot-led tail" "_pattern _word f _bind X _end"
    "_pattern _word f _bind X _bind Y _end"

(* A divergence right behind a shared slot reads like an `_opt` there: led by terminals and the
   pattern end, it anchors the slot for every candidate, so neither precedence nor FOLLOW differ. *)

let t_divergence_anchors_shared_slot () =
  let both name first second head =
    groups_fresh ();
    rule_src ~prec:10 first;
    rule_src ~prec:11 second;
    Alcotest.(check int) (name ^ ": both rules active") 2
      (List.length (Grammar.find_nud !Grammar.current head))
  in
  both "end vs terminal" "_pattern _word [ _bind A _end" "_pattern _word [ _bind A _word ] _end" "[";
  both "two terminals" "_pattern _word f _bind X _word ; _word a _end"
    "_pattern _word f _bind X _word : _word b _end" "f";
  groups_fresh ();
  rule_src ~prec:100 "_pattern _word if _bind C _word then _bind T _end";
  rule_src ~prec:100 "_pattern _word if _bind C _word then _bind T _word else _bind F _end";
  let chosen = function
    | NRule (r, _) -> List.length r.pattern
    | NCore _ | NLit _ | NKey _ | NDispatch _ | NSeq _ | NBuild _ -> 0
  in
  Alcotest.(check (list int)) "if beside if-else, each line picks its own" [ 6; 4; 6 ]
    (List.map chosen (units_with !Grammar.current "if 1 then 2 else 3\nif 1 then 2\nif 0 then 4\nelse 6"))

let t_conflict_same_terminal_two_elements () =
  younger_only ~head:"q" "terminal vs capture" "_pattern _word q _word ' _end"
    "_pattern _word q _word ' _cap S _rep _notword _word ' _end _word ' _end"

let t_conflict_older_returns_when_younger_gone () =
  (* the older rule is only shadowed: it stays in the history, so a grammar without the younger
     one (package 3's removal) has it active again *)
  groups_fresh ();
  rule_src ~prec:10 "_pattern _word [ _bind A _end";
  let before = !Grammar.current in
  rule_src ~prec:11 "_pattern _word [ _binddefer B _end";
  Alcotest.(check int) "history keeps both" 2
    (List.length (StrMap.find "[" !Grammar.current.nud));
  Alcotest.(check (list int)) "older grammar still has the older rule" [ 10 ]
    (List.map (fun r -> r.prec) (Grammar.find_nud before "["))

let t_conflict_legal_divergences () =
  groups_fresh ();
  rule_src "_pattern _word h _word a _end";
  rule_src "_pattern _word h _word b _end";
  rule_src "_pattern _word h _bind X _end";
  rule_src "_pattern _word h _end";
  Alcotest.(check int) "terminals, one slot-led rest and the end coexist" 4
    (List.length (Grammar.find_nud !Grammar.current "h"))

(* --- lockstep parsing: the chosen rule of a group (spec_rule-groups.md) ------- *)

(* the chosen rule's precedence, then the tree: which rule was taken and what it bound *)

let gp src =
  match Parse.parse_expr !Grammar.current (Lex.tokenize src) with
  | NRule (r, _) as n -> Printf.sprintf "%d %s" r.prec (node_str n)
  | n -> node_str n

let t_lockstep_distinct_terminals () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _word a _end";
  rule_src ~prec:2 "_pattern _word h _word b _end";
  Alcotest.(check (list string)) "nud: the next token selects" [ "1 (h)"; "2 (h)" ] [ gp "h a"; gp "h b" ];
  groups_fresh ();
  rule_src ~prec:11 "_pattern _bind L _word o _word a _end";
  rule_src ~prec:12 "_pattern _bind L _word o _word b _end";
  Alcotest.(check (list string)) "led: the next token selects" [ "11 (o x)"; "12 (o x)" ]
    [ gp "x o a"; gp "x o b" ]

let t_lockstep_end_vs_terminal () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _end";
  rule_src ~prec:2 "_pattern _word h _word x _end";
  Alcotest.(check (list string)) "nud: continue iff the terminal follows" [ "1 (h)"; "2 (h)" ]
    [ gp "h"; gp "h x" ];
  Alcotest.(check string) "also across a newline, like a terminal-led _opt" "2 (h)" (gp "h
x");
  groups_fresh ();
  rule_src ~prec:11 "_pattern _bind L _word o _end";
  rule_src ~prec:12 "_pattern _bind L _word o _word x _end";
  Alcotest.(check (list string)) "led: continue iff the terminal follows" [ "11 (o y)"; "12 (o y)" ]
    [ gp "y o"; gp "y o x" ]

let t_lockstep_slot_led_rest () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _end";
  rule_src ~prec:2 "_pattern _word h _word a _end";
  rule_src ~prec:3 "_pattern _word h _bind X _end";
  rule_src ~prec:9 "_pattern _word ( _bind A _word ) _end";
  Alcotest.(check (list string)) "nud: terminal first, then the slot branch, else the end"
    [ "1 (h)"; "2 (h)"; "3 (h 5)" ] [ gp "h"; gp "h a"; gp "h 5" ];
  Alcotest.(check string) "the FOLLOW on pending closes the slot branch" "9 (( (h))" (gp "( h )");
  groups_fresh ();
  rule_src ~prec:11 "_pattern _bind L _word o _end";
  rule_src ~prec:12 "_pattern _bind L _word o _word a _end";
  rule_src ~prec:13 "_pattern _bind L _word o _bind X _end";
  Alcotest.(check (list string)) "led: terminal first, then the slot branch, else the end"
    [ "11 (o y)"; "12 (o y)"; "13 (o y 5)" ] [ gp "y o"; gp "y o a"; gp "y o 5" ]

let t_lockstep_no_branch () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _word a _end";
  rule_src ~prec:2 "_pattern _word h _word b _end";
  let err src =
    match gp src with
    | exception ParseError (m, _) -> m
    | s -> Alcotest.failf "expected ParseError, parsed %s" s
  in
  Alcotest.(check string) "names the expected terminals, youngest rule first" "expected \"b\" or \"a\"" (err "h c");
  Alcotest.(check string) "also at the end of the unit" "expected \"b\" or \"a\"" (err "h")

let t_lockstep_shared_slot () =
  groups_fresh ();
  rule_src ~prec:92 "_pattern _bind L _word [ _bind I _word ] _end";
  rule_src ~prec:45 "_pattern _bindtype 1 V _word [ _bind I _word ] _word = _bind X _end";
  rule_src ~prec:60 "_pattern _bind A _word + _bind B _end";
  Alcotest.(check (list string)) "the shared index is parsed once, the rest per rule"
    [ "92 ([ a 1)"; "45 ([ a 1 2)"; "45 ([ a (+ 1 2) 3)" ]
    [ gp "a [ 1 ]"; gp "a [ 1 ] = 2"; gp "a [ 1 + 2 ] = 3" ];
  Alcotest.(check string) "a newline before the terminal continues the choice" "45 ([ a 1 2)"
    (gp "a [ 1 ]
= 2");
  Alcotest.(check string) "the chosen rule's lead judges the left operand" "92 ([ 5 1)" (gp "5 [ 1 ]");
  expect_parse (fun () -> gp "5 [ 1 ] = 2")

let t_lockstep_chosen_types () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _bind X _word ; _end";
  rule_src ~prec:2 "_pattern _word h _bindtype 1 X _word ; _word b _end";
  Alcotest.(check string) "a value binds the _bind rule" "1 (h 5)" (gp "h 5 ;");
  Alcotest.(check string) "a key binds the place-typed rule" "2 (h k)" (gp "h k ; b");
  expect_parse (fun () -> gp "h 5 ; b")

let t_lockstep_precedence_veto () =
  groups_fresh ();
  rule_src ~prec:92 "_pattern _bind L _word [ _bind I _word ] _end";
  rule_src ~prec:45 "_pattern _bindtype 1 V _word [ _bind I _word ] _word = _bind X _end";
  rule_src ~prec:60 "_pattern _bind A _word + _bind B _end";
  ignore (eb "_activate _ruleright 10 _pattern _bindtype 1 VAR _word = _bind VAL _end M");
  Alcotest.(check string) "the group folds by its maximum: the getter fits under +" "60 (+ x ([ a 1))"
    (gp "x + a [ 1 ]");
  (match gp "x + a [ 1 ] = 2" with
   | exception ParseError (m, _) ->
       Alcotest.(check string) "the veto names the operator" "\"[ … =\" binds looser than the enclosing operator" m
   | s -> Alcotest.failf "expected the veto, parsed %s" s);
  Alcotest.(check string) "under a looser context the setter is fine" "10 (= y ([ a 1 2))"
    (gp "y = a [ 1 ] = 2")

(* --- rule values and _deactivate ------------------------------------------------- *)

let t_remove_reveals_shadowed () =
  let a = grule ~prec:1 "f" [ PTerm "f" ] and b = grule ~prec:2 "f" [ PTerm "f" ] in
  let g = Grammar.install (Grammar.install Grammar.empty a) b in
  let young = List.hd (Grammar.find_nud g "f") in
  (match Grammar.remove g young with
   | Some g' ->
       Alcotest.(check (list int)) "the shadowed rule is active again" [ 1 ]
         (List.map (fun r -> r.prec) (Grammar.find_nud g' "f"));
       Alcotest.(check int) "removal is a new version" (g.v + 1) g'.v
   | None -> Alcotest.fail "expected the rule to be removed");
  Alcotest.(check int) "the old version is untouched" 1 (List.length (Grammar.find_nud g "f"))

let t_remove_reveals_conflict_shadowed () =
  let a = grule ~prec:1 "f" [ PTerm "f"; gslot "X" ] in
  let b = grule ~prec:2 "f" [ PTerm "f"; gslot ~mode:Defer "X" ] in
  let g = Grammar.install (Grammar.install Grammar.empty a) b in
  Alcotest.(check (list int)) "the younger wins the conflict" [ 2 ]
    (List.map (fun r -> r.prec) (Grammar.find_nud g "f"));
  match Grammar.remove g (List.hd (Grammar.find_nud g "f")) with
  | Some g' ->
      Alcotest.(check (list int)) "the conflict-shadowed rule returns" [ 1 ]
        (List.map (fun r -> r.prec) (Grammar.find_nud g' "f"))
  | None -> Alcotest.fail "expected the rule to be removed"

let t_remove_overload_alternative () =
  let a = grule ~prec:1 "f" [ PTerm "f" ] and b = grule ~prec:2 "f" [ PTerm "f"; PTerm "x" ] in
  let g = Grammar.install (Grammar.install Grammar.empty a) b in
  Alcotest.(check int) "both alternatives active" 2 (List.length (Grammar.find_nud g "f"));
  match Grammar.remove g (List.hd (Grammar.find_nud g "f")) with
  | Some g' ->
      Alcotest.(check (list int)) "only that alternative goes" [ 1 ]
        (List.map (fun r -> r.prec) (Grammar.find_nud g' "f"))
  | None -> Alcotest.fail "expected the rule to be removed"

let t_remove_not_installed () =
  let g = Grammar.install Grammar.empty (grule "f" [ PTerm "f" ]) in
  let r = List.hd (Grammar.find_nud g "f") in
  Alcotest.(check bool) "unknown rule" true (Grammar.remove Grammar.empty r = None);
  match Grammar.remove g r with
  | Some g' -> Alcotest.(check bool) "removed twice" true (Grammar.remove g' r = None)
  | None -> Alcotest.fail "expected the rule to be removed"

let t_rule_yields_rule () =
  groups_fresh ();
  ignore (eb "_store R _activate _rule 10 _pattern _word zz _end M");
  (match memv "R" with
   | RuleV (Syntax r) ->
       Alcotest.(check string) "dump line" (Printf.sprintf "rule@v%d nud \"zz\"" r.rv) (Oracle.value_str (RuleV (Syntax r)))
   | v -> Alcotest.failf "expected a rule, got %s" (val_str v));
  Alcotest.(check string) "_typeof answers 8" "int:8" (val_str (eb "_typeof R"));
  ignore (eb "_store R2 _activate _ruleright 5 _pattern _bind A _word zz2 _bind B _end M");
  match memv "R2" with
  | RuleV (Syntax r) -> Alcotest.(check string) "led dump" (Printf.sprintf "rule@v%d led \"zz2\"" r.rv) (Oracle.value_str (RuleV (Syntax r)))
  | v -> Alcotest.failf "expected a rule, got %s" (val_str v)

let t_deactivate_removes () =
  groups_fresh ();
  ignore (eb "_store R _activate _rule 10 _pattern _word zz _end M");
  Alcotest.(check int) "installed" 1 (List.length (Grammar.find_nud !Grammar.current "zz"));
  (match eb "_deactivate R" with
   | RuleV (Syntax _) -> ()
   | v -> Alcotest.failf "_deactivate yields its operand, got %s" (val_str v));
  Alcotest.(check int) "gone" 0 (List.length (Grammar.find_nud !Grammar.current "zz"))

let t_deactivate_reveals_shadowed () =
  groups_fresh ();
  ignore (eb "_store R1 _activate _rule 1 _pattern _word zz _end M");
  ignore (eb "_store R2 _activate _rule 2 _pattern _word zz _end M");
  ignore (eb "_deactivate R2");
  Alcotest.(check (list int)) "the older rule is back" [ 1 ]
    (List.map (fun r -> r.prec) (Grammar.find_nud !Grammar.current "zz"))

let t_deactivate_twice_and_non_rule () =
  groups_fresh ();
  ignore (eb "_store R _activate _rule 10 _pattern _word zz _end M");
  ignore (eb "_deactivate R");
  expect_run (fun () -> eb "_deactivate R");
  expect_run (fun () -> eb "_deactivate 5");
  expect_run (fun () -> eb "_deactivate M")

let t_deactivate_cap_keeps_rule () =
  groups_fresh ();
  ignore (eb "_store M _macro _store HIT 1 _end");
  ignore (eb "_store R _activate _rule 10 _pattern _word zz _end M");
  ignore (eb "_store C _macro zz _end");
  ignore (eb "_deactivate R");
  ignore (eb "_store HIT 0");
  ignore (eb "_exec C");
  Alcotest.(check string) "the macro's captured grammar still has the rule" "int:1" (val_str (memv "HIT"))

(* --- sorts inside a group (ADR 0176): cover, shadow, the active group ----------------------------- *)

let sslot ?(mode = Plain) ?(collect = false) sort dst = PSlot { sort; dst; collect; mode }

let one_slot sort = { sort; dst = "X"; collect = false; mode = Plain }

(* a led `A + B` whose two slots have the given sorts; every such rule is one shape *)
let srule ?(prec = 60) ?(right = false) (s1, s2) : rule =
  { (grule ~prec ~role:Led "+" [ sslot s1 "A"; PTerm "+"; sslot s2 "B" ]) with right }

let rvs = List.map (fun (r : rule) -> r.rv)

let t_covers () =
  let c a b = Grammar.covers (one_slot a) (one_slot b) in
  Alcotest.(check bool) "nil covers an int" true (c (Sort TNil) (Sort TInt));
  Alcotest.(check bool) "nil covers a place" true (c (Sort TNil) (Sort TPlace));
  Alcotest.(check bool) "raw covers an int" true (c Raw (Sort TInt));
  Alcotest.(check bool) "raw and nil cover each other" true (c Raw (Sort TNil) && c (Sort TNil) Raw);
  Alcotest.(check bool) "nil covers nil" true (c (Sort TNil) (Sort TNil));
  Alcotest.(check bool) "the same tag" true (c (Sort TInt) (Sort TInt) && c (Sort TFloat) (Sort TFloat));
  Alcotest.(check bool) "int and float do not cover each other" false
    (c (Sort TInt) (Sort TFloat) || c (Sort TFloat) (Sort TInt));
  Alcotest.(check bool) "an int slot does not cover a char one" false (c (Sort TInt) (Sort TChar));
  Alcotest.(check bool) "a specific sort does not cover nil" false (c (Sort TInt) (Sort TNil));
  Alcotest.(check bool) "nor raw" false (c (Sort TInt) Raw);
  Alcotest.(check bool) "string covers string" true (c (Sort (TSeq TChar)) (Sort (TSeq TChar)));
  Alcotest.(check bool) "string does not cover a list of ints" false (c (Sort (TSeq TChar)) (Sort (TSeq TInt)));
  Alcotest.(check bool) "TSeq TNil covers a string" true (c (Sort (TSeq TNil)) (Sort (TSeq TChar)));
  Alcotest.(check bool) "a list of ints" true (c (Sort (TSeq TNil)) (Sort (TSeq TInt)));
  Alcotest.(check bool) "a nested sequence" true (c (Sort (TSeq TNil)) (Sort (TSeq (TSeq TNil))));
  Alcotest.(check bool) "itself" true (c (Sort (TSeq TNil)) (Sort (TSeq TNil)));
  Alcotest.(check bool) "a string does not cover TSeq TNil" false (c (Sort (TSeq TChar)) (Sort (TSeq TNil)));
  Alcotest.(check bool) "TSeq TNil covers no scalar" false (c (Sort (TSeq TNil)) (Sort TInt));
  Alcotest.(check bool) "nor nil" false (c (Sort (TSeq TNil)) (Sort TNil))

let t_shadows () =
  let sh younger older = Grammar.shadows (srule younger) (srule older) in
  let nn = (Sort TNil, Sort TNil) and ii = (Sort TInt, Sort TInt) and ff = (Sort TFloat, Sort TFloat) in
  Alcotest.(check bool) "a covering younger rule shadows" true (sh nn ii);
  Alcotest.(check bool) "an equal one shadows (a redefinition)" true (sh ii ii);
  Alcotest.(check bool) "an overload does not shadow its fallback" false (sh ii nn);
  Alcotest.(check bool) "int does not shadow float" false (sh ii ff);
  Alcotest.(check bool) "nor float int" false (sh ff ii);
  Alcotest.(check bool) "it must cover at every position: (int, nil) over (nil, int)" false
    (sh (Sort TInt, Sort TNil) (Sort TNil, Sort TInt));
  Alcotest.(check bool) "(nil, int) over (int, int)" true (sh (Sort TNil, Sort TInt) ii);
  Alcotest.(check bool) "(nil, int) over (int, float)" false (sh (Sort TNil, Sort TInt) (Sort TInt, Sort TFloat));
  Alcotest.(check bool) "raw covers the typed" true (sh (Raw, Raw) ii);
  Alcotest.(check bool) "typed does not cover raw" false (sh ii (Raw, Raw));
  Alcotest.(check bool) "a sequence covers by its element rule" true
    (sh (Sort (TSeq TNil), Sort TNil) (Sort (TSeq TChar), Sort TInt));
  let y = srule ~prec:61 ff and o = srule ~prec:60 ii in
  Alcotest.(check bool) "a prec difference shadows whatever the sorts" true (Grammar.shadows y o);
  Alcotest.(check bool) "in both directions" true (Grammar.shadows o y);
  Alcotest.(check bool) "so does an associativity difference" true
    (Grammar.shadows (srule ~right:true ff) (srule ii));
  Alcotest.(check bool) "another head is no shadow" false
    (Grammar.shadows (srule nn) { (srule ii) with head = "-" });
  Alcotest.(check bool) "another role is no shadow" false (Grammar.shadows (srule nn) { (srule ii) with role = Nud });
  Alcotest.(check bool) "a different mode is another shape" false
    (Grammar.shadows (srule nn)
       (grule ~role:Led "+" [ sslot ~mode:Defer (Sort TInt) "A"; PTerm "+"; sslot (Sort TInt) "B" ]));
  Alcotest.(check bool) "a different terminal is another shape" false
    (Grammar.shadows (srule nn) (grule ~role:Led "+" [ sslot (Sort TInt) "A"; PTerm "-"; sslot (Sort TInt) "B" ]))

(* the active group of rules a head holds, youngest first *)
let group_rvs rules = rvs (Grammar.active rules)

let t_active_keeps_sort_differing () =
  let i = srule (Sort TInt, Sort TInt) and f = srule (Sort TFloat, Sort TFloat)
  and any = srule (Sort TNil, Sort TNil) in
  Alcotest.(check (list int)) "an int and a float rule both stay, order kept" (rvs [ f; i ]) (group_rvs [ f; i ]);
  Alcotest.(check (list int)) "overloads younger than their fallback" (rvs [ f; i; any ]) (group_rvs [ f; i; any ])

let t_active_drops_covered () =
  let i = srule (Sort TInt, Sort TInt) and f = srule (Sort TFloat, Sort TFloat)
  and any = srule (Sort TNil, Sort TNil) in
  Alcotest.(check (list int)) "a covering younger rule is alone" [ any.rv ] (group_rvs [ any; i ]);
  Alcotest.(check (list int)) "it drops every covered one" [ any.rv ] (group_rvs [ any; f; i ]);
  let nil_int = srule (Sort TNil, Sort TInt) and int_nil = srule (Sort TInt, Sort TNil) in
  Alcotest.(check (list int)) "neither of (nil, int), (int, nil) covers the other" (rvs [ nil_int; int_nil ])
    (group_rvs [ nil_int; int_nil ])

let t_active_prec_difference_drops () =
  let i = srule ~prec:60 (Sort TInt, Sort TInt) and f = srule ~prec:61 (Sort TFloat, Sort TFloat) in
  Alcotest.(check (list int)) "differing prec: the younger alone" (rvs [ f ]) (group_rvs [ f; i ]);
  let fr = srule ~right:true (Sort TFloat, Sort TFloat) and il = srule (Sort TInt, Sort TInt) in
  Alcotest.(check (list int)) "differing associativity: the younger alone" (rvs [ fr ]) (group_rvs [ fr; il ])

let installed rules = List.fold_left Grammar.install Grammar.empty rules

let t_install_keeps_sort_differing () =
  let any = srule (Sort TNil, Sort TNil) and i = srule (Sort TInt, Sort TInt)
  and f = srule (Sort TFloat, Sort TFloat) in
  let g = installed [ any; i; f ] in
  Alcotest.(check (list int)) "fallback first, overloads after: all three active, youngest first"
    (rvs [ f; i; any ]) (rvs (Grammar.find_led g "+"));
  let g = Grammar.install g (srule (Sort TNil, Sort TNil)) in
  Alcotest.(check int) "a younger fallback shadows the lot" 1 (List.length (Grammar.find_led g "+"))

(* withdrawing the rule that shadowed them brings every shadowed one back, not one per shape *)
let t_remove_revives_covered () =
  let i = srule (Sort TInt, Sort TInt) and f = srule (Sort TFloat, Sort TFloat)
  and any = srule (Sort TNil, Sort TNil) in
  let g = installed [ i; f; any ] in
  Alcotest.(check (list int)) "the covering rule is alone" [ any.rv ] (rvs (Grammar.find_led g "+"));
  match Grammar.remove g (List.hd (Grammar.find_led g "+")) with
  | Some g' ->
      Alcotest.(check (list int)) "both overloads are active again" (rvs [ f; i ]) (rvs (Grammar.find_led g' "+"))
  | None -> Alcotest.fail "expected the rule to be removed"

(* [active_after_add]'s shortcut agrees with the full walk after every install *)
let t_active_after_add_agrees () =
  let any () = srule (Sort TNil, Sort TNil) and i () = srule (Sort TInt, Sort TInt)
  and f () = srule (Sort TFloat, Sort TFloat) in
  let check name rules expected_last =
    let _, last =
      List.fold_left
        (fun (all, act) r ->
          let full = r :: all in
          let got = Grammar.active_after_add r act full in
          Alcotest.(check (list int)) (name ^ ": the shortcut equals the walk") (rvs (Grammar.active full)) (rvs got);
          (full, got))
        ([], []) rules
    in
    Alcotest.(check (list int)) (name ^ ": the final group") (rvs (expected_last rules)) (rvs last)
  in
  check "fallback, int, float" [ any (); i (); f () ] (function [ a; b; c ] -> [ c; b; a ] | _ -> []);
  check "int, float, covering fallback" [ i (); f (); any () ] (function [ _; _; c ] -> [ c ] | _ -> []);
  check "int, then a redefinition" [ i (); i () ] (function [ _; b ] -> [ b ] | _ -> []);
  check "different prec" [ srule ~prec:60 (Sort TInt, Sort TInt); srule ~prec:61 (Sort TFloat, Sort TFloat) ]
    (function [ _; b ] -> [ b ] | _ -> []);
  check "two by position" [ srule (Sort TInt, Sort TNil); srule (Sort TNil, Sort TInt) ]
    (function [ a; b ] -> [ b; a ] | _ -> [])


let suite =
  [ Alcotest.test_case "same_shape" `Quick t_same_shape
  ; Alcotest.test_case "active: youngest per shape" `Quick t_active
  ; Alcotest.test_case "install keeps rv" `Quick t_install_keeps_rv
  ; Alcotest.test_case "shadow and join in the grammar" `Quick t_shadow_and_join_in_grammar
  ; Alcotest.test_case "getter and setter join" `Quick t_group_getter_setter_joins
  ; Alcotest.test_case "a redefinition shadows" `Quick t_group_redefinition_shadows
  ; Alcotest.test_case "build_rule returns a stamped rule, installs nothing" `Quick t_build_rule_returns_stamped
  ; Alcotest.test_case "conflict, younger wins: two slot-led rests" `Quick t_conflict_two_slot_rests
  ; Alcotest.test_case "conflict, younger wins: _opt/_rep at divergence" `Quick t_conflict_opt_at_divergence
  ; Alcotest.test_case "conflict, younger wins: shared slot precedence" `Quick t_conflict_shared_slot_prec
  ; Alcotest.test_case "a divergence anchors the shared slot before it" `Quick t_divergence_anchors_shared_slot
  ; Alcotest.test_case "conflict, younger wins: one terminal, two elements" `Quick
      t_conflict_same_terminal_two_elements
  ; Alcotest.test_case "legal divergences" `Quick t_conflict_legal_divergences
  ; Alcotest.test_case "a conflict-shadowed rule stays in the history" `Quick
      t_conflict_older_returns_when_younger_gone
  ; Alcotest.test_case "lockstep: distinct terminals" `Quick t_lockstep_distinct_terminals
  ; Alcotest.test_case "lockstep: pattern end vs terminal" `Quick t_lockstep_end_vs_terminal
  ; Alcotest.test_case "lockstep: slot-led rest" `Quick t_lockstep_slot_led_rest
  ; Alcotest.test_case "lockstep: no branch matches" `Quick t_lockstep_no_branch
  ; Alcotest.test_case "lockstep: shared slot prefix" `Quick t_lockstep_shared_slot
  ; Alcotest.test_case "lockstep: chosen rule's types" `Quick t_lockstep_chosen_types
  ; Alcotest.test_case "lockstep: precedence veto" `Quick t_lockstep_precedence_veto
  ; Alcotest.test_case "remove: shadowed rule revealed" `Quick t_remove_reveals_shadowed
  ; Alcotest.test_case "remove: conflict-shadowed rule revealed" `Quick t_remove_reveals_conflict_shadowed
  ; Alcotest.test_case "remove: overload alternative only" `Quick t_remove_overload_alternative
  ; Alcotest.test_case "remove: not installed" `Quick t_remove_not_installed
  ; Alcotest.test_case "_rule yields a rule value" `Quick t_rule_yields_rule
  ; Alcotest.test_case "_deactivate removes" `Quick t_deactivate_removes
  ; Alcotest.test_case "_deactivate reveals a shadowed rule" `Quick t_deactivate_reveals_shadowed
  ; Alcotest.test_case "_deactivate twice / non-rule raises" `Quick t_deactivate_twice_and_non_rule
  ; Alcotest.test_case "_deactivate: cap keeps the rule" `Quick t_deactivate_cap_keeps_rule
  ; Alcotest.test_case "covers: nil/raw, same tag, TSeq TNil" `Quick t_covers
  ; Alcotest.test_case "shadows: cover at every position, prec/right, shape" `Quick t_shadows
  ; Alcotest.test_case "active: a sort-differing pair stays" `Quick t_active_keeps_sort_differing
  ; Alcotest.test_case "active: a covered rule is dropped" `Quick t_active_drops_covered
  ; Alcotest.test_case "active: a prec or associativity difference drops" `Quick t_active_prec_difference_drops
  ; Alcotest.test_case "install keeps a sort-differing group" `Quick t_install_keeps_sort_differing
  ; Alcotest.test_case "remove: every covered rule is revived" `Quick t_remove_revives_covered
  ; Alcotest.test_case "active_after_add agrees with active" `Quick t_active_after_add_agrees
  ]
