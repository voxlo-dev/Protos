(* Suite "eval". *)

open Protos
open Types
open Helpers

let t_coerce () =
  Eval.reset ();
  Eval.store "x" (Val (Int 7));
  Alcotest.(check string) "TPlace keeps a bare key as its place" "place:a" (val_str (Eval.coerce TPlace (pk "a")));
  Alcotest.(check string) "TNil derefs a key to its value" "int:7" (val_str (Eval.coerce TNil (pk "x")));
  Alcotest.(check string) "TNil rvalue-derefs a key" "int:7" (val_str (Eval.coerce TNil (pk "x")));
  Alcotest.(check string) "TNil keeps a non-key raw" "int:5" (val_str (Eval.coerce TNil (Val (Int 5))));
  expect_run_msg "expected a place, got a int" (fun () -> Eval.coerce TPlace (Val (Int 5)))

(* ADR 0064's other half: the guard let `1 + 1 = 5` through, so the lvalue check has to be the
   runtime one. Pins that the error moved rather than vanished. *)

let t_rule_expr_lvalue_is_a_runtime_error () =
  expect_run (fun () -> run_src "1 + 1 = 5\n")

let t_coerce_list () =
  Eval.reset ();
  let l = Types.seq_of_list TNil [ Val (Int 1); Val (Int 2) ] in
  Eval.store "L" l;
  Alcotest.(check string) "TSeq keeps a raw sequence" "list[2]" (val_str (Eval.coerce (TSeq TNil) l));
  Alcotest.(check string) "TSeq derefs a sequence-tagged key" "list[2]"
    (val_str (Eval.coerce (TSeq TNil) (pk "L")));
  Alcotest.(check bool) "tag_ok: TSeq accepts a matching sequence" true (Eval.tag_ok (TSeq TNil) l);
  Alcotest.(check bool) "tag_ok: the ELEMENT type must match too" false (Eval.tag_ok (TSeq TChar) l);
  Alcotest.(check bool) "tag_ok: TSeq rejects a value" false (Eval.tag_ok (TSeq TNil) (Val (Int 1)));
  expect_run (fun () -> Eval.coerce (TSeq TNil) (Val (Int 5)))

(* Nesting must round-trip through the tag; the element type is part of the value's identity. *)

let t_ttag_parametric () =
  Alcotest.(check string) "flat" "seq(nil)" (Oracle.ttag_str (TSeq TNil));
  Alcotest.(check string) "nested" "seq(seq(nil))" (Oracle.ttag_str (TSeq (TSeq TNil)));
  (* the char case gets its surface name back, so a dump round-trips through `_bindtype 7`/`_collect` *)
  Alcotest.(check string) "string is the char case" "string" (Oracle.ttag_str (TSeq TChar));
  Alcotest.(check bool) "distinct element types are distinct tags" false
    (TSeq TNil = TSeq TChar)

let t_coerce_char () =
  Eval.reset ();
  Eval.store "c" (Val (Int 65));
  Eval.store "f" (Val (Flt 1.5));
  Alcotest.(check string) "TChar derefs a key and converts an in-range int to a char" "chr:65"
    (val_str (Eval.coerce TChar (pk "c")));
  Alcotest.(check string) "TChar keeps a char" "chr:66" (val_str (Eval.coerce TChar (Val (Chr 66))));
  Alcotest.(check string) "top of the scalar range converts" "chr:1114111"
    (val_str (Eval.coerce TChar (Val (Int 0x10FFFF))));
  Alcotest.(check bool) "tag_ok: TChar rejects a float" false (Eval.tag_ok TChar (Val (Flt 1.5)));
  Alcotest.(check bool) "tag_ok: TChar rejects a bare int" false (Eval.tag_ok TChar (Val (Int 65)));
  expect_run (fun () -> Eval.coerce TChar (pk "f"));
  expect_run (fun () -> Eval.coerce TChar (Val (Int (-1))));
  expect_run (fun () -> Eval.coerce TChar (Val (Int 0xD800)));
  expect_run (fun () -> Eval.coerce TChar (Val (Int 0xDFFF)));
  expect_run (fun () -> Eval.coerce TChar (Val (Int 0x110000)));
  expect_run (fun () -> Eval.coerce TChar Nil)

(* One reader, two callers (ADR 0079): the top-level driver and [ensure_body] both go through
   [Parse.parse_unit], so a macro body splits into units by exactly the rule the file does —
   an operator still short of its right operand reads across the line, the finished statement
   below it does not. *)

let t_body_and_toplevel_segment_alike () =
  run_src "M = _macro
  a = 1 +
  2
  b = 4 * 2
_end
_exec M
";
  Alcotest.(check string) "the missing operand came off the next line" "int:3"
    (val_str (memv "a"));
  Alcotest.(check string) "and the line below it was its own unit" "int:8" (val_str (memv "b"))

let t_assign () =
  run_src "a = 5";
  Alcotest.(check string) "a bound through the key" "int:5" (val_str (memv "a"))

let t_assign_chain () =
  run_src "a = b = 5";
  Alcotest.(check string) "chained assign writes both (right-assoc)" "int:5" (val_str (memv "a"));
  Alcotest.(check string) "inner target too" "int:5" (val_str (memv "b"))

let t_arith () =
  run_src "x = 3 + 4";
  Alcotest.(check string) "3 + 4" "int:7" (val_str (memv "x"))

let t_precedence_eval () =
  run_src "y = 3 * 4 + 5";
  Alcotest.(check string) "post-order aliasing: (3*4)+5" "int:17" (val_str (memv "y"))

let t_recursion () =
  run_src countdown_whilenz;
  Alcotest.(check (list int)) "countdown prints 2,1,0" [ 2; 1; 0 ] (printed_ints ());
  Alcotest.(check string) "N reaches 0" "int:0" (val_str (memv "N"))

let t_depth_limit () =
  Frame.max_depth := 50;
  let loop = "_store LOOP_M _macro _exec LOOP_M _end\n_exec LOOP_M" in
  Fun.protect ~finally:(fun () -> Frame.max_depth := 10000) (fun () ->
      expect_run (fun () -> run_src loop))

(* A nested sequence, end to end: `_collect _bind` elements go in as KEYS whose values happen to
   be sequences themselves — TNil accepts a sequence (P1), so this builds without a rank-2 element
   sort. A genuine `listof listof …` element sort stays unexpressible in the pattern language
   (T-009); the outer collect is TNil-tagged either way. *)

let t_nested_sequence () =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store IN_M _macro IN _end"
    ; "_store OUT_M _macro OUT _end"
    ; "_activate _rule 90 _pattern _word in[ _rep _collect _bind IN _end _word ] _end IN_M"
    ; "_activate _rule 90 _pattern _word out[ _rep _collect _collect _bind OUT _end _word ] _end OUT_M"
    ; "_store A in[ 1 2 ]"
    ; "_store B in[ 3 ]"
    ; "_store N out[ A B ]"
    ; "" ]));
  Alcotest.(check string) "a sequence of sequences" "seq(seq(nil)) = [ [ 1 2 ] [ 3 ] ]"
    (Oracle.value_str (memv "N"));
  Alcotest.(check bool) "and it tag-checks at the nested type" true
    (Eval.tag_ok (TSeq (TSeq TNil)) (memv "N"));
  Alcotest.(check bool) "TSeq TNil takes any sequence, so the nested one too" true
    (Eval.tag_ok (TSeq TNil) (memv "N"));
  Alcotest.(check bool) "but one level off at a nested tag is a mismatch" false
    (Eval.tag_ok (TSeq (TSeq TNil)) (memv "A"))

(* type_id (ADR 0067): every value form and the recursive sequence case. *)

let t_type_id_leaves () =
  let g = { Grammar.empty with v = 1 } in
  Alcotest.(check int) "nil" 0 (Eval.type_id Nil);
  Alcotest.(check int) "place" 1 (Eval.type_id (pk "K"));
  Alcotest.(check int) "macro" 2 (Eval.type_id (Macro { id = 1; toks = [||]; cap = g; cache = Hashtbl.create 1; site = None; scope = Unscoped; shape = ref Unknown }));
  Alcotest.(check int) "pattern" 3 (Eval.type_id (Pat { els = [] }));
  Alcotest.(check int) "nt" 4 (Eval.type_id (NT { sort = Sort TNil; dst = "X"; collect = false; mode = Plain }));
  Alcotest.(check int) "int" 5 (Eval.type_id (Val (Int 0)));
  Alcotest.(check int) "float" 6 (Eval.type_id (Val (Flt 0.0)))

let t_type_id_sequences () =
  Eval.reset (); boot ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store CH_M _macro CH _end"
    ; "_store D_M _macro D _end"
    ; "_store IN_M _macro IN _end"
    ; "_store OUT_M _macro OUT _end"
    ; "_activate _rule 90 _pattern _word chars[ _rep _collect _bindtype 7 CH _end _word ] _end CH_M"
    ; "_activate _rule 90 _pattern _word macs[ _rep _collect _binddefer D _end _word ] _end D_M"
    ; "_activate _rule 90 _pattern _word in[ _rep _collect _bind IN _end _word ] _end IN_M"
    ; "_activate _rule 90 _pattern _word out[ _rep _collect _collect _bind OUT _end _word ] _end OUT_M"
    ; "_store S chars[ ]"
    ; "_store LM macs[ ]"
    ; "_store A in[ 1 2 ]"
    ; "_store B in[ 3 ]"
    ; "_store N out[ A B ]"
    ; "" ]));
  Alcotest.(check int) "string" 23 (Eval.type_id (memv "S"));
  Alcotest.(check int) "listof macro" 18 (Eval.type_id (memv "LM"));
  Alcotest.(check int) "listof nil" 16 (Eval.type_id (memv "A"));
  Alcotest.(check int) "listof listof nil" 32 (Eval.type_id (memv "N"))

let t_typeof_leaves_src_untouched () =
  Eval.reset (); boot ();
  Eval.run_toplevel (Lex.tokenize "_store X 42\n_store T _typeof X\n");
  Alcotest.(check string) "T holds the id (5, an int)" "value = 5" (Oracle.value_str (memv "T"));
  Alcotest.(check string) "X is untouched" "value = 42" (Oracle.value_str (memv "X"))

(* `_string` is the fallback printer's text; `_keys` every dict key, sorted *)
let t_string_is_the_printer_text () =
  Eval.reset (); boot ();
  Eval.run_toplevel (Lex.tokenize "_store X 42
_store S _string X
_store L _string _append EMPTY_LIST X
");
  Alcotest.(check string) "an int as its digits" "string = 42" (Oracle.value_str (memv "S"));
  Alcotest.(check string) "a list in its dump form" "string = seq(nil) = [ 42 ]" (Oracle.value_str (memv "L"))

let t_keys_lists_the_dict_sorted () =
  Eval.reset (); boot ();
  Eval.run_toplevel (Lex.tokenize "_store ZZ 1
_store AA 2
_store K _keys
");
  let keys = match memv "K" with VSeq (_, s) -> List.map Eval.trace_line (Eval.seq_list s) | _ -> [] in
  Alcotest.(check bool) "sorted" true (keys = List.sort String.compare keys);
  Alcotest.(check bool) "holds the program's keys and the pre-filled ones" true
    (List.for_all (fun k -> List.mem k keys) [ "AA"; "ZZ"; "__EMIT__" ])

let t_typeof_on_bound_key_answers_key () =
  Eval.reset (); boot ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store ASKEY_M _macro _store T _typeof K _end"
    ; "_activate _rule 90 _pattern _word askey _bindtype 1 K _end ASKEY_M"
    ; "askey Z"
    ; "" ]));
  Alcotest.(check string) "one deref does not flatten a key into its value" "value = 1"
    (Oracle.value_str (memv "T"))

let t_typeof_old_two_operand_form_is_error () =
  expect_parse (fun () -> run_src "_store X 42\n_typeof T X\n")

let t_typeof_bare_form_parses_and_evaluates () =
  run_src "_store X 42\n_store T _typeof X\n";
  Alcotest.(check string) "bare _typeof yields the id" "int:5" (val_str (memv "T"))

let t_input_old_one_operand_form_is_error () =
  expect_parse (fun () -> run_src "_store T 0\n_input T\n")

(* `_collect _binddefer` is the new capability examples/brainfck.prs was written against: each
   _rep iteration must get its OWN deferred macro, not one shared body re-bound in place — so the
   collected elements have to be distinct Macro values, not merely a list that ran once. *)

let defer_rep_prelude =
  String.concat "\n"
    [ "_store LIST_M _macro D _end"
    ; "_activate _rule 90 _pattern _word [ _rep _collect _binddefer D _opt _word , _end _end _word ] _end LIST_M"
    ; ""
    ]

let t_collect_binddefer_distinct_per_iteration () =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (defer_rep_prelude ^ "_store BODIES [ 1 , 2 , 3 ]\n"));
  match memv "BODIES" with
  | VSeq (TMacro, s) ->
      Alcotest.(check int) "one deferred macro per iteration" 3 s.len;
      let ids =
        List.init 3 (fun i -> match IntMap.find i s.elems with Macro m -> m.id | _ -> -1)
      in
      Alcotest.(check int) "each iteration's macro id is distinct" 3
        (List.length (List.sort_uniq compare ids))
  | v -> Alcotest.failf "BODIES should be a sequence of macros, got %s" (val_str v)

(* P2 (T-007, ADR 0077): the pattern operand's elements are read one nud atom at a time at parse
   time (the `__PATTERN__` readers, ADR 0173) — `_rep`/`_opt`/`_alt` are themselves nuds, so each reads
   through its OWN `_end` regardless of what its content turns out to mean. The semantic checks
   (here: `_collect` must be applied to a slot, ADR 0164) only run once every element has been
   evaluated, at `_rule`'s eval — so the source still needs its own closing `_end` for the
   `_pattern` wrapper (one for the `_rep`, one for the `_pattern` itself); a malformed element
   inside does not shortcut that. *)

let t_collect_of_a_non_slot_is_a_run_error () =
  Eval.reset ();
  boot ();
  let msg =
    try
      Eval.run_toplevel (Lex.tokenize (String.concat "\n"
        [ "_store NOOP_M _macro _end"
        ; "_activate _rule 90 _pattern _word bad[ _rep _collect _collect _word ] _end _end NOOP_M"
        ; "" ]));
      "no error was raised"
    with LexError m | ParseError (m, _) | BuildError m | RunError m -> m
  in
  Alcotest.(check bool) ("names what it got: " ^ msg) true (contains_sub msg "_collect expects a slot, got a string")

(* --- string = the char case of a sequence (ADR 0039) ----------------------- *)

let run_str extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store CS_M _macro CS _end"
    ; "_activate _rule 90 _pattern _word cs[ _rep _collect _bindtype 7 CS _end _word ] _end CS_M"
    ; extra ]))

(* Nothing about it is a special case — only the OUTPUT differs. *)

let t_string_is_a_sequence () =
  run_str "_store S cs[ 72 105 ]\n_store N S\n_store N _len N\n_store C S\n_store C _nth C 0\n\
           _store T S\n_store T _append T 33\n";
  Alcotest.(check string) "_print/dump decodes to text" "string = Hi" (Oracle.value_str (memv "S"));
  Alcotest.(check string) "_len counts characters" "int:2" (val_str (memv "N"));
  Alcotest.(check string) "_nth yields a char" "chr:72" (val_str (memv "C"));
  Alcotest.(check string) "_append grows it" "string = Hi!" (Oracle.value_str (memv "T"));
  Alcotest.(check string) "value semantics hold here too" "string = Hi" (Oracle.value_str (memv "S"))

let t_string_element_type_is_checked () =
  (* the collect slot coerces per element against TChar, so a float is not a codepoint *)
  expect_run (fun () -> run_str "cs[ _float 3 0 ]\n");
  (* a string is a sequence: TSeq TNil takes it (ADR 0176), while a list is no string *)
  run_str "_store S cs[ 65 ]\n";
  Alcotest.(check bool) "TSeq TNil accepts a string" true (Eval.tag_ok (TSeq TNil) (memv "S"));
  Alcotest.(check bool) "TSeq TChar does" true (Eval.tag_ok (TSeq TChar) (memv "S"));
  Alcotest.(check bool) "a list is no string" false
    (Eval.tag_ok (TSeq TChar) (Types.seq_of_list TNil [ Val (Chr 65) ]))

let t_string_non_ascii () =
  run_str "_store S cs[ 955 ]\n";
  Alcotest.(check string) "codepoints are encoded as UTF-8, not truncated to bytes"
    "string = \xce\xbb" (Oracle.value_str (memv "S"))

(* --- char as a value (T-020) ------------------------------------------------ *)

let chr_s = function
  | Val (Chr c) -> "chr:" ^ string_of_int c
  | Val (Int i) -> "int:" ^ string_of_int i
  | Val (Flt f) -> "flt:" ^ Printf.sprintf "%g" f
  | v -> val_str v

(* `__ARITH__` with its op fixed, as the prelude spells `_add` ... `_rshift` (ADR 0175). *)
let arith op = Native.fix Native.op_arith 0 (Val (Int op))

(* A binary arithmetic prim applied to two numbers, as its [run] sees them. *)
let apply_arith (p : prim) x y =
  match p.run [ Val x; Val y ] with Val n -> n | _ -> Alcotest.fail "an arithmetic prim yields a number"

(* Every cell of the result-form table, with the left operand deciding int vs char. *)

let t_char_arith_table () =
  let c = Chr 72 and i = Int 2 and f = Flt 2.0 in
  let check name expect x y =
    Alcotest.(check string) name expect (chr_s (Val (apply_arith (arith 0) x y)))
  in
  check "char+char" "chr:144" c c;
  check "char+int" "chr:74" c i;
  check "char+float" "flt:74" c f;
  check "int+char" "int:74" i c;
  check "int+int" "int:4" i i;
  check "int+float" "flt:4" i f;
  check "float+char" "flt:74" f c;
  check "float+int" "flt:4" f i;
  check "float+float" "flt:4" f f;
  List.iter
    (fun (name, op, expect) ->
      Alcotest.(check string) name expect (chr_s (Val (apply_arith op c i))))
    [ ("sub", (arith 1), "chr:70"); ("mul", (arith 2), "chr:144"); ("div", (arith 3), "chr:36"); ("mod", (arith 4), "chr:0")
    ; ("and", (arith 5), "chr:0"); ("or", (arith 6), "chr:74"); ("xor", (arith 7), "chr:74")
    ; ("lshift", (arith 8), "chr:288"); ("rshift", (arith 9), "chr:18") ];
  Alcotest.(check string) "int - char stays int" "int:-70" (chr_s (Val (apply_arith (arith 1) i c)));
  expect_run (fun () -> apply_arith (arith 5) c f);
  expect_run (fun () -> apply_arith (arith 3) c (Chr 0))

(* Shift right keeps the sign; a count outside 0..int_size-1 is an error, not OCaml's
   unspecified result. *)
let t_shift () =
  let sh op x n = chr_s (Val (apply_arith op (Int x) (Int n))) in
  Alcotest.(check string) "1 << 10" "int:1024" (sh (arith 8) 1 10);
  Alcotest.(check string) "1024 >> 3" "int:128" (sh (arith 9) 1024 3);
  Alcotest.(check string) "-8 >> 1" "int:-4" (sh (arith 9) (-8) 1);
  expect_run (fun () -> apply_arith (arith 8) (Int 1) (Int (-1)));
  expect_run (fun () -> apply_arith (arith 9) (Int 1) (Int Sys.int_size));
  expect_run (fun () -> apply_arith (arith 8) (Flt 1.0) (Int 1))

let t_char_arith_out_of_range () =
  expect_run (fun () -> apply_arith (arith 0) (Chr 0x10FFFF) (Int 1));
  expect_run (fun () -> apply_arith (arith 1) (Chr 0) (Int 1));
  expect_run (fun () -> apply_arith (arith 0) (Chr 0xD7FF) (Int 1));
  Alcotest.(check string) "an int result is never range-checked" "int:1114112"
    (chr_s (Val (apply_arith (arith 0) (Int 0x10FFFF) (Chr 1))))

let t_char_nth_typeof () =
  run_str "_store S cs[ 72 105 ]
_store C _nth S 0
_store T _typeof C
";
  Alcotest.(check string) "char dumps as char = H" "char = H" (Oracle.value_str (memv "C"));
  Alcotest.(check string) "_typeof answers 7" "int:7" (val_str (memv "T"))

let t_char_index () =
  fresh ();
  Eval.store "L" (seq_of_list TNil [ Val (Int 10); Val (Int 20); Val (Int 30) ]);
  Eval.store "I" (Val (Chr 1));
  Alcotest.(check string) "a char indexes by its codepoint" "int:20"
    (val_str (Eval.coerce TNil (eb "_nth L I")));
  Eval.store "I" (Val (Chr 3));
  expect_run (fun () -> eb "_nth L I")

let t_char_oracle () =
  Alcotest.(check string) "dump" "char = H" (Oracle.value_str (Val (Chr 72)));
  Alcotest.(check string) "trace line is the UTF-8 text" "\xce\xbb" (Oracle.trace_line (Val (Chr 955)));
  Alcotest.(check string) "list element is the text" "H" (Oracle.elem_str (Val (Chr 72)));
  Alcotest.(check string) "list of chars shows chars" "seq(nil) = [ H i ]"
    (Oracle.value_str (seq_of_list TNil [ Val (Chr 72); Val (Chr 105) ]))

let t_char_cast () =
  fresh ();
  Eval.store "S1" (seq_of_string "!");
  Eval.store "S2" (seq_of_string "ab");
  Eval.store "S0" (seq_of_string "");
  Eval.store "C" (Val (Chr 33));
  let ch src = chr_s (eb src) in
  Alcotest.(check string) "int" "chr:33" (ch "_char 33");
  Alcotest.(check string) "float truncates" "chr:33" (ch "_char _float 339 _sub 0 1");
  Alcotest.(check string) "char" "chr:33" (ch "_char C");
  Alcotest.(check string) "one-char string" "chr:33" (ch "_char S1");
  Alcotest.(check string) "last scalar" "chr:1114111" (ch "_char 1114111");
  List.iter (fun src -> expect_run (fun () -> eb src))
    [ "_char S2"; "_char S0"; "_char 55296"; "_char 1114112"; "_char _sub 0 1"; "_char NIL" ];
  Alcotest.(check string) "_int of a char" "int:33" (ch "_int C");
  Alcotest.(check string) "_float of a char" "flt:33" (ch "_float C 0");
  Alcotest.(check string) "round trip" "int:33" (ch "_int _char 33")

let t_empty_preset_keys () =
  fresh ();
  boot ();
  (match memv "EMPTY_STRING" with
   | VSeq (TChar, s) -> Alcotest.(check int) "EMPTY_STRING is an empty char sequence" 0 s.len
   | _ -> Alcotest.fail "EMPTY_STRING is not a char sequence");
  (match memv "EMPTY_LIST" with
   | VSeq (TNil, s) -> Alcotest.(check int) "EMPTY_LIST is an empty nil-tagged sequence" 0 s.len
   | _ -> Alcotest.fail "EMPTY_LIST is not a nil-tagged sequence");
  Alcotest.(check bool) "they differ" true (memv "EMPTY_STRING" <> memv "EMPTY_LIST")

let t_sort_naming_error () =
  fresh ();
  Eval.store "S" (seq_of_string "ab");
  let msg = try ignore (eb "_add S 1"); "" with RunError m -> m in
  Alcotest.(check string) "names op and both sorts" "_add: string and int" msg

(* --- numeric coercion in operand position (ADR 0035/0042) ------------------ *)

(* `_div _float A 2` reads A as a float; the cast changes only how the operand READS. Since
   calculators no longer write back (ADR 0072), the result needs an explicit _store. *)

let t_cast_float () =
  run_src (String.concat "\n" [ "_store A 7"; "_store A _div _float A 0 2"; "" ]);
  Alcotest.(check string) "_float forces float division" "flt:3.5" (val_str (memv "A"));
  run_src (String.concat "\n" [ "_store B 7"; "_store B _div B 2"; "" ]);
  Alcotest.(check string) "without it, int division is unchanged" "int:3" (val_str (memv "B"))

let t_cast_int_truncates_toward_zero () =
  run_src (String.concat "\n"
    [ "_store P 0"; "_store P _add P 35"; "_store P _div _float P 0 10"; "_store PI _int P"
    ; "_store N 0"; "_store N _sub N 35"; "_store N _div _float N 0 10"; "_store NI _int N"; "" ]);
  Alcotest.(check string) "3.5 ⇒ 3" "int:3" (val_str (memv "PI"));
  Alcotest.(check string) "-3.5 ⇒ -3, not -4" "int:-3" (val_str (memv "NI"));
  Alcotest.(check string) "the cast does not write the operand back" "flt:-3.5" (val_str (memv "N"))

(* The type builders read no text (ADR 0125): text → number is `numbers.prs`. *)

let t_builders_read_no_text () =
  expect_run (fun () -> run_str "_store S cs[ 52 50 ]\n_store R _int S\n");
  expect_run (fun () -> run_str "_store S cs[ 52 50 ]\n_store R _float S 0\n")

let t_f_opcodes_are_gone () =
  List.iter
    (fun src -> expect_parse (fun () -> run_src (src ^ "\n")))
    [ "_addf A 2"; "_subf A 2"; "_mulf A 2"; "_divf A 2" ]

(* --- whole-file I/O: _read/_write (ADR 0051) --------------------------------
   A file is a string, moved whole; both operands are keys (never a literal, §6.2), so these
   tests store PATH/CONTENT directly via [Eval.store] rather than going through a grammar. *)

(* A fresh, not-yet-existing path under the OS temp dir; [temp_file] only exists to hand out a
   name nothing else is using, so it is removed again immediately. *)

let fresh_tmp_path () =
  let p = Filename.temp_file "protos_io_" ".tmp" in
  Sys.remove p; p

let with_tmp_path f =
  let path = fresh_tmp_path () in
  Fun.protect ~finally:(fun () -> if Sys.file_exists path then Sys.remove path) (fun () -> f path)

let text_of = function
  | VSeq (TChar, s) -> Types.string_of_seq s
  | _ -> Alcotest.fail "expected a string (TSeq TChar)"

(* Round-trip, including a multibyte character: both effect ops yield a value now (ADR 0072/0078,
   behaviour delta 4) — _write yields the content it wrote, _read yields the string it just read. *)

let t_file_roundtrip () =
  with_tmp_path (fun path ->
      Eval.reset (); boot ();
      Eval.store "PATH" (seq_of_string path);
      Eval.store "CONTENT" (seq_of_string "café \xce\xbb"); (* é and λ: multibyte both times *)
      let wv = Eval.drive_frame0 (Lex.tokenize "_write CONTENT PATH\n") in
      Alcotest.(check string) "_write yields the content written" "café \xce\xbb" (text_of wv);
      let before = Hashtbl.length Build.mem in
      let rv = Eval.drive_frame0 (Lex.tokenize "_read PATH\n") in
      Alcotest.(check string) "_read yields the read string" "café \xce\xbb" (text_of rv);
      Alcotest.(check int) "and writes no key" before (Hashtbl.length Build.mem))

(* ADR 0061: an error inside a driven string names the FILE it was read from, not the key that
   holds its text — `_eval TEXT NAME` labels the stream `<resolved NAME>`. *)

let t_eval_names_the_source_file () =
  with_tmp_path (fun path ->
      Eval.reset (); boot ();
      let oc = open_out_bin path in output_string oc "_store A 1\n_store B\n"; close_out oc;
      Eval.store "PATH" (seq_of_string path);
      let msg =
        try ignore (Eval.drive_frame0 (Lex.tokenize "_eval _read PATH PATH\n")); "no error was raised"
        with LexError m | ParseError (m, _) | BuildError m | RunError m -> m
      in
      Alcotest.(check bool) ("names the file: " ^ msg) true (contains_sub msg ("<" ^ path ^ ">")))

(* NAME labels the stream on its own: the text need not come from NAME's file, and nothing
   remembers where a string came from. *)

let t_eval_label_is_the_name () =
  Eval.reset (); boot ();
  Eval.store "SRC" (seq_of_string "_store A 1\n_store B\n");
  Eval.store "NAME" (seq_of_string "lib/x.prs");
  let msg =
    try ignore (Eval.drive_frame0 (Lex.tokenize "_eval SRC NAME\n")); "no error was raised"
    with LexError m | ParseError (m, _) | BuildError m | RunError m -> m
  in
  Alcotest.(check bool) ("labelled <lib/x.prs>: " ^ msg) true (contains_sub msg "in <lib/x.prs>")

let t_eval_yields_the_result_and_checks_operands () =
  Eval.reset (); boot ();
  Eval.store "SRC" (seq_of_string "_store A 1\n_add A 41\n");
  Eval.store "NAME" (seq_of_string "x.prs");
  Alcotest.(check string) "the stream's result register" "int:42"
    (val_str (Eval.drive_frame0 (Lex.tokenize "_eval SRC NAME\n")));
  Eval.store "N5" (Val (Int 5));
  expect_run_msg "_eval: expected a string" (fun () -> Eval.drive_frame0 (Lex.tokenize "_eval N5 NAME\n"));
  expect_run_msg "_eval: the name must be a string" (fun () -> Eval.drive_frame0 (Lex.tokenize "_eval SRC N5\n"))

let t_exec_string_is_an_error () =
  Eval.reset (); boot ();
  Eval.store "SRC" (seq_of_string "_store A 1\n");
  expect_run_msg "_exec: expected a macro, got a string" (fun () ->
      Eval.drive_frame0 (Lex.tokenize "_exec SRC\n"));
  Eval.store "N5" (Val (Int 5));
  expect_run_msg "_exec: expected a macro, got a int" (fun () ->
      Eval.drive_frame0 (Lex.tokenize "_exec N5\n"));
  Alcotest.(check bool) "and the text did not run" false (Hashtbl.mem Build.mem "A")

let t_file_read_missing_names_the_path () =
  with_tmp_path (fun path ->
      Eval.reset (); boot ();
      Eval.store "PATH" (seq_of_string path);
      let msg =
        try ignore (Eval.drive_frame0 (Lex.tokenize "_read PATH\n")); "no error was raised"
        with RunError m -> m
      in
      Alcotest.(check bool) "the error names the missing path" true (contains_sub msg path))

let t_file_non_string_path_is_run_error () =
  Eval.reset (); boot ();
  Eval.store "PATH" (Val (Int 5)); (* not a string: neither _read nor _write can use it *)
  Eval.store "CONTENT" (seq_of_string "x");
  expect_run (fun () -> ignore (Eval.drive_frame0 (Lex.tokenize "_read PATH\n")));
  expect_run (fun () -> ignore (Eval.drive_frame0 (Lex.tokenize "_write CONTENT PATH\n")))

(* A file gets the text the stream would show (ADR 0195): a number is written as its digits. *)
let t_file_non_string_content_is_its_text () =
  with_tmp_path (fun path ->
      Eval.reset (); boot ();
      Eval.store "PATH" (seq_of_string path);
      Eval.store "CONTENT" (Val (Int 5));
      ignore (Eval.drive_frame0 (Lex.tokenize "_write CONTENT PATH\n"));
      Alcotest.(check string) "the number's text" "5" (text_of (Eval.drive_frame0 (Lex.tokenize "_read PATH\n"))))

(* --- structured control: _while/_if/_sign (decisions 0024-0027, 0155) ---- *)

let t_whilenz_zero_iterations () =
  run_src (String.concat "\n"
    [ "_store K 0"; "_store HITS 0"
    ; "_while K _macro _store HITS 1 _end"; "" ]);
  Alcotest.(check string) "condition already false ⇒ body never runs"
    "int:0" (val_str (memv "HITS"))

(* Calculators no longer write back (ADR 0072): every counter update needs an explicit _store. *)

let t_whilenz_n_iterations () =
  run_src (String.concat "\n"
    [ "_store K 4"; "_store COUNT 0"
    ; "_while K _macro"
    ; "    _store COUNT _add COUNT 1"
    ; "    _store K _sub K 1"
    ; "_end"; "" ]);
  Alcotest.(check string) "condition checked before every iteration, incl. the last (K=1)"
    "int:4" (val_str (memv "COUNT"))

