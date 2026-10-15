(* Suite "quote". *)

open Protos
open Types
open Helpers

(* --- _quote: string literals out of the grammar (ADR 0044) ------------------ *)

let quote_prelude =
  String.concat "\n"
    [ "_store STR_M _macro STR _end"
    ; "_rule 95 _pattern _quote _word \" _bind STR _word \" _end _end STR_M"
    ; ""
    ]

let run_quote extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (quote_prelude ^ extra))

(* the literal's text, straight out of the dump — [Types.string_of_seq] is the encode direction *)

let quoted src =
  run_quote ("_store STR " ^ src);
  match memv "STR" with
  | VSeq (TChar, s) -> string_of_seq s
  | v -> Alcotest.failf "STR is not a string (%s)" (val_str v)

(* The content rule: Σ (sep ^ raw) over the inner tokens + the closing delimiter's sep, then AT
   MOST one whitespace character off each end. "At most" is what makes `" "` the empty string. *)

let t_quote_whitespace () =
  Alcotest.(check string) "inner double space survives" "a  b" (quoted "\" a  b \"");
  Alcotest.(check string) "one edge space survives on each side" " a " (quoted "\"  a  \"");
  Alcotest.(check string) "a lone space serves both ends ⇒ empty" "" (quoted "\" \"")

(* The point of [raw] (ADR 0043): `1.50` and `1.5` are the same Flt but different source text. *)

let t_quote_raw_number () =
  Alcotest.(check string) "a float-looking token keeps its source text" "1.50" (quoted "\" 1.50 \"")

let t_quote_non_ascii () =
  Alcotest.(check string) "UTF-8 survives the codepoint round trip" "\xce\xbb" (quoted "\" \xce\xbb \"");
  run_quote "_store STR \" \xce\xbb \"";
  match memv "STR" with
  | VSeq (TChar, s) ->
      Alcotest.(check int) "decoded per codepoint, not per byte" 1 s.len;
      Alcotest.(check string) "U+03BB" "chr:955" (val_str (IntMap.find 0 s.elems))
  | v -> Alcotest.failf "STR is not a string (%s)" (val_str v)

(* v1: no nesting — walk_rep expects a flat body, walk_opt a PTerm-led sub-pattern. *)

let t_quote_not_inside_rep () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  expect_build (fun () ->
      eb "_rule 90 _pattern _word [ _rep _quote _word \" _bind STR _word \" _end _end _word ] _end NOOP_M")

let t_quote_unterminated () =
  expect_parse (fun () -> run_quote "\" a b")

(* P4's bare-`_quote` sugar end to end: a rule installed with no `_pattern … _end` wrapper
   actually matches and binds, not merely installs. *)

let t_bare_quote_rule_matches () =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store STR_M _macro STR _end"
    ; "_rule 95 _quote _word \" _bind STR _word \" _end   STR_M"
    ; "_store STR \" hi \""
    ; "" ]));
  match memv "STR" with
  | VSeq (TChar, s) -> Alcotest.(check string) "bare _quote rule captured the text" "hi" (string_of_seq s)
  | v -> Alcotest.failf "STR is not a string (%s)" (val_str v)

let suite =
  [ Alcotest.test_case "content rule: at most one edge space" `Quick t_quote_whitespace
  ; Alcotest.test_case "raw text beats the parsed number" `Quick t_quote_raw_number
  ; Alcotest.test_case "non-ASCII survives" `Quick t_quote_non_ascii
  ; Alcotest.test_case "_quote inside _rep is a BuildError" `Quick t_quote_not_inside_rep
  ; Alcotest.test_case "missing closing delimiter is a ParseError" `Quick t_quote_unterminated
  ; Alcotest.test_case "bare _quote rule (P4) matches end to end" `Quick t_bare_quote_rule_matches
  ]
