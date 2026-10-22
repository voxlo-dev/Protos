(* Suite "lex". *)

open Protos
open Types
open Helpers

let toks_str (a : tok array) = Array.to_list a |> List.map tok_str

let units_of s = units_with Grammar.empty s

(* --- lex: tokenizer -------------------------------------------------------- *)

(* kind-exact token strings: a number shows with its type, a word as itself *)
let ks (a : tok array) =
  Array.to_list a
  |> List.map (fun t ->
         match t.k with
         | TNum (Int i) -> Printf.sprintf "i:%d" i
         | TNum (Flt f) -> Printf.sprintf "f:%g" f
         | TNum (Chr c) -> Printf.sprintf "c:%d" c
         | TWord w -> w
         | TNL -> "\n")

(* ADR 0123: the kernel reads `digit+` and nothing else; every other literal is a word for a
   `_lead` rule to fold. *)
let t_numbers () =
  Alcotest.(check (list string)) "only digit+ is a number"
    [ "i:42"; "i:7"; "3.14"; "0xFF"; "foo" ]
    (ks (Lex.tokenize "42 007 3.14 0xFF foo"))

let t_newline_tokens () =
  Alcotest.(check (list string)) "newline pseudo-token"
    [ "a"; "\\n"; "b" ]
    (toks_str (Lex.tokenize "a\nb"))

(* T-008: `//` left the tokenizer. Comment text is now ordinary tokens, and `//` is an ordinary
   word — a terminal a rule may claim, and therefore subject to the one law this layer still has:
   a terminal is a whitespace-delimited chunk, so `//x` is one word and not a comment opener. *)

let t_comment_is_not_lexical () =
  Alcotest.(check (list string)) "the comment text survives tokenization"
    [ "a"; "//"; "a"; "comment"; "here"; "\\n"; "b" ]
    (toks_str (Lex.tokenize "a // a comment here\nb"));
  Alcotest.(check (list string)) "and `//` must be its own chunk to be a terminal"
    [ "//x" ] (toks_str (Lex.tokenize "//x"))

(* A digit-initial chunk that is not `digit+` is a word, never an error: konzept §1.3's claim that
   chunking is the only hard layer. *)

let t_number_form () =
  Alcotest.(check (list string)) "every other digit-initial chunk is a word"
    [ "i:42"; "1.5"; "9e10"; "0xFF"; "3.4.5"; "0044)"; "1O"; "1,5"; "1e" ]
    (ks (Lex.tokenize "42 1.5 9e10 0xFF 3.4.5 0044) 1O 1,5 1e"))

(* --- lex: source spans (ADR 0043) ------------------------------------------ *)

