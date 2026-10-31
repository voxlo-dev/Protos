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

(* --- flat: the first closer ends the quote, whatever the delimiters --------- *)

let run_with rules extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (String.concat "
" (rules @ [ extra; "" ])))

let brace_rule =
  [ "_store B_M _macro B _end"; "_rule 95 _quote _word { _bind B _word } _end B_M" ]

let text_of key =
  match memv key with
  | VSeq (TChar, s) -> string_of_seq s
  | v -> Alcotest.failf "%s is not a string (%s)" key (val_str v)

let t_quote_first_close () =
  run_with brace_rule "_store B { a { b }";
  Alcotest.(check string) "an inner opener is plain text" "a { b" (text_of "B")

let t_quote_spans_lines () =
  run_with brace_rule "_store B { a {
  b }";
  Alcotest.(check string) "newlines stay verbatim" "a {
  b" (text_of "B")

(* the closer after the first one is no longer part of the quote *)
let t_quote_second_close_is_left () =
  expect_parse (fun () -> run_with brace_rule "_store B { a { b } c }")

let t_quote_line_end () =
  run_with
    [ "_store C_M _macro C _end"; "_rule 95 _quote _word // _bind C EOL _end C_M" ]
    "_store C // a // b
_store D 1";
  Alcotest.(check string) "inner opener is plain text" "a // b" (text_of "C");
  Alcotest.(check string) "next line still runs" "int:1" (val_str (memv "D"))

(* --- _quote: the trim, aware of claimed positions (T-056) ------------------------------------ *)

(* The claiming rules (oldest first, as declared) are installed before the program is read, so the program
   chunks under them. *)

let quoted_under groups src =
  Eval.reset ();
  Eval.preload_defaults ();
  List.iter
    (fun (chars, single) ->
      let lpat = if single then [ lchars chars ] else lrun chars in
      Grammar.current := Grammar.add_lex !Grammar.current (lrule ~claims:true lpat))
    groups;
  Eval.run_toplevel (Eval.tokenize_live (quote_prelude ^ "_store STR " ^ src));
  text_of "STR"

let t_trim_single_delimiter () =
  let g = [ ("\"", true) ] in
  Alcotest.(check string) "inner text verbatim" "Hallo Welt" (quoted_under g "\"Hallo Welt\"");
  Alcotest.(check string) "a lone space stays: it joins nothing" " " (quoted_under g "\" \"");
  Alcotest.(check string) "edge spaces stay" " x " (quoted_under g "\" x \"")

let t_trim_joining_edges () =
  let g = [ ("(", true) ] in
  Alcotest.(check string) "words on both sides ⇒ the spaces go" "x" (quoted_under g "\" x \"");
  Alcotest.(check string) "whitespace only ⇒ the one space serves both ends" ""
    (quoted_under g "\" \"");
  Alcotest.(check string) "a single at the content edge keeps the space" " (x) "
    (quoted_under [ ("()", true) ] "\" (x) \"")

let t_trim_join_groups () =
  Alcotest.(check string) "same join group on both sides ⇒ trimmed" "+x+"
    (quoted_under [ ("\"+", false) ] "\" +x+ \"");
  Alcotest.(check string) "different join groups ⇒ kept" " +x+ "
    (quoted_under [ ("\"", false); ("+", false) ] "\" +x+ \"")

(* --- _cap/_notword against _quote (ADR 0138, T-063) ------------------------------------------ *)

(* `< _cap X _rep _notword > _end _end >` reads the token span a `_quote` of `{` `}` reads, but X
   carries no edge whitespace, where `_quote` keeps a delimiter-adjacent space except where it
   trims one. *)

let cap_rule =
  [ "_store X_M _macro X _end"
  ; "_rule 95 _pattern _word < _cap X _rep _notword _word > _end _word > _end X_M" ]

let quote_rule =
  [ "_store Q_M _macro Q _end"; "_rule 95 _quote _word { _bind Q _word } _end Q_M" ]

let t_cap_matches_quote_text () =
  run_with (cap_rule @ quote_rule) "_store A < a  b >\n_store B { a  b }";
  Alcotest.(check string) "the same inner text" (text_of "B") (text_of "A");
  Alcotest.(check string) "inner separators are kept" "a  b" (text_of "A")

let t_cap_carries_no_edge_whitespace () =
  run_with (cap_rule @ quote_rule) "_store A <  a  >\n_store B {  a  }";
  Alcotest.(check string) "the cap has no edge whitespace" "a" (text_of "A");
  Alcotest.(check string) "_quote keeps a delimiter-adjacent space" " a " (text_of "B")

let t_cap_spans_lines_like_quote () =
  run_with (cap_rule @ quote_rule) "_store A < a\n b >\n_store B { a\n b }";
  Alcotest.(check string) "a newline token contributes its newline" "a\n b" (text_of "A");
  Alcotest.(check string) "_quote reads the same span" (text_of "B") (text_of "A")

let t_cap_line_comment () =
  run_with
    [ "_store C_M _macro C _end"
    ; "_rule 95 _unit _pattern _word // _cap C _rep _notword EOL _end _end C_M" ]
    "_store D // a // b\n_store E 1";
  Alcotest.(check string) "the cap reads to the line end, with no trailing EOL" "a // b" (text_of "D");
  Alcotest.(check string) "the newline stays the unit boundary" "int:1" (val_str (memv "E"))

let suite =
  [ Alcotest.test_case "content rule: at most one edge space" `Quick t_quote_whitespace
  ; Alcotest.test_case "raw text beats the parsed number" `Quick t_quote_raw_number
  ; Alcotest.test_case "non-ASCII survives" `Quick t_quote_non_ascii
  ; Alcotest.test_case "_quote inside _rep is a BuildError" `Quick t_quote_not_inside_rep
  ; Alcotest.test_case "missing closing delimiter is a ParseError" `Quick t_quote_unterminated
  ; Alcotest.test_case "bare _quote rule (P4) matches end to end" `Quick t_bare_quote_rule_matches
  ; Alcotest.test_case "the first closer ends the quote" `Quick t_quote_first_close
  ; Alcotest.test_case "a quote spans lines" `Quick t_quote_spans_lines
  ; Alcotest.test_case "a second closer is left over" `Quick t_quote_second_close_is_left
  ; Alcotest.test_case "line-end closer ends at the line" `Quick t_quote_line_end
  ; Alcotest.test_case "trim: a single delimiter keeps its spaces" `Quick t_trim_single_delimiter
  ; Alcotest.test_case "trim: joining edges lose one space" `Quick t_trim_joining_edges
  ; Alcotest.test_case "trim: join groups" `Quick t_trim_join_groups
  ; Alcotest.test_case "_cap/_notword read the span _quote reads" `Quick t_cap_matches_quote_text
  ; Alcotest.test_case "_cap carries no edge whitespace, _quote keeps it" `Quick
      t_cap_carries_no_edge_whitespace
  ; Alcotest.test_case "_cap spans lines like _quote" `Quick t_cap_spans_lines_like_quote
  ; Alcotest.test_case "_cap line comment ends at the newline" `Quick t_cap_line_comment
  ]
