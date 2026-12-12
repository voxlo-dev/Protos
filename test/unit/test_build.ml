(* Suite "build". *)

open Protos
open Types
open Helpers

let t_build_store () =
  fresh ();
  ignore (eb "_store X 5");
  Alcotest.(check string) "store binds a value" "int:5" (val_str (find "X"))

let t_build_macro () =
  fresh ();
  ignore (eb "_store ADD_M _macro _add ACC OP _end");
  match find "ADD_M" with
  | Macro m ->
      Alcotest.(check (list string)) "raw body tokens"
        [ "_add"; "ACC"; "OP" ] (List.map tok_str (Array.to_list m.toks));
      Alcotest.(check bool) "body parse deferred" true (Hashtbl.length m.cache = 0);
      Alcotest.(check bool) "no site, not scoped" true (m.site = None && m.scope = Unscoped)
  | _ -> Alcotest.fail "ADD_M should be a macro"

let t_body_id_increments () =
  fresh ();
  ignore (eb "_store A _macro _end");
  ignore (eb "_store B _macro _end");
  let idof k = match find k with Macro m -> m.id | _ -> -1 in
  Alcotest.(check bool) "each _macro gets a fresh, increasing id" true (idof "B" = idof "A" + 1)

let t_nt_snapshot_and_install () =
  fresh ();
  ignore (eb "_store ADD_M _macro _add ACC 1 _end");
  let before = !Grammar.current in
  ignore (eb "_activate _rule 60 _pattern _bind ACC _word + _bind OP _end ADD_M");
  let after = !Grammar.current in
  Alcotest.(check bool) "install takes a fresh version" true (after.v > before.v);
  Alcotest.(check int) "led rule for + installed" 1 (List.length (Grammar.find_led after "+"));
  match Grammar.find_led after "+" with
  | { pattern = PSlot s :: _; _ } :: _ ->
      Alcotest.(check bool) "ACC slot snapshotted as TNil" true (s.sort = Sort TNil)
  | _ -> Alcotest.fail "expected a led rule with a leading slot"

let t_capture_grammar () =
  fresh ();
  let v0 = !Grammar.current.v in
  ignore (eb "_store M1 _macro _add ACC OP _end");
  ignore (eb "_activate _rule 60 _pattern _bind ACC _word + _bind OP _end M1");
  ignore (eb "_store M2 _macro _add ACC OP _end");
  let capv k = match find k with Macro m -> m.cap.v | _ -> -99 in
  Alcotest.(check int) "M1 captured the pre-rule grammar (the prelude's)" v0 (capv "M1");
  Alcotest.(check int) "M2 captured the post-rule grammar" !Grammar.current.v (capv "M2")

(* build_pattern parses an `_opt [ … ]` sub-pattern into a POpt pelem. *)

let install_opt_rule () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_activate _rule 10 _pattern _word mark _bind A _opt _word plus _bind B _end _end NOOP_M")

let t_opt_build () =
  install_opt_rule ();
  match Grammar.find_nud !Grammar.current "mark" with
  | { pattern; _ } :: _ ->
      Alcotest.(check bool) "pattern carries a POpt" true
        (List.exists (function POpt _ -> true | _ -> false) pattern)
  | [] -> Alcotest.fail "mark rule not installed"

(* ADR 0066: `_opt` is no longer required to be terminal-led — its gate is now `follow_of`
   (spec_follow-gate.md), so a slot-led sub builds as long as its own FOLLOW is decidable. *)

