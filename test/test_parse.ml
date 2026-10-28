(* Suite "parse". *)

open Protos
open Types
open Helpers

let pe s = node_str (Parse.parse_expr g_test (Lex.tokenize s))

let t_atoms () =
  Alcotest.(check string) "number literal" "42" (pe "42");
  Alcotest.(check string) "bare identifier ⇒ key atom" "ACC" (pe "ACC");
  Alcotest.(check string) "a digit-led word without a literal rule is a key" "1.5" (pe "1.5")

let t_precedence () =
  Alcotest.(check string) "flat" "(+ 3 4)" (pe "3 + 4");
  Alcotest.(check string) "* binds tighter than +" "(+ 3 (* 4 5))" (pe "3 + 4 * 5");
  Alcotest.(check string) "left operand grouped" "(+ (* 3 4) 5)" (pe "3 * 4 + 5")

let t_left_assoc () =
  Alcotest.(check string) "- is left-associative" "(+ (+ 1 2) 3)" (pe "1 + 2 + 3")

let t_prefix_and_parens () =
  Alcotest.(check string) "prefix minus" "(- 3)" (pe "- 3");
  Alcotest.(check string) "prefix binds tighter than +" "(+ (- 3) 4)" (pe "- 3 + 4");
  (* parens override precedence: root becomes * over the ( ) group *)
  Alcotest.(check bool) "parens re-root at *" true
    (String.length (pe "( 3 + 4 ) * 5") >= 3 && String.sub (pe "( 3 + 4 ) * 5") 0 2 = "(*")

let t_right_assoc () =
  Alcotest.(check string) "assign is right-associative" "(= a (= b 5))" (pe "a = b = 5");
  Alcotest.(check string) "assign binds loosest" "(= a (+ 1 2))" (pe "a = 1 + 2")

let t_type_guard () =
  (* NLit 5 cannot bind to the TPlace VAR slot — the guard still judges what it can see *)
  expect_parse (fun () -> Parse.parse_expr g_test (Lex.tokenize "5 = 3"));
  (* ADR 0064: an NRule is statically unknown, so it reaches the same TPlace slot. The type error
     does not disappear, it moves to the runtime coerce (see the eval suite). *)
  Alcotest.(check string) "a rule expression passes the guard" "(= (+ 1 1) 5)" (pe "1 + 1 = 5")

let t_trailing_tokens () =
  expect_parse (fun () -> Parse.parse_expr g_test (Lex.tokenize "3 4"))

(* --- a slot ends at its anchoring terminals (ADR 0126) ---------------------- *)

(* [g_test]'s `=` is a led at 0, so an unanchored key slot would fold `x = 2` as an assignment.
   `neg` is a nud whose trailing slot parses at [loosest], the nested case. *)
let g_anchor rules =
  List.fold_left Grammar.install g_test
    (mk ~prec:0 ~right:true ~role:Nud ~head:"neg" ~pattern:[ PTerm "neg"; sl TNil "X" ] :: rules)

let local tail = mk ~prec:0 ~right:true ~role:Nud ~head:"local" ~pattern:(PTerm "local" :: sl TPlace "N" :: tail)
let init = [ PTerm "="; sl TNil "V" ]

let pa g s = node_str (Parse.parse_expr g (Lex.tokenize s))

let t_anchor_led_terminal () =
  let g = g_anchor [ local init ] in
  Alcotest.(check string) "a led terminal ends the slot" "(local x 2)" (pa g "local x = 2");
  Alcotest.(check string) "the stop reaches a nested trailing slot" "(local (neg x) 2)"
    (pa g "local neg x = 2");
  Alcotest.(check string) "outside any slot the led still folds" "(neg (= x 2))" (pa g "neg x = 2");
  Alcotest.(check string) "a bracket's own terminal shadows it" "(local (( (= a b)) 2)"
    (pa g "local ( a = b ) = 2")