(* one "sep|raw" string per token, so a whole stream's spans read in a single assertion *)

let spans s = Array.to_list (Lex.tokenize s) |> List.map (fun t -> t.sep ^ "|" ^ t.raw)

let reconstruct s = Array.to_list (Lex.tokenize s) |> List.map (fun t -> t.sep ^ t.raw)
                    |> String.concat ""

let t_span_simple () =
  Alcotest.(check (list string)) "sep = the whitespace run before the token, raw = its text"
    [ "|a"; "   |b"; " |\n"; "|c" ] (spans "a   b \nc");
  Alcotest.(check string) "Σ (sep ^ raw) is the source again" "a   b \nc" (reconstruct "a   b \nc")

let t_span_number_raw () =
  Alcotest.(check (list string)) "raw keeps the literal's text"
    [ "007"; "7" ] (Array.to_list (Lex.tokenize "007 7") |> List.map (fun t -> t.raw));
  Alcotest.(check (list string)) "…while both classify to the same Int"
    [ "7"; "7" ] (toks_str (Lex.tokenize "007 7"))

(* The [sep] invariant [Parse.quote_literal] rests on: a token's separator is whitespace and
   nothing else. It used to need defending against the `//` branch; since T-008 nothing is
   skipped at all, so it holds by construction — and the comment words carry their own spans. *)

let t_span_is_whitespace_only () =
  Alcotest.(check (list string)) "every sep is whitespace, comment text included"
    [ "|a"; " |//"; " |c"; "|\n"; "  |b" ] (spans "a // c\n  b")

let t_span_leading_ws () =
  let t = (Lex.tokenize "\t  a").(0) in
  Alcotest.(check string) "the first token carries the source's leading whitespace" "\t  " t.sep

(* ADR 0054: a token knows the name of the stream it was lexed from. *)

let t_tokenize_src () =
  let t = (Lex.tokenize ~src:"x.prs" "a").(0) in
  Alcotest.(check string) "tokenize ~src stamps every token" "x.prs" t.src;
  let t' = (Lex.tokenize "a").(0) in
  Alcotest.(check string) "no ~src ⇒ synthetic/no source" "" t'.src

let t_tw_src () =
  Alcotest.(check string) "a synthesised token carries no source" "" (tw "_end").src

(* --- lex: segmentation ----------------------------------------------------- *)

let t_core_arity () =
  Alcotest.(check int) "one unit" 1 (List.length (units_of "_store VAR NIL_KEY"))

let t_get_is_one_arg () =
  Alcotest.(check int) "_get X counts as one arg, so still one unit" 1
    (List.length (units_of "_store _get VAR VAL"))

(* A `_macro` block operand keeps the whole unit together across lines: [capture_build] balances
   `_end` over the raw slice, newlines and all — the one construct whose extent is still found
   lexically, which is exactly what lets its grammar grow (ADR 0080). *)

let t_macro_block_arg () =
  Alcotest.(check int) "spans the whole multi-line _macro block" 1
    (List.length (units_of "_store ASSIGN_M _macro
_store _get VAR VAL
VAL
_end"))

(* The EOL default's closing half (ADR 0079): a parse that is COMPLETE at end of line ends
   there. Two core ops on two lines are two units — no lexical cut involved. *)

let t_complete_parse_ends_at_eol () =
  Alcotest.(check int) "two lines, two units" 2
    (List.length (units_of "_add ACC OP\n_sub ACC OP"));
  Alcotest.(check int) "blank lines are separators, not empty units" 2
    (List.length (units_of "\n\n_add ACC OP\n\n\n_sub ACC OP\n\n"))

(* And the opening half: a parse that is still OPEN runs on. A core op short of an operand takes
   it from the next line, exactly as it would from the next token. *)

let t_open_parse_crosses_eol () =
  Alcotest.(check int) "an unfinished operand list continues on the next line" 1
    (List.length (units_of "_store VAR\nVAL"));
  Alcotest.(check int) "and across several" 1 (List.length (units_of "_setnth\nS\nI\nV"))

let t_multiline_macro_keeps_tnl () =
  Alcotest.(check int) "one unit spanning lines" 1
    (List.length (units_of "_store M _macro\n_add ACC OP\n_end"))

let t_expr_rule_one_unit () =
  Alcotest.(check int) "_rule line is one unit" 1
    (List.length (units_of "_rule 90 _pattern _word ( _bind ACC _word ) _end IDENT_M"))

(* B4 (ADR 0071): a unit boundary knows nothing about arities. Two core ops on ONE line are one
   attempted unit — and a ParseError, because the second one is a trailing token. Silently
   splitting there is exactly what the unit-level rule refuses to do. *)

let t_two_core_ops_one_line () =
  expect_parse (fun () -> units_of "_add ACC OP _sub ACC OP")

(* _whilenot0/_whileneg are arity-2 like the branches they replaced (decisions 0024-0027); their
   second operand is usually an inline `_macro … _end`, which the parse must carry whole. *)

let t_loop_core_arity () =
  Alcotest.(check int) "spans the whole inline macro block" 1
    (List.length (units_of "_whilenot0 K _macro _sub K 1 _end"))

let t_loop_key_operand () =
  Alcotest.(check int) "key-operand form (no inline block)" 1
    (List.length (units_of "_whileneg K M"))

(* ADR 0055: `_whilenot0` is the first core name carrying a digit. Classification reads the FIRST
   character of a chunk (konzept §1.3) and that is `_`, so the digit never reaches the number
   path — this test is the standing answer to "does that lex?". *)

let t_digit_in_a_core_name () =
  Alcotest.(check (list string)) "a digit inside a core name is part of the word"
    [ "_whilenot0"; "K"; "M" ] (toks_str (Lex.tokenize "_whilenot0 K M"))

(* The old names are gone, not aliased: nothing answers to them any more. *)

let t_old_names_are_not_core_ops () =
  List.iter
    (fun w -> Alcotest.(check bool) (w ^ " is not a core op") true (Parse.core_op w = None))
    [ "_delete"; "_whilenz"; "_whilelz"; "_nt"; "_t" ]

(* One table, two directions: every core keyword names the opcode the dumps print it as. *)

let t_core_ops_round_trip () =
  List.iter
    (fun (w, op, _) -> Alcotest.(check string) (w ^ " round-trips") w (Oracle.opcode_str op))
    Parse.core_ops

(* A stray `_end` is reported at itself. The balance-counting segmenter used to do this; with
   segmentation gone the diagnostic moved to [nud], where the token is still in hand. Without it
   the `_end` would parse as a bare key and the error would surface somewhere later. *)

let t_stray_end_is_located () =
  match units_of "_store M _macro\n  _store A 1\n_end\n_end\n_store B 2\n" with
  | exception ParseError m ->
      Alcotest.(check bool) ("names the stray _end and its line: " ^ m) true
        (contains_sub m "_end" && contains_sub m "line 4")
  | _ -> Alcotest.fail "a stray _end should be a ParseError"

(* An integer above [max_int] is overflow, so a word, not a wrapped int. *)

let t_overflow_is_a_word () =
  let past = string_of_int max_int ^ "0" in
  Alcotest.(check (list string)) "max_int is a number, past it is a word"
    [ "i:" ^ string_of_int max_int; past ]
    (ks (Lex.tokenize (string_of_int max_int ^ " " ^ past)))

(* --- lex: token groups (T-056) ---------------------------------------------- *)

(* A classifier from a youngest-first list of (chars, single): a join group's [gv] is its list
   index + 1, so two join groups never share a class. *)

let scalars s =
  let rec go i acc =
    if i >= String.length s then List.rev acc
    else
      let d = String.get_utf_8_uchar s i in
      go (i + Uchar.utf_decode_length d) (Uchar.to_int (Uchar.utf_decode_uchar d) :: acc)
  in
  go 0 []

let cls groups c =
  let rec go i = function
    | [] -> CWord
    | (chars, single) :: rest ->
        if List.mem c (scalars chars) then (if single then CSingle else CJoin i) else go (i + 1) rest
  in
  go 1 groups

let chunk groups s = ks (Lex.tokenize ~classes:(cls groups) s)

let t_group_join () =
  Alcotest.(check (list string)) "a join group's run is one token, its edges split"
    [ "a"; "<="; "b"; "+++"; "c" ] (chunk [ ("<=+", false) ] "a<=b+++c");
  Alcotest.(check (list string)) "whitespace still splits a run" [ "+"; "+" ]
    (chunk [ ("+", false) ] "+ +")

let t_group_single () =
  Alcotest.(check (list string)) "a single is a token of its own, even repeated"
    [ "f"; "("; "("; "x"; ")"; ")" ] (chunk [ ("()", true) ] "f((x))")

let t_group_two_joins_split () =
  Alcotest.(check (list string)) "adjacent chars of different groups do not join"
    [ "+"; "-" ] (chunk [ ("-", false); ("+", false) ] "+-");
  Alcotest.(check (list string)) "the same two chars in one group do"
    [ "+-" ] (chunk [ ("+-", false) ] "+-")

let t_group_youngest_wins () =
  Alcotest.(check (list string)) "a younger single shadows an older join for its char"
    [ "a"; "+"; "-"; "b" ] (chunk [ ("-", true); ("+-", false) ] "a+-b");
  Alcotest.(check (list string)) "the older group alone joins both"
    [ "a"; "+-"; "b" ] (chunk [ ("+-", false) ] "a+-b")

let t_group_newline_and_lines () =
  Alcotest.(check (list string)) "a newline ends a run"
    [ "+"; "\n"; "+" ] (chunk [ ("+", false) ] "+\n+");
  let ts = Lex.tokenize ~classes:(cls [ ("(", true) ]) "a(b\nc(" in
  Alcotest.(check (list int)) "lines follow the newlines" [ 1; 1; 1; 1; 2; 2 ]
    (Array.to_list ts |> List.map (fun t -> t.line))

(* The literal extent (ADR 0123): a digit-led chunk holds together across `.digit` and `e±digit`
   while it is decimal, so a `_lead` rule sees the whole literal as one word. *)
let t_group_number_munch () =
  let g = [ ("-+", false); (".", false) ] in
  Alcotest.(check (list string)) "literals hold together as words, digit+ stays a number"
    [ "3.14"; "1e-5"; "2.5E+3"; "1_000.5"; "0x_FF"; "i:42" ]
    (chunk g "3.14 1e-5 2.5E+3 1_000.5 0x_FF 42");
  Alcotest.(check (list string)) "a sign after a non-decimal e splits"
    [ "0x1e"; "-"; "i:5" ] (chunk g "0x1e-5");
  Alcotest.(check (list string)) "a second dot ends the literal"
    [ "1.5"; "."; "i:2" ] (chunk g "1.5.2");
  Alcotest.(check (list string)) "3-1 and 1..10 split"
    [ "i:3"; "-"; "i:1" ] (chunk g "3-1");
  Alcotest.(check (list string)) "1..10 splits around the join run"
    [ "i:1"; ".."; "i:10" ] (chunk g "1..10")

let t_group_number_fallback () =
  let g = [ ("-", false) ] in
  Alcotest.(check (list string)) "a number prefix followed by a word char is a word"
    [ "2nd"; "1e"; "1O" ] (chunk g "2nd 1e 1O");
  Alcotest.(check (list string)) "the fallback chunks by class"
    [ "1e"; "-"; "x" ] (chunk g "1e-x")

let t_no_classifier_identity () =
  let allword = fun _ -> CWord in
  List.iter
    (fun s ->
      Alcotest.(check bool) (Printf.sprintf "%S chunks as before" s) true
        (Lex.tokenize s = Lex.tokenize ~classes:allword s))
    [ "a   b \nc"; "42 3.14 0xFF foo 1O 1,5 3.4.5"; "f(x) //x a<=b\n\n  \"t\" \xce\xbb\xce\xbb\tz" ]

let t_group_round_trip () =
  let s = "f(x) +\t-a\n  \xce\xbb<=\xce\xbb 3.14-1\n" in
  let ts = Lex.tokenize ~classes:(cls [ ("()", true); ("<=+-", false); ("\xce\xbb", true) ]) s in
  Alcotest.(check string) "Σ (sep ^ raw) is the source" s
    (Array.to_list ts |> List.map (fun t -> t.sep ^ t.raw) |> String.concat "")

let t_group_utf8 () =
  let ts = Lex.tokenize ~classes:(cls [ ("\xce\xbb", true) ]) "a\xce\xbbb \xce\xbc\xce\xbc" in
  Alcotest.(check (list string)) "classified by scalar value, raw byte-exact"
    [ "a"; "\xce\xbb"; "b"; "\xce\xbc\xce\xbc" ] (Array.to_list ts |> List.map (fun t -> t.raw))

let t_line_start () =
  let ts = Lex.tokenize ~line:5 "a\nb" in
  Alcotest.(check (list int)) "the first line number is ?line" [ 5; 5; 6 ]
    (Array.to_list ts |> List.map (fun t -> t.line))

let suite =
  [ Alcotest.test_case "numbers" `Quick t_numbers
  ; Alcotest.test_case "integer overflow falls back to a word" `Quick t_overflow_is_a_word
  ; Alcotest.test_case "a stray _end is reported at itself" `Quick t_stray_end_is_located
  ; Alcotest.test_case "a core name may contain a digit" `Quick t_digit_in_a_core_name
  ; Alcotest.test_case "the old core names are gone" `Quick t_old_names_are_not_core_ops
  ; Alcotest.test_case "newline token" `Quick t_newline_tokens
  ; Alcotest.test_case "a comment is not lexical any more" `Quick t_comment_is_not_lexical
  ; Alcotest.test_case "the number form decides, and cannot fail" `Quick t_number_form
  ; Alcotest.test_case "groups: a join run is one token" `Quick t_group_join
  ; Alcotest.test_case "groups: a single is its own token" `Quick t_group_single
  ; Alcotest.test_case "groups: different joins do not fuse" `Quick t_group_two_joins_split
  ; Alcotest.test_case "groups: the youngest class wins" `Quick t_group_youngest_wins
  ; Alcotest.test_case "groups: newline and line numbers" `Quick t_group_newline_and_lines
  ; Alcotest.test_case "groups: literal extent" `Quick t_group_number_munch
  ; Alcotest.test_case "groups: number prefix falls back to a word" `Quick t_group_number_fallback
  ; Alcotest.test_case "groups: all-CWord classifier = no classifier" `Quick t_no_classifier_identity
  ; Alcotest.test_case "groups: Σ sep ^ raw round-trips" `Quick t_group_round_trip
  ; Alcotest.test_case "groups: UTF-8 by scalar value" `Quick t_group_utf8
  ; Alcotest.test_case "?line sets the first line" `Quick t_line_start
  ; Alcotest.test_case "span: sep and raw per token" `Quick t_span_simple
  ; Alcotest.test_case "span: number raw keeps leading zeros" `Quick t_span_number_raw
  ; Alcotest.test_case "span: sep is whitespace only" `Quick t_span_is_whitespace_only
  ; Alcotest.test_case "span: leading whitespace of the first token" `Quick t_span_leading_ws
  ; Alcotest.test_case "tokenize ~src stamps every token" `Quick t_tokenize_src
  ; Alcotest.test_case "tw synthesises with no source" `Quick t_tw_src
  ; Alcotest.test_case "core arity" `Quick t_core_arity
  ; Alcotest.test_case "_get one arg" `Quick t_get_is_one_arg
  ; Alcotest.test_case "macro block arg" `Quick t_macro_block_arg
  ; Alcotest.test_case "a completed parse ends at EOL" `Quick t_complete_parse_ends_at_eol
  ; Alcotest.test_case "an open parse crosses EOL" `Quick t_open_parse_crosses_eol
  ; Alcotest.test_case "multiline macro keeps TNL" `Quick t_multiline_macro_keeps_tnl
  ; Alcotest.test_case "expr rule one unit" `Quick t_expr_rule_one_unit
  ; Alcotest.test_case "two core ops on one line are one unit" `Quick t_two_core_ops_one_line
  ; Alcotest.test_case "_whilenot0/_whileneg core arity (inline macro block)" `Quick t_loop_core_arity
  ; Alcotest.test_case "core keyword table round-trips through opcode_str" `Quick t_core_ops_round_trip
  ; Alcotest.test_case "_whilenot0/_whileneg core arity (key operand)" `Quick t_loop_key_operand
  ]