let t_opt_gating () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* slot-led, FOLLOW = end-of-unit (outer = None) — decidable, builds *)
  ignore (eb "_activate _rule 10 _pattern _word mark _bind A _opt _bind B _end _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* slot-led, FOLLOW = a trailing terminal — decidable, builds *)
  ignore (eb "_activate _rule 10 _pattern _word mark _bind A _opt _bind B _end _word ! _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* a bare slot directly follows the _opt in the enclosing pattern — undecidable FOLLOW *)
  expect_build (fun () ->
      eb "_activate _rule 10 _pattern _word mark _opt _bind A _end _bind B _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* two adjacent _opt's — the first one's FOLLOW is the second _opt itself, undecidable *)
  expect_build (fun () ->
      eb "_activate _rule 10 _pattern _word mark _opt _bind A _end _opt _bind B _end _end NOOP_M")

(* build_pattern parses a `_rep _collect _bind … _end` into a PRep with a collect slot. *)

let t_rep_build () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _end _word ] _end NOOP_M");
  match Grammar.find_nud !Grammar.current "[" with
  | { pattern; _ } :: _ -> (
      match List.find_opt (function PRep _ -> true | _ -> false) pattern with
      | Some (PRep [ PSlot s ]) -> Alcotest.(check bool) "PRep holds a collect slot" true s.collect
      | _ -> Alcotest.fail "expected a PRep with one collect slot")
  | [] -> Alcotest.fail "[ rule not installed"

let t_rep_gating () =
  let setup () = fresh (); ignore (eb "_store NOOP_M _macro _end") in
  (* _collect outside _rep is legal since P2 (spec_follow-gate.md delta 5) — scalar-position *)
  setup ();
  ignore (eb "_activate _rule 90 _pattern _word x _collect _bind E _end NOOP_M");
  (* plain _bind inside _rep *)
  setup ();
  expect_build (fun () -> eb "_activate _rule 90 _pattern _word [ _rep _bind E _end _word ] _end NOOP_M");
  (* a _rep may now end a pattern (spec_follow-gate.md): its stop is end-of-unit *)
  setup ();
  ignore (eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _end _end NOOP_M");
  (* two adjacent slot-led _rep's — no gate exists between them, stays a BuildError *)
  setup ();
  expect_build (fun () ->
      eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _end _rep _collect _bind F _end _word ] _end NOOP_M");
  (* an _opt with a terminal-only body IS allowed inside _rep (optional separator, e.g. comma) *)
  setup ();
  ignore (eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _opt _word , _end _end _word ] _end NOOP_M");
  (* an _opt with collect slots is admitted inside _rep: each iteration appends what was present *)
  setup ();
  ignore (eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _opt _word , _collect _bind E _end _end _word ] _end NOOP_M")

(* P2 (spec_follow-gate.md delta 6): a `dst` bound by both a collect slot and a scalar slot in the
   same pattern is undecidable at the binder and rejected at build time (check_dst_sorts). Two
   collect slots, or two scalar slots, sharing a `dst` are both left alone. *)

let t_collect_scalar_dst_mix_is_build_error () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  expect_build (fun () ->
      eb "_activate _rule 90 _pattern _word tag _collect _bind X _word mid _bind X _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* order reversed: scalar first, collect second — still rejected *)
  expect_build (fun () ->
      eb "_activate _rule 90 _pattern _word tag _bind X _word mid _collect _bind X _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* two collect slots on one dst: fine, that is the feature (concatenation, tested at eval level) *)
  ignore (eb "_activate _rule 90 _pattern _word tag _collect _bind X _word mid _collect _bind X _end NOOP_M")

(* `_binddefer` always yields TMacro (deferred), regardless of anything the key currently holds. *)

let t_ntdefer_build () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_activate _rule 30 _pattern _word lazily _binddefer D _end NOOP_M");
  match Grammar.find_nud !Grammar.current "lazily" with
  | { pattern = [ PTerm _; PSlot s ]; _ } :: _ ->
      Alcotest.(check bool) "slot is deferred" true (s.mode = Defer);
      Alcotest.(check bool) "deferred slot is macro-typed" true (s.sort = Sort TMacro)
  | _ -> Alcotest.fail "lazily rule not installed with a deferred slot"

let t_ntdefer_gating () =
  let setup () = fresh (); ignore (eb "_store NOOP_M _macro _end") in
  (* a led rule's lead slot is parsed before the rule is known — its extent is unrecoverable *)
  setup ();
  expect_build (fun () -> eb "_activate _rule 30 _pattern _binddefer D _word zz _end NOOP_M");
  (* deferring inside _rep would break walk_rep's flat one-value-per-iteration contract *)
  setup ();
  expect_build (fun () -> eb "_activate _rule 30 _pattern _word qq _rep _binddefer D _end _word ww _end NOOP_M")

(* ADR 0065, 0176: the prelude installs the words that fix a slot's mode and `_bind`'s sort
   (`_bind`, `_bindtype`, `_binddefer`, `_bindbody`, `_bindin`, `_bindraw`) over `__SLOT__`; every
   other sort is `_bindtype <id>`, which [bind_kw_of] names back with the tag's id. *)

let t_bindkw_table () =
  let g = prelude_grammar () in
  let nud w = Grammar.find_nud g w <> [] in
  List.iter
    (fun w -> Alcotest.(check bool) (w ^ " is no bind keyword") false (nud w))
    [ "_bindplace"; "_bindmacro"; "_bindchar"; "_bindkey" ];
  List.iter
    (fun w -> Alcotest.(check bool) (w ^ " is a prelude rule") true (nud w))
    [ "_bind"; "_bindtype"; "_binddefer"; "_bindbody"; "_bindin"; "_bindraw" ]

let t_bindkw_names_back () =
  let name t = Build.bind_kw_of (Sort t, Plain) in
  Alcotest.(check string) "nil is _bind" "_bind" (name TNil);
  Alcotest.(check string) "raw is _bindraw" "_bindraw" (Build.bind_kw_of (Raw, Plain));
  Alcotest.(check string) "defer" "_binddefer" (Build.bind_kw_of (Sort TMacro, Defer));
  Alcotest.(check string) "body" "_bindbody" (Build.bind_kw_of (Sort TMacro, Body None));
  List.iter
    (fun (id, t) -> Alcotest.(check string) (Printf.sprintf "type id %d" id) (Printf.sprintf "_bindtype %d" id) (name t))
    [ (1, TPlace); (2, TMacro); (3, TPattern); (4, TNT); (5, TInt); (6, TFloat); (7, TChar); (8, TRule) ]

let t_bindkw_standalone_values () =
  fresh ();
  let typ_of s =
    ignore (eb s);
    match find "X" with NT s -> (s.sort, s.mode) | v -> Alcotest.failf "not an NT: %s" (val_str v)
  in
  Alcotest.(check bool) "_bind -> TNil, strict" true (typ_of "_store X _bind K" = (Sort TNil, Plain));
  Alcotest.(check bool) "_bindtype 1 -> TPlace, strict" true (typ_of "_store X _bindtype 1 K" = (Sort TPlace, Plain));
  Alcotest.(check bool) "_bindtype 2 -> TMacro, strict" true (typ_of "_store X _bindtype 2 K" = (Sort TMacro, Plain));
  Alcotest.(check bool) "_bindtype 7 -> TChar, strict" true (typ_of "_store X _bindtype 7 K" = (Sort TChar, Plain));
  Alcotest.(check bool) "_bindtype 5 -> TInt, strict" true (typ_of "_store X _bindtype 5 K" = (Sort TInt, Plain));
  Alcotest.(check bool) "_bindtype 6 -> TFloat, strict" true (typ_of "_store X _bindtype 6 K" = (Sort TFloat, Plain));
  Alcotest.(check bool) "_bindtype 23 -> string, strict" true (typ_of "_store X _bindtype 23 K" = (Sort (TSeq TChar), Plain));
  Alcotest.(check bool) "_bindtype 0 is _bind" true (typ_of "_store X _bindtype 0 K" = (Sort TNil, Plain));
  Alcotest.(check bool) "_bindtype takes a _get name" true
    (ignore (eb "_store N _word K2"); ignore (eb "_store X _bindtype 5 _get N");
     match find "X" with NT s -> s.dst = "K2" && s.sort = Sort TInt | _ -> false);
  Alcotest.(check bool) "_bindtype takes a key holding the id" true
    (ignore (eb "_store TID 6"); typ_of "_store X _bindtype TID K" = (Sort TFloat, Plain));
  Alcotest.(check bool) "_binddefer -> TMacro, deferred" true (typ_of "_store X _binddefer K" = (Sort TMacro, Defer))

(* ADR 0164: `_collect` is an op on a slot value — one sequence level per `_collect`, through a
   `_get` name and around `_bindin` alike; a body slot collects once, its elements raw. *)
let t_collect_is_an_op () =
  fresh ();
  boot ();
  let slot_of s = ignore (eb ("_store X " ^ s)); match find "X" with NT s -> s | v -> Alcotest.failf "not an NT: %s" (val_str v) in
  let s = slot_of "_collect _bind K" in
  Alcotest.(check bool) "one level: collect, element sort as the keyword's" true (s.collect && s.sort = Sort TNil);
  let s = slot_of "_collect _collect _bindtype 7 K" in
  Alcotest.(check bool) "two levels: one sequence around the element sort" true (s.collect && s.sort = Sort (TSeq TChar));
  ignore (eb "_store N _word K");
  let s = slot_of "_collect _bind _get N" in
  Alcotest.(check bool) "a _get name collects the same" true (s.collect && s.dst = "K");
  ignore (eb "_store G _rule 1 _pattern _word g _end _macro _end");
  let s = slot_of "_collect _bindin G K" in
  Alcotest.(check bool) "around _bindin: collect, raw, read under G" true
    (s.collect && s.sort = Raw && (match s.mode with Body (Some _) -> true | Body None | Plain | Defer -> false));
  expect_run_msg "collects once" (fun () -> eb "_store X _collect _collect _bindbody K");
  expect_run_msg "_collect expects a slot, got a" (fun () -> eb "_store X _collect 5")

(* ADR 0065's whole point: the sort lives on the keyword in the rule, not on the key — so the
   same key spells a different sort in two different rules with no registry to conflict. *)

let t_same_key_different_sorts_in_different_rules () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_activate _rule 90 _pattern _word askey _bindtype 1 K _end NOOP_M");
  ignore (eb "_activate _rule 90 _pattern _word asmacro _bindtype 2 K _end NOOP_M");
  let typ_at head =
    match Grammar.find_nud !Grammar.current head with
    | { pattern = [ PTerm _; PSlot s ]; _ } :: _ -> s.sort
    | _ -> Alcotest.failf "%s rule not installed with a trailing slot" head
  in
  Alcotest.(check bool) "askey binds K as TPlace" true (typ_at "askey" = Sort TPlace);
  Alcotest.(check bool) "asmacro binds the same key K as TMacro" true (typ_at "asmacro" = Sort TMacro)

(* Progress needs one consumed token per iteration: a terminal guarantees it as well as a slot, so
   a terminal-only _rep body installs; an empty body is the BuildError. *)

let t_rep_without_collect_slot () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_activate _rule 90 _pattern _word [ _rep _word , _end _word ] _end NOOP_M");
  expect_build (fun () -> eb "_activate _rule 90 _pattern _word [ _rep _end _word ] _end NOOP_M")

(* --- _alt (T-044) ------------------------------------------------------------- *)

let alt_rule body = "_activate _rule 90 _pattern _word k " ^ body ^ " _end NOOP_M"

let alt_setup () = fresh (); ignore (eb "_store NOOP_M _macro _end")

let t_alt_builds () =
  alt_setup ();
  ignore (eb (alt_rule "_alt _word a _pattern _word b _bind X _end _pattern _end _end"));
  match Grammar.find_nud !Grammar.current "k" with
  | { pattern = [ PTerm "k"; PAlt [ [ PTerm "a" ]; [ PTerm "b"; PSlot _ ]; [] ] ]; _ } :: _ -> ()
  | _ -> Alcotest.fail "expected k followed by a three-branch PAlt (terminal, terminal+slot, empty)"

let t_alt_needs_two_branches () =
  alt_setup ();
  expect_build (fun () -> eb "_alt _word a _end")

let t_alt_flattens_a_lone_alt () =
  alt_setup ();
  match eb "_alt _alt _word a _word b _end _word c _end" with
  | Pat { els = [ EAlt [ [ EStr "a" ]; [ EStr "b" ]; [ EStr "c" ] ] ]; _ } -> ()
  | _ -> Alcotest.fail "expected one flat three-branch PAlt"

let t_alt_rejections () =
  let bad body = alt_setup (); expect_build (fun () -> eb (alt_rule body)) in
  bad "_alt _pattern _word a _bind X _end _pattern _word a _bind Y _end _end";
  bad "_alt _bind X _bind Y _end";
  bad "_alt _pattern _end _pattern _end _end";
  bad "_alt _word a _pattern _opt _word b _end _word c _end _end";
  bad "_alt _word a _pattern _rep _word b _end _word c _end _end";
  bad "_alt _word a _pattern _alt _word b _word c _end _word d _end _end"

let t_alt_body_slot () =
  alt_setup ();
  expect_build (fun () ->
      eb (alt_rule "_alt _pattern _word a _bindbody B _word z _end _word b _end"))

let t_alt_follow_checks () =
  alt_setup ();
  ignore (eb (alt_rule "_opt _bind O _end _alt _word a _word b _end"));
  alt_setup ();
  (* the _opt's FOLLOW is the _alt's slot-led branch: undecidable *)
  expect_build (fun () -> eb (alt_rule "_opt _bind O _end _alt _word a _bind S _end"));
  alt_setup ();
  (* the _opt sits at a branch's end, behind it a slot: undecidable *)
  expect_build (fun () ->
      eb (alt_rule "_alt _pattern _word a _opt _bind O _end _bind S _end _word b _end"))

let t_rep_admits_alt_and_collect_opt () =
  alt_setup ();
  ignore
    (eb "_activate _rule 90 _pattern _word [ _rep _word , _alt _pattern _word a _collect _bind E _end \
         _pattern _word b _collect _bind F _end _end _end _word ] _end NOOP_M");
  alt_setup ();
  ignore
    (eb "_activate _rule 90 _pattern _word [ _rep _word , _alt _pattern _word a _collect _bind E _end \
         _pattern _word b _collect _bind F _end _end _end _end NOOP_M");
  (* a nested _rep in an _alt branch inside a _rep is admitted (T-044, nested _rep) *)
  alt_setup ();
  ignore
    (eb "_activate _rule 90 _pattern _word [ _rep _word , _alt _pattern _word a _rep _collect _bind E _end _end \
         _word b _end _end _word ] _end NOOP_M")

(* --- nested _rep (T-044) ---------------------------------------------------- *)

let t_nested_rep_admitted () =
  alt_setup ();
  ignore (eb "_activate _rule 90 _pattern _word [ _rep _word , _rep _collect _bind E _end _end _word ] _end NOOP_M");
  (match Grammar.find_nud !Grammar.current "[" with
   | { pattern = [ PTerm "["; PRep [ PTerm ","; PRep [ PSlot s ] ]; PTerm "]" ]; _ } :: _ ->
       Alcotest.(check bool) "the inner _rep holds a collect slot" true s.collect
   | _ -> Alcotest.fail "expected a PRep holding a PRep");
  (* the ebnf group shape: a slot-led _rep, then a terminal-led one holding a nested _rep *)
  alt_setup ();
  ignore
    (eb "_activate _rule 90 _pattern _word ( _rep _collect _bindraw A _end _rep _word | _rep _collect _bindraw B \
         _end _end _word ) _end NOOP_M");
  (* inside an _opt in a _rep body *)
  alt_setup ();
  ignore
    (eb "_activate _rule 90 _pattern _word [ _rep _word , _opt _word ; _rep _collect _bind E _end _end _end \
         _word ] _end NOOP_M")

let t_nested_rep_plain_slot_is_still_rejected () =
  alt_setup ();
  expect_build (fun () ->
      eb "_activate _rule 90 _pattern _word [ _rep _word , _rep _bind E _end _end _word ] _end NOOP_M")

let t_rep_behind_rep () =
  alt_setup ();
  ignore
    (eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _end _rep _word | _collect _bind F _end \
         _word ] _end NOOP_M");
  alt_setup ();
  ignore
    (eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _end _rep _alt _word | _word ; _end \
         _collect _bind F _end _word ] _end NOOP_M");
  (* the second _rep slot-led: still no gate *)
  alt_setup ();
  expect_build (fun () ->
      eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _end _rep _collect _bind F _end _word ] _end NOOP_M");
  (* led by an _alt with a slot-led branch: gated like a slot-led body *)
  alt_setup ();
  expect_build (fun () ->
      eb "_activate _rule 90 _pattern _word [ _rep _collect _bind E _end _rep _alt _word | _collect _bind F _end \
          _end _word ] _end NOOP_M")

(* ADR 0065's `_type` deletion: no meta head reads that word anymore, so a program using it fails
   like any other undefined name. Since T-026 there is no meta cursor left to raise a BuildError
   over it either — `_type` parses as a bare key atom (no installed nud), so the old declaration
   shape is simply too many trailing tokens: a ParseError, same as any other unrecognised head. *)

let t_type_no_longer_a_meta_head () =
  fresh ();
  let msg =
    (* the old declaration syntax verbatim — that is the shape every pre-ADR-0065 program holds *)
    try ignore (eb "_type CMT string"); "no error was raised"
    with ParseError (m, _) -> m
  in
  Alcotest.(check bool) ("rejects the old declaration: " ^ msg) true
    (not (contains_sub msg "no error was raised"))

(* T-007 (P2, ADR 0077): a pattern element is an expression now, so a bare STRING VALUE can serve
   as the head terminal — not just `_word <token>`. `pel_of_value` turns any string-valued
   element into a [PTerm] of its text, so a string rule's result works exactly the same way
   `_word` always did. This is what `_pattern " foo " _end` needs to install a rule headed
   "foo": the string rule's macro must actually YIELD the bound text (`{ STR }`, ADR 0073's "a
   macro returns its last unit's value") — an empty macro body would bind STR as a side effect but
   return Nil, and the pattern element would see that Nil, not the string. *)

let t_pattern_string_element_is_terminal () =
  fresh ();
  Eval.run_toplevel
    (Eval.tokenize_live
       (String.concat "\n"
          [ "_store STR_M _macro STR _end"
          ; "_activate _lexrule _pattern _word \" _cap STR _till _word \" _word \" _end STR_M"
          ; "_store FOO_M _macro _store OK 1 _end"
          ; "_activate _rule 90 _pattern \"foo\" _end FOO_M"
          ; "" ]));
  (match Grammar.find_nud !Grammar.current "foo" with
   | { pattern = [ PTerm "foo" ]; _ } :: _ -> ()
   | _ -> Alcotest.fail "expected a nud rule headed foo with a one-element PTerm pattern");
  ignore (eb "foo");
  Alcotest.(check string) "the installed rule actually fires when invoked" "int:1"
    (val_str (find "OK"))

(* A pattern element that evaluates to a [Pat] SPLICES (P2): a named pattern
   fragment's own pelems fold straight into the enclosing pattern, so fragments compose. *)

let t_pattern_element_splices_named_pattern () =
  fresh ();
  ignore (eb "_store FRAG _pattern _word x _end");
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_activate _rule 90 _pattern _word pre FRAG _word post _end NOOP_M");
  match Grammar.find_nud !Grammar.current "pre" with
  | { pattern; _ } :: _ ->
      Alcotest.(check (list string)) "FRAG's one PTerm splices in between the two literal _word's"
        [ "pre"; "x"; "post" ]
        (List.map (function PTerm t -> t | _ -> "?") pattern)
  | [] -> Alcotest.fail "pre rule not installed"

(* P4 (spec_follow-gate.md, T-022): `_rule <prec>` may take a bare element in place of
   `_pattern … _end` — the wrapper carries no information when the whole pattern is one element.
   It installs exactly like the same element written inside `_pattern … _end`. *)

let t_bare_element_rule_installs () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_activate _rule 95 _cap X _word foo NOOP_M");
  ignore (eb "_activate _rule 95 _pattern _cap X _word bar _end NOOP_M");
  let single h =
    match Grammar.find_nud !Grammar.current h with
    | { pattern = [ PCap ("X", [ PTerm t ]) ]; _ } :: _ -> String.equal t h
    | _ -> false
  in
  Alcotest.(check bool) "bare and wrapped element install the same one-element pattern" true
    (single "foo" && single "bar")

(* A bare `_rep`/`_opt` has no head terminal — rules are keyed by head, so it is a BuildError whose
   message states that law, not the generic "need a leading terminal" catch-all. *)

let t_bare_rep_rule_names_missing_head () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  let msg =
    try ignore (eb "_activate _rule 1 _rep _collect _binddefer LINE _end   NOOP_M"); "no error was raised"
    with BuildError m -> m
  in
  Alcotest.(check bool) ("states the head-terminal law: " ^ msg) true
    (contains_sub msg "needs a head terminal" && not (contains_sub msg "T-023"))

let t_bare_opt_rule_names_missing_head () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  let msg =
    try ignore (eb "_activate _rule 1 _opt _bind A _end   NOOP_M"); "no error was raised"
    with BuildError m -> m
  in
  Alcotest.(check bool) ("states the head-terminal law: " ^ msg) true
    (contains_sub msg "needs a head terminal" && not (contains_sub msg "T-023"))

(* ADR 0056: `_word` in VALUE position is a string, not a [Term] of its own. The pattern element
   is unaffected — it is read by the meta cursor, which never runs the grammar. *)

let t_terminal_is_a_string () =
  fresh ();
  ignore (eb "_store T _word moin");
  match find "T" with
  | VSeq (TChar, s) ->
      Alcotest.(check string) "a terminal carries its own name" "moin" (Types.string_of_seq s)
  | v -> Alcotest.failf "_word should build a string, got %s" (val_str v)

(* --- EOL as a writable terminal (ADR 0081), one expression per unit (ADR 0151) --- *)

(* The dict default is the only thing `EOL` is: an ordinary string. The pattern path needs no
   code for it — an element is a value position, so a bare key derefs, and a string element has
   always become a [PTerm]. *)

let t_eol_is_a_dict_default () =
  Eval.reset ();
  boot ();
  Alcotest.(check string) "EOL holds the newline" "\n"
    (match Hashtbl.find Build.mem "EOL" with
     | VSeq (TChar, s) -> string_of_seq s
     | _ -> "not a string");
  (* and it is writable in a pattern before any rule exists — no string rule needed to spell it *)
  ignore (eb "_store P _pattern _word ! EOL _end");
  match find "P" with
  | Pat { els = [ EStr "!"; EStr nl ] } ->
      Alcotest.(check string) "the second element is the newline terminal" "\n" nl
  | v -> Alcotest.fail ("expected a two-terminal pattern, got " ^ val_str v)

(* No source chunk can ever spell this terminal: [Lex.tokenize] splits on whitespace, so the
   newline is only reachable as a [TNL]. That is what makes the head collision-free by
   construction rather than by convention (ADR 0081). *)

let t_eol_terminal_matches_only_a_newline () =
  fresh ();
  boot ();
  ignore (eb "_store M _macro _end");
  ignore (eb "_activate _rule 0 _pattern _word done EOL _end M");
  (* the rule fires on a real line break *)
  ignore (Parse.parse_expr !Grammar.current (Lex.tokenize "done\n"));
  (* and cannot be reached by writing the word — `\n` is not a possible chunk, so the closest a
     program can come is a different terminal, which simply does not match *)
  expect_parse (fun () -> Parse.parse_expr !Grammar.current (Lex.tokenize "done n"))

(* One expression per unit (ADR 0151): a leftover token is a trailing-token error, whether it
   heads a rule or not, and a nud followed by a led head folds into it. *)

let t_one_expression_per_unit () =
  fresh ();
  boot ();
  ignore (eb "_store M _macro _end");
  ignore (eb "_store ADD_M _macro _add ACC 1 _end");
  ignore (eb "_store TEN_M _macro 10 _end");
  ignore (eb "_activate _rule 95 _pattern _word # _end M");
  ignore (eb "_activate _rule 40 _pattern _word shout _bind X _end M");
  ignore (eb "_activate _rule 60 _pattern _bind ACC _word + _end ADD_M");
  ignore (eb "_activate _rule 3 _pattern _word @ _end TEN_M");
  expect_parse (fun () -> Parse.parse_unit !Grammar.current (Lex.tokenize "shout 1 #") 0);
  expect_parse (fun () -> Parse.parse_unit !Grammar.current (Lex.tokenize "shout 1 shout 2") 0);
  Alcotest.(check string) "a nud is an operand" "int:11" (val_str (eb "@ +"))

(* --- `_bindbody` (ADR 0085) ------------------------------------------------ *)

(* The keyword table, and the guards. A body slot's extent is the terminal that follows it, so
   that terminal must exist — and `_opt`/`_rep` cannot supply a fixed one. *)

let t_bindbody_slot_and_guards () =
  fresh ();
  boot ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_store X _bindbody K");
  (match find "X" with
   | NT s -> Alcotest.(check bool) "_bindbody -> TMacro, body-read" true (s.sort = Sort TMacro && s.mode = Body None)
   | v -> Alcotest.failf "not an NT: %s" (val_str v));
  (* no terminal after it: nothing would end the body *)
  expect_build (fun () -> eb "_activate _rule 30 _pattern _word blk _bindbody B _end NOOP_M");
  (* inside _opt/_rep the FOLLOW is not fixed *)
  expect_build (fun () ->
      eb "_activate _rule 30 _pattern _word blk _opt _bindbody B _word zz _end _end NOOP_M");
  (* a led rule's lead slot is already parsed before the rule is known *)
  expect_build (fun () -> eb "_activate _rule 30 _pattern _bindbody B _word zz _end NOOP_M");
  (* the well-formed shape installs *)
  ignore (eb "_activate _rule 90 _pattern _word blk _bindbody B _word endblk _end NOOP_M")

(* The payoff: inside a body a newline closes the unit, because nothing above it is open. The
   same source read through a `_binddefer` slot is ONE expression and fails. *)

let bodyrule_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_store SEQ_M _macro _store d _add ACC OP _end"
    ; "_activate _rule 61 _pattern _bind ACC _word * _bind OP _end SEQ_M"
    ; "_store RUN_M _macro _exec B _end"
    ; "_activate _rule 90 _pattern _word blk _bindbody B _word endblk _end RUN_M"
    ; ""
    ]

let t_bindbody_reads_units () =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (bodyrule_prelude ^ "blk\n_store a 1\n_store b 2\nendblk\n"));
  Alcotest.(check string) "the first unit ran" "int:1" (val_str (find "a"));
  Alcotest.(check string) "and so did the second" "int:2" (val_str (find "b"))

(* A body is a slot for FOLLOW purposes (spec_follow-gate.md P1b) — its stop terminal reaches a
   nested trailing `_opt` — but not for the newline, which is the whole point of [body_floor]. *)

let t_bindbody_is_body_level_not_open () =
  Eval.reset ();
  boot ();
  Eval.run_toplevel
    (Lex.tokenize (bodyrule_prelude ^ "blk\n_store c 3\n4 * 5\nendblk\n"));
  Alcotest.(check string) "a newline ends the unit inside the body" "int:3" (val_str (find "c"));
  Alcotest.(check string) "and a led rule still folds within one" "int:9" (val_str (find "d"))

(* ADR 0087: a nil unit leaves the result register alone, in a body exactly as at frame 0. Since
   P4 a value-less unit (a comment) can end a body, and it must not answer "what does this macro
   yield?" — the shape that silently emptied ProScript's own `and`/`or` branches. *)

let t_nil_unit_does_not_clobber_the_result () =
  fresh ();
  boot ();
  ignore (eb "_store M _macro\n_store a 7\n_exec NIL\n_end");
  Alcotest.(check string) "the last unit WITH a value wins" "int:7" (val_str (eb "_exec M"));
  (* and the register still starts empty: a body of nothing but nil yields nil *)
  ignore (eb "_store N _macro _exec NIL _end");
  Alcotest.(check string) "a body with no value at all is nil" "nil" (val_str (eb "_exec N"))

(* One expression per unit inside a body too, checked on activation (ADR 0110, 0151). *)

let t_bindbody_one_expression_per_unit () =
  fresh ();
  boot ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_activate _rule 95 _pattern _word # _end NOOP_M");
  ignore (eb "_store RUN_M _macro _exec B _end");
  ignore (eb "_activate _rule 90 _pattern _word blk _bindbody B _word endblk _end RUN_M");
  ignore (eb "blk\n_store e 1\n#\nendblk");
  Alcotest.(check string) "one unit per line runs" "int:1" (val_str (find "e"));
  (* a kernel error leaves an activation as a throw to ERROR; a driven stream prints it as its class *)
  let drive src = Eval.run_toplevel (Lex.tokenize src) in
  expect_parse (fun () -> drive "blk\n_store e 1 #\nendblk");
  expect_parse (fun () -> drive "blk\n_store e 1 _store f 2\nendblk")

(* --- build: lexical patterns (ADR 0129/0133) --------------------------------- *)

let t_check_lex_accepts () =
  Build.check_lex (lrun "ab");
  Build.check_lex [ LOpt [ lchars "a" ]; LSeq "b" ];
  Build.check_lex [ LAlt [ [ LSeq "a" ]; [ LSeq "b" ] ]; LCap ("X", [ lchars "c" ]) ];
  Build.check_lex [ LCap ("X", [ LOpt [ lchars "a" ] ]); LSeq "b" ]

let t_check_lex_rejects () =
  let bad name pat = expect_build_named name (fun () -> Build.check_lex pat) in
  bad "an empty class" [ LChars { cs = []; neg = false } ];
  bad "an empty negated class" [ LChars { cs = []; neg = true } ];
  bad "a _cap inside _rep" [ LRep [ LCap ("X", [ lchars "a" ]) ] ];
  bad "a _cap inside _rep behind an _opt" [ LRep [ LOpt [ LCap ("X", [ lchars "a" ]) ]; lchars "b" ] ];
  bad "a _rep body that can match empty" [ LRep [ LOpt [ lchars "a" ] ] ];
  bad "an empty _rep body" [ LRep [] ];
  bad "a pattern that can only match empty" [ LSeq "" ];
  bad "an optional empty sequence" [ LOpt [ LSeq "" ] ];
  bad "a lone empty capture" [ LCap ("X", []) ]

(* --- build: pelems_of / lexels_of (ADR 0136, T-063) ------------------------------------- *)

let sl ?(collect = false) ?(mode = Plain) ?(typ = TNil) dst : slot = { sort = Sort typ; dst; collect; mode }

let pat els = Pat { els }

let t_pelems_of_translates () =
  Alcotest.(check bool) "every neutral element becomes its parser counterpart" true
    (Build.pelems_of
       [ EStr "k"; ESlot (sl "S"); EOpt [ EStr "a"; ESlot (sl "T") ]; EStr "z";
         ERep [ EStr ","; ESlot (sl ~collect:true "L") ]; EStr "y";
         EAlt [ [ EStr "p" ]; [ EStr "q"; ESlot (sl "U") ] ]; EStr "x";
         ENotword [ "a"; "b" ]; ECap ("C", [ EStr "c" ]) ]
     = [ PTerm "k"; PSlot (sl "S"); POpt [ PTerm "a"; PSlot (sl "T") ]; PTerm "z";
         PRep [ PTerm ","; PSlot (sl ~collect:true "L") ]; PTerm "y";
         PAlt [ [ PTerm "p" ]; [ PTerm "q"; PSlot (sl "U") ] ]; PTerm "x";
         PNotword [ "a"; "b" ]; PCap ("C", [ PTerm "c" ]) ])

(* Every parser check that ran at `_pattern` now runs at translation. *)
let t_pelems_of_moved_checks () =
  let bad name els = expect_build_named name (fun () -> Build.pelems_of els) in
  bad "an _opt followed by a slot has no FOLLOW" [ EStr "m"; EOpt [ ESlot (sl "A") ]; ESlot (sl "B") ];
  bad "a slot-led _alt cannot be a FOLLOW"
    [ EStr "m"; EOpt [ ESlot (sl "A") ]; EAlt [ [ EStr "a" ]; [ ESlot (sl "S") ] ] ];
  bad "two adjacent slot-led _rep blocks"
    [ EStr "m"; ERep [ ESlot (sl ~collect:true "A") ]; ERep [ ESlot (sl ~collect:true "B") ]; EStr "e" ];
  bad "a collect and a scalar slot share a dst"
    [ EStr "m"; ESlot (sl ~collect:true "X"); EStr "n"; ESlot (sl "X") ];
  bad "a _bindbody slot needs a following terminal" [ EStr "m"; ESlot (sl ~typ:TMacro ~mode:(Body None) "B") ];
  bad "a _bindbody slot inside _opt"
    [ EStr "m"; EOpt [ ESlot (sl ~typ:TMacro ~mode:(Body None) "B"); EStr "z" ] ];
  bad "a plain slot inside _rep" [ EStr "m"; ERep [ ESlot (sl "E") ]; EStr "e" ];
  bad "a _rep body consuming nothing" [ EStr "m"; ERep []; EStr "e" ];
  bad "an _opt led by an _alt" [ EStr "m"; EOpt [ EAlt [ [ EStr "a" ]; [ EStr "b" ] ] ] ];
  bad "an _alt branch led by _opt" [ EStr "m"; EAlt [ [ EOpt [ EStr "a" ] ]; [ EStr "b" ] ] ];
  bad "two _alt branches share a lead" [ EStr "m"; EAlt [ [ EStr "a" ]; [ EStr "a"; EStr "b" ] ] ];
  bad "two slot-led _alt branches" [ EStr "m"; EAlt [ [ ESlot (sl "A") ]; [ ESlot (sl "B") ] ] ];
  bad "two empty _alt branches" [ EStr "m"; EAlt [ []; []; [ EStr "a" ] ] ];
  bad "a _rep body led by an _alt cannot have an empty branch"
    [ EStr "m"; ERep [ EAlt [ [ EStr "a"; ESlot (sl ~collect:true "L") ]; [] ] ] ]

let t_pelems_of_accepts () =
  ignore (Build.pelems_of [ EStr "m"; EOpt [ EStr "a"; ESlot (sl "A") ]; EStr "b"; ESlot (sl "B") ]);
  ignore (Build.pelems_of [ EStr "["; ERep [ ESlot (sl ~collect:true "E") ]; EStr "]" ])

let t_pelems_of_rejects_chars () =
  let bad name els = expect_build_named name (fun () -> Build.pelems_of els) in
  bad "_chars" [ EStr "k"; EChars { cs = [ 97 ]; neg = false } ];
  bad "_notchars" [ EStr "k"; EChars { cs = [ 97 ]; neg = true } ];
  bad "_chars inside _opt" [ EStr "k"; EOpt [ EChars { cs = [ 97 ]; neg = false } ] ];
  bad "_chars inside _cap" [ EStr "k"; ECap ("X", [ EChars { cs = [ 97 ]; neg = false } ]) ]

let t_pelems_of_notword_checks () =
  let ok els = ignore (Build.pelems_of els) in
  let bad name els = expect_build_named name (fun () -> Build.pelems_of els) in
  (* a gate led by _notword: FOLLOW must lie in W *)
  ok [ EStr "m"; EOpt [ ENotword [ "a"; "b" ]; ESlot (sl "S") ]; EStr "b" ];
  bad "_opt gate: FOLLOW outside W" [ EStr "m"; EOpt [ ENotword [ "a" ]; ESlot (sl "S") ]; EStr "b" ];
  ok [ EStr "m"; ERep [ ENotword [ "a"; "b" ]; ESlot (sl ~collect:true "L") ]; EStr "a" ];
  bad "_rep gate: FOLLOW outside W"
    [ EStr "m"; ERep [ ENotword [ "a" ]; ESlot (sl ~collect:true "L") ]; EStr "z" ];
  (* an _alt branch *)
  ok [ EStr "m"; EAlt [ [ EStr "a" ]; [ ENotword [ "a"; "b" ] ] ] ];
  bad "_alt: a terminal lead outside W" [ EStr "m"; EAlt [ [ EStr "c" ]; [ ENotword [ "a"; "b" ] ] ] ];
  bad "_alt: two _notword-led branches" [ EStr "m"; EAlt [ [ ENotword [ "a" ] ]; [ ENotword [ "b" ] ] ] ];
  bad "_alt: a slot-led branch beside a _notword one"
    [ EStr "m"; EAlt [ [ ENotword [ "a" ] ]; [ ESlot (sl "S") ] ] ];
  ok [ EStr "m"; EAlt [ [ ENotword [ "a" ] ]; [] ]; EStr "a" ];
  bad "_alt: an empty branch needs FOLLOW inside W" [ EStr "m"; EAlt [ [ ENotword [ "a" ] ]; [] ]; EStr "z" ]

let t_pelems_of_cap_checks () =
  let bad name els = expect_build_named name (fun () -> Build.pelems_of els) in
  ignore (Build.pelems_of [ EStr "m"; ECap ("X", [ EStr "a" ]); EStr "z" ]);
  bad "a _cap inside _rep" [ EStr "m"; ERep [ EStr ","; ECap ("X", [ EStr "a" ]) ] ];
  bad "a _cap inside _rep behind an _opt" [ EStr "m"; ERep [ EStr ","; EOpt [ ECap ("X", [ EStr "a" ]) ] ] ];
  bad "a _cap counts as a scalar slot for dst sorts"
    [ EStr "m"; ECap ("X", [ EStr "a" ]); ESlot (sl ~collect:true "X") ];
  ignore (Build.pelems_of [ EStr "m"; ECap ("X", [ EStr "a" ]); ESlot (sl "X") ])

let t_lexels_of_translates () =
  Alcotest.(check bool) "terminals become sequences, the rest converts" true
    (Build.lexels_of
       [ EStr "ab"; EOpt [ EStr "a" ]; ERep [ EStr "b" ]; EAlt [ [ EStr "c" ]; [ EStr "d" ] ];
         ECap ("X", [ EChars { cs = [ 97 ]; neg = false } ]); EChars { cs = [ 98; 99 ]; neg = true } ]
     = [ LSeq "ab"; LOpt [ LSeq "a" ]; LRep [ LSeq "b" ]; LAlt [ [ LSeq "c" ]; [ LSeq "d" ] ];
         LCap ("X", [ lchars "a" ]); lchars ~neg:true "bc" ])

let t_lexels_of_rejects () =
  let bad name els = expect_build_named name (fun () -> Build.lexels_of els) in
  bad "a slot" [ EStr "a"; ESlot (sl "X") ];
  bad "a slot inside an _opt" [ EOpt [ ESlot (sl "X") ] ];
  bad "a _notword" [ EStr "a"; ENotword [ "b" ] ];
  bad "a _notword inside _rep" [ ERep [ ENotword [ "b" ] ] ];
  bad "an empty class" [ EChars { cs = []; neg = false } ];
  bad "a _cap inside _rep" [ ERep [ ECap ("X", [ EStr "a" ]) ] ];
  bad "a _rep body that can match empty" [ ERep [ EOpt [ EStr "a" ] ] ];
  bad "a pattern that can only match empty" [ EStr "" ]

(* The role and head of a built rule are read through a leading `_cap` (ADR 0138). *)
let t_build_rule_head_through_cap () =
  fresh ();
  let build els = Build.build_rule ~right:false ~prec:10 (pat els) dummy_macro in
  let r = build [ ECap ("X", [ EStr "kw" ]); ESlot (sl "A") ] in
  Alcotest.(check bool) "a nud rule's head may lie inside a _cap" true (r.role = Nud && r.head = "kw");
  let r = build [ ESlot (sl "A"); ECap ("X", [ EStr "+" ]); ESlot (sl "B") ] in
  Alcotest.(check bool) "a led rule's head may lie inside a _cap" true (r.role = Led && r.head = "+");
  expect_build_named "a led rule's leading slot inside a _cap" (fun () ->
      build [ ECap ("X", [ ESlot (sl "A") ]); EStr "-"; ESlot (sl "B") ])

let t_build_rule_needs_head () =
  fresh ();
  let build els = Build.build_rule ~right:false ~prec:10 (pat els) dummy_macro in
  expect_build_named "a _notword cannot head a rule" (fun () -> build [ ENotword [ "a" ]; EStr "x" ]);
  expect_build_named "a layer error surfaces at build, not at the builder" (fun () ->
      build [ EStr "k"; EChars { cs = [ 97 ]; neg = false } ])

(* --- _bindin / _bindbody placement and grammar values (T-045) ------------------------ *)

let bi ?(collect = false) dst = sl ~collect ~typ:TMacro ~mode:(Body (Some Grammar.empty)) dst
let bb ?(collect = false) dst = sl ~collect ~typ:TMacro ~mode:(Body None) dst

let t_body_members_placement () =
  let ok name els = try ignore (Build.pelems_of els) with BuildError m -> Alcotest.failf "%s: %s" name m in
  let bad name els = expect_build_named name (fun () -> Build.pelems_of els) in
  List.iter
    (fun (nm, slot) ->
      ok (nm ^ " between terminals") [ EStr "m"; ESlot (slot ~collect:false "B"); EStr "e" ];
      ok (nm ^ " collected") [ EStr "m"; ESlot (slot ~collect:true "B"); EStr "e" ];
      bad (nm ^ " needs a following terminal") [ EStr "m"; ESlot (slot ~collect:false "B") ];
      bad (nm ^ " followed by a slot") [ EStr "m"; ESlot (slot ~collect:false "B"); ESlot (sl "C") ];
      bad (nm ^ " inside _opt") [ EStr "m"; EOpt [ ESlot (slot ~collect:false "B"); EStr "z" ] ];
      bad (nm ^ " inside _rep") [ EStr "m"; ERep [ ESlot (slot ~collect:false "B"); EStr "z" ]; EStr "e" ];
      bad (nm ^ " inside _alt")
        [ EStr "m"; EAlt [ [ ESlot (slot ~collect:false "B"); EStr "z" ]; [ EStr "y" ] ] ];
      expect_build_named (nm ^ " as a led's leading slot") (fun () ->
          fresh ();
          Build.build_rule ~right:false ~prec:10
            (Pat { els = [ ESlot (slot ~collect:false "A"); EStr "+"; EStr "e" ] })
            dummy_macro))
    [ ("_bindbody", fun ~collect d -> bb ~collect d); ("_bindin", fun ~collect d -> bi ~collect d) ]

let rule_ids = List.map (function Syntax r -> r.rv | Lexical l -> l.lv)

let seq_of vs =
  VSeq (TRule, { len = List.length vs; elems = List.fold_left (fun (i, m) v -> (i + 1, IntMap.add i v m)) (0, IntMap.empty) vs |> snd })

let t_rules_of_value () =
  let r n = { prec = 1; right = false; role = Nud; head = "h"; pattern = [ PTerm "h" ]; rv = n; macro = Nil } in
  let l n = { lpat = []; action = Nil; lkind = Chunk; lv = n; lfirst = FAny } in
  Alcotest.(check (list int)) "one rule value" [ 4 ] (rule_ids (Build.rules_of_value (RuleV (Syntax (r 4)))));
  Alcotest.(check (list int)) "one lexical rule value" [ 6 ] (rule_ids (Build.rules_of_value (RuleV (Lexical (l 6)))));
  Alcotest.(check (list int)) "a list, in order" [ 4; 6; 2 ]
    (rule_ids
       (Build.rules_of_value
          (seq_of [ RuleV (Syntax (r 4)); RuleV (Lexical (l 6)); RuleV (Syntax (r 2)) ])));
  Alcotest.(check (list int)) "the empty list" [] (rule_ids (Build.rules_of_value (seq_of [])))

let t_rules_of_value_rejects () =
  let r = { prec = 1; right = false; role = Nud; head = "h"; pattern = [ PTerm "h" ]; rv = 1; macro = Nil } in
  List.iter
    (fun (nm, v) -> expect_run_msg "" (fun () -> Build.rules_of_value v) |> fun () -> ignore nm)
    [ ("nil", Nil); ("a number", Val (Int 1)); ("a macro", dummy_macro);
      ("a list holding a non-rule", seq_of [ RuleV (Syntax r); Val (Int 1) ]) ]

(* --- build: _till and the line anchors in patterns (T-062) -------------------------------- *)

let bol_str = "\002"

let t_lexels_of_till_anchors () =
  Alcotest.(check bool) "_till, the EOL string and the BOL string translate" true
    (Build.lexels_of [ EStr "//"; ETill [ EStr "\n" ] ] = [ LSeq "//"; LTill [ LEol ] ]);
  Alcotest.(check bool) "the BOL string is the line-start anchor" true
    (Build.lexels_of [ EStr bol_str; EStr "a" ] = [ LBol; LSeq "a" ]);
  Alcotest.(check bool) "a longer string with a newline stays a sequence" true
    (Build.lexels_of [ EStr "a\nb" ] = [ LSeq "a\nb" ])

let t_lexels_of_till_rejects () =
  expect_build_named "a _cap inside _till" (fun () ->
      Build.lexels_of [ EStr "/*"; ETill [ ECap ("X", [ EStr "*/" ]) ]; EStr "*/" ]);
  expect_build_named "_till as the only element is nullable: only-empty pattern" (fun () ->
      Build.lexels_of [ ETill [ EStr "a" ] ])

let t_pelems_of_rejects_lexical_only () =
  expect_build_named "_till in a _activate _rule pattern" (fun () -> Build.pelems_of [ EStr "a"; ETill [ EStr "b" ] ]);
  expect_build_named "the BOL string in a _activate _rule pattern" (fun () -> Build.pelems_of [ EStr bol_str; EStr "a" ])

(* A native macro body (ADR 0161): kept as is, and the pattern must bind one distinct dst per operand. *)

let native_rule src =
  fresh ();
  boot ();
  match eb src with
  | RuleV (Syntax r) -> r
  | _ -> Alcotest.fail "expected a rule value"

let t_native_body_is_kept () =
  let r = native_rule "_rule 0 _pattern _word p _bind a _bind b _end _fix __ARITH__ 0 _ARITH_ADD" in
  match r.macro with
  | Native p -> Alcotest.(check string) "the prim itself, no copy" "__ARITH__ 0=0" p.name
  | _ -> Alcotest.fail "the body stays a native"

let t_native_body_counts_distinct_dsts () =
  ignore (native_rule "_rule 0 _pattern _word p _bind a _bind a _end __SIGN__");
  ignore (native_rule "_rule 0 _pattern _word p _bind a _opt _bind b _end _end _fix __ARITH__ 0 _ARITH_ADD");
  ignore (native_rule "_rule 0 _pattern _word p _end _fix __READ__ 0 __NIL__")

let t_native_body_arity_mismatch () =
  fresh (); boot ();
  expect_build (fun () -> eb "_rule 0 _pattern _word p _bind a _end _fix __ARITH__ 0 _ARITH_ADD");
  expect_build (fun () -> eb "_rule 0 _pattern _word p _bind a _bind b _bind c _end _fix __ARITH__ 0 _ARITH_ADD");
  expect_build (fun () -> eb "_rule 0 _pattern _word p _bind a _bind b _end _fix __READ__ 0 __NIL__")

let t_native_body_variadic_is_rejected () =
  fresh (); boot ();
  Eval.store "VP" (Native { word = "_var"; name = ""; operands = None; pat = []; run = (fun _ -> Nil) });
  expect_build (fun () -> eb "_rule 0 _pattern _word p _bind a _end VP")

let suite =
  [ Alcotest.test_case "store" `Quick t_build_store
  ; Alcotest.test_case "_word builds a string" `Quick t_terminal_is_a_string
  ; Alcotest.test_case "macro value" `Quick t_build_macro
  ; Alcotest.test_case "body id increments" `Quick t_body_id_increments
  ; Alcotest.test_case "nt snapshot + install" `Quick t_nt_snapshot_and_install
  ; Alcotest.test_case "grammar capture" `Quick t_capture_grammar
  ; Alcotest.test_case "opt sub-pattern builds (POpt)" `Quick t_opt_build
  ; Alcotest.test_case "opt terminal-led gating" `Quick t_opt_gating
  ; Alcotest.test_case "rep sub-pattern builds (PRep)" `Quick t_rep_build
  ; Alcotest.test_case "rep gating errors" `Quick t_rep_gating
  ; Alcotest.test_case "collect/scalar dst mix is a BuildError" `Quick
      t_collect_scalar_dst_mix_is_build_error
  ; Alcotest.test_case "ntdefer slot builds (TMacro + defer)" `Quick t_ntdefer_build
  ; Alcotest.test_case "ntdefer gating errors" `Quick t_ntdefer_gating
  ; Alcotest.test_case "all five _bind* keywords are standalone build values" `Quick
      t_bindkw_standalone_values
  ; Alcotest.test_case "bind keyword table: the three typed words are gone" `Quick t_bindkw_table
  ; Alcotest.test_case "bind keyword names back as _bindtype N" `Quick t_bindkw_names_back
  ; Alcotest.test_case "the same key carries different sorts in different rules" `Quick
      t_same_key_different_sorts_in_different_rules
  ; Alcotest.test_case "a _rep needs a slot or a terminal, not a collect slot" `Quick
      t_rep_without_collect_slot
  ; Alcotest.test_case "_type is no longer a meta head" `Quick t_type_no_longer_a_meta_head
  ; Alcotest.test_case "a string-valued pattern element is a terminal (T-007)" `Quick
      t_pattern_string_element_is_terminal
  ; Alcotest.test_case "a pattern-valued element splices" `Quick
      t_pattern_element_splices_named_pattern
  ; Alcotest.test_case "a bare element rule installs like the wrapped one (P4)" `Quick
      t_bare_element_rule_installs
  ; Alcotest.test_case "bare _rep rule states the head-terminal law" `Quick
      t_bare_rep_rule_names_missing_head
  ; Alcotest.test_case "bare _opt rule states the head-terminal law" `Quick
      t_bare_opt_rule_names_missing_head
  ; Alcotest.test_case "EOL is an ordinary dict default" `Quick t_eol_is_a_dict_default
  ; Alcotest.test_case "the EOL terminal matches only a newline" `Quick
      t_eol_terminal_matches_only_a_newline
  ; Alcotest.test_case "one expression per unit" `Quick t_one_expression_per_unit
  ; Alcotest.test_case "_bindbody: keyword and install guards" `Quick t_bindbody_slot_and_guards
  ; Alcotest.test_case "_bindbody reads units, not one expression" `Quick t_bindbody_reads_units
  ; Alcotest.test_case "_bindbody is body level, and still inherits its FOLLOW" `Quick
      t_bindbody_is_body_level_not_open
  ; Alcotest.test_case "a nil unit does not clobber the result register" `Quick
      t_nil_unit_does_not_clobber_the_result
  ; Alcotest.test_case "_bindbody: one expression per unit inside" `Quick
      t_bindbody_one_expression_per_unit
  ; Alcotest.test_case "nested _rep is admitted" `Quick t_nested_rep_admitted
  ; Alcotest.test_case "nested _rep: a plain slot is still rejected" `Quick
      t_nested_rep_plain_slot_is_still_rejected
  ; Alcotest.test_case "_rep behind _rep: terminal-led second only" `Quick t_rep_behind_rep
  ; Alcotest.test_case "_alt builds branches (PAlt)" `Quick t_alt_builds
  ; Alcotest.test_case "_alt takes at least two branches" `Quick t_alt_needs_two_branches
  ; Alcotest.test_case "_alt flattens a lone _alt branch" `Quick t_alt_flattens_a_lone_alt
  ; Alcotest.test_case "_alt rejected shapes are BuildErrors" `Quick t_alt_rejections
  ; Alcotest.test_case "_alt: no _bindbody slot in a branch" `Quick t_alt_body_slot
  ; Alcotest.test_case "_alt: FOLLOW checks reach the branches" `Quick t_alt_follow_checks
  ; Alcotest.test_case "_rep admits an _alt and an _opt with collect slots" `Quick
      t_rep_admits_alt_and_collect_opt
  ; Alcotest.test_case "check_lex accepts well-formed lexical patterns" `Quick t_check_lex_accepts
  ; Alcotest.test_case "check_lex rejects ill-formed lexical patterns" `Quick t_check_lex_rejects
  ; Alcotest.test_case "pelems_of translates every neutral element" `Quick t_pelems_of_translates
  ; Alcotest.test_case "pelems_of runs the moved parser checks" `Quick t_pelems_of_moved_checks
  ; Alcotest.test_case "pelems_of accepts decidable shapes" `Quick t_pelems_of_accepts
  ; Alcotest.test_case "pelems_of rejects _chars/_notchars" `Quick t_pelems_of_rejects_chars
  ; Alcotest.test_case "pelems_of: the _notword gate and _alt checks" `Quick t_pelems_of_notword_checks
  ; Alcotest.test_case "pelems_of: the _cap checks" `Quick t_pelems_of_cap_checks
  ; Alcotest.test_case "lexels_of translates every neutral element" `Quick t_lexels_of_translates
  ; Alcotest.test_case "lexels_of rejects slots and _notword" `Quick t_lexels_of_rejects
  ; Alcotest.test_case "build_rule: head and role through a _cap" `Quick t_build_rule_head_through_cap
  ; Alcotest.test_case "build_rule: _notword head, layer error at install" `Quick t_build_rule_needs_head
  ; Alcotest.test_case "_bindbody/_bindin: placement, _collect admitted" `Quick t_body_members_placement
  ; Alcotest.test_case "_collect is an op on a slot value" `Quick t_collect_is_an_op
  ; Alcotest.test_case "rules_of_value: a rule or a flat list of rules" `Quick t_rules_of_value
  ; Alcotest.test_case "rules_of_value: anything else is a RunError" `Quick t_rules_of_value_rejects
  ; Alcotest.test_case "lexels_of: _till and the line anchors" `Quick t_lexels_of_till_anchors
  ; Alcotest.test_case "lexels_of: _cap in _till, only-empty" `Quick t_lexels_of_till_rejects
  ; Alcotest.test_case "pelems_of: _till and BOL are lexical only" `Quick t_pelems_of_rejects_lexical_only
  ; Alcotest.test_case "native body: kept as is" `Quick t_native_body_is_kept
  ; Alcotest.test_case "native body: counts distinct dsts" `Quick t_native_body_counts_distinct_dsts
  ; Alcotest.test_case "native body: slot-count mismatch is a BuildError" `Quick
      t_native_body_arity_mismatch
  ; Alcotest.test_case "native body: a variadic prim is rejected" `Quick
      t_native_body_variadic_is_rejected
  ]
