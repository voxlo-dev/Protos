open Protos
open Types

(* --- helpers --------------------------------------------------------------- *)

let tok_str = function
  | TNum (Int i) -> string_of_int i
  | TNum (Flt f) -> Printf.sprintf "%g" f
  | TWord w -> w
  | TNL -> "\\n"

let toks_str (a : tok array) = Array.to_list a |> List.map tok_str
let units_of s = fst (Lex.segment (Lex.tokenize s))
let labels_of s = snd (Lex.segment (Lex.tokenize s))

let expect_lex f =
  try ignore (f ()); Alcotest.fail "expected LexError"
  with LexError _ -> ()

let expect_parse f =
  try ignore (f ()); Alcotest.fail "expected ParseError"
  with ParseError _ -> ()

(* --- lex: tokenizer -------------------------------------------------------- *)

let t_numbers () =
  Alcotest.(check (list string)) "int/float/hex/word"
    [ "42"; "3.14"; "255"; "foo" ]
    (toks_str (Lex.tokenize "42 3.14 0xFF foo"))

let t_newline_tokens () =
  Alcotest.(check (list string)) "newline pseudo-token"
    [ "a"; "\\n"; "b" ]
    (toks_str (Lex.tokenize "a\nb"))

let t_comment_stripped () =
  Alcotest.(check (list string)) "comment to EOL dropped, newline kept"
    [ "a"; "\\n"; "b" ]
    (toks_str (Lex.tokenize "a ; a comment here\nb"))

let t_bad_number () =
  expect_lex (fun () -> Lex.tokenize "3.4.5")

(* --- lex: segmentation ----------------------------------------------------- *)

let t_core_arity () =
  let u = units_of "_store VAR NIL_KEY" in
  Alcotest.(check int) "one unit" 1 (Array.length u);
  Alcotest.(check (list string)) "tokens" [ "_store"; "VAR"; "NIL_KEY" ] (toks_str u.(0))

let t_get_is_one_arg () =
  let u = units_of "_store _get VAR VAL" in
  Alcotest.(check int) "one unit" 1 (Array.length u);
  Alcotest.(check (list string)) "_get X counts as one arg"
    [ "_store"; "_get"; "VAR"; "VAL" ] (toks_str u.(0))

let t_macro_block_arg () =
  let u = units_of "_store ASSIGN_M _macro _store _get VAR VAL VAL _end" in
  Alcotest.(check int) "one unit" 1 (Array.length u);
  Alcotest.(check int) "spans the whole _macro block" 9 (Array.length u.(0))

let t_expr_to_eol () =
  let u = units_of "ACC = false" in
  Alcotest.(check int) "one unit" 1 (Array.length u);
  Alcotest.(check (list string)) "expr unit runs to EOL"
    [ "ACC"; "="; "false" ] (toks_str u.(0))

let t_multiline_macro_keeps_tnl () =
  let u = units_of "M = _macro\n_add ACC OP\n_end" in
  Alcotest.(check int) "one unit spanning lines" 1 (Array.length u);
  Alcotest.(check (list string)) "internal TNL retained for lazy body segmentation"
    [ "M"; "="; "_macro"; "\\n"; "_add"; "ACC"; "OP"; "\\n"; "_end" ]
    (toks_str u.(0))

let t_label_table () =
  let units, labels = Lex.segment (Lex.tokenize "_label FOO\n_add ACC OP") in
  Alcotest.(check int) "two units" 2 (Array.length units);
  Alcotest.(check (option int)) "FOO at unit index 0" (Some 0) (StrMap.find_opt "FOO" labels)

let t_label_index_after_units () =
  let labels = labels_of "_add ACC OP\n_label END\nACC = 1" in
  Alcotest.(check (option int)) "END is the second unit (index 1)" (Some 1)
    (StrMap.find_opt "END" labels)

let t_duplicate_label () =
  expect_parse (fun () -> Lex.segment (Lex.tokenize "_label X\n_label X"))

let t_expr_rule_one_unit () =
  let u = units_of "_expr 90 _pattern _t ( _nt ACC _t ) _end IDENT_M" in
  Alcotest.(check int) "_expr line is one unit" 1 (Array.length u);
  Alcotest.(check int) "including its balanced _pattern block and trailing macro name" 11
    (Array.length u.(0))

