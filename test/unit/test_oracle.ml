(* Suite "oracle". *)

open Protos
open Types
open Helpers

(* A bare-key operand is read before any sibling slot is written (T-034): swapping two slot keys
   into each other must not see either write. *)

let t_bind_reads_before_writes () =
  run_src
    (String.concat "
"
       [ "A = 1"; "B = 2"
       ; "_activate _rule 60 _pattern _bind A _word <+> _bind B _end _macro"
       ; "    _print A"; "    _print B"
       ; "_end"
       ; "B <+> A" ]);
  Alcotest.(check (list int)) "B <+> A prints 2,1" [ 2; 1 ] (printed_ints ())

(* `_print` reaches [Eval.emit] as it happens, so output before a failure is already out (T-033). *)

let t_print_streams_before_error () =
  let seen = ref [] in
  let saved = !Eval.emit in
  Eval.emit := (fun v -> seen := v :: !seen);
  Fun.protect ~finally:(fun () -> Eval.emit := saved) (fun () ->
      match run_src "_print 1\n_print 2\n_add X 1" with
      | () -> Alcotest.fail "expected a RunError"
      | exception RunError _ ->
          let ints = List.rev_map (function Val (Int i) -> i | _ -> -999) !seen in
          Alcotest.(check (list int)) "1,2 emitted before the error" [ 1; 2 ] ints)

(* --- oracle: dict / trace / parse dumps (§8) ------------------------------- *)

let t_dict_sorted_typed () =
  Eval.reset ();
  Eval.store "ACC" (Val (Int 4));
  Eval.store "K" (pk "ACC");
  Eval.store "NIL" Nil;
  Alcotest.(check string) "keys sorted, value/place/nil typed"
    "ACC : value = 4\nK : place = ACC\nNIL : nil"
    (Oracle.dump_dict ())

let t_place_formatting () =
  Eval.reset ();
  Eval.store "K" (pk ~path:[ 1; 2 ] "M");
  Eval.store "J" (seq_of_list TNil [ pk "a"; pk ~path:[ 0 ] "b" ]);
  Alcotest.(check string) "a place with a path prints its index steps"
    "J : seq(nil) = [ a b[0] ]
K : place = M[1][2]" (Oracle.dump_dict ());
  Alcotest.(check string) "a printed place is the bare payload" "M[1][2]" (Oracle.trace_line (pk ~path:[ 1; 2 ] "M"))

let t_dict_float () =
  Eval.reset ();
  Eval.store "F" (Val (Flt 1.5));
  Eval.store "G" (Val (Flt 2.0));
  Alcotest.(check string) "float keeps a decimal marker (2.0 not 2)"
    "F : value = 1.5\nG : value = 2.0"
    (Oracle.dump_dict ())

let t_dict_macro () =
  Eval.reset ();
  let g = { Grammar.empty with v = 7 } in
  Eval.store "ADD_M" (Macro { id = 3; toks = [||]; cap = g; cache = Hashtbl.create 1; site = None; scope = Unscoped; shape = ref Unknown });
  Alcotest.(check string) "macro identity form (§8)"
    "ADD_M : macro#3 cap=v7"
    (Oracle.dump_dict ())