let t_whilenz_break () =
  run_src (String.concat "\n"
    [ "_store K 5"; "_store COUNT 0"
    ; "_while K _macro"
    ; "    _store COUNT _add COUNT 1"
    ; "    K = 0"       (* break: writing the condition key stops the loop *)
    ; "_end"; "" ]);
  Alcotest.(check string) "writing the condition key inside the body ends the loop after that iteration"
    "int:1" (val_str (memv "COUNT"))

let t_nested_loops_independent () =
  run_src (String.concat "\n"
    [ "_store OUTER 3"; "_store OUTER_HITS 0"
    ; "_while OUTER _macro"
    ; "    _store OUTER_HITS _add OUTER_HITS 1"
    ; "    _store INNER 2"
    ; "    _while INNER _macro"
    ; "        _store INNER _sub INNER 1"
    ; "    _end"
    ; "    _store OUTER _sub OUTER 1"
    ; "_end"; "" ]);
  Alcotest.(check string) "the inner loop's own termination does not end the outer loop"
    "int:3" (val_str (memv "OUTER_HITS"))

(* `_if V T E` (ADR 0155): the branch runs as an activation and its result is the op's. *)
let t_if_branches () =
  run_src (String.concat "
"
    [ "_store A _if 2 _macro 10 _end _macro 20 _end"
    ; "_store B _if 0 _macro 10 _end _macro 20 _end"
    ; "_store C _if 0 _macro 10 _end NIL"
    ; "_store D _if _sub 0 1 _macro _store HIT 1 _end NIL"; "" ]);
  Alcotest.(check string) "non-zero runs T" "int:10" (val_str (memv "A"));
  Alcotest.(check string) "zero runs E" "int:20" (val_str (memv "B"));
  Alcotest.(check string) "a NIL branch yields Nil" "nil" (val_str (memv "C"));
  Alcotest.(check string) "a negative value is true" "int:1" (val_str (memv "HIT"))

let t_if_condition_not_numeric () =
  expect_run (fun () -> run_src "_if NIL NIL NIL
")

let t_sign () =
  run_src (String.concat "
"
    [ "_store N _sign _sub 0 7"; "_store Z _sign 0"; "_store P _sign 7"; "_store F _sign _float 5 _sub 0 1"; "" ]);
  Alcotest.(check string) "negative" "int:-1" (val_str (memv "N"));
  Alcotest.(check string) "zero" "int:0" (val_str (memv "Z"));
  Alcotest.(check string) "positive" "int:1" (val_str (memv "P"));
  Alcotest.(check string) "a float" "int:1" (val_str (memv "F"));
  expect_run (fun () -> run_src "_sign NIL
")
  (* NaN via inf - inf: _float with an out-of-range exponent is infinity *)
  ; run_src "_store INF _float 1 400
_store NAN _sub INF INF
"
  ; expect_run (fun () -> run_src "_sign NAN
")

let t_loop_condition_not_numeric () =
  expect_run (fun () ->
      run_src (String.concat "\n"
        [ "_store K NIL"; "_while K _macro _end"; "" ]))

(* Same identity check as [t_inline_build_once], but for a loop-body operand: the inline
   `_macro … _end` second operand of a loop op is built once (memoised) and reactivated, not
   rebuilt, across iterations (ADR 0010). Since T-003 that operand is an ordinary [NBuild] — the
   memoisation is the same machinery expression position always used, not a second one. *)

let t_loop_body_build_once () =
  match Parse.parse_expr (prelude_grammar ()) (Lex.tokenize "_while K _macro _end") with
  | NRule ({ head = "_while"; _ }, [ _; BVal (_, NRule ({ head = "_macro"; _ }, [ BVal (_, (NBuild _ as m)) ])) ]) ->
      let idof = function Macro mm -> mm.id | _ -> -1 in
      let id1 = idof (Eval.value_of m) in
      let id2 = idof (Eval.value_of m) in
      Alcotest.(check int) "same loop-body operand ⇒ same identity across reactivations" id1 id2
  | _ -> Alcotest.fail "expected a _while expression with an inline macro operand"

(* The REPL foundation: drive_frame0 evaluates a batch against persisting state and returns the
   result register; a later batch (no Eval.reset) sees the earlier dict. *)

let t_drive_persistence () =
  Eval.reset ();
  boot ();
  let run s = Eval.drive_frame0 (Lex.tokenize s) in
  ignore (run "_store x 10");
  let r = run "_store x _add x 5" in
  Alcotest.(check string) "dict persists across batches" "int:15" (val_str (memv "x"));
  Alcotest.(check string) "drive_frame0 returns the result register" "int:15" (val_str r)

(* A one-rule nud with an `_opt [ plus _bind B ]` tail, both slots observable in the dict:
   present ⇒ B binds the value, absent ⇒ B binds Nil (AD-2). MARK_M copies the slots out
   into the dict before the activation ends. *)

let opt_prelude =
  String.concat "\n"
    [ "_store MARK_M _macro
_store GOT_A A
_store GOT_B B
_end"
    ; "_activate _rule 10 _pattern _word mark _bind A _opt _word plus _bind B _end _end MARK_M"
    ; ""
    ]

let run_opt extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (opt_prelude ^ extra))

let t_opt_present () =
  run_opt "mark 5 plus 7";
  Alcotest.(check string) "leading slot bound" "int:5" (val_str (memv "GOT_A"));
  Alcotest.(check string) "opt present ⇒ B bound" "int:7" (val_str (memv "GOT_B"))

let t_opt_absent () =
  run_opt "mark 5";
  Alcotest.(check string) "leading slot bound" "int:5" (val_str (memv "GOT_A"));
  Alcotest.(check string) "opt absent ⇒ B is Nil" "nil" (val_str (memv "GOT_B"))

(* A slot-led `_opt` with a FOLLOW of its own (`]`) looks past a newline: the terminal must still
   come, so the construct is open and the line break is layout. Without one the newline ends the
   unit, as before. *)

let bracket_prelude =
  String.concat "\n"
    [ "_store BR_M _macro _store GOT_X X _end"
    ; "_activate _rule 10 _pattern _word br _opt _bind X _end _word rb _end BR_M"
    ; "_store TL_M _macro _store GOT_Y Y _end"
    ; "_activate _rule 10 _pattern _word tl _opt _bind Y _end _end TL_M"
    ; ""
    ]

let t_opt_gate_looks_past_a_newline_inside_brackets () =
  let run src = Eval.reset (); boot (); Eval.run_toplevel (Lex.tokenize (bracket_prelude ^ src)) in
  run "br\n\n5\nrb";
  Alcotest.(check string) "the slot is read on a later line" "int:5" (val_str (memv "GOT_X"));
  run "br\nrb";
  Alcotest.(check string) "the FOLLOW on the next line leaves it absent" "nil" (val_str (memv "GOT_X"));
  run "_store GOT_Y 0\ntl\n7";
  Alcotest.(check string) "without a FOLLOW the newline still ends the unit" "nil" (val_str (memv "GOT_Y"))

(* --- _alt and the binder's no-overwrite rule (T-044) ----------------------- *)

let alt_prelude =
  String.concat "\n"
    [ "_store PK_M _macro _store GOT X _end"
    ; "_activate _rule 10 _pattern _word pk _alt _pattern _word a _bind X _end _pattern _word b _bind X _end _end _end PK_M"
    ; ""
    ]

let mk_prelude =
  String.concat "
"
    [ "_store MK_M _macro _store GOT X _end"
    ; "_activate _rule 10 _pattern _word mk _bind X _opt _word with _bind X _end _end MK_M"
    ; ""
    ]

let run_alt ?(prelude = alt_prelude) extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (prelude ^ extra))

let t_alt_shared_dst () =
  run_alt "pk a 3";
  Alcotest.(check string) "a shared dst binds the first branch's value" "int:3" (val_str (memv "GOT"));
  run_alt "pk b 7";
  Alcotest.(check string) "and the second branch's" "int:7" (val_str (memv "GOT"))

let t_absent_opt_does_not_overwrite () =
  run_alt ~prelude:mk_prelude "mk 5";
  Alcotest.(check string) "an absent _opt slot keeps the present slot of its dst" "int:5"
    (val_str (memv "GOT"));
  run_alt ~prelude:mk_prelude "mk 5 with 7";
  Alcotest.(check string) "two present scalar slots: the last wins" "int:7" (val_str (memv "GOT"))

(* A `[ … ]` list literal via `_rep _collect _bind E _end`: the collect slot E binds a VList of the
   space-separated element values (empty for `[ ]`). *)

let rep_prelude =
  String.concat "\n"
    [ "_store LIST_M _macro E _end"
    ; "_activate _rule 90 _pattern _word [ _rep _collect _bind E _end _word ] _end LIST_M"
    ; ""
    ]

let run_rep extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (rep_prelude ^ extra))

let t_rep_many () =
  run_rep "_store E [ 1 2 3 ]";
  Alcotest.(check string) "3 elements ⇒ sequence of length 3" "seq(nil) = [ 1 2 3 ]" (Oracle.value_str (memv "E"))

let t_rep_one () =
  run_rep "_store E [ 5 ]";
  Alcotest.(check string) "1 element" "seq(nil) = [ 5 ]" (Oracle.value_str (memv "E"))

let t_rep_empty () =
  run_rep "_store E [ ]";
  Alcotest.(check string) "0 elements ⇒ empty sequence" "seq(nil) = [  ]" (Oracle.value_str (memv "E"))

(* ADR 0147: a slot-led `_rep` a terminal must follow runs across line ends; one at the pattern's
   end still stops at the newline. *)
let t_rep_lines () =
  run_rep "_store E [\n  1 2\n  3\n]";
  Alcotest.(check string) "closed: the newline continues" "seq(nil) = [ 1 2 3 ]" (Oracle.value_str (memv "E"));
  run_rep "_activate _rule 90 _pattern _word all _rep _collect _bind E _end _end LIST_M\n_store E all 1 2\n_store F 3";
  Alcotest.(check string) "open: the newline ends it" "seq(nil) = [ 1 2 ]" (Oracle.value_str (memv "E"))

(* ADR 0068: the strict list grammar. A leading slot-led `_opt` collects the first element (if
   any), then a `_rep` requires a `,` before every further one — so the comma is a mandatory
   separator, not optional sugar. This overturns what this test asserted before P3 (trailing
   comma "tolerated"): it is now a ParseError, same as a missing comma. *)

let comma_prelude =
  String.concat "\n"
    [ "_store LIST_M _macro E _end"
    ; "_activate _rule 90 _pattern _word [ _opt _collect _bind E _end _rep _word , _collect _bind E _end \
       _word ] _end LIST_M"
    ; ""
    ]

let run_comma extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (comma_prelude ^ extra))

let t_rep_comma () =
  run_comma "_store E [ 1 , 2 , 3 ]";
  Alcotest.(check string) "comma-separated ⇒ sequence of length 3" "seq(nil) = [ 1 2 3 ]" (Oracle.value_str (memv "E"));
  expect_parse (fun () -> run_comma "_store E [ 7 , 8 , ]")

(* P2 (spec_follow-gate.md delta 5): `_collect _bind X` in scalar position — outside any `_rep` —
   binds a one-element sequence when present. Absent (inside an `_opt`) binds the empty sequence,
   matching what walk_rep already does for zero iterations (ADR 0066). *)

let scalar_collect_prelude =
  String.concat "\n"
    [ "_store TAG_M _macro X _end"
    ; "_store OPTTAG_M _macro Y _end"
    ; "_activate _rule 90 _pattern _word tag _collect _bind X _end TAG_M"
    ; "_activate _rule 90 _pattern _word opttag _opt _collect _bind Y _end _end OPTTAG_M"
    ; ""
    ]

let run_scalar_collect extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (scalar_collect_prelude ^ extra))

let t_scalar_collect_present () =
  run_scalar_collect "_store X tag 9";
  Alcotest.(check string) "present scalar-position collect ⇒ one-element sequence"
    "seq(nil) = [ 9 ]" (Oracle.value_str (memv "X"))

let t_scalar_collect_absent () =
  run_scalar_collect "_store Y opttag";
  Alcotest.(check string) "absent (inside _opt) ⇒ empty sequence"
    "seq(nil) = [  ]" (Oracle.value_str (memv "Y"))

