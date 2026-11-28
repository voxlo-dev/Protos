(* Suite "parse". *)

open Protos
open Types
open Helpers

let pe s = node_str (Parse.parse_expr g_test (Lex.tokenize s))

(* The same under the prelude's grammar: what a program sees before it adds a rule of its own. *)
let pp s = node_str (Parse.parse_expr (prelude_grammar ()) (Lex.tokenize s))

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

(* An absent optional anchor leaves the slot at its rule's own precedence (ADR 0187): `pick` binds
   at 70, above `+`, so without `to` the `+` folds outside it; with `to` the slot runs loosest. *)
let pick tail = mk ~prec:70 ~right:false ~role:Nud ~head:"pick" ~pattern:(PTerm "pick" :: sl TNil "A" :: tail)
let to_b = [ PTerm "to"; sl TNil "B" ]

let t_anchor_absent_reopens () =
  let g = g_anchor [ pick [ POpt to_b ] ] in
  Alcotest.(check string) "_opt present: the slot runs to it" "(pick (+ 1 2) 3)" (pa g "pick 1 + 2 to 3");
  Alcotest.(check string) "_opt absent: the rule's precedence" "(+ (pick 1 nil) 2)" (pa g "pick 1 + 2");
  let g = g_anchor [ pick []; pick to_b ] in
  Alcotest.(check string) "divergence, terminal branch: loosest" "(pick (+ 1 2) 3)" (pa g "pick 1 + 2 to 3");
  Alcotest.(check string) "divergence, ending branch: the rule's precedence" "(+ (pick 1) 2)" (pa g "pick 1 + 2");
  Alcotest.(check string) "an assignment folds outside the ending branch" "(= (pick x) 7)" (pa g "pick x = 7")

(* --- _alt (T-044) ------------------------------------------------------------- *)

let cs dst = PSlot { sort = Sort TNil; dst; collect = true; mode = Plain }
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

let rawcs dst = PSlot { sort = Raw; dst; collect = true; mode = Plain }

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

(* A `_cap` of `_notword` tokens is content, not structure: the newline goes in verbatim. *)

let t_cap_spans_lines () =
  let g_q =
    Grammar.install Grammar.empty
      (mk ~prec:95 ~right:false ~role:Nud ~head:"\""
         ~pattern:[ PTerm "\""; PCap ("STR", [ PRep [ PNotword [ "\"" ] ] ]); PTerm "\"" ])
  in
  match Parse.parse_expr g_q (Lex.tokenize "\" a\nb \"") with
  | NRule (_, [ BVal (_, NLit (VSeq (TChar, seq))) ]) ->
      Alcotest.(check string) "the line break is part of the capture" "a\nb"
        (string_of_seq seq)
  | _ -> Alcotest.fail "expected a capture binding"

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

(* An inline `_macro` operand is the prelude's `_macro` rule over its body slot, an NBuild node
   holding the bare body (ADR 0010, 0173). *)

let t_inline_nud () =
  Alcotest.(check string) "inline _macro as an operand is a rule over an NBuild body"
    "(_macro <_macro>)" (pp "_macro _add ACC OP _end");
  Alcotest.(check string) "the `(...)` value-slot rule still parses a plain value"
    "(( 5)" (pe "( 5 )")

let t_inline_guard () =
  (* An inline `_macro` is a rule application, so no static guard judges it: a TPlace slot takes
     it at parse time and the mismatch is the runtime coerce's (ADR 0064). A body slot's own
     NBuild is still guarded. *)
  let g_key = Grammar.install (prelude_grammar ()) (mk ~prec:90 ~right:false ~role:Nud ~head:"@"
    ~pattern:[ PTerm "@"; sl TPlace "K" ]) in
  Alcotest.(check string) "the slot takes the macro rule" "(@ (_macro <_macro>))"
    (node_str (Parse.parse_expr g_key (Lex.tokenize "@ _macro _end")))

(* Every unit, `_rule`/`_macro`/`_store`/plain arithmetic alike, is one Pratt parse. A kernel op is
   an NRule of the prelude's rule over its native (ADR 0170), so the node shapes are asserted under
   the prelude grammar, and so are the readers: an inline `_macro` operand is the `_macro` rule over
   an NBuild body, `_pattern` a rule over its element list. *)

let t_core_op_shapes () =
  Alcotest.(check string) "store simple" "(_store ACC 0)" (pp "_store ACC 0");
  Alcotest.(check string) "store through _get" "(_store (_get VAR) VAL)" (pp "_store _get VAR VAL");
  Alcotest.(check string) "operand cast" "(_div (_float A 0) 2)" (pp "_div _float A 0 2");
  Alcotest.(check string) "loop, key operand" "(_while ACC LOOP_M)" (pp "_while ACC LOOP_M");
  Alcotest.(check string) "loop, inline macro operand" "(_while ACC (_macro <_macro>))"
    (pp "_while ACC _macro _sub ACC 1 _end");
  Alcotest.(check string) "if, three operands" "(_if C (_macro <_macro>) NIL)" (pp "_if C _macro 1 _end NIL");
  Alcotest.(check string) "sign" "(_sign (_sub A B))" (pp "_sign _sub A B");
  Alcotest.(check string) "exec" "(_exec ISZERO_M)" (pp "_exec ISZERO_M");
  (* nesting is free — a nud is entered regardless of min_prec (ADR 0075) *)
  Alcotest.(check string) "a core op nests without brackets" "(_store K (_add A B))"
    (pp "_store K _add A B")

let t_rule_shape () =
  Alcotest.(check string) "a top-level `_macro` block is the `_macro` rule over an NBuild body"
    "(_macro <_macro>)" (pp "_macro _add ACC OP _end");
  (* The pattern operand is the `_pattern` rule over its collected elements (ADR 0173); an element
     here is the `_word` rule over the captured token, an [NLit] this local [node_str] does not
     decode beyond "lit?". *)
  Alcotest.(check string) "`_rule` is an ordinary rule over [prec; pattern; macro]"
    "(_rule 60 (_pattern [(_word lit?)]) ADD_M)" (pp "_rule 60 _pattern _word + _end ADD_M");
  Alcotest.(check string) "`_store` of an inline macro is one node, no separate meta form"
    "(_store ASSIGN_M (_macro <_macro>))" (pp "_store ASSIGN_M _macro _add ACC OP _end")

(* ADR 0076: the bootstrap assignment `KEY = <meta-block>` is gone with the second reader that
   made it possible — no predicate resurrects it once `=` is not yet installed. *)

let t_bootstrap_assignment_is_gone () =
  expect_parse (fun () ->
      Parse.parse_expr Grammar.empty (Lex.tokenize "M = _macro _add ACC OP _end"))

(* --- the prelude's rules as rules (ADR 0170) ------------------------------------- *)

(* The prelude's grammar plus the test grammar's `+`/`*` leds, so an operand's extent shows against
   an infix rule that binds tighter than nothing the prelude owns. *)
let g_pre_ops () =
  let g = prelude_grammar () in
  List.fold_left
    (fun g h -> List.fold_left Grammar.install g (Grammar.find_led g_test h))
    g [ "+"; "*" ]

let pop s = node_str (Parse.parse_expr (g_pre_ops ()) (Lex.tokenize s))

(* `_OP_PREC` is the tightest precedence a rule may use, so a kernel op's operand is ONE atom: an
   infix after the last operand applies to the whole op, a nested op needs no brackets. *)
let t_prelude_op_operands () =
  Alcotest.(check string) "an infix after the operands takes the whole op" "(* (_add a b) c)"
    (pop "_add a b * c");
  Alcotest.(check string) "an operand does not swallow an infix" "(+ (_store x 1) 2)"
    (pop "_store x 1 + 2");
  Alcotest.(check string) "an op operand nests without brackets" "(_store x (_add 1 2))"
    (pop "_store x _add 1 2");
  Alcotest.(check string) "and nests to any depth" "(_store x (_add 1 (_mul 2 3)))"
    (pop "_store x _add 1 _mul 2 3")

(* A prelude rule is a rule like any other: a program shadows it with a younger rule on the same
   word, and `_deactivate` gives the prelude's rule back. *)
let t_prelude_rule_rebound () =
  run_core
    (String.concat "
"
       [ "_store M _macro 42 _end"
       ; "_store R _rule _OP_PREC _pattern _word _add _bindraw A _bindraw B _end M"
       ; "_activate R"
       ; "_store REBOUND _add 1 2"
       ; "_deactivate R"
       ; "_store RESTORED _add 1 2"
       ; "" ]);
  Alcotest.(check string) "the younger rule answers for _add" "int:42" (val_str (memv "REBOUND"));
  Alcotest.(check string) "after _deactivate the prelude's rule answers again" "int:3"
    (val_str (memv "RESTORED"))

(* Removing the prelude's own rule from the grammar takes the word away: `_add` is then a bare key
   and its operands trail it. *)
let t_prelude_rule_removed () =
  let g = prelude_grammar () in
  let r = match Grammar.find_nud g "_add" with r :: _ -> r | [] -> Alcotest.fail "no _add rule" in
  Alcotest.(check string) "parses while the rule is active" "(_add 1 2)"
    (node_str (Parse.parse_expr g (Lex.tokenize "_add 1 2")));
  match Grammar.remove g r with
  | None -> Alcotest.fail "the prelude's rule is in the grammar"
  | Some g' -> expect_parse (fun () -> Parse.parse_expr g' (Lex.tokenize "_add 1 2"))

(* --- `_bindbody` extent by token balance (ADR 0110) ------------------------------ *)

(* `{ _bindbody B }` and `do _bindbody B EOL`, on top of the test grammar *)
let body_slot = PSlot { sort = Sort TMacro; dst = "B"; collect = false; mode = Body None }

let g_blk =
  Grammar.install
    (Grammar.install g_test
       (mk ~prec:90 ~right:false ~role:Nud ~head:"{" ~pattern:[ PTerm "{"; body_slot; PTerm "}" ]))
    (mk ~prec:90 ~right:false ~role:Nud ~head:"do" ~pattern:[ PTerm "do"; body_slot; PTerm "\n" ])

(* the tokens of the body one rule bound, and where the parser stopped *)
let read_blk src =
  let toks = Lex.tokenize src in
  let st = { Parse.toks; pos = 0; g = g_blk; pending = []; body_floor = 0 } in
  match Parse.parse st Grammar.loosest with
  | NRule (_, [ BVal (_, NBuild (body, _, _)) ]) -> (List.map tok_str (Array.to_list body), st.Parse.pos)
  | _ -> Alcotest.fail "expected a rule with one body binding"

let t_body_nested_opener () =
  let body, pos = read_blk "{\n a\n { b }\n c\n}" in
  Alcotest.(check (list string)) "the inner block does not end the outer one"
    [ "a"; "\\n"; "{"; "b"; "}"; "\\n"; "c" ] body;
  Alcotest.(check int) "the outer stop is consumed" 11 pos

let t_body_unterminated () =
  match read_blk "{ a" with
  | _ -> Alcotest.fail "expected ParseError"
  | exception ParseError (m, _) ->
      Alcotest.(check bool) "names the stop it expected" true (contains_sub m "}")

(* T-082: a ParseError raised at a known token carries that token's (line, src) in [at] and keeps
   the position out of its message; one with no token to blame carries none. *)

let at_of_parse ?(g = g_test) s =
  match Parse.parse_expr g (Lex.tokenize ~src:"x.prs" s) with
  | _ -> Alcotest.fail "expected ParseError"
  | exception ParseError (m, at) -> (m, at)

let t_parse_error_position_trailing_token () =
  let m, at = at_of_parse "1 2" in
  Alcotest.(check (option (pair int string))) "the trailing token's line and source"
    (Some (1, "x.prs")) at;
  Alcotest.(check bool) ("the message names the token, not the line: " ^ m) true
    (contains_sub m "\"2\"" && not (contains_sub m "line"))

let t_parse_error_position_stray_end () =
  let _, at = at_of_parse "\n_end" in
  Alcotest.(check (option (pair int string))) "a stray _end is blamed on its own line"
    (Some (2, "x.prs")) at

let t_parse_error_position_absent () =
  let _, at = at_of_parse ~g:(prelude_grammar ()) "_macro 1" in
  Alcotest.(check (option (pair int string))) "a missing _end names no token" None at

let t_body_newline_stop () =
  let body, pos = read_blk "do a\nnext" in
  Alcotest.(check (list string)) "the body is the line" [ "a" ] body;
  Alcotest.(check int) "the newline stop is the rule's own terminal" 3 pos

let t_body_unknown_syntax_is_not_read () =
  let body, _ = read_blk "{ foo bar baz }" in
  Alcotest.(check (list string)) "no parse at read time"
    [ "foo"; "bar"; "baz" ] body

let t_place_slot_guard () =
  let g = g_anchor [ local [] ] in
  expect_parse (fun () -> Parse.parse_expr g (Lex.tokenize "local 5"));
  expect_parse (fun () -> Parse.parse_expr g (Lex.tokenize "local _word s"));
  expect_parse (fun () -> Parse.parse_expr g (Lex.tokenize "local _macro _end"));
  Alcotest.(check string) "a key passes" "(local x)" (pa g "local x");
  Alcotest.(check string) "a rule result is left to the runtime" "(local (+ 1 1))" (pa g "local 1 + 1")

let t_body_whole_macro_passes_through () =
  let body, _ = read_blk "{ _macro a _end }" in
  Alcotest.(check (list string)) "the inline macro's own body" [ "a" ] body

(* --- _notword (ADR 0137, T-063) ------------------------------------------------------- *)

let nw l = PNotword l
let nlw = "\n" (* the newline terminal, as a member of a _notword set *)
let fails g s = expect_parse (fun () -> Parse.parse_expr g (Lex.tokenize s))

let t_notword_in_sequence () =
  let g = alt_g [ nw [ "x" ]; PTerm "end" ] in
  Alcotest.(check string) "one word outside the set" "(pick)" (pa g "pick a end");
  Alcotest.(check string) "a number token matches" "(pick)" (pa g "pick 5 end");
  fails g "pick x end";
  fails g "pick end";
  fails g "pick";
  Alcotest.(check string) "a newline is a token it may match, never skipped" "(pick)"
    (pa g "pick\nend");
  let g_eol = alt_g [ nw [ "x"; nlw ]; PTerm "end" ] in
  Alcotest.(check string) "a word still matches" "(pick)" (pa g_eol "pick a end");
  fails g_eol "pick\nend"

let t_notword_opt_gate () =
  let g = alt_g [ POpt [ nw [ "end" ]; sl TNil "S" ]; PTerm "end" ] in
  Alcotest.(check string) "enters on a token outside the set" "(pick 1)" (pa g "pick q 1 end");
  Alcotest.(check string) "stays out on the FOLLOW" "(pick nil)" (pa g "pick end");
  Alcotest.(check string) "a number token enters" "(pick 1)" (pa g "pick 7 1 end");
  Alcotest.(check string) "a newline is the next token: it enters" "(pick 1)" (pa g "pick\n1 end");
  let g_eol = alt_g [ POpt [ nw [ "end"; nlw ]; sl TNil "S" ]; PTerm "end" ] in
  Alcotest.(check string) "with EOL in the set a newline stays out" "(pick nil)" (pa g_eol "pick\nend")

let t_notword_rep_gate () =
  let g = alt_g [ PRep [ nw [ "end" ] ]; PTerm "end" ] in
  Alcotest.(check string) "iterates over any tokens but the set" "(pick)" (pa g "pick a b 5 end");
  Alcotest.(check string) "zero iterations" "(pick)" (pa g "pick end");
  Alcotest.(check string) "a newline is iterated over" "(pick)" (pa g "pick a\nb end");
  let g_eol = alt_g [ PRep [ nw [ "end"; nlw ] ]; PTerm "end" ] in
  Alcotest.(check string) "with EOL in the set it stops at the line end" "(pick)" (pa g_eol "pick a\nend");
  fails g_eol "pick a\nb end"

(* an [Except] FOLLOW holds the rep's lead too: the lead iterates, as the gates prefer taking *)
let t_rep_before_notword_prefers_taking () =
  let g = alt_g [ PRep [ PTerm ","; cs "X" ]; nw [ "q" ] ] in
  Alcotest.(check string) "the lead iterates, the rest is the _notword's" "(pick [1 2])" (pa g "pick , 1 , 2 z")

let t_notword_alt_branch () =
  let alt = PAlt [ [ PTerm "a"; sl TNil "A" ]; [ nw [ "a"; "b" ]; sl TNil "B" ] ] in
  let g = alt_g [ alt ] in
  Alcotest.(check string) "a terminal lead is tried first" "(pick 1 nil)" (pa g "pick a 1");
  Alcotest.(check string) "else the _notword branch" "(pick nil 2)" (pa g "pick c 2");
  fails g "pick b 3";
  Alcotest.(check string) "terminals are seen across a newline" "(pick 1 nil)" (pa g "pick\na 1");
  let g_empty = alt_g [ PAlt [ [ nw [ "a" ] ]; [] ]; PTerm "a" ] in
  Alcotest.(check string) "an empty branch when the next token is in the set" "(pick)" (pa g_empty "pick a");
  Alcotest.(check string) "the _notword branch otherwise" "(pick)" (pa g_empty "pick z a")

let t_notword_in_a_group () =
  let rule pattern = mk ~prec:0 ~right:true ~role:Nud ~head:"pick" ~pattern:(PTerm "pick" :: pattern) in
  let g =
    List.fold_left Grammar.install g_test
      [ rule [ PTerm "a"; sl TNil "A" ]; rule [ nw [ "a"; "b" ]; sl TNil "B"; PTerm "!" ] ]
  in
  Alcotest.(check string) "the terminal-led rule wins on its lead" "(pick 1)" (pa g "pick a 1");
  Alcotest.(check string) "the _notword-led rule takes the rest" "(pick 2)" (pa g "pick c 2 !");
  fails g "pick b 3 !"

let t_notword_anchors_a_slot () =
  let rule ~prec pattern = mk ~prec ~right:false ~role:Nud ~head:"pick" ~pattern:(PTerm "pick" :: pattern) in
  let g_with ~prec pattern = Grammar.install g_test (rule ~prec pattern) in
  let g = g_with ~prec:70 [ sl TNil "X"; nw [ "+"; "*" ] ] in
  Alcotest.(check string) "the fold runs over tokens in the set, then the _notword takes one" "(pick (+ 1 (* 2 3)))"
    (pa g "pick 1 + 2 * 3 z");
  let g_star = g_with ~prec:70 [ sl TNil "X"; nw [ "*" ] ] in
  fails g_star "pick 1 + 2";
  Alcotest.(check string) "the slot parses at the loosest precedence" "(pick (+ 1 2))"
    (pa (g_with ~prec:70 [ sl TNil "X"; nw [ "+" ] ]) "pick 1 + 2 z");
  (* the newline ends the fold when the _notword matches newlines, and is left for it *)
  let g_nl = g_with ~prec:0 [ sl TNil "X"; nw [ "end" ]; sl TNil "Y"; PTerm "end" ] in
  Alcotest.(check string) "a newline ends the slot and is the _notword's token" "(pick 1 2)"
    (pa g_nl "pick 1\n2 end");
  let g_eol = g_with ~prec:0 [ sl TNil "X"; nw [ "+"; "end"; nlw ]; PTerm "end" ] in
  Alcotest.(check string) "with EOL in the set the closed anchor keeps the unit open" "(pick (+ 1 2))"
    (pa g_eol "pick 1\n+ 2 z end")

(* --- _cap (ADR 0138, T-063) ------------------------------------------------------------ *)

let bind_str = function
  | BVal (s, NLit (VSeq (TChar, sq))) -> Printf.sprintf "%s=%S" s.dst (string_of_seq sq)
  | BVal (s, n) -> s.dst ^ ":" ^ node_str n
  | BNil s -> s.dst ^ "=nil"
  | BCollect (s, ns) -> s.dst ^ ":[" ^ String.concat " " (List.map node_str ns) ^ "]"

let pb g s =
  match Parse.parse_expr g (Lex.tokenize s) with
  | NRule (_, bs) -> List.map bind_str bs
  | n -> [ node_str n ]

let cap x sub = PCap (x, sub)
let check_binds msg expected g s = Alcotest.(check (list string)) msg expected (pb g s)

let t_cap_text () =
  let g = alt_g [ cap "T" [ PTerm "a"; PTerm "b" ] ] in
  check_binds "the exact text, inner seps kept" [ "T=\"a    b\"" ] g "pick a    b";
  check_binds "no leading separator" [ "T=\"a b\"" ] g "pick     a b";
  let g_nl = alt_g [ cap "T" [ PTerm "a"; PTerm nlw; PTerm "b" ] ] in
  check_binds "a newline token contributes a newline" [ "T=\"a\\nb\"" ] g_nl "pick a\nb";
  let g_num = alt_g [ cap "T" [ nw [ "x" ]; nw [ "x" ] ] ] in
  check_binds "number tokens keep their raw text" [ "T=\"12 007\"" ] g_num "pick 12 007"

let t_cap_empty_and_untaken () =
  let g = alt_g [ cap "T" [ POpt [ PTerm "a" ] ]; PTerm "end" ] in
  check_binds "a cap matching no token binds the empty string" [ "T=\"\"" ] g "pick end";
  check_binds "and its text when it matches" [ "T=\"a\"" ] g "pick a end";
  let g_opt = alt_g [ POpt [ cap "T" [ PTerm "a" ] ]; PTerm "end" ] in
  check_binds "a cap in an _opt not taken binds Nil" [ "T=nil" ] g_opt "pick end";
  check_binds "and the text when taken" [ "T=\"a\"" ] g_opt "pick a end";
  let g_alt = alt_g [ PAlt [ [ cap "T" [ PTerm "a" ] ]; [ PTerm "b" ] ] ] in
  check_binds "a cap in an _alt branch not taken binds Nil" [ "T=nil" ] g_alt "pick b";
  check_binds "and in the taken branch its text" [ "T=\"a\"" ] g_alt "pick a"

let t_cap_around_slot_and_order () =
  let g = alt_g [ cap "T" [ PTerm "("; sl TNil "X"; PTerm ")" ] ] in
  check_binds "the cap comes before the slots inside it" [ "T=\"( 1 + 2 )\""; "X:(+ 1 2)" ] g
    "pick ( 1 + 2 )";
  let g2 = alt_g [ sl TNil "L"; cap "T" [ PTerm ";" ]; sl TNil "R" ] in
  check_binds "bindings follow the pattern order" [ "L:1"; "T=\";\""; "R:2" ] g2 "pick 1 ; 2"

let t_cap_around_heads () =
  let nud = mk ~prec:0 ~right:true ~role:Nud ~head:"kw" ~pattern:[ cap "H" [ PTerm "kw" ]; sl TNil "A" ] in
  check_binds "a nud head may lie inside a _cap" [ "H=\"kw\""; "A:5" ] (Grammar.install g_test nud) "kw 5";
  let led = mk ~prec:50 ~right:false ~role:Led ~head:"#" ~pattern:[ sl TNil "L"; cap "O" [ PTerm "#" ]; sl TNil "R" ] in
  check_binds "a led head may lie inside a _cap" [ "L:1"; "O=\"#\""; "R:2" ] (Grammar.install g_test led) "1 # 2"

let t_cap_group_conflict_transparent () =
  let rule pattern = mk ~prec:0 ~right:true ~role:Nud ~head:"pick" ~pattern:(PTerm "pick" :: pattern) in
  let g = List.fold_left Grammar.install g_test [ rule [ cap "T" [ PTerm "a" ] ]; rule [ PTerm "b" ] ] in
  check_binds "a group diverges through a _cap's lead" [ "T=\"a\"" ] g "pick a"

(* --- `_bindin`, `_collect` bodies, parse_seq / parse_text (T-045) --------------------- *)

(* G: a nud `k X`, plus a lexical rule that splits `+` off a word; no `+` led rule *)
let g_in =
  Grammar.add_lex
    (Grammar.install Grammar.empty (mk ~prec:50 ~right:false ~role:Nud ~head:"k" ~pattern:[ PTerm "k"; sl TNil "X" ]))
    (lrule ~kind:Split [ lchars "+" ])

let in_slot ?(collect = false) g =
  PSlot { sort = (if collect then Raw else Sort TMacro); dst = "B"; collect; mode = Body (Some g) }

(* the host (g_test, with its `+`) plus `in … fin` and `do … fin` over G / the host *)
let g_bi ?(collect = false) () =
  Grammar.install
    (Grammar.install g_test
       (mk ~prec:90 ~right:false ~role:Nud ~head:"in" ~pattern:[ PTerm "in"; in_slot ~collect g_in; PTerm "fin" ]))
    (mk ~prec:90 ~right:false ~role:Nud ~head:"do"
       ~pattern:[ PTerm "do"; PSlot { sort = Raw; dst = "B"; collect = true; mode = Body None }; PTerm "fin" ])

let run_bi ?(collect = false) src =
  let toks = Lex.tokenize src in
  let st = { Parse.toks; pos = 0; g = g_bi ~collect (); pending = []; body_floor = 0 } in
  let n = Parse.parse st Grammar.loosest in
  (n, st.Parse.pos)

let t_bindin_extent_by_balance () =
  let _, pos = run_bi "in a in b fin c fin d" in
  Alcotest.(check int) "the second fin closes it; the host never parses the contents" 7 pos;
  let _, pos = run_bi "in a b fin c" in
  Alcotest.(check int) "a plain slot" 4 pos

let t_bindin_rechunk () =
  match run_bi "in a+b fin" with
  | NRule (_, [ BVal (_, NBuild (body, _, _)) ]), _ ->
      Alcotest.(check (list string)) "the slice is tokenized again under G's lexical rules"
        [ "a"; "+"; "b" ] (List.map tok_str (Array.to_list body))
  | _ -> Alcotest.fail "expected a rule with one macro binding"

let t_bindin_tokens_keep_lines () =
  match run_bi "in\n a+b\n fin" with
  | NRule (_, [ BVal (_, NBuild (body, _, _)) ]), _ ->
      let words = List.filter (fun t -> match t.k with TWord ("a" | "+" | "b") -> true | _ -> false) (Array.to_list body) in
      Alcotest.(check (list int)) "re-chunked tokens carry their real line" [ 2; 2; 2 ]
        (List.map (fun t -> t.line) words)
  | _ -> Alcotest.fail "expected a rule with one macro binding"

let t_bindin_grammar_inside () =
  match run_bi "in k 1 fin" with
  | NRule (_, [ BVal (_, NBuild (_, cap, _)) ]), _ ->
      Alcotest.(check int) "no host led rule" 0 (List.length (Grammar.find_led cap "+"));
      Alcotest.(check int) "no host nud rule" 0 (List.length (Grammar.find_nud cap "-"));
      Alcotest.(check int) "G's rule" 1 (List.length (Grammar.find_nud cap "k"));
      Alcotest.(check int) "the rule that holds the slot, so it nests" 1 (List.length (Grammar.find_nud cap "in"));
      Alcotest.(check int) "G's lexical rules" 1 (List.length cap.lex)
  | _ -> Alcotest.fail "expected a rule with one macro binding"

let t_bindin_collect_sequence () =
  match run_bi ~collect:true "in k 1 k 2 fin" with
  | NRule (_, [ BCollect (_, ns) ]), pos ->
      Alcotest.(check (list string)) "maximal expressions in sequence" [ "(k 1)"; "(k 2)" ] (List.map node_str ns);
      Alcotest.(check int) "the extent" 6 pos
  | _ -> Alcotest.fail "expected a rule with one collect binding"

let t_bindin_collect_no_host_rule () =
  match run_bi ~collect:true "in k 1 + 2 fin" with
  | NRule (_, [ BCollect (_, ns) ]), _ ->
      Alcotest.(check (list string)) "the host + does not fold" [ "(k 1)"; "+"; "2" ] (List.map node_str ns)
  | _ -> Alcotest.fail "expected a rule with one collect binding"

let t_bindin_collect_nests () =
  match run_bi ~collect:true "in k 1 in k 2 fin fin" with
  | NRule (_, [ BCollect (_, ns) ]), pos ->
      Alcotest.(check int) "two elements: k 1 and the inner in" 2 (List.length ns);
      Alcotest.(check int) "extent by balance" 8 pos
  | _ -> Alcotest.fail "expected a rule with one collect binding"

let t_bindbody_collect () =
  let toks = Lex.tokenize "do 1 + 2 3 fin" in
  let st = { Parse.toks; pos = 0; g = g_bi (); pending = []; body_floor = 0 } in
  match Parse.parse st Grammar.loosest with
  | NRule (_, [ BCollect (_, ns) ]) ->
      Alcotest.(check (list string)) "the host grammar folds" [ "(+ 1 2)"; "3" ] (List.map node_str ns)
  | _ -> Alcotest.fail "expected a rule with one collect binding"

let t_parse_seq () =
  let seq s = List.map node_str (Parse.parse_seq g_test (Lex.tokenize s)) in
  Alcotest.(check (list string)) "maximal expressions, newlines skipped" [ "(+ 1 2)"; "(* 3 4)" ] (seq "1 + 2\n\n3 * 4");
  Alcotest.(check (list string)) "juxtaposed" [ "1"; "2"; "3" ] (seq "1 2 3");
  Alcotest.(check (list string)) "empty" [] (seq "");
  Alcotest.(check (list string)) "only newlines" [] (seq "\n\n");
  expect_parse (fun () -> Parse.parse_seq g_test (Lex.tokenize "( 1"))

let t_parse_text () =
  let g = Grammar.add_lex g_test (lrule ~kind:Split [ lchars "+" ]) in
  Alcotest.(check (list string)) "chunked under the grammar's lexical rules" [ "(+ 1 2)" ]
    (List.map node_str (Parse.parse_text g "1+2"));
  Alcotest.(check (list string)) "without a lexical rule the default chunker" [ "1+2" ]
    (List.map node_str (Parse.parse_text g_test "1+2"));
  expect_parse (fun () -> Parse.parse_text g_test "( 1")

(* --- dispatch groups (ADR 0176): one node holding every surviving candidate -------------------- *)

let plus sa sb = mk ~prec:60 ~right:false ~role:Led ~head:"+" ~pattern:[ sl sa "A"; PTerm "+"; sl sb "B" ]

let g_of rules = List.fold_left Grammar.install Grammar.empty rules

let slot_sorts bs = List.map (function BVal (s, _) | BNil s | BCollect (s, _) -> s.sort) bs

let operand = function BVal (_, n) -> n | BNil _ | BCollect _ -> Alcotest.fail "expected a value binding"

let px g s = Parse.parse_expr g (Lex.tokenize s)

(* `a + b` over two number literals; the kernel lexer reads only ints, so a float literal is a
   token set by hand *)
let pxn g (a : num) (b : num) =
  let toks = Lex.tokenize "1 + 2" in
  toks.(0) <- { (toks.(0)) with k = TNum a };
  toks.(2) <- { (toks.(2)) with k = TNum b };
  Parse.parse_expr g toks

(* the rules a node chose, youngest first: one for an [NRule], every candidate for a dispatch *)
let chosen = function
  | NRule (r, _) -> [ r.rv ]
  | NDispatch cs -> List.map (fun ((r : rule), _) -> r.rv) cs
  | n -> Alcotest.failf "expected a rule node, got %s" (node_str n)

let t_dispatch_group_parses_to_one_node () =
  let any = plus TNil TNil and i = plus TInt TInt and f = plus TFloat TFloat in
  let g = g_of [ any; i; f ] in
  match px g "a + b" with
  | NDispatch [ (rf, bf); (ri, bi); (ra, ba) ] ->
      Alcotest.(check (list int)) "every candidate, youngest first" [ f.rv; i.rv; any.rv ] [ rf.rv; ri.rv; ra.rv ];
      Alcotest.(check bool) "each re-slotted to its own sorts" true
        (slot_sorts bf = [ Sort TFloat; Sort TFloat ]
         && slot_sorts bi = [ Sort TInt; Sort TInt ]
         && slot_sorts ba = [ Sort TNil; Sort TNil ]);
      Alcotest.(check bool) "the operand nodes are the same physical nodes" true
        (operand (List.nth bf 0) == operand (List.nth bi 0)
         && operand (List.nth bi 0) == operand (List.nth ba 0)
         && operand (List.nth bf 1) == operand (List.nth bi 1)
         && operand (List.nth bi 1) == operand (List.nth ba 1));
      Alcotest.(check string) "the operands are the parsed ones" "a b"
        (node_str (operand (List.nth bf 0)) ^ " " ^ node_str (operand (List.nth bf 1)))
  | n -> Alcotest.failf "expected a three-way NDispatch, got %s" (node_str n)

let t_dispatch_nests_left () =
  let any = plus TNil TNil and i = plus TInt TInt in
  match px (g_of [ any; i ]) "a + b + c" with
  | NDispatch [ (_, [ BVal (_, NDispatch [ _; _ ]); BVal (_, NKey "c") ]); _ ] -> ()
  | n -> Alcotest.failf "expected (a + b) + c as nested dispatches, got %s" (node_str n)

let t_dispatch_nud_group () =
  let f sort = mk ~prec:50 ~right:false ~role:Nud ~head:"f" ~pattern:[ PTerm "f"; sl sort "X" ] in
  let any = f TNil and i = f TInt in
  match px (g_of [ any; i ]) "f k" with
  | NDispatch [ (r1, [ BVal (s1, n1) ]); (r2, [ BVal (s2, n2) ]) ] ->
      Alcotest.(check (list int)) "youngest first" [ i.rv; any.rv ] [ r1.rv; r2.rv ];
      Alcotest.(check bool) "own sorts, one operand" true (s1.sort = Sort TInt && s2.sort = Sort TNil && n1 == n2)
  | n -> Alcotest.failf "expected a nud dispatch, got %s" (node_str n)

let t_group_of_one_is_a_rule_node () =
  let any = plus TNil TNil in
  Alcotest.(check (list int)) "one rule: an NRule, as before" [ any.rv ] (chosen (px (g_of [ any ]) "a + b"));
  let i = plus TInt TInt in
  Alcotest.(check (list int)) "a covered rule leaves a group of one" [ any.rv ] (chosen (px (g_of [ i; any ]) "a + b"))

(* A literal that one candidate's sort rejects drops that candidate at parse time. *)
let t_static_guard_drops_candidates () =
  let any = plus TNil TNil and i = plus TInt TInt and f = plus TFloat TFloat in
  let g = g_of [ any; i; f ] in
  let g_word = List.fold_left Grammar.install (prelude_grammar ()) [ any; i; f ] in
  Alcotest.(check (list int)) "an int literal drops the float candidate" [ i.rv; any.rv ] (chosen (px g "1 + 2"));
  Alcotest.(check (list int)) "a float literal drops the int candidate" [ f.rv; any.rv ] (chosen (pxn g (Flt 1.5) (Flt 2.5)));
  Alcotest.(check (list int)) "a mix drops both overloads: the fallback is a group of one" [ any.rv ]
    (chosen (pxn g (Int 1) (Flt 2.5)));
  Alcotest.(check (list int)) "a key is a runtime question: all three stay" [ f.rv; i.rv; any.rv ]
    (chosen (px g "a + b"));
  Alcotest.(check (list int)) "a key beside a literal: the literal still drops the float candidate"
    [ i.rv; any.rv ] (chosen (px g "a + 2"));
  (* `_word x` is a rule application now (ADR 0173), so the parser cannot see a string in it *)
  Alcotest.(check (list int)) "a `_word` operand is a runtime question: all three stay" [ f.rv; i.rv; any.rv ]
    (chosen (px g_word "_word x + _word y"));
  let g2 = g_of [ i; f ] in
  Alcotest.(check (list int)) "with no fallback one candidate is left: an NRule" [ i.rv ] (chosen (px g2 "1 + 2"))

let t_static_guard_rejects_all () =
  let g = g_of [ plus TInt TInt; plus TFloat TFloat ] in
  (match pxn g (Int 1) (Flt 2.5) with
   | exception ParseError (m, _) -> Alcotest.(check bool) "the guard's message" true (contains_sub m "type guard")
   | n -> Alcotest.failf "expected a ParseError, got %s" (node_str n));
  Alcotest.(check int) "a `_word` operand is judged at runtime, not here" 2
    (List.length (chosen (px (List.fold_left Grammar.install (prelude_grammar ()) [ plus TInt TInt; plus TFloat TFloat ]) "_word x + _word y")))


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
  ; Alcotest.test_case "anchor: an absent optional anchor reopens the slot" `Quick t_anchor_absent_reopens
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
  ; Alcotest.test_case "a capture may span lines" `Quick t_cap_spans_lines
  ; Alcotest.test_case "operand precedence (ADR 0075)" `Quick t_operand_prec
  ; Alcotest.test_case "inline macro nud (NBuild)" `Quick t_inline_nud
  ; Alcotest.test_case "inline macro guard" `Quick t_inline_guard
  ; Alcotest.test_case "core op node shapes" `Quick t_core_op_shapes
  ; Alcotest.test_case "_rule/_macro node shapes" `Quick t_rule_shape
  ; Alcotest.test_case "bootstrap assignment is gone (ADR 0076)" `Quick
      t_bootstrap_assignment_is_gone
  ; Alcotest.test_case "prelude ops: an operand is one atom" `Quick t_prelude_op_operands
  ; Alcotest.test_case "prelude rule: rebound, then _deactivate" `Quick t_prelude_rule_rebound
  ; Alcotest.test_case "prelude rule: removed from the grammar" `Quick t_prelude_rule_removed
  ; Alcotest.test_case "_bindbody: nested opener balances" `Quick t_body_nested_opener
  ; Alcotest.test_case "_bindbody: unterminated block names its stop" `Quick t_body_unterminated
  ; Alcotest.test_case "_bindbody: a newline stop ends at TNL" `Quick t_body_newline_stop
  ; Alcotest.test_case "_bindbody: syntax the grammar lacks is read unparsed" `Quick
      t_body_unknown_syntax_is_not_read
  ; Alcotest.test_case "_bindbody: a whole _macro passes through" `Quick
      t_body_whole_macro_passes_through
  ; Alcotest.test_case "_notword: in sequence" `Quick t_notword_in_sequence
  ; Alcotest.test_case "_notword: an _opt gate" `Quick t_notword_opt_gate
  ; Alcotest.test_case "_notword: a _rep gate" `Quick t_notword_rep_gate
  ; Alcotest.test_case "_rep: an Except FOLLOW lets the lead iterate" `Quick t_rep_before_notword_prefers_taking
  ; Alcotest.test_case "_notword: an _alt branch" `Quick t_notword_alt_branch
  ; Alcotest.test_case "_notword: in a diverging group" `Quick t_notword_in_a_group
  ; Alcotest.test_case "_notword: behind a slot" `Quick t_notword_anchors_a_slot
  ; Alcotest.test_case "_cap: the exact span text" `Quick t_cap_text
  ; Alcotest.test_case "_cap: empty and untaken" `Quick t_cap_empty_and_untaken
  ; Alcotest.test_case "_cap: around a slot, binding order" `Quick t_cap_around_slot_and_order
  ; Alcotest.test_case "_cap: around a rule head" `Quick t_cap_around_heads
  ; Alcotest.test_case "_cap: transparent to group divergence" `Quick t_cap_group_conflict_transparent
  ; Alcotest.test_case "_bindin: extent by token balance" `Quick t_bindin_extent_by_balance
  ; Alcotest.test_case "_bindin: re-chunk under G's lexical rules" `Quick t_bindin_rechunk
  ; Alcotest.test_case "_bindin: re-chunked tokens keep their lines" `Quick t_bindin_tokens_keep_lines
  ; Alcotest.test_case "_bindin: G plus the own rule, no host rule" `Quick t_bindin_grammar_inside
  ; Alcotest.test_case "_collect _bindin: expressions in sequence" `Quick t_bindin_collect_sequence
  ; Alcotest.test_case "_collect _bindin: a host led does not fold" `Quick t_bindin_collect_no_host_rule
  ; Alcotest.test_case "_collect _bindin: nests through the own rule" `Quick t_bindin_collect_nests
  ; Alcotest.test_case "_collect _bindbody: the host grammar" `Quick t_bindbody_collect
  ; Alcotest.test_case "parse_seq: maximal expressions" `Quick t_parse_seq
  ; Alcotest.test_case "parse_text: chunk, then parse_seq" `Quick t_parse_text
  ; Alcotest.test_case "ParseError at a token: its position, bare message" `Quick
      t_parse_error_position_trailing_token
  ; Alcotest.test_case "ParseError at a stray _end: its line" `Quick t_parse_error_position_stray_end
  ; Alcotest.test_case "ParseError with no token: no position" `Quick t_parse_error_position_absent
  ; Alcotest.test_case "dispatch: a group parses to one node, re-slotted" `Quick t_dispatch_group_parses_to_one_node
  ; Alcotest.test_case "dispatch: a left fold nests dispatches" `Quick t_dispatch_nests_left
  ; Alcotest.test_case "dispatch: a nud group" `Quick t_dispatch_nud_group
  ; Alcotest.test_case "dispatch: a group of one is an NRule" `Quick t_group_of_one_is_a_rule_node
  ; Alcotest.test_case "static guard: drops the candidates a literal rejects" `Quick t_static_guard_drops_candidates
  ; Alcotest.test_case "static guard: a ParseError when every candidate rejects" `Quick t_static_guard_rejects_all
  ]