(* A scoped copy of a macro dumps as the original does (the spec's shared-cache note). *)
let t_dict_scoped_copy () =
  Eval.reset ();
  let g = { Grammar.empty with v = 7 } in
  Eval.store "S_M" (Macro { id = 3; toks = [||]; cap = g; cache = Hashtbl.create 1; site = Some []; scope = Scoped; shape = ref Unknown });
  Alcotest.(check string) "site and scope flag stay out of the dump"
    "S_M : macro#3 cap=v7"
    (Oracle.dump_dict ())

let t_dict_list () =
  Eval.reset ();
  Eval.store "L" (Types.seq_of_list TNil [ Val (Int 1); Val (Int 2); Val (Int 3) ]);
  Eval.store "E" (Types.seq_of_list TNil []);
  (* the element type is part of the dump: an empty sequence still says what it holds *)
  Alcotest.(check string) "sequence prints elements bare, tagged with its element type"
    "E : seq(nil) = [  ]\nL : seq(nil) = [ 1 2 3 ]"
    (Oracle.dump_dict ());
  (* part-1 "comparability": two structurally-equal sequences produce identical dumps *)
  Alcotest.(check bool) "structural equality ⇒ identical repr" true
    (Oracle.value_str (Types.seq_of_list TNil [ Val (Int 1); Nil ])
     = Oracle.value_str (Types.seq_of_list TNil [ Val (Int 1); Nil ]))

let t_trace_order () =
  run_src countdown_whilenz;
  Alcotest.(check string) "trace is the printed text, in print order" "210" (Oracle.dump_trace ())

let t_node_str () =
  Alcotest.(check string) "lit/key/rule node dump"
    "(rule + (lit 3) (key a))"
    (Oracle.node_str
       (let s t = { sort = Sort t; dst = "x"; collect = false; mode = Plain } in
        NRule
          ( { prec = 60; right = false; role = Led; head = "+"; pattern = []; rv = 0;
              macro = Nil }
          , [ BVal (s TNil, NLit (Val (Int 3))); BVal (s TNil, NKey "a") ] )))

(* Floats dump in their shortest exact form: two different floats never print alike. *)

let t_float_dump_is_exact () =
  List.iter
    (fun (f, want) -> Alcotest.(check string) want want (Oracle.num_str (Flt f)))
    [ (1.0000001, "1.0000001"); (1234567.5, "1234567.5"); (0.1, "0.1"); (3.0, "3.0");
      (1.0 /. 3.0, "0.3333333333333333") ]

(* A pattern dump names each slot's keyword, so a mode or collect change shows in out.dict. *)

let t_pattern_dump_names_slot_keywords () =
  run_core "_store P _pattern _word a _binddefer X _bindbody Y _word b _collect _bind Z _end";
  Alcotest.(check string) "keywords and collect are visible"
    "pattern = [ _word a _binddefer macro@X _bindbody macro@Y _word b _collect _bind nil@Z ]"
    (Oracle.value_str (memv "P"))

(* --- out.parse lines for body units (ADR 0108) --------------------------------- *)

let t_parse_line_formats () =
  let n = NLit (Val (Int 3)) in
  Alcotest.(check string) "a top-level entry"
    "(unit 2 gv=5 (lit 3))" (Oracle.parse_line ~body:0 ~idx:2 ~gv:5 n);
  Alcotest.(check string) "a body entry names its frame"
    "(body#7 unit 2 gv=5 (lit 3))" (Oracle.parse_line ~body:7 ~idx:2 ~gv:5 n)

let starts_with s p = String.length s >= String.length p && String.sub s 0 (String.length p) = p

let t_dump_parse_lists_body_units () =
  let saved = !Eval.log_parses in
  Fun.protect ~finally:(fun () -> Eval.log_parses := saved) (fun () ->
      Eval.log_parses := true;
      run_core "_store M _macro _emit 1 NIL _end\n_exec M";
      (* the prelude's rules set the grammar version the program starts at; its own parses are not logged *)
      let gv = !Grammar.current.v in
      match String.split_on_char '\n' (Oracle.dump_parse ()) with
      | [ a; b; c ] ->
          Alcotest.(check bool) "unit 0 of the top level" true (starts_with a (Printf.sprintf "(unit 0 gv=%d " gv));
          Alcotest.(check bool) "unit 1 of the top level" true (starts_with b (Printf.sprintf "(unit 1 gv=%d " gv));
          (* the prelude's own macros take the first body ids *)
          Alcotest.(check bool) "then the body's unit, once it runs" true
            (starts_with c "(body#" && contains_sub c (Printf.sprintf " unit 0 gv=%d " gv))
      | l -> Alcotest.failf "expected 3 parse lines, got %d" (List.length l))

(* --- oracle: lexical patterns and rules (ADR 0129) --------------------------- *)

let t_lexical_dump () =
  let r lkind lv lpat = RuleV (Lexical { lpat; action = Nil; lkind; lv; lfirst = FAny }) in
  Alcotest.(check string) "a claiming rule" "lexrule@v3 split [ _chars \"+-\" _rep[ _chars \"+-\" ] ]"
    (Oracle.value_str (r Split 3 (Helpers.lrun "+-")));
  Alcotest.(check string) "a token-start rule, UTF-8 chars" "lexrule@v4 token [ _notchars \"(\xce\xbb\" ]"
    (Oracle.value_str (r Chunk 4 [ Helpers.lchars ~neg:true "(\xce\xbb" ]));
  Alcotest.(check string) "a pattern value of neutral elements"
    "pattern = [ _word 0x _alt[ _cap X[ _chars \"ab\" ] | _opt[ _word c ] ] ]"
    (Oracle.value_str
       (Pat { els = [ EStr "0x"; EAlt [ [ ECap ("X", [ EChars { cs = Helpers.scalars "ab"; neg = false } ]) ];
                                      [ EOpt [ EStr "c" ] ] ] ] }))

(* --- oracle: _notword and _cap in patterns (T-063) --------------------------------------------- *)

let t_pel_dump () =
  let slot = { sort = Sort TNil; dst = "S"; collect = false; mode = Plain } in
  Alcotest.(check string) "a stored pattern with every new element"
    "pattern = [ _word k _notword[ a b ] _notchars \"x\" _rep[ _word , _bind nil@S ] _cap Y[ _word z ] ]"
    (Oracle.value_str
       (Pat { els = [ EStr "k"; ENotword [ "a"; "b" ]; EChars { cs = Helpers.scalars "x"; neg = true };
                      ERep [ EStr ","; ESlot slot ]; ECap ("Y", [ EStr "z" ]) ] }))

let t_parser_pattern_dump () =
  Alcotest.(check string) "_notword in a rule's pattern" "_notword[ a b ]"
    (Oracle.pelem_str (PNotword [ "a"; "b" ]));
  Alcotest.(check string) "_cap in a rule's pattern, with its sub-pattern"
    "_cap X[ _word a _notword[ b ] ]"
    (Oracle.pelem_str (PCap ("X", [ PTerm "a"; PNotword [ "b" ] ])))

let t_notword_opcode_name () =
  Alcotest.(check string) "the opcode prints as its keyword" "_elem" (Native.op_elem.word)

(* --- _bindin dump (T-045) ---------------------------------------------------------------- *)

let t_bindin_dump () =
  let g =
    Grammar.add_lex
      (Grammar.install (Grammar.install Grammar.empty (Helpers.mk ~prec:1 ~right:false ~role:Nud ~head:"a" ~pattern:[ PTerm "a" ]))
         (Helpers.mk ~prec:1 ~right:false ~role:Nud ~head:"b" ~pattern:[ PTerm "b" ]))
      (Helpers.lrule [ Helpers.lchars "+" ])
  in
  let s collect = PSlot { sort = (if collect then Raw else Sort TMacro); dst = "B"; collect; mode = Body (Some g) } in
  Alcotest.(check string) "the grammar's rule count" "_bindin 3 macro@B" (Oracle.pelem_str (s false));
  Alcotest.(check string) "_collect prefixed, its elements raw" "_collect _bindin 3 nil@B" (Oracle.pelem_str (s true));
  Alcotest.(check string) "_bindbody unchanged" "_bindbody macro@B"
    (Oracle.pelem_str (PSlot { sort = Sort TMacro; dst = "B"; collect = false; mode = Body None }))

let t_parse_opcode_names () =
  Alcotest.(check string) "_parse" "_parse" (Native.op_parse.word);
  Alcotest.(check string) "_collect" "_collect" (Native.op_collect.word)

(* --- oracle: _till, anchors, the trivia kind (T-062) ---------------------------------------- *)

let t_till_anchor_dump () =
  Alcotest.(check string) "_till, BOL and EOL in a lexical pattern"
    "lexrule@v2 skip [ BOL _word // _till[ EOL ] ]"
    (Oracle.value_str (RuleV (Lexical { lpat = [ LBol; LSeq "//"; LTill [ LEol ] ]; action = Nil; lkind = Skip; lv = 2; lfirst = FAny })));
  Alcotest.(check string) "_till in a stored pattern" "pattern = [ _word /* _till[ _word */ ] ]"
    (Oracle.value_str (Pat { els = [ EStr "/*"; ETill [ EStr "*/" ] ] }));
  Alcotest.(check string) "opcode names" "_elem _lexrule" (Native.op_elem.word ^ " " ^ Native.op_lexrule.word)

(* A `__` key is the kernel's: the dump leaves it out whatever it holds, and shows a program's own
   key, a native included. *)

let t_dict_skips_prefilled_natives () =
  Eval.reset (); Defaults.preload ();
  Eval.store "X" (Val (Int 1));
  Alcotest.(check bool) "no pre-filled native in the dump" false
    (contains_sub (Oracle.dump_dict ()) "native");
  Eval.store "__ADD__" (Val (Int 2));
  Eval.store "MY_ADD" (Native Native.op_arith);
  let dump = Oracle.dump_dict () in
  Alcotest.(check bool) "a `__` key stays out, whatever it holds" false (contains_sub dump "__ADD__");
  Alcotest.(check bool) "a native under another key shows" true
    (contains_sub dump "MY_ADD : native __ARITH__")

(* The pre-filled constants are the interpreter's too: a bare preload dumps nothing, and with the
   prelude the dump shows its plain-name aliases and `_OP_PREC`, never a `__` key. *)

let t_dict_skips_prefilled_constants () =
  Eval.reset (); Defaults.preload ();
  Alcotest.(check string) "a bare preload dumps nothing" "" (Oracle.dump_dict ());
  Eval.reset (); boot ();
  let keys = List.map (fun l -> List.hd (String.split_on_char ' ' l)) (String.split_on_char '\n' (Oracle.dump_dict ())) in
  Alcotest.(check bool) "no __ key in the dump" false (List.exists (fun k -> starts_with k "__") keys);
  Alcotest.(check bool) "the aliases and the precedence show" true
    (List.for_all (fun k -> List.mem k keys) [ "NIL"; "EOL"; "BOL"; "EMPTY_STRING"; "EMPTY_LIST"; "ERROR"; "_OP_PREC" ]);
  Eval.store "__NIL__" (Val (Int 3));
  Alcotest.(check bool) "a pre-filled key is hidden by name, not by what it holds" false
    (contains_sub (Oracle.dump_dict ()) "__NIL__")

let suite =
  [ Alcotest.test_case "dict sorted + typed" `Quick t_dict_sorted_typed
  ; Alcotest.test_case "place formatting" `Quick t_place_formatting
  ; Alcotest.test_case "float dump is exact" `Quick t_float_dump_is_exact
  ; Alcotest.test_case "pattern dump names slot keywords" `Quick t_pattern_dump_names_slot_keywords
  ; Alcotest.test_case "dict float marker" `Quick t_dict_float
  ; Alcotest.test_case "dict macro identity" `Quick t_dict_macro
  ; Alcotest.test_case "dict dumps a scoped copy like the original" `Quick t_dict_scoped_copy
  ; Alcotest.test_case "dict list (VList)" `Quick t_dict_list
  ; Alcotest.test_case "trace emission order" `Quick t_trace_order
  ; Alcotest.test_case "node dump" `Quick t_node_str
  ; Alcotest.test_case "bind reads before writes" `Quick t_bind_reads_before_writes
  ; Alcotest.test_case "print streams before error" `Quick t_print_streams_before_error
  ; Alcotest.test_case "lexical rule and pattern dump lines" `Quick t_lexical_dump
  ; Alcotest.test_case "pattern dump over neutral elements" `Quick t_pel_dump
  ; Alcotest.test_case "rule pattern dump of _notword/_cap" `Quick t_parser_pattern_dump
  ; Alcotest.test_case "_notword opcode name" `Quick t_notword_opcode_name
  ; Alcotest.test_case "parse_line: top level and body formats" `Quick t_parse_line_formats
  ; Alcotest.test_case "dump_parse lists body unit parses" `Quick t_dump_parse_lists_body_units
  ; Alcotest.test_case "_bindin slot dump" `Quick t_bindin_dump
  ; Alcotest.test_case "_parse/_bindin opcode names" `Quick t_parse_opcode_names
  ; Alcotest.test_case "_till, anchors and the skip kind dump" `Quick t_till_anchor_dump
  ; Alcotest.test_case "dict skips the pre-filled natives" `Quick t_dict_skips_prefilled_natives
  ; Alcotest.test_case "dict skips the pre-filled constants" `Quick t_dict_skips_prefilled_constants
  ]