let t_anchor_optional () =
  let g = g_anchor [ local [ POpt init ] ] in
  Alcotest.(check string) "a terminal-led _opt anchors the slot" "(local x 2)" (pa g "local x = 2");
  Alcotest.(check string) "and may be absent" "(local x nil)" (pa g "local x");
  Alcotest.(check int) "an optional anchor leaves the newline a unit boundary" 2
    (List.length (units_with g "local x\n- 1"))

let t_anchor_group () =
  let g = g_anchor [ local []; local init ] in
  Alcotest.(check string) "a group's divergence anchors the shared slot" "(local x 2)"
    (pa g "local x = 2");
  Alcotest.(check string) "the ending branch still parses" "(local x)" (pa g "local x");
  Alcotest.(check int) "and its newline is a unit boundary" 2
    (List.length (units_with g "local x\n- 1"))

(* --- _alt (T-044) ------------------------------------------------------------- *)

let cs dst = PSlot { typ = TNil; dst; collect = true; mode = Plain }
let alt_g pattern = Grammar.install g_test (mk ~prec:0 ~right:true ~role:Nud ~head:"pick" ~pattern:(PTerm "pick" :: pattern))

let two_terms = PAlt [ [ PTerm "a"; sl TNil "A" ]; [ PTerm "b"; sl TNil "B" ] ]
let pk pattern s = pa (alt_g pattern) s

let t_alt_terminal_path () =
  Alcotest.(check string) "first branch; the other binds nil" "(pick 1 nil)" (pk [ two_terms ] "pick a 1");
  Alcotest.(check string) "second branch; the first binds nil" "(pick nil 2)" (pk [ two_terms ] "pick b 2");
  Alcotest.(check string) "the lead may stand across a newline" "(pick 1 nil)" (pk [ two_terms ] "pick\na 1")

let t_alt_slot_led_path () =
  let alt = PAlt [ [ PTerm "a"; sl TNil "A" ]; [ sl TNil "S" ]; [] ] in
  Alcotest.(check string) "a terminal lead wins over the slot-led branch" "(pick 1 nil)"
    (pk [ alt; PTerm ";" ] "pick a 1 ;");
  Alcotest.(check string) "else the slot-led branch" "(pick nil 5)" (pk [ alt; PTerm ";" ] "pick 5 ;")

let t_alt_empty_path () =
  let alt = PAlt [ [ PTerm "a"; sl TNil "A" ]; [ sl TNil "S" ]; [] ] in
  Alcotest.(check string) "the FOLLOW is not a slot-led entry: the empty branch" "(pick nil nil)"
    (pk [ alt; PTerm ";" ] "pick ;");
  Alcotest.(check string) "an alt of terminals and an empty branch, nothing to match" "(pick nil)"
    (pk [ PAlt [ [ PTerm "a"; sl TNil "A" ]; [] ] ] "pick")

let t_alt_no_branch_is_an_error () =
  expect_parse (fun () -> Parse.parse_expr (alt_g [ two_terms ]) (Lex.tokenize "pick c"));
  expect_parse (fun () -> Parse.parse_expr (alt_g [ two_terms ]) (Lex.tokenize "pick"))

let t_alt_absent_bindings () =
  let alt = PAlt [ [ PTerm "a"; sl TNil "A" ]; [ PTerm "b"; cs "C" ] ] in
  Alcotest.(check string) "a scalar slot of a branch not taken binds nil, a collect slot empty"
    "(pick 1 [])" (pk [ alt ] "pick a 1");
  Alcotest.(check string) "a collect slot of the taken branch binds a one-element sequence"
    "(pick nil [2])" (pk [ alt ] "pick b 2")

let t_alt_anchors_a_slot () =
  let g = alt_g [ sl TNil "X"; PAlt [ [ PTerm "="; sl TNil "V" ]; [] ] ] in
  Alcotest.(check string) "the lead of a branch ends the slot before it" "(pick x 2)" (pa g "pick x = 2");
  Alcotest.(check string) "the empty branch" "(pick x nil)" (pa g "pick x");
  Alcotest.(check int) "an optional anchor leaves the newline a unit boundary" 2
    (List.length (units_with g "pick x\n- 1"))