(* P2 delta 6: two collect slots sharing one `dst` concatenate in pattern order — the eval.ml
   NRule binder groups `Collect resolutions by dst instead of letting the last one win. Two
   distinct values pin down the order (1 before 2, not 2 before 1). *)

let concat_dst_prelude =
  String.concat "\n"
    [ "_store TAG_M _macro X _end"
    ; "_activate _rule 90 _pattern _word tag _collect _bind X _word mid _collect _bind X _end TAG_M"
    ; ""
    ]

let t_collect_concat_by_dst () =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (concat_dst_prelude ^ "_store X tag 1 mid 2"));
  Alcotest.(check string) "two collect slots sharing dst concatenate in pattern order"
    "seq(nil) = [ 1 2 ]" (Oracle.value_str (memv "X"))

(* P1b: a slot-led trailing `_opt`'s own FOLLOW is `None` (its pattern tail is empty), so it must
   inherit the enclosing slot's FOLLOW via [pstate.pending] rather than degenerate to "always
   enter" — the gap P1's `follow_of` (purely static, local to one pattern) could not close.
   SEQ_M mirrors ProScript's `;` rule; BLOCK_M mirrors `{ … }`, whose INNER slot's own FOLLOW is
   `}` and must be pushed onto [pending] before SEQ_M (and any of its recursive applications) is
   parsed inside it. *)

let follow_gate_prelude =
  String.concat "\n"
    [ "_store SEQ_M _macro _store GOT_REST REST _end"
    ; "_store BLOCK_M _macro _end"
    ; "_activate _ruleright 0 _pattern _bind STMT _word ; _opt _bind REST _end _end SEQ_M"
    ; "_activate _rule 90 _pattern _word { _bind INNER _word } _end BLOCK_M"
    ; ""
    ]

let run_follow_gate extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (follow_gate_prelude ^ extra))

(* Enclosed, trailing `;`: REST's own FOLLOW is `None` (nothing after it in SEQ_M's pattern), but
   `}` is on [pending] from BLOCK_M's INNER slot, so the gate reads "next is `}`" ⇒ absent — `}`
   itself is left for BLOCK_M's own [PTerm] to consume, not swallowed as if REST were present. *)

let t_follow_gate_enclosed_absent () =
  run_follow_gate "{ 1 ; 2 ; }";
  Alcotest.(check string) "innermost REST absent ⇒ Nil" "nil" (val_str (memv "GOT_REST"))

(* The same pattern at true top level: [pending] is empty (nothing pushed — there is no enclosing
   slot), so the gate falls back exactly to P1's "enter iff a token is left". *)

let t_follow_gate_top_level_absent () =
  run_follow_gate "1 ; 2 ;";
  Alcotest.(check string) "top-level REST absent at end of unit ⇒ Nil" "nil" (val_str (memv "GOT_REST"))

(* Enclosed, with a real value before the closing `}`: the gate must still enter when the next
   token is neither the unit's end nor the pending `}`. A single level (no nested SEQ_M
   application) keeps REST's binding from being overwritten by a recursive activation's own
   store, so the dict value is unambiguous. *)

let t_follow_gate_enclosed_present () =
  run_follow_gate "{ 1 ; 3 }";
  Alcotest.(check string) "REST present ⇒ bound, not swallowed as absent" "int:3" (val_str (memv "GOT_REST"))

(* --- places (ADR 0128, T-014) ---------------------------------------------- *)

let ints xs = seq_of_list TNil (List.map (fun i -> Val (Int i)) xs)
let matrix () = seq_of_list TNil [ ints [ 1; 2 ]; ints [ 3; 4 ] ]
let int_seq v = match v with VSeq (_, s) -> List.map val_str (Eval.seq_list s) | _ -> [ val_str v ]

let t_place_coerce_path () =
  Eval.reset ();
  Eval.store "L" (ints [ 10; 20; 30 ]);
  Alcotest.(check string) "TNil reads a place with a path" "int:20"
    (val_str (Eval.coerce TNil (pk ~path:[ 1 ] "L")));
  Alcotest.(check string) "TPlace keeps a path" "place:L[1]"
    (val_str (Eval.coerce TPlace (pk ~path:[ 1 ] "L")))

let t_place_read_nested () =
  Eval.reset ();
  Eval.store "M" (matrix ());
  Alcotest.(check string) "m[1][0]" "int:3" (val_str (Eval.coerce TNil (pk ~path:[ 1; 0 ] "M")));
  Alcotest.(check (list string)) "m[1]" [ "int:3"; "int:4" ]
    (int_seq (Eval.coerce TNil (pk ~path:[ 1 ] "M")));
  expect_run (fun () -> Eval.coerce TNil (pk ~path:[ 2 ] "M"))

let t_place_nth_extends () =
  fresh ();
  Eval.store "M" (matrix ());
  (* a key HOLDING a place, as a raw-bound getter lead does *)
  Eval.store "A" (pk "M");
  Alcotest.(check string) "a held place extends" "place:M[1]" (val_str (eb "_nth A 1"));
  Eval.store "B" (eb "_nth A 1");
  Alcotest.(check string) "a held extended place extends again" "place:M[1][0]" (val_str (eb "_nth B 0"));
  Alcotest.(check string) "and reads nothing, so an out-of-range index is still a place"
    "place:M[9]" (val_str (eb "_nth A 9"))

let t_place_nth_on_value () =
  fresh ();
  Eval.store "L" (ints [ 10; 20 ]);
  Alcotest.(check string) "a call result is a sequence value, so its element comes back as is" "int:30"
    (val_str (eb "_nth _append L 30 2"));
  Alcotest.(check string) "a key holding a list yields the element's place" "place:L[1]"
    (val_str (eb "_nth L 1"));
  expect_run (fun () -> eb "_nth L 2")

(* ADR 0171: core writes one element as `_store _nth X I V`, no rule needed *)
let t_place_nth_store () =
  fresh ();
  Eval.store "L" (ints [ 10; 20; 30 ]);
  ignore (eb "_store _nth L 1 99");
  Alcotest.(check (list string)) "L[1] written" [ "int:10"; "int:99"; "int:30" ] (int_seq (memv "L"));
  Eval.store "M" (matrix ());
  ignore (eb "_store _nth _nth M 1 0 7");
  Alcotest.(check string) "a nested path writes the inner row" "int:7"
    (val_str (Eval.coerce TNil (pk ~path:[ 1; 0 ] "M")));
  ignore (eb "_store _nth _get _word L 0 5");
  Alcotest.(check (list string)) "a _get operand is the same place" [ "int:5"; "int:99"; "int:30" ]
    (int_seq (memv "L"));
  Eval.store "K" (Val (Int 1));
  Eval.store "R" (seq_of_list TNil [ pk "K" ]);
  Alcotest.(check string) "a raw-key element is yielded as its key" "place:K" (val_str (eb "_nth R 0"))

let t_place_store_one () =
  fresh ();
  Eval.store "L" (ints [ 10; 20; 30 ]);
  Eval.store "P" (pk ~path:[ 1 ] "L");
  ignore (eb "_store _get P 99");
  Alcotest.(check (list string)) "L[1] replaced" [ "int:10"; "int:99"; "int:30" ] (int_seq (memv "L"))

let t_place_store_two () =
  fresh ();
  let m = matrix () in
  Eval.store "M" m;
  let inner = Eval.coerce TNil (pk ~path:[ 1 ] "M") in
  Eval.store "P" (pk ~path:[ 1; 0 ] "M");
  ignore (eb "_store _get P 7");
  Alcotest.(check (list string)) "inner row rewritten" [ "int:7"; "int:4" ]
    (int_seq (Eval.coerce TNil (pk ~path:[ 1 ] "M")));
  Alcotest.(check (list string)) "the other row is untouched" [ "int:1"; "int:2" ]
    (int_seq (Eval.coerce TNil (pk ~path:[ 0 ] "M")));
  Alcotest.(check (list string)) "a value taken earlier is untouched (value semantics)"
    [ "int:3"; "int:4" ] (int_seq inner)

let t_place_store_errors () =
  fresh ();
  Eval.store "M" (matrix ());
  Eval.store "S" (seq_of_string "abc");
  Eval.store "P" (pk ~path:[ 5 ] "M");
  expect_run (fun () -> eb "_store _get P 1");
  Eval.store "P" (pk ~path:[ 1; 9 ] "M");
  expect_run (fun () -> eb "_store _get P 1");
  Eval.store "P" (pk ~path:[ 0; 0; 0 ] "M");
  expect_run (fun () -> eb "_store _get P 1");
  Eval.store "P" (pk ~path:[ 1 ] "S");
  expect_run (fun () -> eb "_store _get P _nth M 0");
  Alcotest.(check string) "a failed write leaves the target alone" "string = abc" (Oracle.value_str (memv "S"))

let t_place_bare_key_ops () =
  fresh ();
  Eval.store "L" (ints [ 1; 2 ]);
  Eval.store "P" (pk ~path:[ 0 ] "L");
  expect_run_msg "expected a bare key" (fun () -> eb "_del _get P");
  expect_run_msg "expected a bare key" (fun () -> eb "_local _get P 1");
  expect_run_msg "_exec: expected a macro" (fun () -> eb "_exec _get P")

(* `put X I V` writes element I of X through a raw-bound place: `_store` on a `_nth` place, the way
   ProScript's setter does (ADR 0128). *)
let put_rule = "_activate _rule 5 _pattern _word put _bindraw PUT_S _bind PUT_I _bind PUT_V _end _macro _store _nth PUT_S PUT_I PUT_V _end
"

(* An effect op's target is whatever evaluates to a place (behaviour/prelude.md): a computed place is
   legal, it is evaluated once, and a non-place names its sort. *)
let t_target_is_an_evaluated_place () =
  run_rep
    (String.concat "\n"
       [ "_store S [ 10 20 30 ]"; "_store C 0"
       ; "_store M _macro"; "    _store C _add C 1"; "    _get _word S"; "_end"
       ; "_store _exec M 5"
       ; "_store _exec _macro _get _word A _end 7"; "" ]);
  Alcotest.(check int) "the target operand ran once" 1
    (match memv "C" with Val (Int i) -> i | _ -> -1);
  Alcotest.(check string) "_store wrote through the computed place S" "int:5" (val_str (memv "S"));
  Alcotest.(check string) "_store wrote through the computed place" "int:7" (val_str (memv "A"));
  Eval.store "A" (Val (Int 2));
  expect_run_msg "expected a place, got a int" (fun () -> eb "_store 5 1");
  expect_run_msg "expected a place, got a float" (fun () -> eb "_store _float A 0 1");
  Alcotest.(check string) "a cast is no target, A untouched" "int:2" (val_str (memv "A"))

(* `getl X` binds X raw, so SEQ holds a place and `_nth SEQ 1` extends it, as ProScript's getter does. *)
let getl_rule = "_activate _rule 5 _pattern _word getl _bindraw SEQ _end _macro _nth SEQ 1 _end
"

let t_place_lifetime_local () =
  run_rep (getl_rule ^ "_store M _scope _macro
_local T [ 1 2 ]
getl T
_end
_store R _exec M
");
  Alcotest.(check string) "a block-local place is read through" "int:2" (val_str (memv "R"))

let t_place_lifetime_outer () =
  run_rep (getl_rule ^ "_store T [ 1 2 ]
_store M _macro
getl T
_end
_store N _scope _macro
_local U 5
_get _word U
_end
");
  Alcotest.(check string) "an outer key's place comes back intact" "place:T[1]" (val_str (eb "_exec M"));
  Alcotest.(check string) "an empty path is a key value and stays" "place:U" (val_str (eb "_exec N"))

(* --- sequence core: _len/_nth/_append (ADR 0036-0038) -------------- *)

(* The `[ … ]` literal is what builds a sequence at all, so these run on the rep prelude. *)

let run_seq extra = run_rep ("_store S [ 10 20 30 ]\n" ^ extra)

(* _len/_nth are calculators now (ADR 0072): they yield, they don't write back — explicit _store. *)

let t_seq_read () =
  run_seq "_store A S\n_store A _nth A 1\n_store N S\n_store N _len N\n";
  Alcotest.(check string) "_nth reads through the first operand" "int:20" (val_str (memv "A"));
  Alcotest.(check string) "_len measures" "int:3" (val_str (memv "N"))

let t_seq_len_of_scalar () =
  run_seq "_store K 7\n_store K _len K\n";
  Alcotest.(check string) "a number has length 1, it is not an error" "int:1" (val_str (memv "K"))

(* `_len` takes a sequence, a number or a char; every other sort is a RunError naming itself. *)

let t_seq_len_domain () =
  run_seq "_store K _len _char 65
_store N _len _word abc
";
  Alcotest.(check string) "a char has length 1" "int:1" (val_str (memv "K"));
  Alcotest.(check string) "a string has its length" "int:3" (val_str (memv "N"));
  expect_run_msg "_len: expected a sequence or a scalar, got a nil" (fun () -> run_seq "_store K _len NIL
");
  expect_run_msg "got a nil" (fun () -> run_seq "_store Z NIL
_store K _len Z
");
  expect_run_msg "got a macro" (fun () -> run_seq "_store K _len _macro _end
");
  expect_run_msg "got a pattern" (fun () -> run_seq "_store K _len _pattern _word a _end
")

(* …but it has no element to read: `_nth` rejects it — the error a `for` over a scalar dies on. *)

let t_seq_nth_of_scalar () =
  let msg = try run_seq "_store K 5
_store K _nth K 0
"; "" with RunError m -> m in
  Alcotest.(check bool) "_nth names what it needed" true
    (String.starts_with ~prefix:"expected a sequence" msg)

(* The property a pointer representation would break: the source binding must not move.
   a write goes through a place (`_store` on `_nth`); _append is a calculator, so it needs _store. *)

let t_seq_value_semantics () =
  run_seq (put_rule ^ "_store B S\nput B 0 99\n_store C S\n_store C _append C 40\n");
  Alcotest.(check string) "a write through a place produced a new sequence" "seq(nil) = [ 99 20 30 ]"
    (Oracle.value_str (memv "B"));
  Alcotest.(check string) "_append produced a new sequence" "seq(nil) = [ 10 20 30 40 ]"
    (Oracle.value_str (memv "C"));
  Alcotest.(check string) "and the original is untouched by both" "seq(nil) = [ 10 20 30 ]"
    (Oracle.value_str (memv "S"))

let t_seq_bounds () =
  expect_run (fun () -> run_seq "_store A S\n_nth A 3\n");
  expect_run (fun () -> run_seq "_store A S\n_nth A -1\n");
  (* _append is the only way to grow: a write past the end is an error, not an extension *)
  expect_run (fun () -> run_seq (put_rule ^ "_store B S\nput B 3 99\n"));
  expect_run (fun () -> run_seq "_store K 7\n_nth K 0\n")

(* `_binddefer` at eval level: the slot binds a *macro* built from the consumed slice rather than
   the slice's value, so the rule body decides whether to run it. `lazily X` never touches X;
   `eagerly X` (plain `_bind`) does — and blows up on an undefined key, which is the contrast. *)

let defer_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_store LAZY_M _macro _store GOT_D D _end"
    ; "_activate _rule 30 _pattern _word lazily _binddefer D _end LAZY_M"
    ; "_activate _rule 30 _pattern _word eagerly _bind V _end NOOP_M"
    ; ""
    ]

let run_defer extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (defer_prelude ^ extra))

let t_defer_binds_macro () =
  run_defer "lazily UNDEFINED_KEY";
  (* bound without ever dereferencing the operand: a plain _bind slot would have raised here *)
  Alcotest.(check string) "deferred slot holds a macro" "macro"
    (match memv "GOT_D" with Macro _ -> "macro" | v -> val_str v)

(* The trailing " in top-level" is the §10 frame-chain context (ADR 0032). It is *only* the top
   level here: slot binding resolves before the rule macro is activated (§6.3), so no macro frame
   is on the stack yet. [t_error_context_chain] covers the nested case. The "(line N)" between the
   two is the source line of the failing unit (ADR 0048); N is derived from [defer_prelude] rather
   than written out, so growing the fixture does not break this. *)

let t_defer_not_evaluated () =
  let n = 1 + List.length (String.split_on_char '\n' defer_prelude) - 1 in
  Alcotest.check_raises "a strict slot derefs (and fails) where a deferred one does not"
    (RunError (Printf.sprintf "UNDEFINED_KEY: undefined key (line %d) in top-level" n))
    (fun () -> run_defer "eagerly UNDEFINED_KEY")

(* An explicit inline `_macro … _end` passes through a deferred slot untouched (no double wrap),
   so a deferred slot accepts both the sugared and the explicit form. *)

let t_defer_explicit_macro_passthrough () =
  run_defer "lazily _macro 42 _end";
  match memv "GOT_D" with
  | Macro m -> Alcotest.(check string) "no extra _macro wrapper" "num" (
      match m.toks with [| { k = TNum _; _ } |] -> "num" | _ -> "wrapped")
  | v -> Alcotest.fail ("expected a macro, got " ^ val_str v)

(* Inline `_macro` (P4): a bootstrap with `=` installed, so `M = _macro …` reaches the Pratt
   parser and its RHS is an inline NBuild — built without pre-binding, then executable. *)

let inline_prelude =
  String.concat "\n"
    [ "_store ASSIGN_M _macro
_store _get VAR VAL
VAL
_end"
    ; "_activate _ruleright 0 _pattern _bindtype 1 VAR _word = _bind VAL _end ASSIGN_M"
    ; ""
    ]

let run_inline extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize (inline_prelude ^ extra))

let t_inline_assign_rhs () =
  run_inline (String.concat "\n" [ "_store M _macro _store ACC 42 _end"; "_exec M"; "" ]);
  (match memv "M" with Macro _ -> () | v -> Alcotest.failf "M should be a macro, got %s" (val_str v));
  Alcotest.(check string) "inline macro RHS bound without pre-binding, then executable"
    "int:42" (val_str (memv "ACC"))

(* Build-once: the SAME NBuild node keeps one identity across activations (warm cache); two
   DISTINCT nodes over the same source get distinct identities (ADR 0010). *)

let t_inline_build_once () =
  Eval.reset ();
  boot ();
  let idof = function Macro m -> m.id | _ -> -1 in
  let node = Parse.parse_expr !Grammar.current (Lex.tokenize "_macro _end") in
  let id1 = idof (Eval.eval_node node) in
  let id2 = idof (Eval.eval_node node) in
  Alcotest.(check int) "same NBuild node ⇒ same identity (build-once)" id1 id2;
  let other = Parse.parse_expr !Grammar.current (Lex.tokenize "_macro _end") in
  Alcotest.(check bool) "a distinct NBuild node ⇒ a fresh identity" true
    (idof (Eval.eval_node other) <> id1)

(* ADR 0031: an inline macro freezes the grammar it was PARSED under, not the one current when it
   happens to be built. Inside a macro body a unit is parsed under the frame grammar at that unit
   (live bodies, ADR 0108): the rule installed by the earlier body unit is in it, so the inline
   macro's cap is the grammar version that rule created, newer than the outer macro's. *)

let t_inline_cap_is_parse_time () =
  Eval.reset ();
  boot ();
  let src =
    String.concat "\n"
      [ "_store NOOP_M _macro _end"
      ; "_store HOLD_M _macro _store GOT_SLOT SLOT _end"
      ; "_activate _rule 95 _pattern _word hold _bindtype 2 SLOT _end HOLD_M"
      ; "_store OUTER _macro"
      ; "_activate _rule 30 _pattern _word zzz _end NOOP_M" (* runs on activation ⇒ bumps gv mid-body *)
      ; "hold _macro _end" (* inline macro, built only when execution reaches it *)
      ; "_end"
      ; "_exec OUTER"
      ; ""
      ]
  in
  Eval.run_toplevel ((Lex.tokenize src));
  let capv k = match memv k with Macro m -> m.cap.v | v -> Alcotest.failf "%s: not a macro (%s)" k (val_str v) in
  Alcotest.(check bool) "the body's own unit moved the grammar after OUTER was defined" true
    ((!Grammar.current).v > capv "OUTER");
  Alcotest.(check int) "inline macro captured the frame grammar at its own unit"
    (!Grammar.current).v (capv "GOT_SLOT")

(* ADR 0032: a RunError names the frame chain it was raised in. Two nested activations ⇒ both
   body_ids appear, innermost first, with the top level last. The ids themselves are allocation
   order and would make this test a churn magnet, so only the shape is asserted. *)

let t_error_context_chain () =
  Eval.reset ();
  boot ();
  let src =
    String.concat "\n"
      [ "_store INNER _macro _add MISSING 1 _end"; "_store OUTER _macro _exec INNER _end"; "_exec OUTER"; "" ]
  in
  let msg =
    try Eval.run_toplevel (Lex.tokenize src); "no error was raised" with RunError m -> m
  in
  let count_macros =
    String.split_on_char '#' msg |> List.length |> fun n -> n - 1
  in
  (* line 3 is `_exec OUTER` — the top-level unit that failed, not the line inside INNER's body:
     a lazily-parsed body reports its activation site (ADR 0048). *)
  Alcotest.(check bool) "keeps the original message" true
    (String.length msg > 0
     && String.starts_with ~prefix:"MISSING: undefined key (line 3) in " msg);
  Alcotest.(check int) "both activation frames are named" 2 count_macros;
  Alcotest.(check bool) "top level is the outermost link" true
    (String.ends_with ~suffix:"<- top-level" msg);
  (* ADR 0050: each link also names the line its body was WRITTEN on — INNER on line 1, OUTER on
     line 2, innermost first. The ids stay unasserted (allocation order), the lines do not. *)
  Alcotest.(check bool) "each macro names its definition line" true
    (String.length msg > 0
     && (let has s =
           let n = String.length msg and k = String.length s in
           let rec go i = i + k <= n && (String.sub msg i k = s || go (i + 1)) in
           go 0
         in
         has "(line 1) <- " && has "(line 2) <- top-level"))

(* ADR 0048/0049, 0166: a ParseError names the offending token and the line the token was lexed
   on — which for a lazily-parsed macro body is the line INSIDE the body (3), not the activation
   site (6). The message ends in that position and carries no note about a lazy parse: the macro
   chain of a RunError is where a body is named. *)

let t_parse_error_points_into_lazy_body () =
  Eval.reset ();
  boot ();
  let src =
    String.concat "\n"
      [ "_store BAD _macro"; "  _store a 1"; "  _notacoreop a"; "  a"; "_end"; "_exec BAD"; "" ]
  in
  let msg =
    try Eval.run_toplevel (Lex.tokenize src); "no error was raised" with ParseError (m, _) -> m
  in
  Alcotest.(check string) "names the token and its true line"
    "trailing token \"a\" after expression unit (line 3)" msg

(* The unit-level line is a *fallback*: it is appended only when the message carries no better
   position of its own, so a token-precise error never gains a second, coarser one. *)

let t_error_line_not_doubled () =
  Eval.reset ();
  boot ();
  let msg =
    try Eval.run_toplevel (Lex.tokenize "_store a 1\na b c\n"); "" with ParseError (m, _) -> m
  in
  let count_lines =
    let n = String.length msg and p = "(line " in
    let k = String.length p in
    let rec cnt i acc =
      if i + k > n then acc else cnt (i + 1) (if String.sub msg i k = p then acc + 1 else acc)
    in
    cnt 0 0
  in
  Alcotest.(check int) "exactly one position in the message" 1 count_lines

(* ADR 0054: [drive_frame0]'s fallback position names the source, once given one. *)

let t_error_names_src () =
  Eval.reset ();
  boot ();
  let msg =
    try Eval.run_toplevel ~src:"x.prs" (Lex.tokenize ~src:"x.prs" "a b c\n"); ""
    with ParseError (m, _) -> m
  in
  Alcotest.(check bool) "message names both the line and the source" true
    (let n = String.length msg and s = "(line 1 in x.prs)" in
     let k = String.length s in
     let rec has i = i + k <= n && (String.sub msg i k = s || has (i + 1)) in
     has 0)

(* Regression: without ~src (default ""), the fallback position is unchanged from before P2. *)

let t_error_no_src_unchanged () =
  Eval.reset ();
  boot ();
  let msg =
    try Eval.run_toplevel (Lex.tokenize "a b c\n"); "" with ParseError (m, _) -> m
  in
  Alcotest.(check bool) "no source name in the fallback position" true
    (let n = String.length msg and s = "(line 1)" in
     let k = String.length s in
     let rec has i = i + k <= n && (String.sub msg i k = s || has (i + 1)) in
     has 0)

(* _exec on a Nil-valued key is a no-op (ADR 0015): no error, execution continues. This is what
   lets a single if-rule `_exec` an absent (_opt → Nil) else-branch unconditionally. *)

let t_exec_nil_noop () =
  run_src (String.concat "\n" [ "_store E NIL"; "_exec E"; "_store DONE 1"; "" ]);
  Alcotest.(check string) "_exec Nil does nothing and does not abort the run"
    "int:1" (val_str (memv "DONE"))

(* Macro activation is `_exec`'s one remaining job. *)

let t_exec_macro_still_activates () =
  run_src (String.concat "\n" [ "_store M _macro _store DONE 1 _end"; "_exec M"; "" ]);
  Alcotest.(check string) "_exec on a macro still activates it"
    "int:1" (val_str (memv "DONE"))

(* --- _eval: the core of import (ADR 0053) ----------------------------------
   `_eval TEXT NAME` decodes, tokenizes and drives it live, unit-by-unit — a nested TOP LEVEL,
   not a macro body. That distinction is the whole point: [ensure_body] parses a macro body whole
   under the grammar frozen at first activation (ADR 0031), so a rule installed inside it would
   never apply to the body's own later units. Driving live sidesteps that entirely. *)

let count_sub s sub =
  let n = String.length s and k = String.length sub in
  let rec go i acc = if i + k > n then acc else go (i + 1) (if String.sub s i k = sub then acc + 1 else acc) in
  go 0 0

let exec_str src =
  Eval.reset (); boot ();
  Eval.store "SRC" (seq_of_string src);
  Eval.store "NAME" (seq_of_string "t.prs");
  Eval.run_toplevel (Lex.tokenize "_eval SRC NAME\n")

let hash_rule =
  (* the sum goes into a dict key: the rule's slots die with its activation *)
  [ "_store HASH_M _macro _store LIBSUM _add LACC LOP _end"
  ; "_activate _rule 60 _pattern _bind LACC _word # _bind LOP _end HASH_M" ]

(* The core of ADR 0053: a rule installed by an earlier unit of the driven string is already live
   for a LATER unit of that same string — exactly the half a macro-body _exec could never give. *)

let t_eval_installs_grammar_live () =
  exec_str (String.concat "\n" (hash_rule @ [ "3 # 4"; "" ]));
  Alcotest.(check string) "the later unit already parses under the rule its own earlier unit installed"
    "int:7" (val_str (memv "LIBSUM"))

(* And the installed rule keeps applying afterward to the CALLING stream's own later units —
   behaviour delta 5: dict/grammar/body-id counter are shared state, not stacked/restored. *)

let t_eval_grammar_persists_to_caller () =
  Eval.reset (); boot ();
  Eval.store "SRC" (seq_of_string (String.concat "\n" (hash_rule @ [ "" ])));
  Eval.store "NAME" (seq_of_string "t.prs");
  Eval.run_toplevel (Lex.tokenize (String.concat "\n" [ "_eval SRC NAME"; "5 # 6"; "" ]));
  Alcotest.(check string) "the caller's own later unit uses the rule the eval'd string installed"
    "int:11" (val_str (memv "LIBSUM"))

(* Regression against double decoration. A RunError raised while driving the string names its line
   AND source (the `<NAME>` label), and the §10 frame chain —
   formatted once, where the error converts in the innermost frame — appears exactly once: the
   outer drive passes the already-converted error through rather than decorating it again. *)

let t_eval_error_names_source_once () =
  Eval.reset (); boot ();
  Eval.store "SRC" (seq_of_string "_add MISSING 1\n");
  Eval.store "NAME" (seq_of_string "t.prs");
  let msg =
    try Eval.run_toplevel (Lex.tokenize "_eval SRC NAME\n"); "no error was raised"
    with RunError m -> m
  in
  Alcotest.(check bool) "names the line and the <NAME> source" true
    (contains_sub msg "(line 1 in <t.prs>)");
  Alcotest.(check int) "the frame chain appears exactly once (no double decoration)" 1
    (count_sub msg " in top-level")

(* ADR 0056/BACKLOG 7: `_word <token>` is one operand carrying that token's text. This is what
   lets the bootstrap loader name a path with no grammar loaded — `"…"` is itself a rule. *)

let t_word_as_core_operand () =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize "_store S _word proscript.prs\n");
  match memv "S" with
  | VSeq (TChar, s) ->
      Alcotest.(check string) "the token's own text" "proscript.prs" (Types.string_of_seq s)
  | v -> Alcotest.failf "_word should bind a string, got %s" (val_str v)

(* A number operand keeps its RAW text: `_word 007` is "007", not the int's shortest form. *)

let t_word_keeps_raw_text () =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Lex.tokenize "_store S _word 007\n");
  match memv "S" with
  | VSeq (TChar, s) -> Alcotest.(check string) "raw, not reformatted" "007" (Types.string_of_seq s)
  | v -> Alcotest.failf "expected a string, got %s" (val_str v)

(* …but it names no cell, so it is never an lvalue. *)

let t_word_is_not_a_store_target () =
  Eval.reset ();
  boot ();
  expect_run (fun () -> Eval.run_toplevel (Lex.tokenize "_store _word foo 1\n"))

let t_word_needs_a_token () =
  Eval.reset ();
  boot ();
  (try
     Eval.run_toplevel (Lex.tokenize "_store S _word\n");
     Alcotest.fail "expected a ParseError"
   with ParseError _ -> ())

(* Below [Grammar.loosest] a led rule could never fold, so installing one is the error. *)

let t_negative_precedence_rejected () =
  expect_run (fun () -> run_core "_activate _rule _sub 0 5 _pattern _bind A _word ++ _bind B _end _macro _end")

(* `_float M E` is the float nearest M·10^E (ADR 0125); E = 0 is the plain conversion. *)

let t_float_scaled () =
  run_core "_store A _float 314 _sub 0 2
_store B _float 7 0
_store C _float 1 400
_store D _float _float 35 _sub 0 1 2
_store E _float 1 _sub 0 400";
  Alcotest.(check string) "M·10^-2" "flt:3.14" (val_str (memv "A"));
  Alcotest.(check string) "E = 0 converts" "flt:7" (val_str (memv "B"));
  Alcotest.(check string) "overflow is inf" "flt:inf" (val_str (memv "C"));
  Alcotest.(check string) "a float mantissa scales too" "flt:350" (val_str (memv "D"));
  Alcotest.(check string) "underflow is zero" "flt:0" (val_str (memv "E"));
  List.iter
    (fun src -> expect_run (fun () -> run_core src))
    [ "_float 1 _float 1 0"; "_float EMPTY_STRING 0" ]

(* An end-of-line terminal also matches end of input — no trailing newline needed. *)

let t_eol_terminal_at_eof () =
  run_core "_activate _rule 10 _pattern _word say _bind X EOL _end _macro _print X _end
say 5";
  Alcotest.(check (list int)) "the rule matched at end of input" [ 5 ] (printed_ints ())

(* `_emit V T` (ADR 0195): T nil reaches the print hook, a string appends V's text to the string at
   that key, `_print` follows `_SINK`; any other target is a RunError. *)

let t_emit_targets () =
  run_core "_store B EMPTY_STRING
_emit 1 _word B
_emit _word ab _word B
_store _SINK _word B
_print 3
_store _SINK NIL
_print 7
_emit 8 NIL";
  let str k = match memv k with VSeq (TChar, s) -> string_of_seq s | v -> Oracle.value_str v in
  Alcotest.(check string) "appended to B, _print through the sink" "1ab3" (str "B");
  Alcotest.(check (list int)) "nil is the hook" [ 7; 8 ] (printed_ints ());
  expect_run (fun () -> run_core "_emit 1 5");
  expect_run (fun () -> run_core "_store B 1\n_emit 1 _word B");
  expect_run (fun () -> run_core "_emit 1 _word NOWHERE")

(* EBNF pattern layer (spec_ebnf-patterns.md): a raw slot keeps a bare word as its key, so the
   tests stash keys through this rule. *)

let raw_rule = "_activate _rule 51 _pattern _word raw _bindraw RV _word as _bindtype 1 RT _end _macro _store _get RT RV _end
"

let pat_str k = Oracle.value_str (memv k)

let t_bindraw_keeps_the_key () =
  run_core (raw_rule ^ "raw FOO as A
raw _word str as B
_store X 5
raw X as C");
  Alcotest.(check string) "a bare word binds as its key" "place = FOO" (pat_str "A");
  Alcotest.(check string) "a value binds as itself" "string = str" (pat_str "B");
  Alcotest.(check string) "a bound key is not dereffed either" "place = X" (pat_str "C")

(* ADR 0164: raw is a sort, not a mode, so `_bind X` and `_bindraw X` are parser-equal and two
   rules differing only there share a group prefix, each binding its own sort. *)
let t_bind_and_bindraw_share_a_prefix () =
  run_core "_store K 7
_activate _rule 51 _pattern _word twin _bind X _word a _end _macro _store OA X _end
_activate _rule 51 _pattern _word twin _bindraw X _word b _end _macro _store OB X _end
twin K a
twin K b";
  Alcotest.(check string) "the _bind rule derefs" "value = 7" (pat_str "OA");
  Alcotest.(check string) "the _bindraw rule keeps the key" "place = K" (pat_str "OB")

let t_sequence_and_key_elements () =
  run_core (raw_rule
    ^ "raw ACC as K
_store L _append _append _append EMPTY_LIST _word a _bindtype 1 X _pattern _word b _end
"
    ^ "_store P _pattern L _word c K _end
_store E _pattern EMPTY_LIST _word d _end");
  Alcotest.(check string) "a list splices, a key value is a plain slot"
    "pattern = [ _word a _bindtype 1 place@X _word b _word c _bind nil@ACC ]" (pat_str "P");
  Alcotest.(check string) "the empty list contributes nothing" "pattern = [ _word d ]" (pat_str "E")

let t_collect_raw_builds_a_pattern () =
  run_core (raw_rule
    ^ "_activate _rule 52 _pattern _word cr _rep _collect _bindraw E _end _word ; _end _macro _pattern E _end _end
"
    ^ "_store P cr A _word b _pattern _word c _end ;");
  Alcotest.(check string) "collected raw elements become one pattern"
    "pattern = [ _bind nil@A _word b _word c ]" (pat_str "P")

(* --- nested _rep: NSeq (T-044) ---------------------------------------------- *)

let t_nseq_keeps_raw_keys () =
  match Eval.eval_node (NSeq [ NKey "a"; NLit (Val (Int 1)) ]) with
  | VSeq (_, s) ->
      Alcotest.(check bool) "elements evaluate uncoerced: a key stays a key" true
        (Eval.seq_list s = [ (pk "a"); Val (Int 1) ])
  | _ -> Alcotest.fail "expected a sequence"

let t_nseq_empty () =
  match Eval.eval_node (NSeq []) with
  | VSeq (_, s) -> Alcotest.(check int) "the empty sequence" 0 (List.length (Eval.seq_list s))
  | _ -> Alcotest.fail "expected a sequence"

let grp_rule =
  "_activate _rule 52 _pattern _word grp _word ( _rep _collect _bindraw A _end _rep _word | _rep _collect _bindraw B \
   _end _end _word ) _end _macro _store RA A\n_store RB B _end\n"

let t_nested_collect_binds_lists () =
  let keys = function
    | VSeq (_, s) -> Eval.seq_list s
    | _ -> Alcotest.fail "expected a sequence"
  in
  run_core (grp_rule ^ "grp ( a b | c | d e )");
  Alcotest.(check bool) "the flat collect holds raw keys" true (keys (memv "RA") = [ (pk "a"); (pk "b") ]);
  (match keys (memv "RB") with
   | [ c; de ] ->
       Alcotest.(check bool) "the nested collect holds one list per iteration, keys raw" true
         (keys c = [ (pk "c") ] && keys de = [ (pk "d"); (pk "e") ])
   | _ -> Alcotest.fail "expected two inner sequences");
  run_core (grp_rule ^ "grp ( a )");
  Alcotest.(check int) "no second alternative: an empty outer sequence" 0
    (List.length (keys (memv "RB")))

let t_slot_named_at_eval () =
  run_core (raw_rule
    ^ "raw EVAL_M as K
_store A _pattern _bind _get K _end
_store D _pattern _binddefer _get K _end
"
    ^ "_store C _pattern _word q _rep _word , _collect _bind _get K _end _end");
  Alcotest.(check string) "_bind _get" "pattern = [ _bind nil@EVAL_M ]" (pat_str "A");
  Alcotest.(check string) "_binddefer _get" "pattern = [ _binddefer macro@EVAL_M ]" (pat_str "D");
  Alcotest.(check string) "_collect _bind _get"
    "pattern = [ _word q _rep[ _word , _collect _bind nil@EVAL_M ] ]" (pat_str "C");
  expect_run (fun () -> run_core "_store N 5
_store X _pattern _bind _get N _end")

let t_terminal_only_rep () =
  run_core "_activate _rule 50 _pattern _word zz _rep _word a _end _word yy _end _macro _store HIT 1 _end
zz a a a yy
zz yy";
  Alcotest.(check string) "a slot-free _rep matches its terminals" "int:1" (val_str (memv "HIT"));
  (* a terminal-led _rep ending the pattern stops at a line that does not start with its lead *)
  run_core "_activate _rule 50 _pattern _word beep _rep _word ! _end _end _macro _store B 1 _end
beep ! !
_store C 2";
  Alcotest.(check string) "the next line is its own unit" "int:2" (val_str (memv "C"))

(* ADR 0099: a relative path resolves against the directory of the file being driven, so a file
   read and _eval'd loads its own neighbours; with no file behind the stream, the cwd. *)

let t_read_resolves_against_the_running_file () =
  let dir = Filename.concat (Filename.get_temp_dir_name ()) "protos_t0099" in
  (try Sys.mkdir dir 0o755 with Sys_error _ -> ());
  let put f s = let oc = open_out_bin (Filename.concat dir f) in output_string oc s; close_out oc in
  put "lib.prs" "_store NEIGHBOUR _read _word data.txt
";
  put "data.txt" "hi";
  let lib = String.map (fun c -> if c = '\\' then '/' else c) (Filename.concat dir "lib.prs") in
  run_core ("_store P _word " ^ lib ^ "
_eval _read P P");
  Alcotest.(check string) "the neighbour of lib.prs" "string = hi" (Oracle.value_str (memv "NEIGHBOUR"));
  run_core "_store X 1";
  Alcotest.(check bool) "the base is gone once the stream ends" true (!Eval.base_dir = None)

(* --- namespaces, locals, scopes, sites (ADR 0101–0105) -------------------- *)

let in_dict k = Hashtbl.mem Build.mem k

(* A rule's slots live in its activation: invisible afterwards. An undeclared write still reaches
   the dict. *)
let t_slot_gone_after_activation () =
  run_core
    (String.concat "\n"
       [ "_store R_M _macro _store OUT X _end"
       ; "_activate _rule 5 _pattern _word foo _bind X _end R_M"
       ; "foo 7"; "" ]);
  Alcotest.(check string) "the body saw its slot and wrote through to the dict" "int:7" (val_str (memv "OUT"));
  Alcotest.(check bool) "the slot is not in the dict after the rule ran" false (in_dict "X")

(* `_local` shadows an outer key, reads its value before declaring (ADR 0090), and dies with the
   scope. *)
let t_local_shadows_and_expires () =
  run_core
    (String.concat "\n"
       [ "_store X 1"
       ; "_store M _scope _macro"
       ; "    _local X _add X 1"
       ; "    _print X"
       ; "_end"
       ; "_exec M"
       ; "_print X"; "" ]);
  Alcotest.(check (list int)) "inner X = outer + 1, outer untouched" [ 2; 1 ] (printed_ints ())

(* With no scope open, `_local` is a plain dict write. *)
let t_local_without_scope_is_dict () =
  run_core "_local Y 5\n_print Y";
  Alcotest.(check string) "Y landed in the dict" "int:5" (val_str (memv "Y"))

(* A rule's `_local` skips its own Act namespace and declares in the caller's scope. A `_get`
   target works as for `_store` (ADR 0096). *)
let t_local_targets_callers_scope () =
  run_core
    (String.concat "\n"
       [ "_store LOC_M _macro _local _get VAR VAL _end"
       ; "_activate _rule 5 _pattern _word loc _bindtype 1 VAR _word = _bind VAL _end LOC_M"
       ; "_store M _scope _macro"
       ; "    loc V = 4"
       ; "    _print V"
       ; "_end"
       ; "_exec M"; "" ]);
  Alcotest.(check (list int)) "declared and readable in the block" [ 4 ] (printed_ints ());
  Alcotest.(check bool) "neither in the dict nor left in the rule's slots" false (in_dict "V")

(* A stored helper has no site: it runs in its caller's env and writes through to an outer local. *)
let t_write_through_to_outer_local () =
  run_core
    (String.concat "\n"
       [ "_store INNER_M _macro _store V 9 _end"
       ; "_store M _scope _macro"
       ; "    _local V 1"
       ; "    _exec INNER_M"
       ; "    _print V"
       ; "_end"
       ; "_exec M"; "" ]);
  Alcotest.(check (list int)) "the helper wrote the caller's local" [ 9 ] (printed_ints ());
  Alcotest.(check bool) "nothing leaked to the dict" false (in_dict "V")

(* The intermediate rule's own slot V would catch the write if the block ran at the rule that
   passed it on; it must run at the user's call site instead, and keep that site through a re-bind. *)
let wrap_prelude =
  [ "_store RUN_M _macro _exec B _end"
  ; "_activate _rule 5 _pattern _word run2 _bindtype 2 B _end RUN_M"
  ; "_store WRAP_M _macro run2 C _end"
  ; "_activate _rule 5 _pattern _word wrap _bindtype 2 C _bind V _end WRAP_M" ]

let t_site_kept_across_rebind () =
  run_core
    (String.concat "\n"
       (wrap_prelude
        @ [ "_store M _scope _macro"
          ; "    _local V 1"
          ; "    wrap _macro _store V 2 _end 0"
          ; "    _print V"
          ; "_end"
          ; "_exec M"; "" ]));
  Alcotest.(check (list int)) "the block wrote its call site's V, not wrap's slot" [ 2 ] (printed_ints ());
  Alcotest.(check bool) "no V in the dict" false (in_dict "V")

(* ADR 0164: the site follows the value, not the sort word — a block passed through a plain
   `_bind` slot runs at its call site too, so the rule's own slot V does not catch the write. *)
let t_bind_stamps_site () =
  run_core
    (String.concat "
"
       [ "_store RUN1_M _macro _exec B _end"
       ; "_activate _rule 5 _pattern _word run1 _bind B _bind V _end RUN1_M"
       ; "_store M _scope _macro"
       ; "    _local V 1"
       ; "    run1 _macro _store V 2 _end 0"
       ; "    _print V"
       ; "_end"
       ; "_exec M"; "" ]);
  Alcotest.(check (list int)) "the block wrote its call site's V" [ 2 ] (printed_ints ());
  Alcotest.(check bool) "no V in the dict" false (in_dict "V")

(* `_store` forgets the site: the stored block is a named helper and runs wherever it is called. *)
let t_store_drops_site () =
  run_core
    (String.concat "\n"
       [ "_store KEEP_M _macro _store KEPT C _end"
       ; "_activate _rule 5 _pattern _word keep _bindtype 2 C _end KEEP_M"
       ; "_store M1 _scope _macro"
       ; "    _local V 1"
       ; "    keep _macro _store V 2 _end"
       ; "_end"
       ; "_exec M1"
       ; "_store M2 _scope _macro"
       ; "    _local V 10"
       ; "    _exec KEPT"
       ; "    _print V"
       ; "_end"
       ; "_exec M2"; "" ]);
  Alcotest.(check (list int)) "KEPT wrote M2's V (dynamic), not M1's dead scope" [ 2 ] (printed_ints ())

(* `_rule` forgets the site too: the installed macro is a rule body, which runs in its activation. *)
let t_rule_drops_site () =
  run_core
    (String.concat "\n"
       [ "_store INST_M _macro _store RV _activate _rule 5 _pattern _word zap _end C _end"
       ; "_activate _rule 5 _pattern _word inst _bindtype 2 C _end INST_M"
       ; "_store M _scope _macro"
       ; "    _local V 1"
       ; "    inst _macro _store V 2 _end"
       ; "_end"
       ; "_exec M"; "" ]);
  match memv "RV" with
  | RuleV (Syntax { macro = Macro m; _ }) -> Alcotest.(check bool) "the rule's macro has no site" true (m.site = None)
  | v -> Alcotest.failf "RV should hold a rule, got %s" (val_str v)

(* Every run of a scoped macro opens a fresh scope: a `_local` does not survive into the next run. *)
let t_scope_fresh_per_run () =
  run_core
    (String.concat "\n"
       [ "_store V 0"
       ; "_store M _scope _macro"
       ; "    _local V _add V 1"
       ; "    _print V"
       ; "_end"
       ; "_exec M"
       ; "_exec M"; "" ]);
  Alcotest.(check (list int)) "both runs start from the dict's V" [ 1; 1 ] (printed_ints ());
  Alcotest.(check string) "dict V untouched" "int:0" (val_str (memv "V"))

(* A string run by `_eval` is a nested top level: it sees no namespace of the caller. *)
let t_string_exec_sees_no_namespace () =
  Eval.reset (); boot ();
  Eval.store "SRC" (seq_of_string "_store V 2\n");
  Eval.store "NAME" (seq_of_string "t.prs");
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "\n"
          [ "_store M _scope _macro"; "    _local V 1"; "    _eval SRC NAME"; "    _print V"; "_end"; "_exec M"; "" ]));
  Alcotest.(check (list int)) "the caller's local is untouched" [ 1 ] (printed_ints ());
  Alcotest.(check string) "the string wrote the dict" "int:2" (val_str (memv "V"))

(* --- live bodies (ADR 0108, 0112) ------------------------------------------------ *)

(* the `#` rule over HASH_M, as core lines; HASH_M stores the sum in SUM *)
let hash_m = "_store HASH_M _macro _store SUM _add LACC LOP _end"
let hash_rule_line = "_activate _rule 60 _pattern _bind LACC _word # _bind LOP _end HASH_M"

let t_body_rule_usable_next_line () =
  run_core (String.concat "\n"
    [ hash_m; "_store M _macro"; hash_rule_line; "3 # 4"; "_end"; "_exec M"; "" ]);
  Alcotest.(check string) "the line after the _activate _rule parses under it" "int:7" (val_str (memv "SUM"))

let t_callee_rule_visible_to_caller () =
  run_core (String.concat "\n"
    [ hash_m
    ; "_store DEF_M _macro"; hash_rule_line; "_end"
    ; "_store CALLER_M _macro"; "_exec DEF_M"; "3 # 4"; "_end"
    ; "_exec CALLER_M"; "" ]);
  Alcotest.(check string) "the caller's next line sees the callee's rule" "int:7"
    (val_str (memv "SUM"))

let t_rule_after_capture_is_invisible () =
  expect_parse (fun () ->
      run_core (String.concat "\n"
        [ hash_m; "_store M _macro"; "3 # 4"; "_end"; hash_rule_line; "_exec M"; "" ]))

let t_body_change_is_global () =
  run_core (String.concat "\n"
    [ hash_m; "_store M _macro"; hash_rule_line; "_end"; "_exec M"; "5 # 6"; "" ]);
  Alcotest.(check string) "the top level uses the rule the body installed" "int:11"
    (val_str (memv "SUM"))

(* a body unit's parse error surfaces when the unit is reached: the units before it have run, and
   the message ends in the line of the offending token *)
let t_body_parse_error_at_activation () =
  let seen = ref [] in
  let saved = !Eval.emit in
  Eval.emit := (fun v -> seen := v :: !seen);
  Fun.protect ~finally:(fun () -> Eval.emit := saved) (fun () ->
      match run_core "_store M _macro\n_print 1\n_print 2 3\n_end\n_exec M\n" with
      | () -> Alcotest.fail "expected a ParseError"
      | exception ParseError (m, _) ->
          Alcotest.(check (list int)) "the unit before the bad one already ran" [ 1 ]
            (List.rev_map (function Val (Int i) -> i | _ -> -999) !seen);
          Alcotest.(check bool) "names the line of the offending token" true
            (contains_sub m "(line 3)");
          Alcotest.(check bool) "and adds no note about a lazy parse" false
            (contains_sub m "in a macro body"))