let t_two_core_units_one_line () =
  let u = units_of "_add ACC OP _sub ACC OP" in
  Alcotest.(check int) "two core units on one line" 2 (Array.length u)

let lex_suite =
  [ Alcotest.test_case "numbers" `Quick t_numbers
  ; Alcotest.test_case "newline token" `Quick t_newline_tokens
  ; Alcotest.test_case "comment stripped" `Quick t_comment_stripped
  ; Alcotest.test_case "bad number" `Quick t_bad_number
  ; Alcotest.test_case "core arity" `Quick t_core_arity
  ; Alcotest.test_case "_get one arg" `Quick t_get_is_one_arg
  ; Alcotest.test_case "macro block arg" `Quick t_macro_block_arg
  ; Alcotest.test_case "expr to EOL" `Quick t_expr_to_eol
  ; Alcotest.test_case "multiline macro keeps TNL" `Quick t_multiline_macro_keeps_tnl
  ; Alcotest.test_case "label table" `Quick t_label_table
  ; Alcotest.test_case "label index" `Quick t_label_index_after_units
  ; Alcotest.test_case "duplicate label" `Quick t_duplicate_label
  ; Alcotest.test_case "expr rule one unit" `Quick t_expr_rule_one_unit
  ; Alcotest.test_case "two core units one line" `Quick t_two_core_units_one_line
  ]

(* --- grammar: install, lookup, slot precedence ----------------------------- *)

let mk_rule ?(prec = 50) ?(right = false) ~role ~head () : rule =
  { prec; right; role; head; pattern = [ PTerm head ]; macro = Nil }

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
  Alcotest.(check int) "followed by terminal ⇒ 0" 0
    (Grammar.slot_prec ~prec:60 ~right:false ~next_is_term:true);
  Alcotest.(check int) "left-assoc ⇒ prec" 60
    (Grammar.slot_prec ~prec:60 ~right:false ~next_is_term:false);
  Alcotest.(check int) "right-assoc ⇒ prec-1" 59
    (Grammar.slot_prec ~prec:60 ~right:true ~next_is_term:false)

let grammar_suite =
  [ Alcotest.test_case "install bumps version" `Quick t_install_bumps_version
  ; Alcotest.test_case "redefine prepends" `Quick t_redefine_prepends
  ; Alcotest.test_case "lookup miss" `Quick t_lookup_miss
  ; Alcotest.test_case "nud/led separate" `Quick t_nud_led_separate
  ; Alcotest.test_case "slot precedence" `Quick t_slot_prec
  ]

(* --- cache: top-level unit cache ------------------------------------------- *)

let up_name = function
  | Some (ULabel s) -> "L:" ^ s
  | Some _ -> "other"
  | None -> "miss"

let t_cache_miss () =
  let c = Cache.create () in
  Alcotest.(check string) "empty ⇒ miss" "miss" (up_name (Cache.find c 3 5))

let t_cache_hit_same_gv () =
  let c = Cache.create () in
  Cache.store c 3 5 (ULabel "A");
  Alcotest.(check string) "same gv ⇒ hit" "L:A" (up_name (Cache.find c 3 5))

let t_cache_gv_mismatch () =
  let c = Cache.create () in
  Cache.store c 3 5 (ULabel "A");
  Alcotest.(check string) "different gv ⇒ miss (re-parse)" "miss" (up_name (Cache.find c 3 6))

let t_cache_overwrite () =
  let c = Cache.create () in
  Cache.store c 3 5 (ULabel "A");
  Cache.store c 3 6 (ULabel "B");
  Alcotest.(check string) "re-store at new gv wins" "L:B" (up_name (Cache.find c 3 6))

let cache_suite =
  [ Alcotest.test_case "miss" `Quick t_cache_miss
  ; Alcotest.test_case "hit same gv" `Quick t_cache_hit_same_gv
  ; Alcotest.test_case "gv mismatch" `Quick t_cache_gv_mismatch
  ; Alcotest.test_case "overwrite" `Quick t_cache_overwrite
  ]

let () =
  Alcotest.run "protos"
    [ ("lex", lex_suite); ("grammar", grammar_suite); ("cache", cache_suite) ]