let t_opt_stops_at_an_alt_lead () =
  let g = alt_g [ POpt [ sl TNil "O" ]; two_terms ] in
  Alcotest.(check string) "the _opt enters on a token that is no lead" "(pick 1 2 nil)" (pa g "pick 1 a 2");
  Alcotest.(check string) "and stays out on a lead" "(pick nil 2 nil)" (pa g "pick a 2")

let t_alt_in_a_rep () =
  let body = [ PTerm ","; PAlt [ [ PTerm "a"; cs "E" ]; [ PTerm "b"; cs "E" ] ] ] in
  let g = alt_g [ PRep body; PTerm "end" ] in
  Alcotest.(check string) "a shared dst gathers in iteration order" "(pick [1 2 3] [])"
    (pa g "pick , a 1 , b 2 , a 3 end");
  Alcotest.(check string) "no iteration: the empty sequence" "(pick [] [])" (pa g "pick end");
  let g2 = alt_g [ PRep [ PTerm ","; PAlt [ [ PTerm "a"; cs "E" ]; [ PTerm "b"; cs "F" ] ] ]; PTerm "end" ] in
  Alcotest.(check string) "each iteration appends only the taken branch's slot" "(pick [1 3] [2])"
    (pa g2 "pick , a 1 , b 2 , a 3 end")

(* --- nested _rep (T-044) ------------------------------------------------------ *)

let rawcs dst = PSlot { typ = TNil; dst; collect = true; mode = Raw }

let t_nested_rep_one_seq_per_iteration () =
  let g = alt_g [ PRep [ PTerm ","; PRep [ cs "E" ] ]; PTerm "end" ] in
  Alcotest.(check string) "one sequence per outer iteration, the empty one included"
    "(pick [{1 2} {} {3}])" (pa g "pick , 1 2 , , 3 end");
  Alcotest.(check string) "no outer iteration: the empty sequence" "(pick [])" (pa g "pick end");
  Alcotest.(check string) "an iteration with an empty inner _rep" "(pick [{}])" (pa g "pick , end")

let t_nested_rep_stops_at_the_outer_lead () =
  let g = alt_g [ PRep [ PTerm ","; PRep [ cs "E" ] ] ] in
  Alcotest.(check string) "the inner slot-led _rep stops at the outer body's lead"
    "(pick [{1 2} {3}])" (pa g "pick , 1 2 , 3")

let t_rep_stops_at_the_next_rep_lead () =
  let g = alt_g [ PRep [ cs "E" ]; PRep [ PTerm "|"; cs "F" ]; PTerm "end" ] in
  Alcotest.(check string) "the first _rep stops at the second's lead" "(pick [1 2] [3 4])"
    (pa g "pick 1 2 | 3 | 4 end");
  Alcotest.(check string) "the second may not run" "(pick [1 2] [])" (pa g "pick 1 2 end");
  Alcotest.(check string) "the first may be empty" "(pick [] [3])" (pa g "pick | 3 end")

(* the ebnf group shape: `( a b | c | d e )` binds the first alternative flat, the rest nested *)
let t_nested_rep_group_shape () =
  let g =
    alt_g [ PTerm "("; PRep [ rawcs "A" ]; PRep [ PTerm "|"; PRep [ rawcs "B" ] ]; PTerm ")" ]
  in
  Alcotest.(check string) "first alternative flat, the others one sequence each"
    "(pick [a b] [{c} {d e}])" (pa g "pick ( a b | c | d e )");
  Alcotest.(check string) "a single alternative" "(pick [a] [])" (pa g "pick ( a )");
  Alcotest.(check string) "empty alternatives keep their place" "(pick [] [{} {c}])"
    (pa g "pick ( | | c )")