(* the unit indices of one frame's real parses, oldest first *)
let body_parses id =
  List.rev
    (List.filter_map (fun (b, idx, _, _) -> if b = id then Some idx else None) !Eval.parse_log)

let with_parse_log f =
  let saved = !Eval.log_parses in
  Fun.protect ~finally:(fun () -> Eval.log_parses := saved) (fun () ->
      Eval.log_parses := true;
      f ())

let macro_id k = match memv k with Macro m -> m.id | _ -> -1

let t_cache_change_free_body () =
  with_parse_log (fun () ->
      run_core "_store M _macro\n_store A 1\n_store B 2\n_end\n_exec M\n_exec M\n";
      Alcotest.(check (list int)) "each unit is parsed once over two activations" [ 0; 1 ]
        (body_parses (macro_id "M")))

let t_units_after_a_change_reparse () =
  with_parse_log (fun () ->
      run_core (String.concat "\n"
        [ hash_m; "_store M _macro"; "_store A 1"; hash_rule_line; "3 # 4"; "_end"
        ; "_exec M"; "_exec M"; "" ]);
      Alcotest.(check (list int))
        "units 0 and 1 (before the change took effect) are cached, unit 2 parses per activation"
        [ 0; 1; 2; 2 ] (body_parses (macro_id "M")))

let t_deactivate_restores_the_cache () =
  with_parse_log (fun () ->
      run_core (String.concat "\n"
        [ hash_m; "_store M _macro"; "_store R " ^ hash_rule_line; "_deactivate R"; "_store A 1"; "_end"
        ; "_exec M"; "_exec M"; "" ]);
      Alcotest.(check (list int))
        "unit 1 runs under a non-empty delta and re-parses; unit 2, after the _deactivate, is cached"
        [ 0; 1; 2; 1 ] (body_parses (macro_id "M")))

(* --- deferred propagation (ADR 0204): a suspended caller gets the net change on resume ---- *)

(* the [gv] each real parse of a frame's units ran under, oldest first *)
let body_parse_gvs id =
  List.rev
    (List.filter_map (fun (b, _, gv, _) -> if b = id then Some gv else None) !Eval.parse_log)

let t_callee_scoped_rule_keeps_caller_cache () =
  with_parse_log (fun () ->
      run_core (String.concat "\n"
        [ hash_m; "_store INNER _scope _macro"; hash_rule_line; "_store S 3 # 4"; "_end"
        ; "_store OUTER _macro"; "_store A 1"; "_exec INNER"; "_store B 2"; "_end"
        ; "_exec OUTER"; "_exec OUTER"; "" ]);
      Alcotest.(check string) "the callee used its rule" "int:7" (val_str (memv "SUM"));
      Alcotest.(check (list int)) "the caller parses each unit once over two activations" [ 0; 1; 2 ]
        (body_parses (macro_id "OUTER"));
      match body_parse_gvs (macro_id "OUTER") with
      | [ g0; _; g2 ] ->
          Alcotest.(check int) "the unit after the call parses under the caller's own grammar" g0 g2
      | _ -> Alcotest.fail "expected three parses")

let t_callee_rule_left_active_reaches_caller () =
  run_core (String.concat "\n"
    [ hash_m; "_store INNER _macro"; hash_rule_line; "_end"
    ; "_store OUTER _macro"; "_exec INNER"; "3 # 4"; "_end"; "_exec OUTER"; "" ]);
  Alcotest.(check string) "the caller parses under the callee's rule" "int:7" (val_str (memv "SUM"))

let t_throw_hands_changes_down () =
  run_core (String.concat "\n"
    [ hash_m; "_store DEEP _macro"; hash_rule_line; "_throw 1 0"; "_end"
    ; "_store MID _macro _exec DEEP _end"
    ; "_store OUTER _macro"; "_store R _catch 1 MID"; "3 # 4"; "_end"; "_exec OUTER"; "" ]);
  Alcotest.(check string) "the change unwinds to the catching caller" "int:7" (val_str (memv "SUM"))

(* --- self-sight (ADR 0113): a rule's body sees the rule itself ------------------- *)

let t_rule_body_calls_itself () =
  run_core (String.concat "
"
    [ "_store CNT_M _macro"; "_store HITS _add HITS 1"; "_store K N"
    ; "_while K _macro"; "_store K 0"; "cnt _sub N 1"; "_end"; "_end"
    ; "_store HITS 0"; "_activate _rule 10 _pattern _word cnt _bind N _end CNT_M"; "cnt 3"; "" ]);
  Alcotest.(check string) "the body recursed down to 0" "int:4" (val_str (memv "HITS"))

let t_rule_body_misses_a_later_rule () =
  expect_parse (fun () ->
      run_core (String.concat "
"
        [ hash_m; "_store M _macro"; "3 # 4"; "_end"; hash_rule_line
        ; "_activate _rule 10 _pattern _word f _end M"; "f"; "" ]))

let t_each_rule_owns_its_copy () =
  run_core (String.concat "
"
    [ "_store M _macro _store A 1 _end"
    ; "_store R1 _activate _rule 10 _pattern _word r1 _end M"
    ; "_store R2 _activate _rule 10 _pattern _word r2 _end M"; "" ]);
  let src = match memv "M" with Macro m -> m | _ -> Alcotest.fail "M is not a macro" in
  let own k =
    match memv k with
    | RuleV (Syntax ({ macro = Macro m; _ } as r)) -> (r, m)
    | _ -> Alcotest.failf "%s is not a rule with a macro" k
  in
  let r1, m1 = own "R1" and r2, m2 = own "R2" in
  let holds (m : macro) (r : rule) =
    match StrMap.find_opt r.head m.cap.nud with
    | Some rs -> List.exists (fun (x : rule) -> x.rv = r.rv) rs
    | None -> false
  in
  Alcotest.(check bool) "r1's body sees r1" true (holds m1 r1);
  Alcotest.(check bool) "r1's body does not see r2" false (holds m1 r2);
  Alcotest.(check bool) "r2's body sees r2" true (holds m2 r2);
  Alcotest.(check bool) "the source macro sees neither" false (holds src r1 || holds src r2);
  Alcotest.(check bool) "each copy keeps the source's id" true (m1.id = src.id && m2.id = src.id);
  Alcotest.(check bool) "but has its own cache" true (m1.cache != src.cache && m1.cache != m2.cache)

let t_get_on_a_string () =
  run_core (String.concat "
"
    [ "_store S _word foo"; "_store _get S 7"
    ; "_store P _pattern _word twice _bind _get _word N _end"
    ; "_activate _rule 10 P _macro _store OUT _add N N _end"; "twice 4"; "" ]);
  Alcotest.(check string) "a string names the store target" "int:7" (val_str (memv "foo"));
  Alcotest.(check string) "a string names the slot" "int:8" (val_str (memv "OUT"))

(* --- lexical rules: ops, _deactivate, re-chunking (ADR 0129) --------------------- *)

(* [mini_prelude] plus two string rules, `{ … }` and `' … '`; the program is read under the lexical
   rules in force, as `bin/main.ml` does. *)

let tg_prelude =
  mini_prelude
  ^ String.concat "\n"
      [ "_store STR_M _macro STR _end"
      ; "_activate _rule 95 _pattern _word { _cap STR _rep _notword _word } _end _word } _end STR_M"
      ; "_activate _rule 95 _pattern _word ' _cap STR _rep _notword _word ' _end _word ' _end STR_M"
      ; "" ]

let run_live extra =
  Eval.reset ();
  boot ();
  Eval.run_toplevel (Eval.tokenize_live (tg_prelude ^ extra))

(* A claiming rule over a class: the run of `S`, and the single character of `S`. *)
let run_of s = Printf.sprintf "_activate _lexsplit _pattern _chars ' %s ' _rep _chars ' %s ' _end _end NIL" s s
let single_of s = Printf.sprintf "_activate _lexsplit _chars ' %s ' NIL" s

(* The neutral elements a stored pattern holds (ADR 0136). *)
let pel_of k =
  match find k with
  | Pat { els } -> els
  | v -> Alcotest.failf "%s is not an unmarked pattern (%s)" k (val_str v)

let echars ?(neg = false) s = EChars { cs = scalars s; neg }

let lexrule_of k = match find k with RuleV (Lexical l) -> l | v -> Alcotest.failf "%s is not a lexical rule (%s)" k (val_str v)

let rule_of k = match find k with RuleV (Syntax r) -> r | v -> Alcotest.failf "%s is not a rule (%s)" k (val_str v)

let t_lexsplit_ops () =
  run_live (Printf.sprintf "G = %s\nS = %s" (run_of "+-") (single_of "()"));
  let g = lexrule_of "G" and s = lexrule_of "S" in
  Alcotest.(check bool) "_activate _lexsplit claims" true (g.lkind = Split && s.lkind = Split);
  Alcotest.(check bool) "a run is a class and its _rep" true
    (g.lpat = lrun "+-");
  Alcotest.(check bool) "a single is one class" true (s.lpat = [ lchars "()" ]);
  Alcotest.(check bool) "no action" true (g.action = Nil);
  Alcotest.(check int) "lv is the version it created" (List.nth !Grammar.current.lex 1).lv g.lv;
  Alcotest.(check int) "both are installed on the live grammar, youngest first" 2
    (List.length !Grammar.current.lex);
  Alcotest.(check int) "the youngest is the last declared" s.lv (List.hd !Grammar.current.lex).lv

let t_lexrule_does_not_claim () =
  run_live "R = _activate _lexrule _chars ' a ' NIL";
  Alcotest.(check bool) "_activate _lexrule competes at a token start only" true ((lexrule_of "R").lkind = Chunk)

(* One pattern value (ADR 0136): every builder yields a [Pat] of neutral elements. *)
let t_pattern_values () =
  run_live
    (String.concat "\n"
       [ "A = _chars ' ab '"; "B = _notchars ' ab '"; "C = _cap X _chars ' a '"
       ; "D = _pattern _word ab _chars ' c ' _end"; "E = _opt _chars ' a ' _end"
       ; "F = _rep _chars ' a ' _end"; "G = _alt _chars ' a ' _word bc _end"
       ; "P = _pattern _word ab _end"; "H = _pattern P _chars ' c ' _end"
       ; "I = _alt _alt _word a _word b _end _word c _end" ]);
  Alcotest.(check bool) "_chars is one class" true (pel_of "A" = [ echars "ab" ]);
  Alcotest.(check bool) "_notchars is a negated class" true (pel_of "B" = [ echars ~neg:true "ab" ]);
  Alcotest.(check bool) "_cap binds its span" true (pel_of "C" = [ ECap ("X", [ echars "a" ]) ]);
  Alcotest.(check bool) "a string is a neutral string element" true
    (pel_of "D" = [ EStr "ab"; echars "c" ]);
  Alcotest.(check bool) "_opt of a class" true (pel_of "E" = [ EOpt [ echars "a" ] ]);
  Alcotest.(check bool) "_rep needs no terminal or collect slot at the builder" true
    (pel_of "F" = [ ERep [ echars "a" ] ]);
  Alcotest.(check bool) "_alt of a class" true
    (pel_of "G" = [ EAlt [ [ echars "a" ]; [ EStr "bc" ] ] ]);
  Alcotest.(check bool) "a spliced pattern is flattened in" true (pel_of "H" = [ EStr "ab"; echars "c" ]);
  Alcotest.(check bool) "a nested _alt flattens" true
    (pel_of "I" = [ EAlt [ [ EStr "a" ]; [ EStr "b" ]; [ EStr "c" ] ] ])

let t_typeof_is_3_for_every_builder () =
  run_live "";
  List.iter
    (fun src -> Alcotest.(check string) src "int:3" (val_str (eb ("_typeof " ^ src))))
    [ "_pattern _word a _end"; "_opt _word a _end"; "_rep _word a _end"; "_alt _word a _word b _end"
    ; "_chars ' a '"; "_notchars ' a '"; "_notword _word a"; "_cap X _word a" ]

let t_syntactic_patterns_unchanged () =
  run_live "P = _pattern _word ab _bind X _end\nQ = _rep _word a _end";
  (match find "P" with Pat _ -> () | v -> Alcotest.failf "P is not a pattern (%s)" (val_str v));
  (match find "Q" with Pat _ -> () | v -> Alcotest.failf "Q is not a pattern (%s)" (val_str v))

(* A pattern or a list of patterns splices into any pattern. *)
let t_patterns_splice_everywhere () =
  run_live
    (String.concat "\n"
       [ "CA = _chars ' a '"; "CB = _chars ' b '"
       ; "L = _append _append EMPTY_LIST CA CB"
       ; "P = _pattern _word k L _end"
       ; "R = _activate _lexrule _pattern L _end NIL" ]);
  Alcotest.(check bool) "a list of _chars patterns splices without a BuildError" true
    (pel_of "P" = [ EStr "k"; echars "a"; echars "b" ]);
  Alcotest.(check bool) "and installs as a lexical rule" true
    ((lexrule_of "R").lpat = [ lchars "a"; lchars "b" ])

(* One stored pattern of strings and _opt/_rep/_alt is both a rule and a lexical rule. *)
let t_one_pattern_both_layers () =
  run_live
    (String.concat "\n"
       [ "P = _pattern _word ab _opt _word c _end _end"
       ; "R = _activate _rule 5 P _macro _end"
       ; "X = _activate _lexrule P NIL"
       ; "Q = _pattern _word xy _rep _word z _end _alt _word p _word q _end _end"
       ; "R2 = _activate _rule 5 Q _macro _end"
       ; "X2 = _activate _lexrule Q NIL" ]);
  let r = rule_of "R" and x = lexrule_of "X" in
  Alcotest.(check bool) "as a syntactic rule: terminals and _opt" true
    (r.pattern = [ PTerm "ab"; POpt [ PTerm "c" ] ] && r.head = "ab");
  Alcotest.(check bool) "as a lexical rule: sequences and _opt" true
    (x.lpat = [ LSeq "ab"; LOpt [ LSeq "c" ] ]);
  Alcotest.(check bool) "_rep and _alt install in both layers" true
    ((rule_of "R2").pattern = [ PTerm "xy"; PRep [ PTerm "z" ]; PAlt [ [ PTerm "p" ]; [ PTerm "q" ] ] ]
     && (lexrule_of "X2").lpat
        = [ LSeq "xy"; LRep [ LSeq "z" ]; LAlt [ [ LSeq "p" ]; [ LSeq "q" ] ] ])

(* Layer errors are raised by the install, located there, and not by the builder. *)
let t_layer_errors_at_install () =
  run_live "CP = _pattern _word k _chars ' a ' _end\nSP = _pattern _word k _bind X _end";
  Alcotest.(check bool) "the builder accepted both" true
    (pel_of "CP" = [ EStr "k"; echars "a" ] && List.length (pel_of "SP") = 2);
  List.iter
    (fun src -> expect_build_named src (fun () -> run_live ("CP = _pattern _word k _chars ' a ' _end\n" ^ src)))
    [ "_activate _rule 5 CP _macro _end"; "_activate _ruleright 5 CP _macro _end"
    ; "_activate _rule 5 _pattern _word k _notchars ' a ' _end _macro _end" ];
  List.iter
    (fun src -> expect_build_named src (fun () -> run_live ("SP = _pattern _word k _bind X _end\n" ^ src)))
    [ "_activate _lexrule SP NIL"; "_activate _lexsplit SP NIL"
    ; "_activate _lexrule _pattern _word a _notword _word b _end NIL"
    ; "_activate _lexrule _rep _cap X _chars ' a ' _end NIL"
    ; "_activate _lexrule _rep _opt _chars ' a ' _end _end NIL"
    ; "_activate _lexrule _pattern _chars ' b ' _rep _cap X _chars ' a ' _end _end NIL" ];
  (* a parser-layer check that ran at `_pattern` now runs at `_rule` *)
  run_live "";
  let q = "_pattern _word k _opt _bind A _end _bind B _end" in
  ignore (eb ("_store UP " ^ q));
  expect_build_named "FOLLOW check at _activate _rule" (fun () -> eb "_activate _rule 5 UP _macro _end")

let t_layer_neutral_errors_at_builder () =
  List.iter
    (fun src -> expect_build_named src (fun () -> run_live src))
    [ "_chars EMPTY_STRING"
    ; "_notchars EMPTY_STRING"
    ; "_notword EMPTY_LIST"
    ; "_alt _word a _end" ];
  expect_run (fun () -> run_live "_notword 5");
  expect_run (fun () -> run_live "_chars 5")

let t_notword_and_cap_values () =
  run_live
    (String.concat "\n"
       [ "N1 = _notword _word a"
       ; "L = _append _append _append EMPTY_LIST _word b _word a _word b"
       ; "N2 = _notword L"
       ; "C1 = _cap X _word a"
       ; "C2 = _cap Y _pattern _word a _word b _end"
       ; "C3 = _cap Z _notword _word q" ]);
  Alcotest.(check bool) "a string is a one-element set" true (pel_of "N1" = [ ENotword [ "a" ] ]);
  Alcotest.(check bool) "a list is sorted and unique" true (pel_of "N2" = [ ENotword [ "a"; "b" ] ]);
  Alcotest.(check bool) "_cap names a key and holds one element" true (pel_of "C1" = [ ECap ("X", [ EStr "a" ]) ]);
  Alcotest.(check bool) "_cap over a pattern holds its elements" true
    (pel_of "C2" = [ ECap ("Y", [ EStr "a"; EStr "b" ]) ]);
  Alcotest.(check bool) "_cap over _notword" true (pel_of "C3" = [ ECap ("Z", [ ENotword [ "q" ] ]) ])

let t_tpattern_accepts_every_pattern () =
  let pats =
    [ Pat { els = [ EStr "a" ] }
    ; Pat { els = [ EChars { cs = [ 97 ]; neg = false } ] }
    ; Pat { els = [ ENotword [ "a" ] ] } ]
  in
  List.iter
    (fun p ->
      Alcotest.(check bool) "tag_ok TPattern" true (Eval.tag_ok TPattern p);
      Alcotest.(check string) "coerce TPattern keeps it" "pat" (val_str (Eval.coerce TPattern p)))
    pats

let t_lexical_run_errors () =
  expect_run (fun () -> run_live "_chars 5");
  expect_run (fun () -> run_live "_activate _lexrule 5 NIL");
  expect_run (fun () -> run_live "_activate _lexrule _chars ' a ' 5");
  expect_run (fun () -> run_live "_match 5 ' a '")

let t_deactivate_lexical () =
  run_live ("G = " ^ run_of "+");
  let v0 = !Grammar.current.v in
  ignore (Eval.eval_node (Parse.parse_expr !Grammar.current (Lex.tokenize "_deactivate G")));
  Alcotest.(check int) "the rule is withdrawn" 0 (List.length !Grammar.current.lex);
  Alcotest.(check int) "and that is a new version" (v0 + 1) !Grammar.current.v;
  expect_run (fun () ->
      Eval.eval_node (Parse.parse_expr !Grammar.current (Lex.tokenize "_deactivate G")))

(* --- lexical rules: parse-time actions with captures (ADR 0124/0133) ---------- *)

(* the whole word starting with `c`, captured as T *)
let word_of c = Printf.sprintf "_cap T _pattern _chars _word %s _rep _notchars _word ` _end _end" c

let hash_len = "_activate _lexrule " ^ word_of "#" ^ " _macro _len T _end"

let t_lexrule_folds () =
  run_core (String.concat "\n"
    [ hash_len; "_store A #abc"; "_activate _rule 100 _pattern _word #k _end _macro 99 _end"; "_store B #k" ]);
  Alcotest.(check string) "the rule's result replaces the word" "int:4" (val_str (memv "A"));
  Alcotest.(check string) "a word with its own nud rule is not tried" "int:99" (val_str (memv "B"))

let t_lexrule_declines () =
  run_core (String.concat "\n"
    [ "_activate _lexrule " ^ word_of "$" ^ " _macro NIL _end"; "_store $x 5"; "_store Y $x" ]);
  Alcotest.(check string) "Nil leaves the word a key" "int:5" (val_str (memv "$x"));
  Alcotest.(check string) "…read as one too" "int:5" (val_str (memv "Y"));
  run_core (String.concat "\n"
    [ "_activate _lexrule " ^ word_of "$" ^ " _macro"; "_store R 1"; "T"; "_end"
    ; "_store $y 6"; "_store Z $y" ]);
  Alcotest.(check string) "so does handing the text back from a multi-unit body" "int:6"
    (val_str (memv "Z"))

let t_lexrule_runs_once () =
  run_core (String.concat "\n"
    [ "_activate _lexrule " ^ word_of "#" ^ " _macro"
    ; "_print 1"
    ; "_len T"
    ; "_end"
    ; "_store N 3"
    ; "_while N _macro"
    ; "_store N _sub N 1"
    ; "_store L #ab"
    ; "_end"
    ; "_store A #ab"
    ; "_store B #ab" ]);
  Alcotest.(check (list int)) "one conversion for the loop body and both later literals" [ 1 ]
    (printed_ints ());
  Alcotest.(check string) "and the value is the rule's" "int:3" (val_str (memv "B"))

let t_lexrule_deactivate () =
  run_core (String.concat "\n"
    [ "_store R1 _activate _lexrule " ^ word_of "#" ^ " _macro 1 _end"
    ; "_store R2 _activate _lexrule " ^ word_of "#!" ^ " _macro 2 _end"
    ; "_store A #a"; "_deactivate R2"; "_store B #a"; "_deactivate R1"; "_store #a 7" ]);
  Alcotest.(check string) "the youngest rule matching wins" "int:2" (val_str (memv "A"));
  Alcotest.(check string) "_deactivate gives the word back to the older one" "int:1" (val_str (memv "B"));
  Alcotest.(check string) "and then to plain words" "int:7" (val_str (memv "#a"))

let t_lexrule_captures_bind () =
  run_core (String.concat "\n"
    [ "_activate _lexrule _pattern _word @ _chars _word ab _opt _cap V _word 12 _end _end"
    ; "_macro V _end"; "_store A @a12"; "_store @a 5"; "_store B @a" ]);
  (match memv "A" with
   | VSeq (TChar, s) -> Alcotest.(check string) "a taken capture binds its text" "12" (string_of_seq s)
   | v -> Alcotest.failf "A is not a string (%s)" (val_str v));
  Alcotest.(check string) "an _opt not taken binds Nil, which declines to a key" "int:5"
    (val_str (memv "B"))

(* --- _match (ADR 0133, 0175) ------------------------------------------------- *)

let text_of = function
  | VSeq (TChar, s) -> string_of_seq s
  | v -> Alcotest.failf "expected a string, got %s" (val_str v)

(* The three strings of a caught kernel error [KIND, MESSAGE, WHERE]. *)
let triple_of k =
  match memv k with
  | VSeq (_, s) when s.len = 3 -> List.map text_of (Eval.seq_list s)
  | v -> Alcotest.failf "%s should be a [KIND, MESSAGE, WHERE] list, got %s" k (val_str v)

let lm_setup =
  String.concat "\n"
    [ "D = _activate _lexrule _cap N _pattern _chars ' ab ' _rep _chars ' ab ' _end _end _macro _len N _end"
    ; "_deactivate D"
    ; "NA = _activate _lexrule _pattern _chars ' ab ' _rep _chars ' ab ' _end _end NIL"
    ; "_deactivate NA"
    ; "DEC = _activate _lexrule _cap N _pattern _chars ' ab ' _rep _chars ' ab ' _end _end _macro NIL _end"
    ; "_deactivate DEC"
    ; "OP = _activate _lexrule _pattern _cap X _chars ' a ' _opt _cap Y _chars ' b ' _end _end _macro Y _end"
    ; "_deactivate OP"
    ; "EC = _activate _lexrule _pattern _cap X _opt _chars ' a ' _end _chars ' b ' _end _macro _len X _end"
    ; "_deactivate EC"
    ; "" ]

let text_k k = match memv k with VSeq (TChar, s) -> string_of_seq s | v -> val_str v

let t_parse () =
  run_live
    (lm_setup
     ^ String.concat "
"
         [ "SELF = _activate _lexrule _cap N _pattern _chars ' ab ' _rep _chars ' ab ' _end _end _macro N _end"
         ; "_deactivate SELF"
         ; "A = _match D ' abba '"; "C = _match NA ' ab '"; "E = _match DEC ' ab '"
         ; "G = _match SELF ' abba '" ]);
  Alcotest.(check string) "a full match yields the action's value" "int:4" (val_str (memv "A"));
  Alcotest.(check string) "no action: the text comes back" "ab" (text_k "C");
  Alcotest.(check string) "a declining action: the text comes back" "ab" (text_k "E");
  Alcotest.(check string) "an action yielding its own text is a match" "abba" (text_k "G")

(* a pattern that does not cover all of S throws a ParseError to ERROR, which a catch can inspect *)
let t_parse_no_match_throws () =
  run_live
    (lm_setup
     ^ String.concat "
"
         [ "B = _catch ERROR _macro _match D ' abx ' _end"
         ; "F = _catch ERROR _macro _match D ' ' _end" ]);
  Alcotest.(check (list string)) "a prefix is no match"
    [ "ParseError"; "_match: no match for \"abx\"" ] (List.filteri (fun i _ -> i < 2) (triple_of "B"));
  Alcotest.(check (list string)) "empty text is no match"
    [ "ParseError"; "_match: no match for \"\"" ] (List.filteri (fun i _ -> i < 2) (triple_of "F"));
  expect_parse (fun () -> run_live (lm_setup ^ "X = _match D ' abx '"))

(* an error raised by the action itself is not turned into a no-match *)
let t_parse_action_error_passes () =
  run_live
    (lm_setup
     ^ String.concat "
"
         [ "BAD = _activate _lexrule _pattern _chars ' ab ' _end _macro _add 1 _word a _end"
         ; "_deactivate BAD"
         ; "R = _catch ERROR _macro _match BAD ' a ' _end" ]);
  Alcotest.(check string) "the action's RunError arrives as it is" "RunError" (List.hd (triple_of "R"))

let t_parse_captures () =
  run_live
    (lm_setup
     ^ String.concat "\n"
         [ "A = _match OP ' ab '"; "B = _match OP ' a '"; "C = _match EC ' b '"
         ; "D2 = _match EC ' ab '" ]);
  Alcotest.(check string) "a taken capture binds its text" "b" (text_k "A");
  Alcotest.(check string) "an absent capture is Nil, so the action declines" "a" (text_k "B");
  Alcotest.(check string) "an empty capture binds the empty string" "int:0" (val_str (memv "C"));
  Alcotest.(check string) "…and a filled one its text" "int:1" (val_str (memv "D2"))

(* an outer unit `_eval`s a string that declares `+`; the outer stream's unread `1+2` is then
   chunked under it *)
let t_rechunk_outer_stream () =
  run_live ("DECL = { " ^ run_of "+" ^ " }\n_eval DECL DECL\nR = 1+2");
  Alcotest.(check string) "R = 1 + 2" "int:3" (val_str (memv "R"))

(* a body captured before the declaration keeps the chunking it was read under *)
let t_captured_body_keeps_chunking () =
  run_live
    ("M = _macro\n    W = _word a+b\n_end\n" ^ run_of "+" ^ "\n_exec M");
  match memv "W" with
  | VSeq (TChar, s) -> Alcotest.(check string) "still one word" "a+b" (string_of_seq s)
  | v -> Alcotest.failf "W is not a string (%s)" (val_str v)

(* text read after the declaration chunks under it: a second `_eval` string, and a REPL input *)
let t_text_after_declaration () =
  run_live
    ("TWO = { R = 1+2 }\nDECL = { " ^ run_of "+" ^ " }\n_eval DECL DECL\n_eval TWO TWO");
  Alcotest.(check string) "the second string was read under the rule" "int:3" (val_str (memv "R"));
  Alcotest.(check (list string)) "and so is the next input"
    [ "x"; "+"; "y" ] (Array.to_list (Eval.tokenize_live "x+y") |> List.map tok_str)

(* `_deactivate` of a claiming rule gives `++` back to the older run, and the unread rest is re-chunked
   (ADR 0118): a `++` operator is only read as one token again once the single is gone *)
let t_deactivate_rechunks_rest () =
  run_live
    (String.concat "\n"
       [ "_activate _rule 60 _pattern _bind ACC _word ++ _bind OP _end ADD_M"
       ; "OLD = " ^ run_of "+"; "NEW = " ^ single_of "+"; "_deactivate NEW"; "R = 1++2" ]);
  Alcotest.(check string) "R = 1 ++ 2" "int:3" (val_str (memv "R"))

(* --- _bindin and _parse under a grammar (T-045) ------------------------------------- *)

let bi_src =
  String.concat "\n"
    [ "ITEM = _activate _rule 50 _pattern _word item _bind V _end _macro _add V V _end"
    ; "_deactivate ITEM"
    ; "_activate _rule 40 _pattern _word wrap _bindin ITEM B _word fin _end _macro _exec B _end"
    ; "_activate _rule 40 _pattern _word coll _collect _bindin ITEM XS _word fin _end _macro XS _end"
    ; "" ]

(* the `_parse` tests need only a grammar value, no `_bindin` *)
let ps_src = String.concat "
" (List.filteri (fun i _ -> i < 2) (String.split_on_char '
' bi_src)) ^ "
"

let seq_elems k = match find k with VSeq (_, s) -> s | v -> Alcotest.failf "%s is not a list (%s)" k (val_str v)

let t_bindin_slot_value () =
  run_live (ps_src ^ "PX = _pattern _word w _bindin ITEM B _word fin _end");
  match find "PX" with
  | Pat { els = [ EStr "w"; ESlot s; EStr "fin" ]; _ } ->
      Alcotest.(check bool) "a macro slot of mode Body (Some g)" true
        (s.sort = Sort TMacro && (match s.mode with Body (Some _) -> true | Body None | Plain | Defer -> false))
  | _ -> Alcotest.fail "expected a pattern holding the slot"

let t_bindin_plain_binds_macro () =
  run_live (bi_src ^ "R1 = wrap item 3 fin");
  Alcotest.(check string) "the slot parses under G when it runs" "int:6" (val_str (memv "R1"))

let t_bindin_collect_binds_list () =
  run_live (bi_src ^ "R2 = coll item 1 item 2 fin\nR0 = coll fin");
  Alcotest.(check int) "two expressions" 2 (seq_elems "R2").len;
  Alcotest.(check string) "evaluated in order" "int:4" (val_str (IntMap.find 1 (seq_elems "R2").elems));
  Alcotest.(check int) "empty contents bind the empty list" 0 (seq_elems "R0").len

let t_bindin_collect_is_raw () =
  run_live (bi_src ^ "R3 = coll item 1 xyz fin");
  Alcotest.(check string) "a bare word stays its place" "place:xyz" (val_str (IntMap.find 1 (seq_elems "R3").elems))

let t_bindin_collect_nests () =
  run_live (bi_src ^ "R4 = coll item 1 coll item 2 fin fin");
  let s = seq_elems "R4" in
  Alcotest.(check int) "the inner coll is the slot's own rule" 2 s.len;
  Alcotest.(check string) "…and yields a list" "list[1]" (val_str (IntMap.find 1 s.elems))

let t_bindin_not_a_grammar () =
  expect_run (fun () -> run_live "_activate _rule 40 _pattern _word w _bindin 5 B _word fin _end _macro _end");
  expect_run (fun () -> run_live "_activate _rule 40 _pattern _word w _bindin _macro _end B _word fin _end _macro _end")

let t_parse_syntax_rule () =
  run_live (ps_src ^ "L = _parse ITEM ' item 3 item 4 '\nE = _catch ERROR _macro _parse ITEM ' item ' _end");
  let s = seq_elems "L" in
  Alcotest.(check int) "a list of the expression values" 2 s.len;
  Alcotest.(check string) "…evaluated" "int:8" (val_str (IntMap.find 1 s.elems));
  Alcotest.(check string) "a ParseError throws to ERROR, caught and inspectable" "ParseError"
    (List.hd (triple_of "E"))

let t_parse_list_of_rules () =
  run_live
    (ps_src
     ^ String.concat "\n"
         [ "SP = _activate _lexsplit _chars ' , ' NIL"; "_deactivate SP"
         ; "GL = _append _append EMPTY_LIST ITEM SP"; "" ]
     ^ "L = _parse GL ' item 1,item 2 '");
  Alcotest.(check int) "the list's lexical rule chunks the text" 3 (seq_elems "L").len

let t_parse_raw_elements () =
  run_live (ps_src ^ "L = _parse ITEM ' item 1 xyz '");
  Alcotest.(check string) "a bare word stays its place" "place:xyz" (val_str (IntMap.find 1 (seq_elems "L").elems))

let t_parse_errors () =
  expect_run_msg "_parse" (fun () -> run_live (ps_src ^ "X = _parse 5 ' a '"));
  expect_run (fun () -> run_live (ps_src ^ "X = _parse ' a ' ' b '"));
  expect_run (fun () -> run_live (ps_src ^ "X = _parse ITEM 5"));
  expect_run (fun () ->
      run_live (ps_src ^ "DIV = _activate _rule 50 _pattern _word dv _bind V _end _macro _div V 0 _end\n_deactivate DIV\nX = _parse DIV ' dv 1 '"));
  expect_run (fun () -> run_live (ps_src ^ "L = _append _append EMPTY_LIST ITEM 5\nX = _parse L ' item 1 '"))

(* `_match` and `_parse` split by rule kind over one `__PARSE__` (ADR 0175) *)
let t_match_parse_wrong_kind () =
  expect_run_msg "_parse: expected a grammar, got a rule"
    (fun () -> run_live (lm_setup ^ "X = _parse D ' abba '"));
  expect_run_msg "_match: expected a lexical rule, got a rule"
    (fun () -> run_live (ps_src ^ "X = _match ITEM ' item 3 '"));
  expect_run_msg "_match: expected a lexical rule, got a list"
    (fun () -> run_live (ps_src ^ "L = _append EMPTY_LIST ITEM\nX = _match L ' item 3 '"));
  expect_run_msg "mode must be"
    (fun () ->
      run_live
        (lm_setup
         ^ "_activate _rule 0 _pattern _word badparse _bindraw A _bindraw B _end _fix __PARSE__ 0 5\n\
            X = badparse D ' ab '"))

(* --- _till, _lexskip, BOL (T-062) ---------------------------------------------------------- *)

let t_till_op () =
  run_live "T = _pattern _word a _till _word b _end";
  Alcotest.(check bool) "_till yields a neutral element holding its operand" true
    (pel_of "T" = [ EStr "a"; ETill [ EStr "b" ] ])

let t_bol_default () =
  Eval.reset ();
  boot ();
  Alcotest.(check string) "BOL holds U+0002 as a one-character string" "\002"
    (match Hashtbl.find_opt Build.mem "BOL" with
     | Some (VSeq (TChar, s)) -> string_of_seq s
     | _ -> "not a string")

let ls_src = "S = _activate _lexskip _pattern _word /* _till _word */ _word */ _end"

let t_lexskip_op () =
  run_live ls_src;
  let s = lexrule_of "S" in
  Alcotest.(check bool) "kind Skip" true (s.lkind = Skip);
  Alcotest.(check bool) "no action" true (s.action = Nil);
  Alcotest.(check bool) "the pattern as lexels" true (s.lpat = [ LSeq "/*"; LTill [ LSeq "*/" ]; LSeq "*/" ]);
  Alcotest.(check int) "installed on the live grammar" 1 (List.length !Grammar.current.lex)

let t_lexskip_deactivate () =
  run_live (ls_src ^ "\n_deactivate S");
  Alcotest.(check int) "_deactivate withdraws a trivia rule" 0 (List.length !Grammar.current.lex)

let t_lexskip_in_parse_grammar () =
  run_live
    (ps_src
     ^ String.concat "\n" [ ls_src; "_deactivate S"; "GL = _append _append EMPTY_LIST ITEM S"; "" ]
     ^ "L = _parse GL ' item 1 /* c */ item 2 '");
  Alcotest.(check int) "the grammar's trivia rule is discarded while parsing" 2 (seq_elems "L").len

(* --- rule values: constructors build, _activate/_deactivate install (T-065) -------------------- *)

let zq_rule n = Printf.sprintf "_rule %d _pattern _word zq _end _macro %d _end" n n
let nud_count head = List.length (Grammar.find_nud !Grammar.current head)

let t_constructors_install_nothing () =
  run_live
    (String.concat "
"
       [ "R = " ^ zq_rule 1
       ; "RR = _ruleright 2 _pattern _word zr _end _macro 2 _end"
       ; "L = _lexrule _chars ' a ' NIL"
       ; "S = _lexsplit _chars ' b ' NIL"
       ; "K = _lexskip _pattern _word // _end"
       ; "" ]);
  Alcotest.(check int) "no syntax rule is live" 0 (nud_count "zq" + nud_count "zr");
  Alcotest.(check int) "no lexical rule is live" 0 (List.length !Grammar.current.lex);
  Alcotest.(check bool) "the values are rules" true
    (List.for_all (fun k -> match find k with RuleV _ -> true | _ -> false) [ "R"; "RR"; "L"; "S"; "K" ])

let t_activate_rule () =
  run_live (String.concat "
" [ "R = " ^ zq_rule 7; "X = _activate R"; "V = zq"; "" ]);
  Alcotest.(check int) "installed" 1 (nud_count "zq");
  Alcotest.(check string) "the rule fires" "int:7" (val_str (memv "V"));
  Alcotest.(check int) "_activate yields its operand" (rule_of "R").rv (rule_of "X").rv;
  Alcotest.(check int) "the rule keeps the identity it was built with" (rule_of "R").rv
    (List.hd (Grammar.find_nud !Grammar.current "zq")).rv

let t_activate_list () =
  run_live
    (String.concat "
"
       [ "A = " ^ zq_rule 1; "B = _lexsplit _chars ' b ' NIL"
       ; "G = _append _append EMPTY_LIST A B"; "X = _activate G"; "" ]);
  Alcotest.(check int) "the syntax rule is live" 1 (nud_count "zq");
  Alcotest.(check int) "the lexical rule is live" 1 (List.length !Grammar.current.lex);
  Alcotest.(check int) "the operand comes back" 2 (seq_elems "X").len;
  expect_run (fun () -> run_live "G = _append EMPTY_LIST 5
_activate G")

let t_activate_errors () =
  expect_run (fun () -> run_live ("R = " ^ zq_rule 1 ^ "
_activate R
_activate R"));
  (* the check covers the whole operand before anything installs *)
  expect_run (fun () ->
      run_live
        (String.concat "
"
           [ "A = " ^ zq_rule 1; "B = _rule 2 _pattern _word zs _end _macro 2 _end"
           ; "_activate B"; "G = _append _append EMPTY_LIST A B"; "_activate G" ]));
  Alcotest.(check int) "so the inactive rule of the list stays out" 0 (nud_count "zq");
  expect_run (fun () -> run_live ("R = " ^ zq_rule 1 ^ "
_deactivate R"));
  expect_run (fun () -> run_live "_activate 5")

let t_reactivation () =
  run_live
    (String.concat "
" [ "R = " ^ zq_rule 7; "_activate R"; "_deactivate R"; "_activate R"; "V = zq"; "" ]);
  Alcotest.(check int) "active again, once" 1 (nud_count "zq");
  Alcotest.(check string) "and it fires" "int:7" (val_str (memv "V"))

let t_activation_order_is_age () =
  run_live
    (String.concat "
"
       [ "A = " ^ zq_rule 1; "B = " ^ zq_rule 2; "_activate B"; "_activate A"; "V = zq"; "" ]);
  Alcotest.(check string) "the youngest activated shadows, though built first" "int:1" (val_str (memv "V"))

let t_deactivate_list () =
  run_live
    (String.concat "
"
       [ "A = " ^ zq_rule 1; "B = _lexsplit _chars ' b ' NIL"
       ; "G = _append _append EMPTY_LIST A B"; "_activate G"; "_deactivate G"; "" ]);
  Alcotest.(check int) "the syntax rule is withdrawn" 0 (nud_count "zq");
  Alcotest.(check int) "the lexical rule is withdrawn" 0 (List.length !Grammar.current.lex)

(* --- activation lifetime (ADR 0163) ------------------------------------------ *)

let lines l = String.concat "
" (l @ [ "" ])

(* A rule activated in a scope serves the scope's later units and is gone once it closes; the
   rule it shadowed is in force again. *)
let t_scoped_activation_withdrawn () =
  run_live
    (lines
       [ "_activate " ^ zq_rule 1
       ; "_store F _scope _macro"
       ; "    _activate " ^ zq_rule 7
       ; "    _store IN zq"
       ; "_end"
       ; "_exec F"
       ; "_store OUT zq" ]);
  Alcotest.(check string) "the scope's later unit sees its rule" "int:7" (val_str (memv "IN"));
  Alcotest.(check string) "after the close the shadowed rule is back" "int:1" (val_str (memv "OUT"));
  Alcotest.(check int) "one rule on the head" 1 (nud_count "zq")

(* An error unwinding through the scope withdraws its rules too. *)
let t_scoped_activation_withdrawn_on_error () =
  (try
     run_live
       (lines [ "_store F _scope _macro"; "    _activate " ^ zq_rule 7; "    _activate 5"; "_end"; "_exec F" ])
   with RunError _ -> ());
  Alcotest.(check int) "withdrawn by the unwind" 0 (nud_count "zq")

(* A `_deactivate` before the close is legal, and the close does not withdraw twice. *)
let t_scoped_deactivate_before_close () =
  run_live
    (lines
       [ "_store F _scope _macro"; "    _store R _activate " ^ zq_rule 7; "    _deactivate R"; "_end"; "_exec F";
         "_store V 1" ]);
  Alcotest.(check string) "the run went on" "int:1" (val_str (memv "V"));
  Alcotest.(check int) "nothing left" 0 (nud_count "zq")

(* With no scope open the activation is global: at frame 0, and from a raw macro run there. *)
let t_unscoped_activation_global () =
  run_live
    (lines [ "_store F _macro"; "    _activate " ^ zq_rule 7; "_end"; "_exec F"; "_store V zq" ]);
  Alcotest.(check string) "a raw macro at top level installs for good" "int:7" (val_str (memv "V"));
  Alcotest.(check int) "still active" 1 (nud_count "zq")

(* A raw macro run inside a scope installs into that scope, skipping its own activation. *)
let t_raw_definer_installs_for_caller () =
  run_live
    (lines
       [ "_store D _macro"; "    _activate " ^ zq_rule 7; "_end"; "_store F _scope _macro"; "    _exec D";
         "    _store IN zq"; "_end"; "_exec F" ]);
  Alcotest.(check string) "the caller's scope sees it" "int:7" (val_str (memv "IN"));
  Alcotest.(check int) "gone with the caller's scope" 0 (nud_count "zq")

(* --- _catch / _throw and kernel errors as values (T-082, ADR 0154, 0166) ------------------ *)

(* A program run as the file [t.prs], so a position names its source. *)
let run_named text =
  Eval.reset ();
  boot ();
  Eval.run_toplevel ~src:"t.prs" (Lex.tokenize ~src:"t.prs" text)

(* The class and message a run ends with; a [Thrown] must never leave the evaluator. *)
let error_of f =
  match f () with
  | _ -> ("none", "")
  | exception LexError m -> ("LexError", m)
  | exception ParseError (m, _) -> ("ParseError", m)
  | exception BuildError m -> ("BuildError", m)
  | exception RunError m -> ("RunError", m)
  | exception Thrown _ -> ("Thrown", "")

let dict_has k = Hashtbl.mem Build.mem k

(* the tag equality: one test per rule of the Behaviour delta *)

let t_tag_equal_by_value () =
  let str = seq_of_string and lst = seq_of_list TNil in
  let same name a b = Alcotest.(check bool) (name ^ ": equal") true (Eval.tag_equal a b)
  and differ name a b = Alcotest.(check bool) (name ^ ": different") false (Eval.tag_equal a b) in
  same "ints" (Val (Int 3)) (Val (Int 3));
  differ "ints" (Val (Int 3)) (Val (Int 4));
  same "floats" (Val (Flt 1.5)) (Val (Flt 1.5));
  differ "floats" (Val (Flt 1.5)) (Val (Flt 2.5));
  same "chars" (Val (Chr 65)) (Val (Chr 65));
  differ "chars" (Val (Chr 65)) (Val (Chr 66));
  same "strings" (str "abc") (str "abc");
  differ "strings by element" (str "abc") (str "abd");
  differ "a string and its prefix" (str "abc") (str "ab");
  same "lists" (lst [ Val (Int 1); str "a" ]) (lst [ Val (Int 1); str "a" ]);
  same "nested lists" (lst [ lst [ Val (Int 1) ] ]) (lst [ lst [ Val (Int 1) ] ]);
  differ "lists by element" (lst [ Val (Int 1); str "a" ]) (lst [ Val (Int 1); str "b" ]);
  differ "lists by length" (lst [ Val (Int 1) ]) (lst [ Val (Int 1); Val (Int 1) ]);
  same "NIL" Nil Nil;
  same "keys" (pk "a") (pk "a");
  differ "keys by name" (pk "a") (pk "b");
  differ "a key and a place in it" (pk "a") (pk ~path:[ 0 ] "a");
  same "key paths" (pk ~path:[ 0; 1 ] "a") (pk ~path:[ 0; 1 ] "a");
  differ "key paths by index" (pk ~path:[ 0 ] "a") (pk ~path:[ 1 ] "a")

let t_tag_equal_sorts_differ () =
  List.iter
    (fun (name, a, b) ->
      Alcotest.(check bool) (name ^ ": never equal") false (Eval.tag_equal a b);
      Alcotest.(check bool) (name ^ ": never equal, flipped") false (Eval.tag_equal b a))
    [ ("an int and a char", Val (Int 65), Val (Chr 65))
    ; ("an int and a float", Val (Int 1), Val (Flt 1.0))
    ; ("a number and a string", Val (Int 1), seq_of_string "1")
    ; ("NIL and an int", Nil, Val (Int 0))
    ; ("NIL and a list", Nil, seq_of_list TNil [])
    ; ("NIL and a string", Nil, seq_of_string "")
    ; ("a key and a string", pk "a", seq_of_string "a") ]

(* code is identity, not structure: two equal-looking blocks are never the same target *)
let t_tag_equal_code () =
  let macro id =
    Macro { id; toks = [||]; cap = Grammar.empty; cache = Hashtbl.create 1; site = None; scope = Unscoped; shape = ref Unknown }
  in
  Alcotest.(check bool) "a macro by its body id" true (Eval.tag_equal (macro 4) (macro 4));
  Alcotest.(check bool) "another body id" false (Eval.tag_equal (macro 4) (macro 5));
  let r1 = mk ~prec:1 ~right:false ~role:Nud ~head:"a" ~pattern:[] in
  let r2 = mk ~prec:1 ~right:false ~role:Nud ~head:"a" ~pattern:[] in
  Alcotest.(check bool) "a rule by its identity, a copy included" true
    (Eval.tag_equal (RuleV (Syntax r1)) (RuleV (Syntax { r1 with prec = 9 })));
  Alcotest.(check bool) "an equal-looking rule is another" false
    (Eval.tag_equal (RuleV (Syntax r1)) (RuleV (Syntax r2)));
  Alcotest.(check bool) "a lexical rule by its identity" true
    (Eval.tag_equal (RuleV (Lexical (lrule ~lv:7 []))) (RuleV (Lexical (lrule ~lv:7 []))));
  Alcotest.(check bool) "another lexical rule" false
    (Eval.tag_equal (RuleV (Lexical (lrule ~lv:7 []))) (RuleV (Lexical (lrule ~lv:8 []))));
  (* built from a runtime string, so the two are distinct allocations *)
  let pat s = Pat { els = [ EStr (String.concat "" [ s ]) ] } in
  let nt s = NT { sort = Sort TNil; dst = String.concat "" [ s ]; collect = false; mode = Plain } in
  let p = pat "a" and n = nt "X" in
  Alcotest.(check bool) "a pattern by physical identity" true (Eval.tag_equal p p);
  Alcotest.(check bool) "an equal-looking pattern is another" false (Eval.tag_equal p (pat "a"));
  Alcotest.(check bool) "an NT by physical identity" true (Eval.tag_equal n n);
  Alcotest.(check bool) "an equal-looking NT is another" false (Eval.tag_equal n (nt "X"))

(* `_catch` / `_throw` *)

let t_catch_yields_the_result () =
  run_core "_store R _catch 1 _macro 7 _end\n";
  Alcotest.(check string) "no throw: the macro's result" "int:7" (val_str (memv "R"))

let t_catch_yields_the_payload () =
  run_core (lines [ "_store R _catch 1 _macro"; "    _throw 1 42"; "    _store SKIPPED 1"; "_end" ]);
  Alcotest.(check string) "the throw's payload" "int:42" (val_str (memv "R"));
  Alcotest.(check bool) "the units after the throw never ran" false (dict_has "SKIPPED")

let t_catch_takes_a_macro_key_and_a_key_tag () =
  run_core (lines [ "_store T 3"; "_store M _macro _throw 3 4 _end"; "_store R _catch T M" ]);
  Alcotest.(check string) "a key's tag is its value, a key's macro is activated" "int:4" (val_str (memv "R"))

let t_catch_innermost_wins () =
  run_core
    (lines
       [ "_store R _catch 1 _macro"
       ; "    _store A _catch 1 _macro _throw 1 10 _end"
       ; "    _store B 20"
       ; "    _throw 1 30"
       ; "    _store C 40"
       ; "_end" ]);
  Alcotest.(check string) "the inner catch took its own throw" "int:10" (val_str (memv "A"));
  Alcotest.(check string) "the run went on in the outer macro" "int:20" (val_str (memv "B"));
  Alcotest.(check string) "the outer catch took the second" "int:30" (val_str (memv "R"));
  Alcotest.(check bool) "and nothing ran after it" false (dict_has "C")

let t_throw_passes_a_foreign_catch () =
  run_core
    (lines
       [ "_store R _catch 1 _macro"
       ; "    _store A _catch 2 _macro _throw 1 10 _end"
       ; "    _store B 20"
       ; "_end" ]);
  Alcotest.(check string) "the outer catch got it" "int:10" (val_str (memv "R"));
  Alcotest.(check bool) "the inner catch's store never ran" false (dict_has "A");
  Alcotest.(check bool) "nor the rest of the outer body" false (dict_has "B")

let t_catch_tags_by_sort () =
  run_core "_store R _catch _word foo _macro _throw _word foo 5 _end\n";
  Alcotest.(check string) "strings compare by their characters" "int:5" (val_str (memv "R"));
  expect_run (fun () -> run_core "_catch 1 _macro _throw _word 1 5 _end\n")

(* `_catching` (ADR 0172) *)

let t_catching_yields_the_payload () =
  run_core
    (lines
       [ "_store R _exec _catching K _macro"; "    _throw K 7"; "    _store SKIPPED 1"; "_end"
       ; "_store S _exec _catching K _macro 3 _end" ]);
  Alcotest.(check string) "a throw to K ends the activation with its payload" "int:7" (val_str (memv "R"));
  Alcotest.(check bool) "the units after it never ran" false (dict_has "SKIPPED");
  Alcotest.(check string) "no throw: the body's result" "int:3" (val_str (memv "S"))

let t_catching_declares_a_fresh_tag () =
  run_core
    (lines
       [ "_store M _catching K _macro"; "    _store SEEN _append SEEN K"; "_end"
       ; "_store SEEN EMPTY_LIST"; "_exec M"; "_exec M" ]);
  Alcotest.(check string) "K is local to the activation" "nil" (val_str (memv "K"));
  Alcotest.(check bool) "each activation draws another tag" false
    (Eval.tag_equal (Eval.coerce TNil (pk ~path:[ 0 ] "SEEN")) (Eval.coerce TNil (pk ~path:[ 1 ] "SEEN")));
  Alcotest.(check string) "a kernel string" "catch#1" (text_of (Eval.coerce TNil (pk ~path:[ 0 ] "SEEN")))

let t_catching_rule_recursion () =
  run_core
    (lines
       [ "_activate _rule 5 _pattern _word down _bind N _end _catching RT _macro"
       ; "    _if N _macro"
       ; "        _store R down _sub N 1"
       ; "        _throw RT _add R 10"
       ; "    _end _macro"
       ; "        _throw RT 0"
       ; "    _end"
       ; "    _store SKIPPED 1"
       ; "_end"
       ; "_store OUT down 3" ]);
  Alcotest.(check string) "each level returned its own value through its own tag" "int:30"
    (val_str (memv "OUT"));
  Alcotest.(check bool) "no level ran past its throw" false (dict_has "SKIPPED")

let t_catching_dead_tag () =
  expect_run_msg "no matching _catch" (fun () ->
      run_core
        (lines [ "_store M _catching K _macro _store SAVED K _end"; "_exec M"; "_throw SAVED 1" ]))

let t_catching_passes_a_foreign_throw () =
  run_core
    (lines
       [ "_store R _catch 1 _macro"; "    _exec _catching K _macro _throw 1 5 _end"; "    _store B 2"; "_end" ]);
  Alcotest.(check string) "the outer catch got it" "int:5" (val_str (memv "R"));
  Alcotest.(check bool) "the rest of the outer body never ran" false (dict_has "B")

let t_catching_scope_and_operands () =
  run_core "_store M _scope _catching K _macro _throw K 4 _end
_store R _exec M
";
  Alcotest.(check string) "_scope leaves a catching macro catching" "int:4" (val_str (memv "R"));
  expect_run (fun () -> run_core "_catching K 5
");
  expect_run (fun () -> run_core "_store L EMPTY_LIST
_store L _append L 1
_catching _nth L 0 _macro _end
")

let t_error_tag_catches_a_user_throw () =
  run_core "_store R _catch ERROR _macro _throw ERROR 7 _end\n";
  Alcotest.(check string) "ERROR is a tag like any other" "int:7" (val_str (memv "R"))

let t_error_is_a_default () =
  run_core "_store X 1\n";
  Alcotest.(check string) "the string ERROR" "ERROR" (text_of (memv "ERROR"))

let t_throw_without_catch_is_a_run_error () =
  expect_run (fun () -> run_core "_throw 1 42\n");
  expect_run (fun () -> run_core "_catch 1 _macro _throw 2 5 _end\n");
  expect_run_msg "(line 2 in t.prs)" (fun () -> run_named "_store A 1\n_throw 1 2\n")

let t_throw_to_a_dead_target_is_a_run_error () =
  expect_run (fun () ->
      run_core (lines [ "_store M _macro _throw 5 1 _end"; "_catch 5 _macro _end"; "_exec M" ]))

(* unwinding *)

let t_unwind_pops_the_frames () =
  Frame.max_depth := 12;
  Fun.protect ~finally:(fun () -> Frame.max_depth := 10000) (fun () ->
      (* each iteration throws out of three frames; were they left on the stack, thirty rounds
         would pass the limit of twelve *)
      run_core
        (lines
           [ "_store DEEP _macro _throw 1 7 _end"
           ; "_store MID _macro _exec DEEP _end"
           ; "_store N 30"
           ; "_while N _macro"
           ; "    _store N _sub N 1"
           ; "    _store R _catch 1 _macro _exec MID _end"
           ; "_end" ]));
  Alcotest.(check string) "every round was caught" "int:7" (val_str (memv "R"));
  Alcotest.(check string) "the loop ran to its end" "int:0" (val_str (memv "N"));
  Alcotest.(check int) "the stack is back at frame 0's pop" 0 !Frame.depth

let t_unwind_keeps_dict_writes () =
  run_core (lines [ "_store R _catch 1 _macro"; "    _store W 5"; "    _throw 1 0"; "_end" ]);
  Alcotest.(check string) "the write before the throw stays" "int:5" (val_str (memv "W"))

let t_unwind_closes_the_scope () =
  run_core
    (lines
       [ "_store F _scope _macro"; "    _activate " ^ zq_rule 7; "    _throw 1 5"; "_end"
       ; "_store R _catch 1 F" ]);
  Alcotest.(check string) "the throw was caught" "int:5" (val_str (memv "R"));
  Alcotest.(check int) "the scope's rule is withdrawn" 0 (nud_count "zq")

let t_unwind_keeps_an_unscoped_activation () =
  run_core
    (lines
       [ "_store G _macro"; "    _activate " ^ zq_rule 7; "    _throw 1 5"; "_end"; "_store R _catch 1 G" ]);
  Alcotest.(check int) "a rule activated with no scope open stays" 1 (nud_count "zq")

let t_throw_passes_an_eval_driven_string () =
  Eval.reset ();
  boot ();
  Eval.store "SRC" (seq_of_string "_throw 1 9\n_store AFTER 1\n");
  Eval.store "NAME" (seq_of_string "t.prs");
  Eval.run_toplevel (Lex.tokenize "_store R _catch 1 _macro _eval SRC NAME _end\n");
  Alcotest.(check string) "caught beyond the driven stream" "int:9" (val_str (memv "R"));
  Alcotest.(check bool) "the rest of the string never ran" false (dict_has "AFTER");
  Alcotest.(check int) "its frame 0 is gone" 0 !Frame.depth

(* a throw out of a parse-time action: its parse caches nothing, its literal is not memoised *)
let t_throw_out_of_a_parse_time_action () =
  run_core
    (lines
       [ "_store ACT_M _macro _throw 1 9 _end"
       ; "_activate _lexrule _chars _word @ ACT_M"
       ; "_store M _macro @ _end"
       ; "_store R _catch 1 M" ]);
  Alcotest.(check string) "the action's throw reached the catch" "int:9" (val_str (memv "R"));
  Alcotest.(check int) "no literal-memo entry" 0 (Hashtbl.length Eval.literal_memo);
  match memv "M" with
  | Macro m -> Alcotest.(check int) "no parse-cache entry" 0 (Hashtbl.length m.cache)
  | v -> Alcotest.failf "M should be a macro, got %s" (val_str v)

(* kernel errors as values *)

let boom_rule =
  [ "_store BOOM_M _macro"; "    _add 1 _word a"; "_end"
  ; "_activate _rule 90 _pattern _word boom _end BOOM_M" ]

(* WHERE names the user's line (the unit at frame 0), not the line inside the rule body, then the
   frame chain; the message carries no position *)
let t_kernel_run_error_is_caught_as_a_triple () =
  run_named
    (lines (boom_rule @ [ "_store R _catch ERROR _macro"; "    boom"; "_end"; "_store AFTER 1" ]));
  (match triple_of "R" with
   | [ kind; msg; where ] ->
       Alcotest.(check string) "KIND" "RunError" kind;
       Alcotest.(check string) "MESSAGE is bare" "_add: int and string" msg;
       Alcotest.(check bool) ("WHERE starts at the user's line: " ^ where) true
         (String.starts_with ~prefix:" (line 5 in t.prs) in macro#" where);
       Alcotest.(check bool) "and ends at frame 0" true
         (String.ends_with ~suffix:"<- top-level (t.prs)" where);
       (* the catch's frame; `boom`'s body is one unit and has none (ADR 0206) *)
       Alcotest.(check int) "the catch's frame is named" 1 (count_sub where "macro#")
   | _ -> Alcotest.fail "unreachable");
  Alcotest.(check string) "the run went on after the catch" "int:1" (val_str (memv "AFTER"));
  Alcotest.(check int) "with the stack back at frame 0" 0 !Frame.depth

let t_kernel_parse_error_keeps_its_tokens_line () =
  run_named
    (lines
       [ "_store R _catch ERROR _macro"; "  _store a 1"; "  _notacoreop a"; "  a"; "_end" ]);
  Alcotest.(check (list string)) "the token's line (3), not the user's (1); no macro-body note"
    [ "ParseError"; "trailing token \"a\" after expression unit"; " (line 3 in t.prs)" ]
    (triple_of "R")

let t_kernel_build_error_has_no_chain () =
  run_named (lines [ "_store R _catch ERROR _macro _alt _word a _end _end" ]);
  Alcotest.(check (list string)) "KIND, bare message, the user's line only"
    [ "BuildError"; "_alt takes at least two branches"; " (line 1 in t.prs)" ]
    (triple_of "R")

let t_kernel_error_in_an_eval_string_names_its_stream () =
  Eval.reset ();
  boot ();
  Eval.store "SRC" (seq_of_string "_add MISSING 1\n");
  Eval.store "NAME" (seq_of_string "t.prs");
  Eval.run_toplevel (Lex.tokenize "_store R _catch ERROR _macro _eval SRC NAME _end\n");
  match triple_of "R" with
  | [ kind; msg; where ] ->
      Alcotest.(check string) "KIND" "RunError" kind;
      Alcotest.(check string) "MESSAGE" "MISSING: undefined key" msg;
      Alcotest.(check bool) ("the innermost frame 0 is the string: " ^ where) true
        (String.starts_with ~prefix:" (line 1 in <t.prs>)" where)
  | _ -> Alcotest.fail "unreachable"

(* ERROR is read from the dict at the conversion, so a program can rename it *)
let t_kernel_error_goes_to_the_current_error_tag () =
  run_core
    (lines [ "_store ERROR _word BOOM"; "_store R _catch _word BOOM _macro _add 1 _word a _end" ]);
  match triple_of "R" with
  | kind :: _ -> Alcotest.(check string) "caught under the new tag" "RunError" kind
  | [] -> Alcotest.fail "unreachable"

let t_depth_limit_can_be_caught () =
  Frame.max_depth := 50;
  Fun.protect ~finally:(fun () -> Frame.max_depth := 10000) (fun () ->
      run_core
        (lines
           [ "_store LOOP_M _macro _exec LOOP_M _end"
           ; "_store R _catch ERROR _macro _exec LOOP_M _end"
           ; "_store AFTER _catch ERROR _macro 5 _end" ]));
  (match triple_of "R" with
   | [ kind; msg; _ ] ->
       Alcotest.(check string) "KIND" "RunError" kind;
       Alcotest.(check string) "MESSAGE" "stack depth limit 50 exceeded (runaway recursion?)" msg
   | _ -> Alcotest.fail "unreachable");
  Alcotest.(check string) "a normal call afterwards works" "int:5" (val_str (memv "AFTER"));
  Alcotest.(check int) "the stack is back" 0 !Frame.depth

(* a catch for another tag does not stop a kernel error; the fallback prints it as before *)
let t_kernel_error_through_a_foreign_catch () =
  let cls, msg = error_of (fun () -> run_named "_catch 1 _macro _add 1 _word a _end\n") in
  Alcotest.(check string) "still a RunError" "RunError" cls;
  Alcotest.(check bool) ("with today's text: " ^ msg) true
    (String.starts_with ~prefix:"_add: int and string (line 1 in t.prs) in macro#" msg
     && String.ends_with ~suffix:"<- top-level (t.prs)" msg)

(* the fallback printer *)

let throw_triple k m w =
  Printf.sprintf "_throw ERROR _append _append _append EMPTY_LIST _word %s _word %s _word %s\n" k m w

let t_fallback_prints_a_triple_as_its_class () =
  List.iter
    (fun cls ->
      let got, msg = error_of (fun () -> run_core (throw_triple cls "boom" "@here")) in
      Alcotest.(check (pair string string)) ("class " ^ cls) (cls, "boom@here") (got, msg))
    [ "LexError"; "ParseError"; "BuildError"; "RunError" ]

let t_fallback_names_any_other_value () =
  List.iter
    (fun (name, src) ->
      let cls, msg = error_of (fun () -> run_core src) in
      Alcotest.(check string) (name ^ ": class") "RunError" cls;
      Alcotest.(check bool) (name ^ ": " ^ msg) true
        (String.starts_with ~prefix:"uncaught throw to ERROR: " msg))
    [ ("a number", "_throw ERROR 42\n")
    ; ("a string", "_throw ERROR _word hello\n")
    ; ("a triple of an unknown class", throw_triple "Foo" "boom" "@here")
    ; ("a pair", "_throw ERROR _append _append EMPTY_LIST _word RunError _word boom\n")
    ; ("a triple that is not all strings",
       "_throw ERROR _append _append _append EMPTY_LIST _word RunError _word boom 3\n") ];
  Alcotest.(check string) "the value as _print renders it" "uncaught throw to ERROR: 42"
    (snd (error_of (fun () -> run_core "_throw ERROR 42\n")))

(* --- native macros (ADR 0161): a rule whose body is a prim reduces without an activation ------- *)

(* A prim that records the frame depth it runs at and the values it was handed. *)
let probe ?(operands = [ OValue; OValue ]) () =
  let seen = ref [] in
  let p =
    { word = "_probe"; name = ""; operands = Some operands; pat = Native.default_pat (Some operands);
      run = (fun vs -> seen := (!Frame.depth, vs) :: !seen; Val (Int 0)) }
  in
  (p, seen)

let t_native_rule_adds () =
  run_core
    (String.concat "\n"
       [ "_activate _rule 0 _pattern _word plus _bind a _bind b _end _fix __ARITH__ 0 _ARITH_ADD"
       ; "_store R plus 2 3"; "" ]);
  Alcotest.(check string) "plus 2 3 reduces by __ARITH__" "int:5" (val_str (memv "R"))

let t_native_rule_no_frame () =
  let p, seen = probe () in
  Eval.reset (); boot ();
  Eval.store "PROBE" (Native p);
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "\n"
          [ "_activate _rule 0 _pattern _word probe _bind a _bind b _end PROBE"
          ; "probe 1 2"
          ; "_store M _macro probe 3 4 _end"
          ; "_exec M"; "" ]));
  (* frame 0 is one frame deep, the macro two: the native adds none *)
  Alcotest.(check (list int)) "depth at each call is the caller's" [ 1; 2 ]
    (List.rev_map fst !seen)

(* --- single-unit bodies (ADR 0206): an unscoped body of one unit reduces in its caller's frame ---- *)

(* Frames pushed by one top-level line beyond frame 0's own. *)
let frames_of line =
  let before = !Frame.pushed in
  Eval.run_toplevel (Lex.tokenize (line ^ "\n"));
  !Frame.pushed - before - 1

let t_single_unit_body_pushes_no_frame () =
  run_core
    (lines
       [ "_activate _rule 0 _pattern _word dbl _bind A _end _macro _add A A _end"
       ; "_activate _rule 0 _pattern _word dbl2 _bind A _end _macro"
       ; "    _store T A"
       ; "    _add T T"
       ; "_end"
       ; "_activate _rule 0 _pattern _word dbl3 _bind A _end _scope _macro _add A A _end"
       ; "_store F _lambda _append EMPTY_LIST _word A _macro _add A A _end" ]);
  Alcotest.(check int) "single unit, first reduction: no frame" 0 (frames_of "_store R1 dbl 21");
  Alcotest.(check int) "and every later one" 0 (frames_of "_store R1 dbl 21");
  Alcotest.(check int) "a lambda of one unit: no frame" 0 (frames_of "_store R4 _apply F _append EMPTY_LIST 21");
  Alcotest.(check int) "two units: one frame" 1 (frames_of "_store R2 dbl2 21");
  Alcotest.(check int) "a scoped body: one frame" 1 (frames_of "_store R3 dbl3 21");
  Alcotest.(check (list string)) "same results either way"
    [ "int:42"; "int:42"; "int:42"; "int:42" ]
    (List.map (fun k -> val_str (memv k)) [ "R1"; "R2"; "R3"; "R4" ])

(* Resolution inside the body is that of a frame of its own: a computed key named like a slot hits
   the slot, a lambda built there captures the slot namespace. *)
let t_single_unit_body_resolves_its_slots () =
  run_core
    (lines
       [ "_store A 100"
       ; "_activate _rule 0 _pattern _word inc _bind A _end _macro _add _get _word A 1 _end"
       ; "_activate _rule 0 _pattern _word mk _bind A _end _macro _lambda EMPTY_LIST _macro _add A 1 _end _end"
       ; "_store R1 inc 5"
       ; "_store F mk 41"
       ; "_store R2 _apply F EMPTY_LIST" ]);
  Alcotest.(check string) "the computed key hits the slot" "int:6" (val_str (memv "R1"));
  Alcotest.(check string) "the lambda sees the slot" "int:42" (val_str (memv "R2"))

(* A place into the slot namespace is read through before the namespace ends. *)
let t_single_unit_body_reads_its_places_through () =
  run_core
    (lines
       [ "_activate _rule 0 _pattern _word first _bind A _end _macro _nth A 0 _end"
       ; "_store L _append _append EMPTY_LIST 7 8"
       ; "_store R first L" ]);
  Alcotest.(check string) "the element, not a place into A" "int:7" (val_str (memv "R"))

let t_single_unit_recursion_hits_the_depth_limit () =
  Frame.max_depth := 50;
  Fun.protect ~finally:(fun () -> Frame.max_depth := 10000) (fun () ->
      run_core
        (lines
           [ "_activate _rule 0 _pattern _word spin _bind A _end _macro spin A _end"
           ; "_store R _catch ERROR _macro spin 1 _end" ]));
  (match triple_of "R" with
   | [ _; msg; _ ] ->
       Alcotest.(check string) "MESSAGE" "stack depth limit 50 exceeded (runaway recursion?)" msg
   | _ -> Alcotest.fail "unreachable");
  Alcotest.(check int) "the depth is back" 0 !Frame.depth

(* The frame chain of a RunError has no entry for a single-unit reduction; a multi-unit body keeps
   its frame. *)
let t_single_unit_body_has_no_chain_entry () =
  let where body =
    run_named
      (lines
         ([ "_store BOOM_M _macro" ] @ body
          @ [ "_end"; "_activate _rule 90 _pattern _word boom _end BOOM_M"
            ; "_store R _catch ERROR _macro"; "    boom"; "_end" ]));
    match triple_of "R" with [ _; _; w ] -> w | _ -> Alcotest.fail "unreachable"
  in
  Alcotest.(check int) "single unit: only the catch's frame" 1
    (count_sub (where [ "    _add 1 _word a" ]) "macro#");
  Alcotest.(check int) "two units: the body's frame too" 2
    (count_sub (where [ "    _store T 1"; "    _add T _word a" ]) "macro#")

(* --- compiled units (ADR 0207): a unit served from its macro's cache runs as compiled code ------- *)

let t_cached_units_run_compiled () =
  let compiled m = Hashtbl.fold (fun _ e acc -> acc && Option.is_some e.ucode) m.cache true in
  run_core
    (lines
       [ "_store M _macro"; "    _store X 1"; "    _add X 2"; "_end"; "_store R _exec M"
       ; "_store D _macro"; "    _activate _rule 0 _pattern _word one _end _macro 1 _end"; "    _add one 2"; "_end"
       ; "_store S _exec D" ]);
  (match memv "M" with
   | Macro m ->
       Alcotest.(check int) "both units cached" 2 (Hashtbl.length m.cache);
       Alcotest.(check bool) "and compiled" true (compiled m)
   | _ -> Alcotest.fail "M is a macro");
  (match memv "D" with
   | Macro m ->
       Alcotest.(check int) "a unit after a grammar change stays uncached" 1 (Hashtbl.length m.cache);
       Alcotest.(check bool) "the cached one compiled" true (compiled m)
   | _ -> Alcotest.fail "D is a macro");
  Alcotest.(check (list string)) "results" [ "int:3"; "int:3" ] [ val_str (memv "R"); val_str (memv "S") ]

(* [line] at frame 0, where it is interpreted, and from a macro's cache, where it is compiled, each
   after [pre]: the two results. *)
let interpreted_and_compiled ?(setup = []) ?(pre = []) line =
  run_core
    (lines
       (setup @ pre @ [ "_store TOP " ^ line; "_store M _macro" ] @ pre @ [ "_store IN " ^ line; "_end"; "_exec M" ]));
  (val_str (memv "TOP"), val_str (memv "IN"))

let same what expect (top, compiled) =
  Alcotest.(check string) (what ^ ", interpreted") expect top;
  Alcotest.(check string) (what ^ ", compiled") expect compiled

(* Every operand is evaluated before any slot is read: a later operand writing the key an earlier
   one names is seen by the earlier slot. *)
let t_compiled_operand_aliasing () =
  let setup =
    [ "_activate _rule 0 _pattern _word plus _bind a _bind b _end _fix __ARITH__ 0 _ARITH_ADD"
    ; "_activate _rule 0 _pattern _word mplus _bind A _bind B _end _macro _add A B _end" ]
  in
  let pre = [ "_store X 1" ] in
  same "native rule" "int:20" (interpreted_and_compiled ~setup ~pre "plus X _store X 10");
  same "macro rule" "int:20" (interpreted_and_compiled ~setup ~pre "mplus X _store X 10")

(* Every slot is coerced before any operand meets its sort: of a bad place in the first operand
   and a bad type in the second, the type mismatch is raised. *)
let t_compiled_coercion_error_order () =
  let setup = [ "_activate _rule 0 _pattern _word put _bind a _bindtype 5 b _end __STORE__" ] in
  expect_run_msg "type mismatch on bind" (fun () -> run_core (lines (setup @ [ "put 5 _word x" ])));
  run_core (lines (setup @ [ "_store R _catch ERROR _macro"; "    put 5 _word x"; "_end" ]));
  match triple_of "R" with
  | [ _; msg; _ ] -> Alcotest.(check string) "compiled" "type mismatch on bind" msg
  | _ -> Alcotest.fail "unreachable"

(* A macro bound through a sorted slot runs where it was written; a raw slot binds a bare word as
   its key. *)
let t_compiled_site_and_raw_slots () =
  let setup =
    [ "_store Y 1"
    ; "_activate _rule 0 _pattern _word call _bind M _bind Y _end _macro _exec M _end"
    ; "_activate _rule 0 _pattern _word setv _bindraw K _bind V _end __STORE__" ]
  in
  same "the macro sees its site's Y" "int:1" (interpreted_and_compiled ~setup "call _macro Y _end 2");
  same "the raw slot stores into the word" "int:5"
    (interpreted_and_compiled ~setup ~pre:[ "setv FOO 5" ] "FOO")

(* A place into a single-unit body's slot namespace is read through, called from either path. *)
let t_compiled_single_unit_read_through () =
  let setup =
    [ "_activate _rule 0 _pattern _word first _bind A _end _macro _nth A 0 _end"
    ; "_store L _append _append EMPTY_LIST 7 8" ]
  in
  same "the element" "int:7" (interpreted_and_compiled ~setup "first L")

let t_native_rule_slot_order () =
  let p, seen = probe () in
  Eval.reset (); boot ();
  Eval.store "PROBE" (Native p);
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "\n"
          [ "_activate _rule 0 _pattern _word swap _bind b _bind a _end PROBE"
          ; "swap 1 2"; "" ]));
  match !seen with
  | [ (_, [ x; y ]) ] ->
      Alcotest.(check (list string)) "values arrive in pattern order" [ "int:1"; "int:2" ]
        [ val_str x; val_str y ]
  | _ -> Alcotest.fail "the probe ran once with two operands"

let t_native_rule_coerces_by_operand_sort () =
  let p, seen = probe ~operands:[ OPlace; OValue; ORaw ] () in
  Eval.reset (); boot ();
  Eval.store "PROBE" (Native p);
  Eval.store "K" (Val (Int 9));
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "\n"
          [ "_activate _rule 0 _pattern _word probe _bindtype 1 x _bindtype 1 y _bindtype 1 z _end PROBE"
          ; "probe K K K"; "" ]));
  match !seen with
  | [ (_, [ a; b; c ]) ] ->
      Alcotest.(check (list string)) "OPlace keeps the key, OValue derefs it, ORaw leaves it"
        [ "place:K"; "int:9"; "place:K" ] [ val_str a; val_str b; val_str c ]
  | _ -> Alcotest.fail "the probe ran once with three operands"

let t_native_rule_store_place () =
  run_core
    (String.concat "\n"
       [ "_activate _rule 0 _pattern _word st _bindtype 1 k _bind v _end __STORE__"
       ; "st X 5"; "" ]);
  Alcotest.(check string) "a place-typed target writes the key" "int:5" (val_str (memv "X"))

let t_native_rule_store_sort_mismatch () =
  expect_run_msg "expected a place, got a int" (fun () ->
      run_core
        (String.concat "\n"
           [ "_store X 7"
           ; "_activate _rule 0 _pattern _word st _bind k _bind v _end __STORE__"
           ; "st X 5"; "" ]))

let t_native_rule_collect_slot () =
  let p, seen = probe ~operands:[ OValue ] () in
  Eval.reset (); boot ();
  Eval.store "PROBE" (Native p);
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "\n"
          [ "_activate _rule 90 _pattern _word in[ _rep _collect _bind IN _end _word ] _end PROBE"
          ; "in[ 1 2 3 ]"; "" ]));
  match !seen with
  | [ (_, [ VSeq (_, s) ]) ] -> Alcotest.(check int) "the collect slot hands one list" 3 s.len
  | _ -> Alcotest.fail "the probe ran once with the collected list"

let t_native_rule_loop () =
  run_core
    (String.concat "\n"
       [ "_activate _rule 0 _pattern _word wh _bindtype 1 k _bindtype 2 m _end __WHILE__"
       ; "_store N 3"
       ; "_store C 0"
       ; "wh N _macro"
       ; "  _store N _sub N 1"
       ; "  _store C _add C 1"
       ; "_end"; "" ]);
  Alcotest.(check (list string)) "the loop ran through the native" [ "int:0"; "int:3" ]
    [ val_str (memv "N"); val_str (memv "C") ]

let t_native_runs_only_as_a_rule_body () =
  expect_run_msg "a native macro runs only as a rule body" (fun () -> run_core "_exec __ARITH__\n");
  expect_run_msg "a native macro runs only as a rule body" (fun () ->
      run_core
        (String.concat "\n"
           [ "_activate _rule 0 _pattern _word m _bindtype 2 f _end __SIGN__"
           ; "m __ARITH__"; "" ]));
  expect_run_msg "a native macro runs only as a rule body" (fun () ->
      run_core "_store L _lexrule _pattern _word x _end __ARITH__\n");
  expect_run_msg "a native macro runs only as a rule body" (fun () ->
      run_core "_if 1 __ARITH__ NIL\n")

let t_native_typeof () =
  run_core "_store T _typeof __ARITH__\n";
  Alcotest.(check string) "a native is id 9" "int:9" (val_str (memv "T"));
  Alcotest.(check string) "its sort name" "native macro" (Eval.sort_name (memv "__ARITH__"));
  Alcotest.(check string) "its dump form" "native __ARITH__" (Eval.value_str (memv "__ARITH__"))

let t_preload_fills_the_natives () =
  Eval.reset (); Defaults.preload ();
  let names = List.filter_map (fun (p : prim) -> if p.name = "" then None else Some p.name) Native.all in
  Alcotest.(check int) "39 natives: the delta set and the five readers" 39 (List.length names);
  List.iter
    (fun n ->
      match Hashtbl.find_opt Build.mem n with
      | Some (Native p) -> Alcotest.(check string) ("native under " ^ n) n p.name
      | Some _ | None -> Alcotest.failf "%s is not a native after preload" n)
    names;
  List.iter
    (fun n -> Alcotest.(check bool) (n ^ " is folded into its family") false (Hashtbl.mem Build.mem n))
    [ "__CATCHING__"; "__RULERIGHT__"; "__LEXSPLIT__"; "__LEXSKIP__"; "__ADD__"; "__CHARS__" ];
  Alcotest.(check int) "no body id allocated" 1 !Build.next_body_id

(* The prelude gives every surface word one nud rule whose native body — a named native or one
   derived by `_fix` (ADR 0175) — takes one operand per bound name of its pattern, and every named
   native is the body, or the base of a body, of at least one of them, the readers included. *)
let t_prelude_rule_per_native () =
  Eval.reset (); boot ();
  let named = List.filter (fun (p : prim) -> p.name <> "") Native.all in
  (* `__SLOT__`'s, `__ARITH__`'s, `__ELEM__`'s and `__SEQ__`'s words are family names; their surface words follow *)
  let words =
    List.filter (fun w -> not (List.mem w [ "_slot"; "_arith"; "_elem"; "_seq" ])) (List.map (fun (p : prim) -> p.word) named)
    @ [ "_append"; "_cat"; "_add"; "_sub"; "_mul"; "_div"; "_mod"; "_and"; "_or"; "_xor"; "_lshift"; "_rshift"; "_chars";
        "_notchars"; "_notword"; "_till";  "_ruleright"; "_lexsplit"; "_lexskip"; "_opt"; "_rep"; "_alt"; "_bind"; "_bindtype"; "_bindraw";
        "_binddefer"; "_bindbody"; "_bindin" ]
  in
  let bodies =
    List.map
      (fun w ->
        match Grammar.find_nud !Grammar.current w with
        | [ { macro = Native q; pattern; _ } ] ->
            let slots = List.length (List.sort_uniq String.compare (List.map (fun s -> s.dst) (Parse.opt_slots pattern))) in
            Alcotest.(check int) (w ^ " binds one name per operand")
              (match q.operands with Some l -> List.length l | None -> -1) slots;
            q.name
        | [] | _ :: _ -> Alcotest.failf "%s: expected exactly one prelude rule over a native" w)
      (List.sort_uniq String.compare words)
  in
  List.iter
    (fun (p : prim) ->
      Alcotest.(check bool) (p.name ^ " backs a prelude rule") true
        (List.exists (fun b -> b = p.name || String.starts_with ~prefix:(p.name ^ " ") b) bodies))
    named;
  Alcotest.(check bool) "_OP_PREC is stored once" true
    (match memv "_OP_PREC" with Val (Int n) -> n = max_int | _ -> false)

(* --- constant operands (ADR 0175) --------------------------------------------------- *)

let t_fix_dump_and_nesting () =
  run_core "_store F _fix __SCOPE__ 0 NIL\n_store G _fix _fix __LEXRULE__ 0 2 1 NIL\n";
  Alcotest.(check string) "one fixing" "native __SCOPE__ 0=nil" (Eval.value_str (memv "F"));
  Alcotest.(check string) "fixings stack, each index into what is left" "native __LEXRULE__ 0=2 1=nil"
    (Eval.value_str (memv "G"));
  match memv "G" with
  | Native { operands = Some [ OValue ]; _ } -> ()
  | v -> Alcotest.failf "expected a one-operand native, got %s" (Eval.value_str v)

let t_fix_equality () =
  run_core "_store A _fix __SCOPE__ 0 NIL\n_store B _fix __SCOPE__ 0 NIL\n_store C _fix __RULE__ 0 1\n";
  Alcotest.(check bool) "two equal fixings are one tag" true (Eval.tag_equal (memv "A") (memv "B"));
  Alcotest.(check bool) "a fixing is not its base" false (Eval.tag_equal (memv "A") (memv "__SCOPE__"));
  Alcotest.(check bool) "nor another family's" false (Eval.tag_equal (memv "A") (memv "C"))

let t_fix_run_errors () =
  expect_run_msg "expected a native macro" (fun () -> run_core "_fix 5 0 1\n");
  expect_run_msg "no operand 2" (fun () -> run_core "_fix __SCOPE__ 2 1\n");
  expect_run_msg "no operand -1" (fun () -> run_core "_fix __SCOPE__ _sub 0 1 1\n");
  expect_run_msg "must be an int" (fun () -> run_core "_fix __SCOPE__ NIL 1\n");
  expect_run_msg "variable number" (fun () -> ignore (Native.fix { word = "_var"; name = ""; operands = None; pat = []; run = (fun _ -> Nil) } 0 Nil))

(* A fixed body keeps the native path: no frame, the constant at its position, uncoerced. *)
let t_fix_body_no_frame () =
  let p, seen = probe () in
  Eval.reset (); boot ();
  Eval.store "PROBE" (Native p);
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "\n"
          [ "_activate _rule 0 _pattern _word probe _bind b _end _fix PROBE 0 NIL"
          ; "probe 1"
          ; "_store M _macro probe 2 _end"
          ; "_exec M"; "" ]));
  Alcotest.(check (list int)) "depth at each call is the caller's" [ 1; 2 ] (List.rev_map fst !seen);
  Alcotest.(check (list string)) "the constant first, as it was fixed" [ "nil"; "int:1" ]
    (List.map val_str (snd (List.nth (List.rev !seen) 0)))

let t_rule_family () =
  run_core
    "_store L _rule 5 _pattern _bind A _word ^ _bind B _end _macro _end\n\
     _store R _ruleright 5 _pattern _bind A _word ^ _bind B _end _macro _end\n";
  let right v = match v with RuleV (Syntax r) -> r.right | _ -> Alcotest.fail "expected a rule" in
  Alcotest.(check bool) "_rule is left" false (right (memv "L"));
  Alcotest.(check bool) "_ruleright is right" true (right (memv "R"));
  expect_run_msg "associativity"
    (fun () ->
      run_core
        "_activate _rule 0 _pattern _word badrule _bindraw A _bindraw B _bindraw C _end _fix __RULE__ 0 7\n\
         badrule 5 _pattern _word x _end _macro _end\n")

let t_lexrule_family () =
  run_core
    "_store C _lexrule _chars _word a NIL\n_store S _lexsplit _chars _word a NIL\n_store K _lexskip _chars _word a\n";
  let kind v = match v with RuleV (Lexical l) -> l.lkind | _ -> Alcotest.fail "expected a lexical rule" in
  Alcotest.(check bool) "_lexrule chunks" true (kind (memv "C") = Chunk);
  Alcotest.(check bool) "_lexsplit splits" true (kind (memv "S") = Split);
  Alcotest.(check bool) "_lexskip skips" true (kind (memv "K") = Skip);
  expect_run_msg "kind must be"
    (fun () ->
      run_core
        "_activate _rule 0 _pattern _word badlex _bindraw A _bindraw B _end _fix __LEXRULE__ 0 9\n\
         badlex _chars _word a NIL\n");
  expect_run_msg "takes no action"
    (fun () ->
      run_core
        "_activate _rule 0 _pattern _word badskip _bindraw A _bindraw B _end _fix __LEXRULE__ 0 2\n\
         badskip _chars _word a _macro _end\n")

let t_scope_family () =
  run_core "_store M _scope _macro _end\n_store C _catching K _macro _end\n";
  let scope v = match v with Macro m -> m.scope | _ -> Alcotest.fail "expected a macro" in
  Alcotest.(check bool) "_scope scopes" true (scope (memv "M") = Scoped);
  Alcotest.(check bool) "_catching catches at K" true (scope (memv "C") = Catching "K");
  expect_run (fun () -> run_core "_catching 5 _macro _end\n");
  expect_run_msg "_scope: expected a macro" (fun () -> run_core "_scope 5\n")

(* --- loading the prelude (ADR 0170) ----------------------------------------------- *)

let keys_stored () = Hashtbl.fold (fun k _ acc -> k :: acc) Build.mem []

(* `Beside` is the copy dune puts next to the executable: after it the surface names and `_OP_PREC`
   exist, and the interpreter's own parses stay out of the parse log. *)
let t_prelude_beside () =
  Alcotest.(check bool) "the copy sits beside the executable" true
    (Sys.file_exists (Defaults.beside_binary ()));
  Eval.reset ();
  Eval.log_parses := true;
  Fun.protect ~finally:(fun () -> Eval.log_parses := false) (fun () ->
      Defaults.boot Defaults.Beside;
      Alcotest.(check bool) "the logging switch is restored" true !Eval.log_parses);
  Alcotest.(check bool) "_OP_PREC is a prelude key" true (Hashtbl.mem Build.mem "_OP_PREC");
  Alcotest.(check string) "NIL aliases __NIL__" "nil" (val_str (memv "NIL"));
  Alcotest.(check bool) "_store is a rule" true (Grammar.find_nud !Grammar.current "_store" <> []);
  Alcotest.(check string) "the prelude's parses are not the program's" "" (Oracle.dump_parse ())

(* `At path` replaces the beside copy: only that file's rules and keys exist. *)
let t_prelude_explicit_path () =
  with_tmp_path (fun path ->
      let oc = open_out_bin path in
      output_string oc
        "__bootstrap__ put __STORE__
put MARK 7
";
      close_out oc;
      Eval.reset ();
      Defaults.boot (Defaults.At path);
      Alcotest.(check string) "the given file ran" "int:7" (val_str (memv "MARK"));
      Alcotest.(check bool) "the beside copy did not" false (Hashtbl.mem Build.mem "_OP_PREC");
      Alcotest.(check bool) "its own rule is the grammar's" true
        (Grammar.find_nud !Grammar.current "put" <> []))

(* `Bare` is `__bootstrap__` alone: the `__` pre-fills, no rule and no plain name. *)
let t_prelude_bare () =
  Eval.reset ();
  Defaults.boot Defaults.Bare;
  Alcotest.(check bool) "the natives are pre-filled" true (Hashtbl.mem Build.mem "__ARITH__");
  Alcotest.(check bool) "so is __NIL__" true (Hashtbl.mem Build.mem "__NIL__");
  Alcotest.(check bool) "no plain name" false
    (List.exists (fun k -> k = "NIL" || k = "_OP_PREC") (keys_stored ()));
  Alcotest.(check bool) "no op rule" true (Grammar.find_nud !Grammar.current "_store" = []);
  expect_parse (fun () -> Parse.parse_expr !Grammar.current (Lex.tokenize "_store X 1"))

(* A missing or broken prelude is fatal, and its message names the file and the error class. *)
let t_prelude_errors_are_fatal () =
  let boot_msg src =
    with_tmp_path (fun path ->
        let oc = open_out_bin path in
        output_string oc src;
        close_out oc;
        Eval.reset ();
        match Defaults.boot (Defaults.At path) with
        | () -> Alcotest.fail "expected Prelude_error"
        | exception Defaults.Prelude_error m ->
            Alcotest.(check bool) ("names the file: " ^ m) true (contains_sub m path);
            m)
  in
  Alcotest.(check bool) "a stray _end is a ParseError" true
    (contains_sub (boot_msg "_end
") "ParseError");
  Alcotest.(check bool) "a failing run is a RunError" true
    (contains_sub (boot_msg "__bootstrap__ put UNDEFINED_KEY
") "RunError");
  let missing = fresh_tmp_path () in
  Eval.reset ();
  match Defaults.boot (Defaults.At missing) with
  | () -> Alcotest.fail "expected Prelude_error"
  | exception Defaults.Prelude_error m ->
      Alcotest.(check bool) ("a missing file is named: " ^ m) true (contains_sub m "cannot read the prelude")

(* The kernel gate: under `--bare` a program writes a rule with `__bootstrap__` over a native and
   runs it. Nothing but the parser's own syntax word and the pre-filled natives exist, so this is
   the smallest program that proves the kernel stands without the prelude. *)
let t_kernel_gate_bare () =
  Eval.reset ();
  Defaults.boot Defaults.Bare;
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "
"
          [ "__bootstrap__ store __STORE__"
          ; "__bootstrap__ fix __FIX__"
          ; "__bootstrap__ plus fix __ARITH__ 0 0"
          ; "store R plus 1 2"; "" ]));
  Alcotest.(check string) "a rule over a native ran" "int:3" (val_str (memv "R"));
  Alcotest.(check bool) "and nothing of the prelude is there" false (Hashtbl.mem Build.mem "_OP_PREC")

(* The parser's one word is `__bootstrap__` (ADR 0173): under `--bare` no reader form is read, so
   `_macro`, `_pattern`, the slot words, `_collect` and `_activate` are plain keys there. *)
let t_parser_knows_only_bootstrap () =
  Alcotest.(check (list string)) "the parser's prim table" [ "__bootstrap__" ]
    (List.of_seq (Hashtbl.to_seq_keys Parse.prim_tbl));
  Eval.reset ();
  Defaults.boot Defaults.Bare;
  List.iter
    (fun w ->
      Alcotest.(check bool) (w ^ " has no rule under --bare") true (Grammar.find_nud !Grammar.current w = []))
    [ "_macro"; "_pattern"; "_opt"; "_rep"; "_alt"; "_word"; "_bind"; "_bindtype"; "_bindraw"; "_binddefer";
      "_bindbody"; "_bindin"; "_collect"; "_rule"; "_ruleright"; "_activate"; "_fix"; "__rule__"; "__activate__" ];
  Alcotest.(check bool) "`_macro` is a key there" true
    (match Parse.parse_expr !Grammar.current (Lex.tokenize "_macro") with NKey "_macro" -> true | _ -> false)

let t_native_in_a_catch_tag () =
  Alcotest.(check bool) "a native equals itself" true
    (Eval.tag_equal (Native (arith 0)) (Native (arith 0)));
  Alcotest.(check bool) "two natives differ" false
    (Eval.tag_equal (Native (arith 0)) (Native (arith 1)))

(* --- typed slots (ADR 0176, T-080): int/float tags, `_bindtype`, `TSeq TNil`, dispatch ------------- *)

(* The type ids a slot can be typed by, and the tag each names. *)
let all_tags =
  [ TNil; TPlace; TMacro; TPattern; TNT; TInt; TFloat; TChar; TRule; TSeq TNil; TSeq TChar; TSeq TInt;
    TSeq TFloat; TSeq (TSeq TNil) ]

let t_tag_id_int_float () =
  Alcotest.(check int) "int is id 5" 5 (Eval.tag_id TInt);
  Alcotest.(check int) "float is id 6" 6 (Eval.tag_id TFloat);
  Alcotest.(check int) "a list of ints is 16 + 5" 21 (Eval.tag_id (TSeq TInt));
  Alcotest.(check int) "the tag space is _typeof's: an int value" (Eval.tag_id TInt) (Eval.type_id (Val (Int 0)));
  Alcotest.(check int) "the tag space is _typeof's: a float value" (Eval.tag_id TFloat) (Eval.type_id (Val (Flt 0.0)));
  Alcotest.(check string) "int names itself" "int" (Oracle.ttag_str TInt);
  Alcotest.(check string) "float names itself" "float" (Oracle.ttag_str TFloat);
  Alcotest.(check string) "a nested one" "seq(int)" (Oracle.ttag_str (TSeq TInt))

let t_tag_of_id () =
  let check id expected =
    Alcotest.(check bool) (Printf.sprintf "id %d" id) true (Eval.tag_of_id id = expected)
  in
  check 0 (Some TNil); check 1 (Some TPlace); check 2 (Some TMacro); check 3 (Some TPattern);
  check 4 (Some TNT); check 5 (Some TInt); check 6 (Some TFloat); check 7 (Some TChar);
  check 8 (Some TRule);
  check 16 (Some (TSeq TNil)); check 21 (Some (TSeq TInt)); check 23 (Some (TSeq TChar));
  check 32 (Some (TSeq (TSeq TNil)));
  List.iter (fun id -> check id None) [ -1; 9; 10; 15; 25; 41 ];
  List.iter
    (fun t ->
      Alcotest.(check bool) (Printf.sprintf "id %d round-trips" (Eval.tag_id t)) true
        (Eval.tag_of_id (Eval.tag_id t) = Some t))
    all_tags

let t_coerce_int_float () =
  Eval.reset ();
  Eval.store "i" (Val (Int 3));
  Eval.store "f" (Val (Flt 1.5));
  Alcotest.(check string) "TInt derefs a key" "int:3" (val_str (Eval.coerce TInt (pk "i")));
  Alcotest.(check string) "TInt keeps an int" "int:7" (val_str (Eval.coerce TInt (Val (Int 7))));
  Alcotest.(check string) "TFloat derefs a key" "flt:1.5" (val_str (Eval.coerce TFloat (pk "f")));
  Alcotest.(check string) "TFloat keeps a float" "flt:2.5" (val_str (Eval.coerce TFloat (Val (Flt 2.5))));
  expect_run (fun () -> Eval.coerce TInt (pk "f"));
  expect_run (fun () -> Eval.coerce TInt (Val (Chr 65)));
  expect_run (fun () -> Eval.coerce TInt Nil);
  expect_run (fun () -> Eval.coerce TFloat (pk "i"));
  expect_run (fun () -> Eval.coerce TFloat (Val (Int 1)));
  expect_run (fun () -> Eval.coerce TFloat (Val (Chr 65)));
  Alcotest.(check bool) "tag_ok: int takes an int" true (Eval.tag_ok TInt (Val (Int 1)));
  Alcotest.(check bool) "tag_ok: int rejects a float" false (Eval.tag_ok TInt (Val (Flt 1.0)));
  Alcotest.(check bool) "tag_ok: float takes a float" true (Eval.tag_ok TFloat (Val (Flt 1.0)));
  Alcotest.(check bool) "tag_ok: float rejects an int, no promotion" false (Eval.tag_ok TFloat (Val (Int 1)));
  Alcotest.(check string) "char still converts an int" "chr:65" (val_str (Eval.coerce TChar (Val (Int 65))))

(* [TSeq TNil] is the one sequence tag that is no exact comparison: any sequence, its element tag kept. *)
let t_tseq_nil_takes_any_sequence () =
  Eval.reset ();
  let s = seq_of_string "hi"
  and l = Types.seq_of_list TNil [ Val (Int 1) ]
  and pl = Types.seq_of_list TPlace [ pk "a" ] in
  Eval.store "S" s;
  List.iter
    (fun (name, v) ->
      Alcotest.(check bool) ("tag_ok: TSeq TNil takes " ^ name) true (Eval.tag_ok (TSeq TNil) v))
    [ ("a string", s); ("a list", l); ("a list of places", pl) ];
  Alcotest.(check bool) "but no value" false (Eval.tag_ok (TSeq TNil) (Val (Int 1)));
  Alcotest.(check bool) "nor nil" false (Eval.tag_ok (TSeq TNil) Nil);
  (match Eval.coerce (TSeq TNil) s with
   | VSeq (TChar, _) -> ()
   | v -> Alcotest.failf "a string stays a string, got %s" (val_str v));
  (match Eval.coerce (TSeq TNil) (pk "S") with
   | VSeq (TChar, _) -> ()
   | v -> Alcotest.failf "a key derefs to the string, got %s" (val_str v));
  Alcotest.(check bool) "every other tag compares exactly: string vs list" false (Eval.tag_ok (TSeq TChar) l);
  Alcotest.(check bool) "string vs places" false (Eval.tag_ok (TSeq TChar) pl);
  Alcotest.(check bool) "places vs string" false (Eval.tag_ok (TSeq TPlace) s);
  Alcotest.(check bool) "a nested tag is exact" false (Eval.tag_ok (TSeq (TSeq TNil)) s)

let t_accepts () =
  Eval.reset ();
  Eval.store "i" (Val (Int 3));
  Eval.store "s" (seq_of_string "hi");
  let acc sort v = Eval.accepts sort v in
  Alcotest.(check bool) "int takes an int" true (acc (Sort TInt) (Val (Int 1)));
  Alcotest.(check bool) "int takes a key holding one" true (acc (Sort TInt) (pk "i"));
  Alcotest.(check bool) "int rejects a float, without raising" false (acc (Sort TInt) (Val (Flt 1.0)));
  Alcotest.(check bool) "float rejects an int" false (acc (Sort TFloat) (Val (Int 1)));
  Alcotest.(check bool) "char takes an in-range int" true (acc (Sort TChar) (Val (Int 65)));
  Alcotest.(check bool) "char rejects an out-of-range int" false (acc (Sort TChar) (Val (Int (-1))));
  Alcotest.(check bool) "TSeq TNil takes a string" true (acc (Sort (TSeq TNil)) (pk "s"));
  Alcotest.(check bool) "nil takes anything" true (acc (Sort TNil) (Val (Flt 1.0)));
  Alcotest.(check bool) "an undefined key fails a dereferencing sort" false (acc (Sort TInt) (pk "UNDEF"));
  Alcotest.(check bool) "nil derefs too" false (acc (Sort TNil) (pk "UNDEF"));
  Alcotest.(check bool) "an undefined key passes a place slot" true (acc (Sort TPlace) (pk "UNDEF"));
  Alcotest.(check bool) "a value is no place" false (acc (Sort TPlace) (Val (Int 1)));
  Alcotest.(check bool) "an undefined key passes a raw slot" true (acc Raw (pk "UNDEF"));
  Alcotest.(check bool) "a native is no macro" false
    (acc (Sort TMacro) (Native { word = "_x"; name = ""; operands = Some []; pat = []; run = (fun _ -> Nil) }))

(* The values `bt ARG` is tried with: one key per sort, the macro storing the slot K to GOT. *)
let bt_setup =
  [ "_store VI 5"; "_store VF _float 3 0"; "_store VC _char 65"; "_store VS _word hi"
  ; "_store VL _append EMPTY_LIST 1"; "_store VM _macro _end"; "_store VP _pattern _word x _end"
  ; "_store VNT _bind Q"; "_store VR _rule 10 _pattern _word zzr _end VM"
  ; "_store BT_M _macro _store GOT K\n_store TYP _typeof K _end" ]

let bt_run id arg =
  run_core
    (String.concat "\n"
       (bt_setup
        @ [ Printf.sprintf "_activate _rule 90 _pattern _word bt _bindtype %d K _end BT_M" id
          ; "bt " ^ arg; "" ]))

(* `_bindtype T X` per id: what its slot accepts (`GOT` holds a value of the sort of the key
   passed, the key itself for a place slot) and what it rejects. *)
let t_bindtype_ids () =
  List.iter
    (fun (id, accepts, rejects) ->
      List.iter
        (fun key ->
          bt_run id key;
          (* a place slot holds the key, every other the value the key held *)
          let expected = if id = 1 then 1 else Eval.type_id (memv key) in
          Alcotest.(check int) (Printf.sprintf "id %d takes %s" id key) expected (Eval.type_id (memv "GOT")))
        accepts;
      List.iter
        (fun arg ->
          Alcotest.(check bool) (Printf.sprintf "id %d rejects %s" id arg) true
            (match bt_run id arg with () -> false | exception RunError _ -> true))
        rejects)
    [ (0, [ "VI"; "VS"; "VL"; "VM" ], [])
    ; (1, [ "VI" ], [ "_add 1 2" ])
    ; (2, [ "VM" ], [ "VI" ])
    ; (3, [ "VP" ], [ "VI" ])
    ; (4, [ "VNT" ], [ "VI" ])
    ; (5, [ "VI" ], [ "VF"; "VC"; "VS" ])
    ; (6, [ "VF" ], [ "VI"; "VC"; "VS" ])
    ; (7, [ "VC" ], [ "VF"; "VS" ])
    ; (8, [ "VR" ], [ "VI" ])
    ; (16, [ "VL"; "VS" ], [ "VI" ])
    ; (23, [ "VS" ], [ "VL"; "VI" ]) ]

let t_bindtype_place_is_the_key () =
  bt_run 1 "VI";
  Alcotest.(check string) "id 1 binds the key itself: _typeof answers 1, not the pointee's 5" "int:1"
    (val_str (memv "TYP"));
  bt_run 0 "VI";
  Alcotest.(check string) "id 0 derefs it" "int:5" (val_str (memv "TYP"))

let t_bindtype_char_converts_an_int () =
  bt_run 7 "VI";
  Alcotest.(check string) "an in-range int becomes a char" "chr:5" (val_str (memv "GOT"))

(* No promotion: the float slot refuses an int and the int slot a float, the same as at `coerce`. *)
let t_bindtype_int_float_no_promotion () =
  bt_run 5 "VI";
  Alcotest.(check string) "int slot keeps the int" "int:5" (val_str (memv "GOT"));
  bt_run 6 "VF";
  Alcotest.(check string) "float slot keeps the float" "flt:3" (val_str (memv "GOT"));
  expect_run_msg "type mismatch on bind" (fun () -> bt_run 6 "VI");
  expect_run_msg "type mismatch on bind" (fun () -> bt_run 5 "VF")

let t_bindtype_unknown_id () =
  let prog id = Printf.sprintf "_activate _rule 90 _pattern _word bt _bindtype %s K _end BT_M\n" id in
  List.iter
    (fun id ->
      expect_run_msg (Printf.sprintf "_bindtype: no type id %s" id) (fun () ->
          run_core (String.concat "\n" bt_setup ^ "\n" ^ prog id)))
    [ "9"; "10"; "15"; "25"; "41" ];
  expect_run_msg "_bindtype:" (fun () -> run_core (String.concat "\n" bt_setup ^ "\n" ^ prog "_float 3 0"));
  expect_run_msg "_bindtype:" (fun () -> run_core (String.concat "\n" bt_setup ^ "\n" ^ prog "VS"))

(* T is any one nud atom: a key holding the id, as the prelude's `_T_*` are; X may be `_get K`. *)
let t_bindtype_operands () =
  run_core
    (String.concat "\n"
       (bt_setup
        @ [ "_store TID 5"; "_store NM _word K"
          ; "_activate _rule 90 _pattern _word bt _bindtype TID _get NM _end BT_M"
          ; "bt VI"; "_store R1 GOT"; "" ]));
  Alcotest.(check string) "a key holding the id types the slot, a _get names it" "int:5" (val_str (memv "R1"));
  expect_run_msg "type mismatch on bind" (fun () ->
      run_core
        (String.concat "\n"
           (bt_setup
            @ [ "_store TID 5"; "_store NM _word K"
              ; "_activate _rule 90 _pattern _word bt _bindtype TID _get NM _end BT_M"; "bt VF"; "" ])))

(* `_collect _bindtype 5 X` collects ints; the list is typed by its element, which `_bindtype 16+5`
   then takes and `_bindtype 16` takes with every other list. *)
let ints_rules =
  [ "_store IN_M _macro _store GOT X _end"
  ; "_activate _rule 90 _pattern _word ints[ _rep _collect _bindtype 5 X _end _word ] _end IN_M"
  ; "_store TK_M _macro _store GOT2 K _end"
  ; "_activate _rule 90 _pattern _word takes21 _bindtype 21 K _end TK_M"
  ; "_activate _rule 90 _pattern _word takes16 _bindtype 16 K _end TK_M"
  ; "_store VL _append EMPTY_LIST 1"; "_store VF _float 3 0" ]

let t_collect_bindtype_collects_ints () =
  run_core (String.concat "\n" (ints_rules @ [ "ints[ 1 2 3 ]"; "_store INTS GOT"; "" ]));
  Alcotest.(check int) "a list of ints is 16 + 5" 21 (Eval.type_id (memv "INTS"));
  (match memv "INTS" with
   | VSeq (TInt, s) -> Alcotest.(check int) "three of them" 3 s.len
   | v -> Alcotest.failf "expected a list of ints, got %s" (val_str v));
  expect_run (fun () -> run_core (String.concat "\n" (ints_rules @ [ "ints[ 1 VF ]"; "" ])))

let t_bindtype_sequence_ids () =
  let run tail = run_core (String.concat "\n" (ints_rules @ [ "ints[ 1 2 ]"; "_store INTS GOT" ] @ tail @ [ "" ])) in
  run [ "takes21 INTS" ];
  Alcotest.(check string) "id 21 takes a list of ints" "list[2]" (val_str (memv "GOT2"));
  expect_run (fun () -> run [ "takes21 VL" ]);
  run [ "takes16 INTS" ];
  Alcotest.(check int) "id 16 takes it too, element tag kept" 21 (Eval.type_id (memv "GOT2"));
  run [ "takes16 VL" ];
  Alcotest.(check int) "and an untyped list" 16 (Eval.type_id (memv "GOT2"))

let t_bindtype_16_takes_a_string () =
  bt_run 16 "VS";
  Alcotest.(check int) "a string through id 16 is still a string" 23 (Eval.type_id (memv "GOT"))

let t_bindtype_dump () =
  run_core "_store P _pattern _word a _bindtype 5 X _bindtype 6 Y _bindtype 1 Z _bind W _bindraw R _end\n";
  Alcotest.(check string) "int@X and float@Y, every existing slot as before"
    "pattern = [ _word a _bindtype 5 int@X _bindtype 6 float@Y _bindtype 1 place@Z _bind nil@W _bindraw nil@R ]"
    (Oracle.value_str (memv "P"))

(* The prelude stores the type ids beside the mode keys. *)
let t_type_id_keys () =
  fresh ();
  List.iter
    (fun (k, id) ->
      Alcotest.(check string) (k ^ " is the id") (Printf.sprintf "int:%d" id) (val_str (memv k)))
    [ ("_T_NIL", 0); ("_T_PLACE", 1); ("_T_MACRO", 2); ("_T_PATTERN", 3); ("_T_NT", 4); ("_T_INT", 5)
    ; ("_T_FLOAT", 6); ("_T_CHAR", 7); ("_T_RULE", 8); ("_T_SEQ", 16); ("_T_STRING", 23) ];
  run_core
    (String.concat "\n"
       [ "_store IN_M _macro _store GOT X _end"
       ; "_activate _rule 90 _pattern _word ints[ _rep _collect _bindtype _T_INT X _end _word ] _end IN_M"
       ; "ints[ 1 2 ]"; "" ]);
  Alcotest.(check int) "`_collect _bindtype _T_INT X` collects ints" 21 (Eval.type_id (memv "GOT"))

(* --- dispatch groups (ADR 0176): hand-written rules, no ProScript --------------------------------- *)

let disp_setup =
  [ "_store VI 1"; "_store VF _float 3 0"
  ; "_store M_ANY _macro _print 0 _end"; "_store M_INT _macro _print 1 _end"
  ; "_store M_FLT _macro _print 2 _end" ]

let disp_rule ?(prec = 60) a b body =
  Printf.sprintf "_activate _rule %d _pattern %s _word <+> %s _end %s" prec a b body

(* a fallback written first, overloads after: each operand pair reaches the youngest rule that takes it *)
let t_dispatch_youngest_first () =
  let rules =
    [ disp_rule "_bind A" "_bind B" "M_ANY"; disp_rule "_bindtype 5 A" "_bindtype 5 B" "M_INT"
    ; disp_rule "_bindtype 6 A" "_bindtype 6 B" "M_FLT" ]
  in
  run_core
    (String.concat "\n"
       (disp_setup @ rules @ [ "VI <+> VI"; "VF <+> VF"; "VI <+> VF"; "VF <+> VI"; "1 <+> 2"; "_float 3 0 <+> _float 5 0"; "" ]));
  Alcotest.(check (list int)) "int, float, then the fallback twice; literals alike" [ 1; 2; 0; 0; 1; 2 ]
    (printed_ints ())

(* two rules that both take a pair: the younger wins; the older answers where the younger declines *)
let t_dispatch_both_accept_younger_wins () =
  let rules =
    [ disp_rule "_bindtype 5 A" "_bind B" "M_INT"; disp_rule "_bind A" "_bindtype 5 B" "M_FLT" ]
  in
  run_core (String.concat "\n" (disp_setup @ rules @ [ "VI <+> VI"; "VI <+> VF"; "VF <+> VI"; "" ]));
  Alcotest.(check (list int)) "(int,int): the younger; (int,float): the older; (float,int): the younger"
    [ 2; 1; 2 ] (printed_ints ())

let t_dispatch_no_match_names_the_sorts () =
  let rules =
    [ disp_rule "_bindtype 5 A" "_bind B" "M_INT"; disp_rule "_bind A" "_bindtype 5 B" "M_FLT" ]
  in
  expect_run_msg "no rule \"<+>\" for (float, float): (nil, int), (int, nil)" (fun () ->
      run_core
        (String.concat "\n" (disp_setup @ rules @ [ "_float 3 0 <+> _float 3 0"; "" ])))

(* §4.2: the operands are evaluated once, whichever candidate ends up binding them *)
let t_dispatch_evaluates_operands_once () =
  let rules = [ disp_rule "_bind A" "_bind B" "M_ANY"; disp_rule "_bindtype 5 A" "_bindtype 5 B" "M_INT" ] in
  run_core
    (String.concat "\n"
       (disp_setup @ rules
        @ [ "_store C _float 1 0"; "_store D _float 1 0"
          ; "_store C _add C _float 1 0 <+> _store D _add D _float 1 0"; "" ]));
  Alcotest.(check (list string)) "the int candidate declined, the fallback bound: each operand ran once"
    [ "flt:2"; "flt:2"; "0" ]
    [ val_str (memv "C"); val_str (memv "D"); string_of_int (List.hd (printed_ints ())) ]

(* a macro candidate beside a native one; the native runs in the caller's frame, no activation *)
let t_dispatch_native_candidate () =
  let p, seen = probe () in
  Eval.reset (); boot ();
  Eval.store "PROBE" (Native p);
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "\n"
          (disp_setup
           @ [ disp_rule "_bind A" "_bind B" "M_ANY"; disp_rule "_bindtype 5 A" "_bindtype 5 B" "PROBE"
             ; "VI <+> VI"; "VI <+> VF"; "" ])));
  (match !seen with
   | [ (depth, [ a; b ]) ] ->
       Alcotest.(check int) "the native adds no frame: frame 0 only" 1 depth;
       Alcotest.(check (list string)) "it got both ints" [ "int:1"; "int:1" ] [ val_str a; val_str b ]
   | l -> Alcotest.failf "the native ran %d times, expected once" (List.length l));
  Alcotest.(check (list int)) "the macro candidate ran for the float operand only" [ 0 ] (printed_ints ())

(* the stated aim: `int + int` reaches the arithmetic native with no activation anywhere *)
let t_dispatch_int_add_runs_no_activation () =
  with_parse_log (fun () ->
      run_core
        (String.concat "\n"
           (disp_setup
            @ [ disp_rule "_bind A" "_bind B" "M_ANY"; disp_rule "_bindtype 5 A" "_bindtype 5 B" "_fix __ARITH__ 0 _ARITH_ADD"
              ; "VI <+> VI"; "" ]));
      Alcotest.(check string) "the native adds" "int:2" (val_str (eb "VI <+> VI"));
      Alcotest.(check (list int)) "no macro body was parsed, so none activated" []
        (List.filter_map (fun (b, _, _, _) -> if b <> 0 then Some b else None) !Eval.parse_log);
      run_core
        (String.concat "\n"
           (disp_setup
            @ [ disp_rule "_bind A" "_bind B" "M_ANY"; disp_rule "_bindtype 5 A" "_bindtype 5 B" "M_INT"
              ; "VI <+> VI"; "" ]));
      Alcotest.(check bool) "the macro candidate does activate (control)" true
        (List.exists (fun (b, _, _, _) -> b <> 0) !Eval.parse_log))

(* a covering younger rule shadows: only it is in the group, so no dispatch is left *)
let t_dispatch_covering_rule_shadows () =
  let rules = [ disp_rule "_bindtype 5 A" "_bindtype 5 B" "M_INT"; disp_rule "_bind A" "_bind B" "M_ANY" ] in
  run_core (String.concat "\n" (disp_setup @ rules @ [ "VI <+> VI"; "" ]));
  Alcotest.(check (list int)) "the covering rule answers the ints too" [ 0 ] (printed_ints ())


(* the plain-slot fast path of a native body: sorted slots coerce by their own sort first, then by the
   prim's operand sorts; a mismatch is the bind error, no frame added *)
let t_native_sorted_slots_fast_path () =
  let p, seen = probe ~operands:[ OValue ] () in
  Eval.reset (); boot ();
  Eval.store "PROBE" (Native p);
  Eval.run_toplevel
    (Lex.tokenize
       (String.concat "
"
          [ "_activate _rule 0 _pattern _word pc _bindtype 7 a _end PROBE"
          ; "_activate _rule 0 _pattern _word pi _bindtype 5 a _end PROBE"
          ; "_store K 65"; "pc 66"; "pc K"; "pi K"; "" ]));
  Alcotest.(check (list (pair int string))) "an int fills a char slot, the key is read first; no frame"
    [ (1, "chr:66"); (1, "chr:65"); (1, "int:65") ]
    (List.rev_map (fun (d, vs) -> (d, val_str (List.hd vs))) !seen);
  expect_run_msg "type mismatch on bind" (fun () ->
      Eval.run_toplevel
        (Lex.tokenize
           (String.concat "
"
              [ "_activate _rule 0 _pattern _word pf _bindtype 6 a _end PROBE"; "_store K 1"; "pf K"; "" ])))

(* `+` over the loaded ProScript: every member of the dispatch group is a macro body, so an int, a float,
   a mixed pair and a sequence with a value each push one frame; two sequences concatenate in a loop *)
let t_proscript_plus_activations () =
  fresh ();
  Eval.run_toplevel
    (Lex.tokenize "_eval _read _word ../../examples/proscript.prs _word ../../examples/proscript.prs
");
  let frames s =
    let before = !Frame.pushed in
    let v = val_str (Eval.eval_node (Parse.parse_expr !Grammar.current (Eval.tokenize_live s))) in
    (v, !Frame.pushed - before)
  in
  Eval.run_toplevel (Lex.tokenize "_store F1 _float 3 0
_store F2 _float 1 0
_store I1 7
_store S1 _word ab
_store S2 _word cd
_store C1 _char 99
");
  Alcotest.(check (pair string int)) "int + int" ("int:5", 1) (frames "2 + 3");
  Alcotest.(check (pair string int)) "float + float" ("flt:4", 1) (frames "F1 + F2");
  Alcotest.(check (pair string int)) "int + float takes the fallback" ("flt:8", 1) (frames "I1 + F2");
  Alcotest.(check (pair string int)) "string + char appends" ("list[3]", 1) (frames "S1 + C1");
  let v, n = frames "S1 + S2" in
  Alcotest.(check string) "string + string" "list[4]" v;
  Alcotest.(check bool) "concatenation is a macro body" true (n > 0)


(* --- native patterns and `__bootstrap__` (ADR 0173, 0177) ----------------------------------- *)

let dsts (p : prim) = Native.pat_dsts p.pat

let t_every_native_has_a_pattern () =
  List.iter
    (fun (p : prim) ->
      match p.operands with
      | Some ops ->
          Alcotest.(check int) (p.word ^ ": one bound name per operand") (List.length ops)
            (List.length (dsts p));
          Alcotest.(check bool) (p.word ^ ": a pattern when it takes operands") true
            (ops = [] || p.pat <> [])
      | None -> Alcotest.(check bool) (p.word ^ ": a variadic native has none") true (p.pat = []))
    Native.all;
  Alcotest.(check (list string)) "the default is a raw atom per operand, A B" [ "A"; "B" ] (dsts Native.op_cap);
  (match Native.op_cap.pat with
   | [ ESlot { sort = Raw; mode = Plain; collect = false; _ }; ESlot { sort = Raw; _ } ] -> ()
   | _ -> Alcotest.fail "_cap has two raw plain atoms as its default pattern")

let t_fix_drops_the_slot () =
  let fixed = Native.fix Native.op_rule 0 (Val (Int 0)) in
  Alcotest.(check (list string)) "slot 0 gone, the rest keep their names" [ "B"; "C"; "D" ] (dsts fixed);
  let twice = Native.fix fixed 1 Nil in
  Alcotest.(check (list string)) "an index counts what is left" [ "B"; "D" ] (dsts twice);
  Alcotest.(check int) "operands and slots stay in step" 2
    (match twice.operands with Some l -> List.length l | None -> -1)

let t_fix_inside_alt_and_cap () =
  let slot = Native.op_slot in
  Alcotest.(check (list string)) "the custom pattern, left to right" [ "MODE"; "A"; "NAME"; "KEY" ] (dsts slot);
  Alcotest.(check (list string)) "a slot of an _alt branch drops" [ "MODE"; "A"; "NAME" ]
    (dsts (Native.fix slot 3 Nil));
  (match (Native.fix slot 3 Nil).pat with
   | [ _; _; EAlt [ [ ECap ("NAME", _) ]; [ EStr "_get" ] ] ] -> ()
   | _ -> Alcotest.fail "the _get branch keeps its terminal and loses its slot");
  (match (Native.fix slot 2 Nil).pat with
   | [ _; _; EAlt [ [ ENotword _ ]; [ EStr "_get"; ESlot _ ] ] ] -> ()
   | _ -> Alcotest.fail "a dropped _cap leaves its sub-pattern to be read");
  Alcotest.(check (list string)) "MODE then A" [ "NAME"; "KEY" ]
    (dsts (Native.fix (Native.fix slot 0 (Val (Int 0))) 0 (Val (Int 0))))

(* The rule `__bootstrap__` installs: nud, at the tightest precedence, over the native itself. *)
let t_bootstrap_installs () =
  run_core "_store R __bootstrap__ mymacro __MACRO__\n";
  (match memv "R" with
   | RuleV (Syntax r) ->
       Alcotest.(check string) "head" "mymacro" r.head;
       Alcotest.(check int) "prec" max_int r.prec;
       Alcotest.(check bool) "nud" true (r.role = Nud);
       Alcotest.(check bool) "left" false r.right;
       (match r.macro with
        | Native p -> Alcotest.(check string) "body" "__MACRO__" p.name
        | _ -> Alcotest.fail "a native body")
   | v -> Alcotest.failf "expected a rule, got %s" (val_str v));
  Alcotest.(check int) "active" 1 (List.length (Grammar.find_nud !Grammar.current "mymacro"));
  (* an ordinary rule: a younger one shadows it, and it can be deactivated *)
  Eval.run_toplevel
    (Lex.tokenize "_activate _rule 0 _pattern _word mymacro _end _macro 7 _end\n_store S mymacro\n");
  Alcotest.(check string) "a younger rule shadows it" "int:7" (val_str (memv "S"));
  run_core "_store R __bootstrap__ mymacro __MACRO__\n_deactivate R\n";
  Alcotest.(check int) "deactivated" 0 (List.length (Grammar.find_nud !Grammar.current "mymacro"))

let t_bootstrap_needs_a_native () =
  expect_run_msg "__bootstrap__" (fun () -> run_core "__bootstrap__ w 5\n");
  expect_run_msg "__bootstrap__" (fun () -> run_core "__bootstrap__ w NIL\n");
  expect_run_msg "__bootstrap__" (fun () -> run_core "_store M _macro _end\n__bootstrap__ w M\n");
  expect_run_msg "__bootstrap__" (fun () -> run_core "__bootstrap__ w NOPE\n");
  expect_parse (fun () -> Parse.parse_expr !Grammar.current (Lex.tokenize "__bootstrap__\n"))

(* A value built by a freshly bootstrapped reader equals the prelude's word's. *)
let same_value name setup a b =
  run_core (setup ^ Printf.sprintf "_store L %s\n_store R %s\n" a b);
  Alcotest.(check string) name (Eval.value_str (memv "R")) (Eval.value_str (memv "L"))

let t_readers_match_the_old_arms () =
  let p kind w = Printf.sprintf "__bootstrap__ %s _fix __PATTERN__ 0 %d\n" w kind in
  let setup =
    p 0 "xpattern" ^ p 1 "xopt" ^ p 2 "xrep" ^ p 3 "xalt"
    ^ "__bootstrap__ xword __WORD__\n__bootstrap__ xcollect __COLLECT__\n"
  in
  same_value "_pattern" setup "xpattern _word a _bindraw X _end" "_pattern _word a _bindraw X _end";
  same_value "_opt" setup "xopt _word a _bindraw X _end" "_opt _word a _bindraw X _end";
  same_value "_rep" setup "xrep _word a _collect _bindraw X _end"
    "_rep _word a _collect _bindraw X _end";
  same_value "_alt" setup "xalt _word a _word b _end" "_alt _word a _word b _end";
  same_value "an empty block" setup "xpattern _end" "_pattern _end";
  same_value "nested blocks" setup "xpattern xopt _word a _end xrep _word b _bindraw Y _end _end"
    "_pattern _opt _word a _end _rep _word b _bindraw Y _end _end";
  same_value "a list element, a key element"
    (setup ^ "_store EL _pattern _word k _end\n") "xpattern EL _bindraw Z _end" "_pattern EL _bindraw Z _end";
  same_value "_word" setup "xword hello" "_word hello";
  same_value "_word of a number" setup "xword 42" "_word 42";
  same_value "_collect" setup "xcollect _bind X" "_collect _bind X";
  run_core (setup ^ "_store L xword hello\n");
  Alcotest.(check string) "_word's value" "string = hello" (Eval.value_str (memv "L"))

let t_slot_readers_match_the_old_arms () =
  let b w spec = Printf.sprintf "__bootstrap__ %s %s\n" w spec in
  let setup =
    b "xbind" "_fix _fix __SLOT__ 0 0 0 0" ^ b "xraw" "_fix _fix __SLOT__ 0 1 0 0"
    ^ b "xdefer" "_fix _fix __SLOT__ 0 2 0 0" ^ b "xbody" "_fix _fix __SLOT__ 0 3 0 NIL"
    ^ b "xtype" "_fix __SLOT__ 0 0" ^ b "xin" "_fix __SLOT__ 0 3"
    ^ "_store K1 _word Q\n_store G _rule 5 _pattern _word zz _end _macro 1 _end\n"
  in
  same_value "_bind" setup "xbind X" "_bind X";
  same_value "_bindraw" setup "xraw X" "_bindraw X";
  same_value "_binddefer" setup "xdefer X" "_binddefer X";
  same_value "_bindbody" setup "xbody X" "_bindbody X";
  same_value "_bindtype" setup "xtype 5 X" "_bindtype 5 X";
  same_value "_bindtype by a key" (setup ^ "_store T _T_STRING\n") "xtype T X" "_bindtype T X";
  same_value "_bindin" setup "xin G X" "_bindin G X";
  same_value "_collect _bindtype" (setup ^ "__bootstrap__ xcollect __COLLECT__\n")
    "xcollect xtype 5 X" "_collect _bindtype 5 X";
  same_value "_bind _get names by the held key" setup "xbind _get K1" "_bind _get K1";
  same_value "_bindtype _get" setup "xtype 5 _get K1" "_bindtype 5 _get K1";
  Alcotest.(check string) "the key's value names it" "Q" (match memv "L" with NT s -> s.dst | _ -> "?");
  expect_run_msg "no type id" (fun () -> run_core (setup ^ "_store L xtype 9 X\n"));
  expect_run_msg "int type id" (fun () -> run_core (setup ^ "_store L xtype NIL X\n"));
  expect_run_msg "must be a word" (fun () -> run_core (setup ^ "_store L xbind 5\n"))

let body_of name =
  match memv name with
  | Macro m -> String.concat " " (List.map tok_str (Array.to_list m.toks))
  | v -> Alcotest.failf "%s: expected a macro, got %s" name (val_str v)

(* A body slot that ends at `_end` balances every `_end` opener; a reader never passes an inner
   whole macro through. *)
let t_body_balance () =
  run_core
    "__bootstrap__ mymacro __MACRO__\n\
     _store M1 mymacro _pattern _word x _end y _end\n\
     _store M2 mymacro _opt _rep _alt _word q _end _end _end _end\n\
     _store M3 mymacro _macro x _end _end\n\
     _store M4 _macro _macro x _end _end\n\
     _store M5 _macro _pattern _word x _end _end\n";
  Alcotest.(check string) "a nested pattern does not cut a native's body" "_pattern _word x _end y" (body_of "M1");
  Alcotest.(check string) "every opener balances" "_opt _rep _alt _word q _end _end _end" (body_of "M2");
  Alcotest.(check string) "a reader's body keeps an inner whole macro" "_macro x _end" (body_of "M3");
  Alcotest.(check string) "so does _macro's" "_macro x _end" (body_of "M4");
  Alcotest.(check string) "_macro over a pattern block" "_pattern _word x _end" (body_of "M5")

let t_body_balance_user_rule () =
  run_core
    "_activate _rule 0 _pattern _word blk _bindbody B _word _end _end _macro B _end\n\
     _store M1 blk _pattern _word x _end y _end\n\
     _store M2 blk _macro x _end _end\n\
     _store M3 blk _macro x _end _macro y _end _end\n";
  Alcotest.(check string) "user rule: nested pattern" "_pattern _word x _end y" (body_of "M1");
  Alcotest.(check string) "user rule: a whole inner macro still passes through" "x" (body_of "M2");
  Alcotest.(check string) "two inner macros are a body" "_macro x _end _macro y _end" (body_of "M3")

(* A ParseError of a reader rule names its head, the innermost once. *)
let parse_msg src =
  match Parse.parse_expr !Grammar.current (Lex.tokenize src) with
  | _ -> Alcotest.failf "%S parsed" src
  | exception ParseError (m, _) -> m

let t_reader_diagnostics () =
  run_core
    "__bootstrap__ mymacro __MACRO__\n__bootstrap__ mypat _fix __PATTERN__ 0 0\n\
     __bootstrap__ mybind _fix _fix __SLOT__ 0 0 0 0\n";
  Alcotest.(check string) "unterminated macro" "mymacro: expected terminal \"_end\"" (parse_msg "mymacro _add 1 2");
  Alcotest.(check string) "unterminated pattern" "mypat: expected terminal \"_end\"" (parse_msg "mypat _word x");
  Alcotest.(check string) "the innermost reader, once" "mymacro: expected terminal \"_end\""
    (parse_msg "mypat mymacro foo");
  Alcotest.(check bool) "a slot word at a line end" true
    (contains_sub (parse_msg "mybind\n") "mybind: expected a token other than");
  Alcotest.(check bool) "a slot word at the end of input" true
    (contains_sub (parse_msg "mybind") "mybind: ");
  Alcotest.(check bool) "a stray _end keeps today's message" true
    (contains_sub (parse_msg "_end") "unexpected \"_end\"");
  Alcotest.(check bool) "a stray _end inside an operand" true
    (contains_sub (parse_msg "_store X _end") "unexpected \"_end\"")

let suite =
  [ Alcotest.test_case "coerce table" `Quick t_coerce
  ; Alcotest.test_case "_bindraw keeps a bare word as its key" `Quick t_bindraw_keeps_the_key
  ; Alcotest.test_case "_bind and _bindraw share a group prefix" `Quick t_bind_and_bindraw_share_a_prefix
  ; Alcotest.test_case "a block through _bind runs at its call site" `Quick t_bind_stamps_site
  ; Alcotest.test_case "NSeq keeps raw keys raw" `Quick t_nseq_keeps_raw_keys
  ; Alcotest.test_case "NSeq: the empty sequence" `Quick t_nseq_empty
  ; Alcotest.test_case "nested collect binds a list of lists" `Quick t_nested_collect_binds_lists
  ; Alcotest.test_case "a list splices and a key value is a slot" `Quick t_sequence_and_key_elements
  ; Alcotest.test_case "collected raw elements build one pattern" `Quick t_collect_raw_builds_a_pattern
  ; Alcotest.test_case "_bind* _get names the slot at eval" `Quick t_slot_named_at_eval
  ; Alcotest.test_case "a _rep body may be terminals only" `Quick t_terminal_only_rep
  ; Alcotest.test_case "a relative path resolves against the running file" `Quick
      t_read_resolves_against_the_running_file
  ; Alcotest.test_case "a negative rule precedence is rejected" `Quick t_negative_precedence_rejected
  ; Alcotest.test_case "_float M E scales by a power of ten" `Quick t_float_scaled
  ; Alcotest.test_case "an EOL terminal matches end of input" `Quick t_eol_terminal_at_eof
  ; Alcotest.test_case "_word is a core operand" `Quick t_word_as_core_operand
  ; Alcotest.test_case "_word keeps a number's raw text" `Quick t_word_keeps_raw_text
  ; Alcotest.test_case "_word is not a store target" `Quick t_word_is_not_a_store_target
  ; Alcotest.test_case "_word needs exactly one token" `Quick t_word_needs_a_token
  ; Alcotest.test_case "coerce/tag sequence (TSeq)" `Quick t_coerce_list
  ; Alcotest.test_case "ttag is parametric" `Quick t_ttag_parametric
  ; Alcotest.test_case "coerce/tag codepoint (TChar)" `Quick t_coerce_char
  ; Alcotest.test_case "opt present binds slot" `Quick t_opt_present
  ; Alcotest.test_case "opt absent binds Nil" `Quick t_opt_absent
  ; Alcotest.test_case "_opt gate looks past a newline inside brackets" `Quick
      t_opt_gate_looks_past_a_newline_inside_brackets
  ; Alcotest.test_case "_alt: a shared dst binds the taken branch" `Quick t_alt_shared_dst
  ; Alcotest.test_case "an absent _opt slot does not overwrite a present one" `Quick
      t_absent_opt_does_not_overwrite
  ; Alcotest.test_case "scalar-position _collect present ⇒ one-element sequence" `Quick
      t_scalar_collect_present
  ; Alcotest.test_case "scalar-position _collect absent ⇒ empty sequence" `Quick
      t_scalar_collect_absent
  ; Alcotest.test_case "two collect slots sharing dst concatenate in pattern order" `Quick
      t_collect_concat_by_dst
  ; Alcotest.test_case "rep collects N elements" `Quick t_rep_many
  ; Alcotest.test_case "rep collects 1 element" `Quick t_rep_one
  ; Alcotest.test_case "rep empty list" `Quick t_rep_empty
  ; Alcotest.test_case "rep across line ends iff closed" `Quick t_rep_lines
  ; Alcotest.test_case "rep comma separator (optional)" `Quick t_rep_comma
  ; Alcotest.test_case "follow gate: enclosed trailing _opt absent" `Quick t_follow_gate_enclosed_absent
  ; Alcotest.test_case "follow gate: top-level trailing _opt absent" `Quick t_follow_gate_top_level_absent
  ; Alcotest.test_case "follow gate: enclosed trailing _opt present" `Quick t_follow_gate_enclosed_present
  ; Alcotest.test_case "ntdefer binds a macro, not a value" `Quick t_defer_binds_macro
  ; Alcotest.test_case "strict slot evaluates (contrast)" `Quick t_defer_not_evaluated
  ; Alcotest.test_case "ntdefer passes an explicit _macro through" `Quick t_defer_explicit_macro_passthrough
  ; Alcotest.test_case "inline macro RHS (no pre-binding)" `Quick t_inline_assign_rhs
  ; Alcotest.test_case "inline macro build-once identity" `Quick t_inline_build_once
  ; Alcotest.test_case "inline macro cap is parse-time, not build-time" `Quick t_inline_cap_is_parse_time
  ; Alcotest.test_case "_exec Nil is a no-op" `Quick t_exec_nil_noop
  ; Alcotest.test_case "_exec on a macro still activates it" `Quick t_exec_macro_still_activates
  ; Alcotest.test_case "_exec on a string is a RunError" `Quick t_exec_string_is_an_error
  ; Alcotest.test_case "_eval installs a rule its own later unit uses" `Quick
      t_eval_installs_grammar_live
  ; Alcotest.test_case "_eval: the rule persists to the caller stream" `Quick
      t_eval_grammar_persists_to_caller
  ; Alcotest.test_case "_eval: error names line+source, frame chain once" `Quick
      t_eval_error_names_source_once
  ; Alcotest.test_case "_eval yields the result and checks its operands" `Quick
      t_eval_yields_the_result_and_checks_operands
  ; Alcotest.test_case "_eval labels the stream with its NAME" `Quick t_eval_label_is_the_name
  ; Alcotest.test_case "RunError names the frame chain" `Quick t_error_context_chain
  ; Alcotest.test_case "ParseError points into a lazy macro body" `Quick
      t_parse_error_points_into_lazy_body
  ; Alcotest.test_case "error carries exactly one position" `Quick t_error_line_not_doubled
  ; Alcotest.test_case "ParseError names line and source" `Quick t_error_names_src
  ; Alcotest.test_case "no ~src ⇒ error message unchanged" `Quick t_error_no_src_unchanged
  ; Alcotest.test_case "rule expression as lvalue ⇒ RunError, not ParseError" `Quick
      t_rule_expr_lvalue_is_a_runtime_error
  ; Alcotest.test_case "a macro body segments like the top level" `Quick t_body_and_toplevel_segment_alike
  ; Alcotest.test_case "assignment through key" `Quick t_assign
  ; Alcotest.test_case "chained assignment" `Quick t_assign_chain
  ; Alcotest.test_case "arithmetic" `Quick t_arith
  ; Alcotest.test_case "sequence: _nth/_len" `Quick t_seq_read
  ; Alcotest.test_case "sequence: _len of a scalar is 1" `Quick t_seq_len_of_scalar
  ; Alcotest.test_case "sequence: _len's domain" `Quick t_seq_len_domain
  ; Alcotest.test_case "sequence: _nth of a scalar raises" `Quick t_seq_nth_of_scalar
  ; Alcotest.test_case "sequence: value semantics" `Quick t_seq_value_semantics
  ; Alcotest.test_case "sequence: bounds + non-sequence" `Quick t_seq_bounds
  ; Alcotest.test_case "nested sequence (listof listof value)" `Quick t_nested_sequence
  ; Alcotest.test_case "type_id: leaf value forms" `Quick t_type_id_leaves
  ; Alcotest.test_case "type_id: sequences, incl. the recursive case" `Quick t_type_id_sequences
  ; Alcotest.test_case "_typeof leaves its operand untouched" `Quick
      t_typeof_leaves_src_untouched
  ; Alcotest.test_case "_string is the fallback printer's text" `Quick t_string_is_the_printer_text
  ; Alcotest.test_case "_keys lists the dict, sorted" `Quick t_keys_lists_the_dict_sorted
  ; Alcotest.test_case "_typeof on a place slot answers key, not the pointee" `Quick
      t_typeof_on_bound_key_answers_key
  ; Alcotest.test_case "_typeof's old 2-operand form is a ParseError" `Quick
      t_typeof_old_two_operand_form_is_error
  ; Alcotest.test_case "bare _typeof parses and evaluates" `Quick
      t_typeof_bare_form_parses_and_evaluates
  ; Alcotest.test_case "_input's old 1-operand form is a ParseError" `Quick
      t_input_old_one_operand_form_is_error
  ; Alcotest.test_case "_collect of a non-slot is a RunError" `Quick
      t_collect_of_a_non_slot_is_a_run_error
  ; Alcotest.test_case "_collect _binddefer: each iteration binds a separately deferred macro" `Quick
      t_collect_binddefer_distinct_per_iteration
  ; Alcotest.test_case "string is the char case of a sequence" `Quick t_string_is_a_sequence
  ; Alcotest.test_case "string element type is enforced" `Quick t_string_element_type_is_checked
  ; Alcotest.test_case "string encodes non-ASCII as UTF-8" `Quick t_string_non_ascii
  ; Alcotest.test_case "char arithmetic result forms" `Quick t_char_arith_table
  ; Alcotest.test_case "char arithmetic range" `Quick t_char_arith_out_of_range
  ; Alcotest.test_case "bit shifts" `Quick t_shift
  ; Alcotest.test_case "char nth/typeof/dump" `Quick t_char_nth_typeof
  ; Alcotest.test_case "char as index" `Quick t_char_index
  ; Alcotest.test_case "char oracle" `Quick t_char_oracle
  ; Alcotest.test_case "_char cast and _int/_float on chars" `Quick t_char_cast
  ; Alcotest.test_case "EMPTY_STRING / EMPTY_LIST preset keys" `Quick t_empty_preset_keys
  ; Alcotest.test_case "arithmetic names both sorts" `Quick t_sort_naming_error
  ; Alcotest.test_case "_float in operand position" `Quick t_cast_float
  ; Alcotest.test_case "_int truncates toward zero" `Quick t_cast_int_truncates_toward_zero
  ; Alcotest.test_case "the builders read no text" `Quick t_builders_read_no_text
  ; Alcotest.test_case "the f-opcodes are gone" `Quick t_f_opcodes_are_gone
  ; Alcotest.test_case "_write/_read file round-trip (incl. multibyte)" `Quick t_file_roundtrip
  ; Alcotest.test_case "_read on a missing path names it in the error" `Quick
      t_file_read_missing_names_the_path
  ; Alcotest.test_case "_eval names the file its text was read from" `Quick t_eval_names_the_source_file
  ; Alcotest.test_case "_read/_write with a non-string path is a RunError" `Quick
      t_file_non_string_path_is_run_error
  ; Alcotest.test_case "_write of a non-string writes its text" `Quick
      t_file_non_string_content_is_its_text
  ; Alcotest.test_case "precedence + aliasing" `Quick t_precedence_eval
  ; Alcotest.test_case "recursion via one-shot _while" `Quick t_recursion
  ; Alcotest.test_case "depth limit" `Quick t_depth_limit
  ; Alcotest.test_case "drive_frame0 persistence (REPL core)" `Quick t_drive_persistence
  ; Alcotest.test_case "_while: 0 iterations" `Quick t_whilenz_zero_iterations
  ; Alcotest.test_case "_while: n iterations" `Quick t_whilenz_n_iterations
  ; Alcotest.test_case "_while: break via condition-key write" `Quick t_whilenz_break
  ; Alcotest.test_case "nested loops: inner does not end outer" `Quick t_nested_loops_independent
  ; Alcotest.test_case "_if: branch by value, result, NIL branch" `Quick t_if_branches
  ; Alcotest.test_case "_if: non-numeric condition is a RunError" `Quick t_if_condition_not_numeric
  ; Alcotest.test_case "_sign: -1/0/1, non-number and NaN are RunErrors" `Quick t_sign
  ; Alcotest.test_case "loop condition must be numeric ⇒ RunError" `Quick t_loop_condition_not_numeric
  ; Alcotest.test_case "loop-body macro operand is build-once" `Quick t_loop_body_build_once
  ; Alcotest.test_case "a rule's slots are gone after its activation" `Quick t_slot_gone_after_activation
  ; Alcotest.test_case "_local shadows and expires with its scope" `Quick t_local_shadows_and_expires
  ; Alcotest.test_case "_local without a scope writes the dict" `Quick t_local_without_scope_is_dict
  ; Alcotest.test_case "a rule's _local declares in the caller's scope" `Quick t_local_targets_callers_scope
  ; Alcotest.test_case "a helper writes through to an outer local" `Quick t_write_through_to_outer_local
  ; Alcotest.test_case "a site is kept across a re-bind" `Quick t_site_kept_across_rebind
  ; Alcotest.test_case "_store drops the site" `Quick t_store_drops_site
  ; Alcotest.test_case "_rule drops the site" `Quick t_rule_drops_site
  ; Alcotest.test_case "a scoped macro opens a fresh scope per run" `Quick t_scope_fresh_per_run
  ; Alcotest.test_case "a string _eval sees no namespace" `Quick t_string_exec_sees_no_namespace
  ; Alcotest.test_case "live body: a rule is usable on the next line" `Quick
      t_body_rule_usable_next_line
  ; Alcotest.test_case "live body: a callee's rule is visible to the caller" `Quick
      t_callee_rule_visible_to_caller
  ; Alcotest.test_case "live body: a rule installed after capture is invisible" `Quick
      t_rule_after_capture_is_invisible
  ; Alcotest.test_case "live body: the change is global afterwards" `Quick t_body_change_is_global
  ; Alcotest.test_case "live body: a parse error surfaces at activation" `Quick
      t_body_parse_error_at_activation
  ; Alcotest.test_case "body cache: a change-free body parses once" `Quick t_cache_change_free_body
  ; Alcotest.test_case "body cache: units after a change re-parse" `Quick
      t_units_after_a_change_reparse
  ; Alcotest.test_case "body cache: _deactivate brings the cache back" `Quick
      t_deactivate_restores_the_cache
  ; Alcotest.test_case "deferred: a callee's scoped rule keeps the caller's cache" `Quick
      t_callee_scoped_rule_keeps_caller_cache
  ; Alcotest.test_case "deferred: a rule left active reaches the caller" `Quick
      t_callee_rule_left_active_reaches_caller
  ; Alcotest.test_case "deferred: a throw hands changes down" `Quick t_throw_hands_changes_down
  ; Alcotest.test_case "self-sight: a rule body calls itself" `Quick t_rule_body_calls_itself
  ; Alcotest.test_case "self-sight: a later rule stays invisible" `Quick
      t_rule_body_misses_a_later_rule
  ; Alcotest.test_case "self-sight: each rule owns its copy" `Quick t_each_rule_owns_its_copy
  ; Alcotest.test_case "_get on a string names a key" `Quick t_get_on_a_string
  ; Alcotest.test_case "places: coerce reads a path" `Quick t_place_coerce_path
  ; Alcotest.test_case "places: read-through, nested" `Quick t_place_read_nested
  ; Alcotest.test_case "places: _nth extends a place" `Quick t_place_nth_extends
  ; Alcotest.test_case "places: _nth on a value yields the element, on a key its place" `Quick t_place_nth_on_value
  ; Alcotest.test_case "places: _store _nth writes one element" `Quick t_place_nth_store
  ; Alcotest.test_case "places: _store through a 1-level path" `Quick t_place_store_one
  ; Alcotest.test_case "places: _store through a 2-level path" `Quick t_place_store_two
  ; Alcotest.test_case "places: range and sort errors per level" `Quick t_place_store_errors
  ; Alcotest.test_case "places: bare-key ops reject a path" `Quick t_place_bare_key_ops
  ; Alcotest.test_case "places: an effect op's target is an evaluated place" `Quick t_target_is_an_evaluated_place
  ; Alcotest.test_case "places: a block-local place is read through on close" `Quick t_place_lifetime_local
  ; Alcotest.test_case "places: an outer place survives the close" `Quick t_place_lifetime_outer
  ; Alcotest.test_case "lexical rules: _lexsplit builds and installs a claiming rule" `Quick t_lexsplit_ops
  ; Alcotest.test_case "lexical rules: _lexrule does not claim" `Quick t_lexrule_does_not_claim
  ; Alcotest.test_case "one pattern value: every builder yields neutral elements" `Quick t_pattern_values
  ; Alcotest.test_case "one pattern value: _typeof is 3 for every builder" `Quick
      t_typeof_is_3_for_every_builder
  ; Alcotest.test_case "one pattern value: syntactic patterns are unchanged" `Quick t_syntactic_patterns_unchanged
  ; Alcotest.test_case "one pattern value: a pattern and a list splice everywhere" `Quick
      t_patterns_splice_everywhere
  ; Alcotest.test_case "one pattern value: one pattern is a rule and a lexical rule" `Quick
      t_one_pattern_both_layers
  ; Alcotest.test_case "layer errors are raised at _rule/_lexrule/_lexsplit" `Quick t_layer_errors_at_install
  ; Alcotest.test_case "layer-neutral errors stay at the builder" `Quick t_layer_neutral_errors_at_builder
  ; Alcotest.test_case "_notword and _cap build neutral elements" `Quick t_notword_and_cap_values
  ; Alcotest.test_case "a TPattern slot accepts every pattern" `Quick t_tpattern_accepts_every_pattern
  ; Alcotest.test_case "lexical rules: a bad operand is a RunError" `Quick t_lexical_run_errors
  ; Alcotest.test_case "lexical rules: _deactivate withdraws, twice is a RunError" `Quick t_deactivate_lexical
  ; Alcotest.test_case "lexical rule: folds a word at parse time" `Quick t_lexrule_folds
  ; Alcotest.test_case "lexical rule: Nil declines to a key" `Quick t_lexrule_declines
  ; Alcotest.test_case "lexical rule: one conversion per text" `Quick t_lexrule_runs_once
  ; Alcotest.test_case "lexical rule: youngest wins, _deactivate gives back" `Quick t_lexrule_deactivate
  ; Alcotest.test_case "lexical rule: captures bind text or Nil" `Quick t_lexrule_captures_bind
  ; Alcotest.test_case "_parse(lex): full match, decline, no action" `Quick t_parse
  ; Alcotest.test_case "_parse(lex): no match throws" `Quick t_parse_no_match_throws
  ; Alcotest.test_case "_parse(lex): an action's error passes" `Quick t_parse_action_error_passes
  ; Alcotest.test_case "_parse: capture bindings" `Quick t_parse_captures
  ; Alcotest.test_case "lexical rules: an outer stream is re-chunked" `Quick t_rechunk_outer_stream
  ; Alcotest.test_case "lexical rules: a captured body keeps its chunking" `Quick
      t_captured_body_keeps_chunking
  ; Alcotest.test_case "lexical rules: text read after a declaration" `Quick t_text_after_declaration
  ; Alcotest.test_case "lexical rules: _deactivate re-chunks the unread rest" `Quick t_deactivate_rechunks_rest
  ; Alcotest.test_case "_bindin: the pattern slot" `Quick t_bindin_slot_value
  ; Alcotest.test_case "_bindin: a plain slot binds a macro" `Quick t_bindin_plain_binds_macro
  ; Alcotest.test_case "_collect _bindin: binds the value list" `Quick t_bindin_collect_binds_list
  ; Alcotest.test_case "_collect _bindin: elements are raw" `Quick t_bindin_collect_is_raw
  ; Alcotest.test_case "_collect _bindin: nests through its own rule" `Quick t_bindin_collect_nests
  ; Alcotest.test_case "_bindin: G must be rules" `Quick t_bindin_not_a_grammar
  ; Alcotest.test_case "_parse: a syntax rule, ParseError throws" `Quick t_parse_syntax_rule
  ; Alcotest.test_case "_parse: a list of rules" `Quick t_parse_list_of_rules
  ; Alcotest.test_case "_parse: elements are raw" `Quick t_parse_raw_elements
  ; Alcotest.test_case "_parse: RunError cases" `Quick t_parse_errors
  ; Alcotest.test_case "_match/_parse: the wrong rule kind is a RunError" `Quick t_match_parse_wrong_kind
  ; Alcotest.test_case "_till builds a neutral element" `Quick t_till_op
  ; Alcotest.test_case "BOL is a dict default" `Quick t_bol_default
  ; Alcotest.test_case "_lexskip installs a Skip rule" `Quick t_lexskip_op
  ; Alcotest.test_case "_lexskip: _deactivate" `Quick t_lexskip_deactivate
  ; Alcotest.test_case "rule constructors install nothing" `Quick t_constructors_install_nothing
  ; Alcotest.test_case "_activate: a rule" `Quick t_activate_rule
  ; Alcotest.test_case "_activate: a list of rules" `Quick t_activate_list
  ; Alcotest.test_case "_activate/_deactivate: RunErrors" `Quick t_activate_errors
  ; Alcotest.test_case "_activate: re-activation" `Quick t_reactivation
  ; Alcotest.test_case "_activate: activation order is age" `Quick t_activation_order_is_age
  ; Alcotest.test_case "_deactivate: a list of rules" `Quick t_deactivate_list
  ; Alcotest.test_case "lifetime: withdrawn when the scope closes" `Quick t_scoped_activation_withdrawn
  ; Alcotest.test_case "lifetime: withdrawn when an error unwinds" `Quick t_scoped_activation_withdrawn_on_error
  ; Alcotest.test_case "lifetime: _deactivate before the close" `Quick t_scoped_deactivate_before_close
  ; Alcotest.test_case "lifetime: global with no scope open" `Quick t_unscoped_activation_global
  ; Alcotest.test_case "lifetime: a raw definer installs for its caller" `Quick t_raw_definer_installs_for_caller
  ; Alcotest.test_case "_lexskip: trivia in a _parse grammar" `Quick t_lexskip_in_parse_grammar  ; Alcotest.test_case "tag equality: by value" `Quick t_tag_equal_by_value
  ; Alcotest.test_case "tag equality: different sorts never equal" `Quick t_tag_equal_sorts_differ
  ; Alcotest.test_case "tag equality: code is identity" `Quick t_tag_equal_code
  ; Alcotest.test_case "_catch yields the macro's result" `Quick t_catch_yields_the_result
  ; Alcotest.test_case "_catch yields the throw's payload" `Quick t_catch_yields_the_payload
  ; Alcotest.test_case "_catch: a macro key and a key tag" `Quick t_catch_takes_a_macro_key_and_a_key_tag
  ; Alcotest.test_case "_catch: the innermost matching one wins" `Quick t_catch_innermost_wins
  ; Alcotest.test_case "_throw passes a catch of another tag" `Quick t_throw_passes_a_foreign_catch
  ; Alcotest.test_case "_catch: tags compare by sort" `Quick t_catch_tags_by_sort
  ; Alcotest.test_case "_catching: a throw to K is the result" `Quick t_catching_yields_the_payload
  ; Alcotest.test_case "_catching: a fresh local tag per activation" `Quick t_catching_declares_a_fresh_tag
  ; Alcotest.test_case "_catching: a rule body recurses, each level its own tag" `Quick t_catching_rule_recursion
  ; Alcotest.test_case "_catching: a dead tag is a RunError" `Quick t_catching_dead_tag
  ; Alcotest.test_case "_catching: a foreign throw passes" `Quick t_catching_passes_a_foreign_throw
  ; Alcotest.test_case "_catching: _scope keeps it, operand errors" `Quick t_catching_scope_and_operands
  ; Alcotest.test_case "ERROR catches a user throw" `Quick t_error_tag_catches_a_user_throw
  ; Alcotest.test_case "ERROR is a dict default" `Quick t_error_is_a_default
  ; Alcotest.test_case "_throw without a catch is a RunError at the throw" `Quick t_throw_without_catch_is_a_run_error
  ; Alcotest.test_case "_throw to a dead target is a RunError" `Quick t_throw_to_a_dead_target_is_a_run_error
  ; Alcotest.test_case "unwind: frames are popped" `Quick t_unwind_pops_the_frames
  ; Alcotest.test_case "unwind: dict writes stay" `Quick t_unwind_keeps_dict_writes
  ; Alcotest.test_case "unwind: the scope closes" `Quick t_unwind_closes_the_scope
  ; Alcotest.test_case "unwind: an unscoped activation stays" `Quick t_unwind_keeps_an_unscoped_activation
  ; Alcotest.test_case "unwind: through an _eval-driven string" `Quick t_throw_passes_an_eval_driven_string
  ; Alcotest.test_case "unwind: out of a parse-time action" `Quick t_throw_out_of_a_parse_time_action
  ; Alcotest.test_case "kernel RunError caught as [KIND, MESSAGE, WHERE]" `Quick t_kernel_run_error_is_caught_as_a_triple
  ; Alcotest.test_case "kernel ParseError keeps its token's line" `Quick t_kernel_parse_error_keeps_its_tokens_line
  ; Alcotest.test_case "kernel BuildError has no frame chain" `Quick t_kernel_build_error_has_no_chain
  ; Alcotest.test_case "kernel error in an _eval string names its stream" `Quick t_kernel_error_in_an_eval_string_names_its_stream
  ; Alcotest.test_case "kernel error goes to the current ERROR" `Quick t_kernel_error_goes_to_the_current_error_tag
  ; Alcotest.test_case "the depth limit can be caught" `Quick t_depth_limit_can_be_caught
  ; Alcotest.test_case "kernel error through a catch of another tag" `Quick t_kernel_error_through_a_foreign_catch
  ; Alcotest.test_case "fallback printer: a triple prints as its class" `Quick t_fallback_prints_a_triple_as_its_class
  ; Alcotest.test_case "fallback printer: any other value is named" `Quick t_fallback_names_any_other_value
  ; Alcotest.test_case "native rule: __ADD__ reduces" `Quick t_native_rule_adds
  ; Alcotest.test_case "native rule: no frame is pushed" `Quick t_native_rule_no_frame
  ; Alcotest.test_case "single-unit body: no frame is pushed" `Quick t_single_unit_body_pushes_no_frame
  ; Alcotest.test_case "single-unit body: slots resolve as in a frame" `Quick t_single_unit_body_resolves_its_slots
  ; Alcotest.test_case "single-unit body: places into it read through" `Quick t_single_unit_body_reads_its_places_through
  ; Alcotest.test_case "single-unit recursion: the depth limit" `Quick t_single_unit_recursion_hits_the_depth_limit
  ; Alcotest.test_case "single-unit body: no frame-chain entry" `Quick t_single_unit_body_has_no_chain_entry
  ; Alcotest.test_case "compiled units: cached units run compiled" `Quick t_cached_units_run_compiled
  ; Alcotest.test_case "compiled units: operand aliasing" `Quick t_compiled_operand_aliasing
  ; Alcotest.test_case "compiled units: coercion error order" `Quick t_compiled_coercion_error_order
  ; Alcotest.test_case "compiled units: site stamp and raw slots" `Quick t_compiled_site_and_raw_slots
  ; Alcotest.test_case "compiled units: single-unit read-through" `Quick t_compiled_single_unit_read_through
  ; Alcotest.test_case "native rule: values in pattern order" `Quick t_native_rule_slot_order
  ; Alcotest.test_case "native rule: coerced by the operand sort" `Quick
      t_native_rule_coerces_by_operand_sort
  ; Alcotest.test_case "native rule: __STORE__ writes a place" `Quick t_native_rule_store_place
  ; Alcotest.test_case "native rule: a _bind target is a RunError" `Quick
      t_native_rule_store_sort_mismatch
  ; Alcotest.test_case "native rule: a collect slot" `Quick t_native_rule_collect_slot
  ; Alcotest.test_case "native rule: __WHILE__ loops" `Quick t_native_rule_loop
  ; Alcotest.test_case "native: only as a rule body" `Quick t_native_runs_only_as_a_rule_body
  ; Alcotest.test_case "native: _typeof, sort name, dump form" `Quick t_native_typeof
  ; Alcotest.test_case "native: Defaults.preload fills every delta native" `Quick t_preload_fills_the_natives
  ; Alcotest.test_case "native: tag equality" `Quick t_native_in_a_catch_tag
  ; Alcotest.test_case "prelude: one rule per named native" `Quick t_prelude_rule_per_native
  ; Alcotest.test_case "_fix: dump form and nesting" `Quick t_fix_dump_and_nesting
  ; Alcotest.test_case "_fix: tag equality" `Quick t_fix_equality
  ; Alcotest.test_case "_fix: RunErrors" `Quick t_fix_run_errors
  ; Alcotest.test_case "_fix: a fixed body pushes no frame" `Quick t_fix_body_no_frame
  ; Alcotest.test_case "families: _rule and _ruleright over __RULE__" `Quick t_rule_family
  ; Alcotest.test_case "families: the lexical words over __LEXRULE__" `Quick t_lexrule_family
  ; Alcotest.test_case "families: _scope and _catching over __SCOPE__" `Quick t_scope_family
  ; Alcotest.test_case "prelude: found beside the executable" `Quick t_prelude_beside
  ; Alcotest.test_case "prelude: --prelude PATH replaces it" `Quick t_prelude_explicit_path
  ; Alcotest.test_case "prelude: --bare is __bootstrap__ alone" `Quick t_prelude_bare
  ; Alcotest.test_case "the parser knows only __bootstrap__" `Quick t_parser_knows_only_bootstrap
  ; Alcotest.test_case "prelude: a missing or broken one is fatal" `Quick t_prelude_errors_are_fatal
  ; Alcotest.test_case "kernel gate: a rule over a native under --bare" `Quick t_kernel_gate_bare
  ; Alcotest.test_case "typed slots: int/float tag ids and names" `Quick t_tag_id_int_float
  ; Alcotest.test_case "typed slots: tag_of_id inverts tag_id" `Quick t_tag_of_id
  ; Alcotest.test_case "typed slots: int and float coerce, no promotion" `Quick t_coerce_int_float
  ; Alcotest.test_case "typed slots: TSeq TNil takes any sequence" `Quick t_tseq_nil_takes_any_sequence
  ; Alcotest.test_case "typed slots: accepts is coerce without the raise" `Quick t_accepts
  ; Alcotest.test_case "_bindtype: what each id accepts and rejects" `Quick t_bindtype_ids
  ; Alcotest.test_case "_bindtype: id 1 binds the key, id 0 derefs" `Quick t_bindtype_place_is_the_key
  ; Alcotest.test_case "_bindtype: id 7 converts an int" `Quick t_bindtype_char_converts_an_int
  ; Alcotest.test_case "_bindtype: int and float, no promotion" `Quick t_bindtype_int_float_no_promotion
  ; Alcotest.test_case "_bindtype: an unknown id or a non-int is a RunError" `Quick t_bindtype_unknown_id
  ; Alcotest.test_case "_bindtype: a key for T, _get for X" `Quick t_bindtype_operands
  ; Alcotest.test_case "_collect _bindtype 5 collects ints" `Quick t_collect_bindtype_collects_ints
  ; Alcotest.test_case "_bindtype: sequence ids 21 and 16" `Quick t_bindtype_sequence_ids
  ; Alcotest.test_case "_bindtype: id 16 keeps a string a string" `Quick t_bindtype_16_takes_a_string
  ; Alcotest.test_case "_bindtype: dumps spell int@X and float@X" `Quick t_bindtype_dump
  ; Alcotest.test_case "prelude: the _T_* type id keys" `Quick t_type_id_keys
  ; Alcotest.test_case "dispatch: youngest first, fallback written first" `Quick t_dispatch_youngest_first
  ; Alcotest.test_case "dispatch: both accept, the younger wins" `Quick t_dispatch_both_accept_younger_wins
  ; Alcotest.test_case "dispatch: no match names the sorts" `Quick t_dispatch_no_match_names_the_sorts
  ; Alcotest.test_case "dispatch: operands evaluated once" `Quick t_dispatch_evaluates_operands_once
  ; Alcotest.test_case "dispatch: a native candidate beside a macro one" `Quick t_dispatch_native_candidate
  ; Alcotest.test_case "dispatch: int add over a native runs no activation" `Quick
      t_dispatch_int_add_runs_no_activation
  ; Alcotest.test_case "dispatch: a covering rule shadows" `Quick t_dispatch_covering_rule_shadows
  ; Alcotest.test_case "native body: sorted slots take the fast path" `Quick t_native_sorted_slots_fast_path
  ; Alcotest.test_case "ProScript `+`: one activation per operand pair" `Quick t_proscript_plus_activations
  ; Alcotest.test_case "native patterns: one slot per operand, default raw atoms" `Quick t_every_native_has_a_pattern
  ; Alcotest.test_case "_fix drops the fixed operand's slot" `Quick t_fix_drops_the_slot
  ; Alcotest.test_case "_fix drops a slot inside _alt and _cap" `Quick t_fix_inside_alt_and_cap
  ; Alcotest.test_case "__bootstrap__ installs a nud rule at tightest" `Quick t_bootstrap_installs
  ; Alcotest.test_case "__bootstrap__ needs a native" `Quick t_bootstrap_needs_a_native
  ; Alcotest.test_case "readers: pattern, word, collect equal the prelude's" `Quick t_readers_match_the_old_arms
  ; Alcotest.test_case "readers: the slot words equal the prelude's" `Quick t_slot_readers_match_the_old_arms
  ; Alcotest.test_case "body slot: every _end opener balances" `Quick t_body_balance
  ; Alcotest.test_case "body slot: a user rule keeps the macro pass-through" `Quick t_body_balance_user_rule
  ; Alcotest.test_case "readers: errors name the innermost reader" `Quick t_reader_diagnostics
  ; Alcotest.test_case "_emit: the hook, a key, the sink" `Quick t_emit_targets
  ]