(* a group's shared prefix holds the _rep: bindings stay positional, so the slot after it is not shifted *)
let t_rep_slots_stay_positional_in_a_group () =
  let body = [ PTerm ","; PAlt [ [ PTerm "a"; cs "E" ]; [ PTerm "b"; cs "E" ] ] ] in
  let rule t = mk ~prec:0 ~right:true ~role:Nud ~head:"pick"
      ~pattern:[ PTerm "pick"; PRep body; PTerm "end"; PTerm t; sl TNil "Z" ] in
  let g = Grammar.install (Grammar.install g_test (rule "x")) (rule "y") in
  Alcotest.(check string) "the slot after the rep binds its own value" "(pick [1 2] [] 7)"
    (pa g "pick , a 1 , b 2 end x 7")

(* --- the EOL default, through a real grammar (ADR 0079) -------------------- *)

let units_g s = units_with g_test s

(* The one rule, in both directions: a newline is skipped while something is still open, and
   stops the fold once nothing is. `( 1` waits for its `)`, so the `+ 2` on the next line is part
   of the same expression; `1 + 2` on its own is finished, so the next line is the next unit. *)

let t_eol_inside_an_open_construct () =
  Alcotest.(check string) "a paren group folds across the line" "(( (+ 1 2))"
    (pe "( 1\n+ 2 )");
  Alcotest.(check string) "so does the terminal it is still waiting for" "(( (+ 1 2))"
    (pe "( 1 + 2\n)");
  Alcotest.(check int) "one unit, not two" 1 (List.length (units_g "( 1\n+ 2 )"))

let t_eol_closes_a_finished_expression () =
  Alcotest.(check int) "two complete expressions are two units" 2
    (List.length (units_g "1 + 2\n3 * 4"));
  (* the case that made a grammar-blind boundary tempting in the first place: `- 1` is a prefix
     nud, so without the stop it would fold onto the line above as a subtraction *)
  Alcotest.(check int) "a prefix nud on the next line starts its own unit" 2
    (List.length (units_g "foo\n- 1"));
  Alcotest.(check string) "and it is a prefix there, not an infix" "(- 1)"
    (node_str (List.nth (units_g "foo\n- 1") 1))

(* A mandatory continuation reads across the line: an operand a nud still needs, and a terminal
   a pattern is still missing. Both are "something is open", stated at the two dispatch points
   that see it — [nud] and [walk]'s PTerm arm. *)

let t_eol_before_a_missing_operand () =
  Alcotest.(check string) "an operator's right operand may sit on the next line" "(+ 1 2)"
    (pe "1 +\n2");
  Alcotest.(check string) "and a prefix nud's operand too" "(- 3)" (pe "-\n3")

(* A quote is content, not structure: the newline goes in verbatim (ADR 0079 removed the raise
   that used to stand here). *)

let t_quote_spans_lines () =
  let g_q =
    Grammar.install Grammar.empty
      (mk ~prec:95 ~right:false ~role:Nud ~head:"\""
         ~pattern:[ PQuote ("\"", Build.mk_slot ~collect:false (TSeq TChar, Plain) "STR", "\"") ])
  in
  match Parse.parse_expr g_q (Lex.tokenize "\" a\nb \"") with
  | NRule (_, [ BVal (_, NLit (VSeq (TChar, seq))) ]) ->
      Alcotest.(check string) "the line break is part of the string" "a\nb"
        (string_of_seq seq)
  | _ -> Alcotest.fail "expected a quote literal binding"

let t_operand_prec () =
  Alcotest.(check (pair string int)) "`_add A + B C` does not eat `A + B`" ("A", 1)
    (operand "A + B C");
  Alcotest.(check (pair string int)) "not even the tightest installable rule folds" ("A", 1)
    (operand "A [ I ] 0");
  (* the counterpart, and the reason one atom is affordable: nud entry ignores min_prec *)
  Alcotest.(check (pair string int)) "a nud operand is entered whole" ("(( (+ A B))", 5)
    (operand "( A + B ) C");
  Alcotest.(check (pair string int)) "a prefix nud carries its own operand" ("(- 3)", 2)
    (operand "- 3 4");
  (* the same law, reached through the pattern side: `slot_prec ~atom:true` (ADR 0069) *)
  Alcotest.(check int) "one law, one constant" Grammar.tightest
    (Grammar.slot_prec ~prec:92 ~right:false ~next_is_term:false ~atom:true)

(* inline _macro operand → NBuild node, wrapper tokens and all (ADR 0010). Since P2 the pattern
   heads (_pattern/_opt/_rep/_quote) no longer capture a raw slice this way — they read their
   elements directly into an NCore (see the _rule/_macro node-shapes test below). *)

let t_inline_nud () =
  Alcotest.(check string) "inline _macro as an operand parses to an NBuild node"
    "<_macro>" (pe "_macro _add ACC OP _end");
  Alcotest.(check string) "the `(...)` value-slot rule still parses a plain value"
    "(( 5)" (pe "( 5 )")

let t_inline_guard () =
  (* TValue/TNil merged (P1): TNil is now permissive, so `(...)`'s ACC slot no longer rejects an
     inline _macro. The guard still rejects a non-nil, non-macro slot type — exercise that on a
     TPlace slot instead. *)
  let g_key = Grammar.install g_test (mk ~prec:90 ~right:false ~role:Nud ~head:"@"
    ~pattern:[ PTerm "@"; sl TPlace "K" ]) in
  expect_parse (fun () -> Parse.parse_expr g_key (Lex.tokenize "@ _macro _end"))

(* T-026: the meta layer lost its own reader, so there is no more dispatch to speak of — every
   unit, `_rule`/`_macro`/`_store`/plain arithmetic alike, is one Pratt parse. What used to be
   [t_dispatch_core]/[t_dispatch_meta]/[t_dispatch_expr] collapses into node-shape assertions:
   `_get`/`_float`/`_int` among the operands as ordinary unary ops, `_rule` as an ordinary
   NCore(Rule, …), an inline `_macro` operand as an NBuild — one tree, no separate meta form. *)

let t_core_op_shapes () =
  Alcotest.(check string) "store simple" "(_store ACC 0)" (pe "_store ACC 0");
  Alcotest.(check string) "store through _get" "(_store (_get VAR) VAL)" (pe "_store _get VAR VAL");
  Alcotest.(check string) "operand cast" "(_div (_float A 0) 2)" (pe "_div _float A 0 2");
  Alcotest.(check string) "loop, key operand" "(_whilenot0 ACC LOOP_M)" (pe "_whilenot0 ACC LOOP_M");
  Alcotest.(check string) "loop, inline macro operand" "(_whileneg ACC <_macro>)"
    (pe "_whileneg ACC _macro _sub ACC 1 _end");
  Alcotest.(check string) "exec" "(_exec ISZERO_M)" (pe "_exec ISZERO_M");
  (* nesting is free — a nud is entered regardless of min_prec (ADR 0075) *)
  Alcotest.(check string) "a core op nests without brackets" "(_store K (_add A B))"
    (pe "_store K _add A B")

let t_rule_shape () =
  Alcotest.(check string) "a top-level `_macro` block parses to NBuild, wrapper tokens and all"
    "<_macro>" (pe "_macro _add ACC OP _end");
  (* Since P2 (T-007, ADR 0077) the pattern operand is itself an NCore(Pattern, elems) — no more
     NBuild wrapper — so its dump reflects the one element (`_word +`, an [NLit] this local
     [node_str] doesn't decode beyond "lit?"), not a raw-slice placeholder. *)
  Alcotest.(check string) "`_rule` is an ordinary NCore(Rule, [prec; pattern; macro])"
    "(_rule 60 (_pattern lit?) ADD_M)" (pe "_rule 60 _pattern _word + _end ADD_M");
  Alcotest.(check string) "`_store` of an inline macro is one node, no separate meta form"
    "(_store ASSIGN_M <_macro>)" (pe "_store ASSIGN_M _macro _add ACC OP _end")

(* ADR 0076: the bootstrap assignment `KEY = <meta-block>` is gone with the second reader that
   made it possible — no predicate resurrects it once `=` is not yet installed. *)

let t_bootstrap_assignment_is_gone () =
  expect_parse (fun () ->
      Parse.parse_expr Grammar.empty (Lex.tokenize "M = _macro _add ACC OP _end"))

(* --- `_bindbody` extent by token balance (ADR 0110) ------------------------------ *)

(* `{ _bindbody B }` and `do _bindbody B EOL`, on top of the test grammar *)
let body_slot = PSlot { typ = TMacro; dst = "B"; collect = false; mode = Body }

let g_blk =
  Grammar.install
    (Grammar.install g_test
       (mk ~prec:90 ~right:false ~role:Nud ~head:"{" ~pattern:[ PTerm "{"; body_slot; PTerm "}" ]))
    (mk ~prec:90 ~right:false ~role:Nud ~head:"do" ~pattern:[ PTerm "do"; body_slot; PTerm "\n" ])

(* the tokens of the body one rule bound, and where the parser stopped *)
let read_blk src =
  let toks = Lex.tokenize src in
  let st = { Parse.toks; pos = 0; g = g_blk; pending = []; body_floor = 0; unit_head = false } in
  match Parse.parse st Grammar.loosest with
  | NRule (_, [ BVal (_, NBuild (body, _, _)) ]) -> (List.map tok_str body, st.Parse.pos)
  | _ -> Alcotest.fail "expected a rule with one body binding"

let t_body_nested_opener () =
  let body, pos = read_blk "{\n a\n { b }\n c\n}" in
  Alcotest.(check (list string)) "the inner block does not end the outer one"
    [ "_macro"; "a"; "\\n"; "{"; "b"; "}"; "\\n"; "c"; "_end" ] body;
  Alcotest.(check int) "the outer stop is consumed" 11 pos

let t_body_unterminated () =
  match read_blk "{ a" with
  | _ -> Alcotest.fail "expected ParseError"
  | exception ParseError m ->
      Alcotest.(check bool) "names the stop it expected" true (contains_sub m "}")

let t_body_newline_stop () =
  let body, pos = read_blk "do a\nnext" in
  Alcotest.(check (list string)) "the body is the line" [ "_macro"; "a"; "_end" ] body;
  Alcotest.(check int) "the newline stop is the rule's own terminal" 3 pos

let t_body_unknown_syntax_is_not_read () =
  let body, _ = read_blk "{ foo bar baz }" in
  Alcotest.(check (list string)) "no parse at read time"
    [ "_macro"; "foo"; "bar"; "baz"; "_end" ] body

let t_place_slot_guard () =
  let g = g_anchor [ local [] ] in
  expect_parse (fun () -> Parse.parse_expr g (Lex.tokenize "local 5"));
  expect_parse (fun () -> Parse.parse_expr g (Lex.tokenize "local _word s"));
  expect_parse (fun () -> Parse.parse_expr g (Lex.tokenize "local _macro _end"));
  Alcotest.(check string) "a key passes" "(local x)" (pa g "local x");
  Alcotest.(check string) "a rule result is left to the runtime" "(local (+ 1 1))" (pa g "local 1 + 1")

let t_body_whole_macro_passes_through () =
  let body, _ = read_blk "{ _macro a _end }" in
  Alcotest.(check (list string)) "not wrapped a second time" [ "_macro"; "a"; "_end" ] body

let suite =
  [ Alcotest.test_case "atoms" `Quick t_atoms
  ; Alcotest.test_case "precedence" `Quick t_precedence
  ; Alcotest.test_case "left associativity" `Quick t_left_assoc
  ; Alcotest.test_case "prefix and parens" `Quick t_prefix_and_parens
  ; Alcotest.test_case "right associativity" `Quick t_right_assoc
  ; Alcotest.test_case "type guard" `Quick t_type_guard
  ; Alcotest.test_case "trailing tokens" `Quick t_trailing_tokens
  ; Alcotest.test_case "place slot: the guard" `Quick t_place_slot_guard
  ; Alcotest.test_case "anchor: a led terminal ends the slot" `Quick t_anchor_led_terminal
  ; Alcotest.test_case "anchor: a terminal-led _opt" `Quick t_anchor_optional
  ; Alcotest.test_case "anchor: a group's divergence" `Quick t_anchor_group
  ; Alcotest.test_case "_alt: a terminal lead chooses" `Quick t_alt_terminal_path
  ; Alcotest.test_case "_alt: else the slot-led branch" `Quick t_alt_slot_led_path
  ; Alcotest.test_case "_alt: else the empty branch" `Quick t_alt_empty_path
  ; Alcotest.test_case "_alt: no branch is a ParseError" `Quick t_alt_no_branch_is_an_error
  ; Alcotest.test_case "_alt: absent branches bind nil or empty" `Quick t_alt_absent_bindings
  ; Alcotest.test_case "_alt anchors the slot before it" `Quick t_alt_anchors_a_slot
  ; Alcotest.test_case "_opt stops at an _alt lead" `Quick t_opt_stops_at_an_alt_lead
  ; Alcotest.test_case "_alt in a _rep collects in iteration order" `Quick t_alt_in_a_rep
  ; Alcotest.test_case "nested _rep: one NSeq per outer iteration" `Quick
      t_nested_rep_one_seq_per_iteration
  ; Alcotest.test_case "nested _rep: the inner _rep stops at the outer lead" `Quick
      t_nested_rep_stops_at_the_outer_lead
  ; Alcotest.test_case "_rep behind _rep: the first stops at the second's lead" `Quick
      t_rep_stops_at_the_next_rep_lead
  ; Alcotest.test_case "nested _rep: the group shape" `Quick t_nested_rep_group_shape
  ; Alcotest.test_case "rep slots stay positional in a group's prefix" `Quick t_rep_slots_stay_positional_in_a_group
  ; Alcotest.test_case "EOL is skipped inside an open construct" `Quick t_eol_inside_an_open_construct
  ; Alcotest.test_case "EOL closes a finished expression" `Quick t_eol_closes_a_finished_expression
  ; Alcotest.test_case "EOL before a missing operand" `Quick t_eol_before_a_missing_operand
  ; Alcotest.test_case "a quote may span lines" `Quick t_quote_spans_lines
  ; Alcotest.test_case "operand precedence (ADR 0075)" `Quick t_operand_prec
  ; Alcotest.test_case "inline macro nud (NBuild)" `Quick t_inline_nud
  ; Alcotest.test_case "inline macro guard" `Quick t_inline_guard
  ; Alcotest.test_case "core op node shapes" `Quick t_core_op_shapes
  ; Alcotest.test_case "_rule/_macro node shapes" `Quick t_rule_shape
  ; Alcotest.test_case "bootstrap assignment is gone (ADR 0076)" `Quick
      t_bootstrap_assignment_is_gone
  ; Alcotest.test_case "_bindbody: nested opener balances" `Quick t_body_nested_opener
  ; Alcotest.test_case "_bindbody: unterminated block names its stop" `Quick t_body_unterminated
  ; Alcotest.test_case "_bindbody: a newline stop ends at TNL" `Quick t_body_newline_stop
  ; Alcotest.test_case "_bindbody: syntax the grammar lacks is read unparsed" `Quick
      t_body_unknown_syntax_is_not_read
  ; Alcotest.test_case "_bindbody: a whole _macro passes through" `Quick
      t_body_whole_macro_passes_through
  ]
