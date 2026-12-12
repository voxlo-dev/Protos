(* Suite "lex". *)

open Protos
open Types
open Helpers

let toks_str (a : tok array) = Array.to_list a |> List.map tok_str

let units_of s = units_with (prelude_grammar ()) s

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
   lexical rule to fold. *)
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

(* A digit-initial chunk that is not `digit+` is a word, never an error: behaviour/machine.md's claim that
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

(* A token's separator is whitespace and nothing else; comment words carry their own spans. *)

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

(* --- lex: segmentation ----------------------------------------------------- *)

let t_core_arity () =
  Alcotest.(check int) "one unit" 1 (List.length (units_of "_store VAR VAL"))

let t_get_is_one_arg () =
  Alcotest.(check int) "_get X counts as one arg, so still one unit" 1
    (List.length (units_of "_store _get VAR VAL"))

(* A `_macro` block operand keeps the whole unit together across lines: [Parse.body_slice] balances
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
  Alcotest.(check int) "and across several" 1 (List.length (units_of "_store\nS\n_add\nA\nB"))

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

(* `_while` is arity-2 like the branches it replaced (decisions 0024-0027, 0155); its
   second operand is usually an inline `_macro … _end`, which the parse must carry whole. *)

let t_loop_core_arity () =
  Alcotest.(check int) "spans the whole inline macro block" 1
    (List.length (units_of "_while K _macro _sub K 1 _end"))

let t_loop_key_operand () =
  Alcotest.(check int) "key-operand form (no inline block)" 1
    (List.length (units_of "_while K M"))

(* ADR 0055: a `_` word may carry a digit. Classification reads the FIRST character of a chunk
   (behaviour/machine.md) and that is `_`, so the digit never reaches the number path. *)

let t_digit_in_an_underscore_word () =
  Alcotest.(check (list string)) "a digit inside a `_` word is part of the word"
    [ "_x0"; "K"; "M" ] (toks_str (Lex.tokenize "_x0 K M"))

(* The old names are gone, not aliased: nothing answers to them any more. *)

let t_old_names_are_not_core_ops () =
  List.iter
    (fun w -> Alcotest.(check bool) (w ^ " is not a core op") true (Option.is_none (Hashtbl.find_opt Parse.prim_tbl w)))
    [ "_delete"; "_whilenz"; "_whilelz"; "_whilenot0"; "_whileneg"; "_nt"; "_t" ]

(* One table, two directions: every core keyword names the opcode the dumps print it as. *)

let t_core_ops_round_trip () =
  List.iter
    (fun (w, (op : prim)) -> Alcotest.(check string) (w ^ " round-trips") w op.word)
    (List.of_seq (Hashtbl.to_seq Parse.prim_tbl))

(* A stray `_end` is reported at itself. The balance-counting segmenter used to do this; with
   segmentation gone the diagnostic moved to [nud], where the token is still in hand. Without it
   the `_end` would parse as a bare key and the error would surface somewhere later. *)

let t_stray_end_is_located () =
  match units_of "_store M _macro\n  _store A 1\n_end\n_end\n_store B 2\n" with
  | exception ParseError (m, at) ->
      Alcotest.(check bool) ("names the stray _end: " ^ m) true (contains_sub m "_end");
      Alcotest.(check (option (pair int string))) "and carries its token's position" (Some (4, "")) at
  | _ -> Alcotest.fail "a stray _end should be a ParseError"

(* An integer above [max_int] is overflow, so a word, not a wrapped int. *)

let t_overflow_is_a_word () =
  let past = string_of_int max_int ^ "0" in
  Alcotest.(check (list string)) "max_int is a number, past it is a word"
    [ "i:" ^ string_of_int max_int; past ]
    (ks (Lex.tokenize (string_of_int max_int ^ " " ^ past)))

(* --- lex: Lex.matches (ADR 0133) -------------------------------------------- *)

let ends ms = List.map fst ms

let t_matches_class () =
  Alcotest.(check (list int)) "a class is one character" [ 1 ] (ends (Lex.matches [ lchars "ab" ] "abc" 0));
  Alcotest.(check (list int)) "no match outside the class" [] (ends (Lex.matches [ lchars "ab" ] "cab" 0));
  Alcotest.(check (list int)) "from an offset" [ 2 ] (ends (Lex.matches [ lchars "ab" ] "cab" 1));
  Alcotest.(check (list int)) "a multi-byte character is one step, ends are bytes" [ 2 ]
    (ends (Lex.matches [ lchars "\xce\xbb" ] "\xce\xbbx" 0))

let t_matches_negation () =
  let n = lchars ~neg:true "a" in
  Alcotest.(check (list int)) "any other non-whitespace character" [ 1 ] (ends (Lex.matches [ n ] "ba" 0));
  Alcotest.(check (list int)) "not the excluded one" [] (ends (Lex.matches [ n ] "ab" 0));
  Alcotest.(check (list int)) "never whitespace" [] (ends (Lex.matches [ n ] " b" 0));
  Alcotest.(check (list int)) "never a newline" [] (ends (Lex.matches [ n ] "\nb" 0))

let t_matches_whitespace_class () =
  let sp = lchars "a " in
  Alcotest.(check (list int)) "a class naming a space matches it" [ 1; 2; 3 ]
    (ends (Lex.matches [ sp; LRep [ sp ] ] "a a" 0));
  Alcotest.(check (list int)) "a class not naming it stops there" [ 1 ]
    (ends (Lex.matches [ lchars "a"; LRep [ lchars "a" ] ] "a a" 0))

let t_matches_seq () =
  Alcotest.(check (list int)) "a literal sequence" [ 3 ] (ends (Lex.matches [ LSeq "ab" ] "xaby" 1));
  Alcotest.(check (list int)) "or nothing" [] (ends (Lex.matches [ LSeq "ab" ] "xay" 1))

let t_matches_opt_rep () =
  let a = lchars "a" in
  Alcotest.(check (list int)) "_opt: with and without" [ 1; 2 ]
    (ends (Lex.matches [ LSeq "b"; LOpt [ LSeq "c" ] ] "bc" 0));
  Alcotest.(check (list int)) "zero-length ends do not count" [] (ends (Lex.matches [ LOpt [ a ] ] "b" 0));
  Alcotest.(check (list int)) "_rep: every prefix is an end" [ 1; 2; 3 ]
    (ends (Lex.matches [ LRep [ a ] ] "aaab" 0));
  Alcotest.(check (list int)) "_rep then a tail" [ 3 ]
    (ends (Lex.matches [ LRep [ lchars "12" ]; LSeq "." ] "12." 0))

let t_matches_alt () =
  Alcotest.(check (list int)) "every branch contributes its ends" [ 1; 2 ]
    (ends (Lex.matches [ LAlt [ [ LSeq "a" ]; [ LSeq "ab" ] ] ] "abc" 0))

let cap_of name ms end_ = List.assoc name (List.assoc end_ ms)

let t_matches_captures () =
  let ms = Lex.matches [ LCap ("X", [ LSeq "a" ]); LSeq "b" ] "ab" 0 in
  Alcotest.(check (list (pair string (option string)))) "a capture binds its span's text"
    [ ("X", Some "a") ] (sorted_caps (List.assoc 2 ms));
  let ms = Lex.matches [ LCap ("X", [ LOpt [ LSeq "a" ] ]); LSeq "b" ] "b" 0 in
  Alcotest.(check (option string)) "a capture may be empty" (Some "") (cap_of "X" ms 1)

let t_matches_absent_captures () =
  let ms = Lex.matches [ LOpt [ LCap ("X", [ LSeq "a" ]) ]; LSeq "b" ] "b" 0 in
  Alcotest.(check (option string)) "an _opt not taken gives None" None (cap_of "X" ms 1);
  let ms = Lex.matches [ LAlt [ [ LCap ("X", [ LSeq "a" ]) ]; [ LCap ("Y", [ LSeq "b" ]) ] ] ] "b" 0 in
  Alcotest.(check (list (pair string (option string)))) "an _alt branch not taken gives None"
    [ ("X", None); ("Y", Some "b") ] (sorted_caps (List.assoc 1 ms));
  let ms = Lex.matches [ LCap ("X", [ LSeq "a" ]); LOpt [ LCap ("X", [ LSeq "b" ]) ] ] "a" 0 in
  Alcotest.(check (option string)) "an absent capture never overwrites a present one" (Some "a")
    (cap_of "X" ms 1)

let t_matches_preference () =
  let ms = Lex.matches [ LOpt [ LCap ("X", [ LSeq "a" ]) ]; LOpt [ LSeq "a" ] ] "a" 0 in
  Alcotest.(check (option string)) "_opt prefers taking, per end position" (Some "a") (cap_of "X" ms 1);
  let ms = Lex.matches [ LAlt [ [ LCap ("X", [ LSeq "a" ]) ]; [ LCap ("Y", [ LSeq "a" ]) ] ] ] "a" 0 in
  Alcotest.(check (list (pair string (option string)))) "_alt prefers the first branch"
    [ ("X", Some "a"); ("Y", None) ] (sorted_caps (List.assoc 1 ms))

(* --- lex: chunking under lexical rules (ADR 0132) ---------------------------- *)

(* Token-group declarations as claiming rules, youngest first: [(chars, single)], [lv] the
   position in the list. *)

let group_rules groups =
  List.mapi
    (fun i (cs, single) -> lrule ~kind:Split ~lv:(i + 1) (if single then [ lchars cs ] else lrun cs))
    groups

let chunk groups s = ks (Lex.tokenize ~rules:(group_rules groups) s)

let t_group_join () =
  Alcotest.(check (list string)) "a join rule's run is one token, its edges split"
    [ "a"; "<="; "b"; "+++"; "c" ] (chunk [ ("<=+", false) ] "a<=b+++c");
  Alcotest.(check (list string)) "whitespace still splits a run" [ "+"; "+" ]
    (chunk [ ("+", false) ] "+ +")

let t_group_single () =
  Alcotest.(check (list string)) "a single is a token of its own, even repeated"
    [ "f"; "("; "("; "x"; ")"; ")" ] (chunk [ ("()", true) ] "f((x))")

let t_group_two_joins_split () =
  Alcotest.(check (list string)) "adjacent chars of different rules do not join"
    [ "+"; "-" ] (chunk [ ("-", false); ("+", false) ] "+-");
  Alcotest.(check (list string)) "the same two chars in one rule do"
    [ "+-" ] (chunk [ ("+-", false) ] "+-")

let t_group_youngest_wins () =
  Alcotest.(check (list string)) "a younger claiming rule owns its positions against an older run"
    [ "a"; "+"; "-"; "b" ] (chunk [ ("-", true); ("+-", false) ] "a+-b");
  Alcotest.(check (list string)) "the older rule alone joins both"
    [ "a"; "+-"; "b" ] (chunk [ ("+-", false) ] "a+-b");
  Alcotest.(check (list string)) "brainfck's `++` stays two under a younger single"
    [ "+"; "+"; "-" ] (chunk [ ("+-", true); ("+-*/", false) ] "++-")

let t_group_newline_and_lines () =
  Alcotest.(check (list string)) "a newline ends a run"
    [ "+"; "\n"; "+" ] (chunk [ ("+", false) ] "+\n+");
  let ts = Lex.tokenize ~rules:(group_rules [ ("(", true) ]) "a(b\nc(" in
  Alcotest.(check (list int)) "lines follow the newlines" [ 1; 1; 1; 1; 2; 2 ]
    (Array.to_list ts |> List.map (fun t -> t.line))

(* A number rule younger than the claiming rules: `digits [. digits] [e [+-] digits]` (ADR 0123). *)
let digits = lchars "0123456789_"

let num_rule =
  lrule ~lv:99
    [ digits; LRep [ digits ];
      LOpt [ lchars "."; digits; LRep [ digits ] ];
      LOpt [ lchars "eE"; LOpt [ lchars "+-" ]; digits; LRep [ digits ] ] ]

let chunk_num groups s = ks (Lex.tokenize ~rules:(num_rule :: group_rules groups) s)

let t_number_rule_extent () =
  let g = [ ("-+", false); (".", false) ] in
  Alcotest.(check (list string)) "a number rule holds a literal together, digit+ stays a number"
    [ "3.14"; "1e-5"; "2.5E+3"; "1_000.5"; "0x_FF"; "i:42" ]
    (chunk_num g "3.14 1e-5 2.5E+3 1_000.5 0x_FF 42");
  Alcotest.(check (list string)) "a sign after a non-decimal e splits"
    [ "0x1e"; "-"; "i:5" ] (chunk_num g "0x1e-5");
  Alcotest.(check (list string)) "a second dot ends the literal"
    [ "1.5"; "."; "i:2" ] (chunk_num g "1.5.2");
  Alcotest.(check (list string)) "3-1 splits" [ "i:3"; "-"; "i:1" ] (chunk_num g "3-1");
  Alcotest.(check (list string)) "1..10 splits around the run"
    [ "i:1"; ".."; "i:10" ] (chunk_num g "1..10");
  Alcotest.(check (list string)) "without a number rule a claimed `.` ends the digits"
    [ "i:3"; "."; "i:14" ] (chunk g "3.14")

let t_default_run_beats_short_match () =
  let g = [ ("-", false) ] in
  Alcotest.(check (list string)) "a number prefix followed by a word char is a word"
    [ "2nd"; "1e"; "1O"; "x3"; "3abc" ] (chunk_num g "2nd 1e 1O x3 3abc");
  Alcotest.(check (list string)) "the default run ends at a claimed position"
    [ "1e"; "-"; "x" ] (chunk_num g "1e-x");
  Alcotest.(check (list string)) "abc+d is abc + d" [ "abc"; "+"; "d" ]
    (chunk_num [ ("+", false) ] "abc+d")

let t_tie_youngest_wins () =
  let action = dummy_macro in
  let older = lrule ~action ~lv:1 [ LSeq "ab" ] and younger = lrule ~action ~lv:2 [ LSeq "ab" ] in
  (match (Lex.tokenize ~rules:[ younger; older ] "ab").(0).hit with
   | Some h -> Alcotest.(check int) "the younger rule breaks a tie" 2 h.lr.lv
   | None -> Alcotest.fail "expected a rule hit");
  (match (Lex.tokenize ~rules:[ older ] "ab").(0).hit with
   | Some h -> Alcotest.(check int) "a rule beats the equally long default run" 1 h.lr.lv
   | None -> Alcotest.fail "expected a rule hit");
  Alcotest.(check bool) "an action-less rule leaves no hit" true
    ((Lex.tokenize ~rules:[ lrule [ LSeq "ab" ] ] "ab").(0).hit = None)

let t_hit_carries_captures () =
  let r = lrule ~action:dummy_macro ~lv:5 [ LSeq "#"; LCap ("X", lrun "abc") ] in
  let ts = Lex.tokenize ~rules:[ r ] "#abc #abcd" in
  (match ts.(0).hit with
   | Some h ->
       Alcotest.(check (list (pair string (option string)))) "the capture text rides on the token"
         [ ("X", Some "abc") ] h.caps
   | None -> Alcotest.fail "expected a rule hit");
  Alcotest.(check bool) "a shorter match loses to the default run, no hit" true (ts.(1).hit = None);
  Alcotest.(check (list string)) "and the chunk is the whole run" [ "#abc"; "#abcd" ] (ks ts)

let t_claim_beats_older_rule_match () =
  let older = lrule ~lv:1 [ LSeq "a+b" ] and plus = lrule ~kind:Split ~lv:2 [ lchars "+" ] in
  Alcotest.(check (list string)) "an older rule may not cover a younger claimed position"
    [ "a"; "+"; "b" ] (ks (Lex.tokenize ~rules:[ plus; older ] "a+b"));
  Alcotest.(check (list string)) "a younger non-claiming rule may"
    [ "a+b" ] (ks (Lex.tokenize ~rules:[ lrule ~lv:3 [ LSeq "a+b" ]; plus ] "a+b"))

(* ADR 0130: whitespace is crossed only through a class that names it. *)
let t_whitespace_crossing () =
  let ang = lrule [ LSeq "<"; LRep [ lchars "abcd " ]; LSeq ">" ] in
  Alcotest.(check (list string)) "a class naming a space lets one token span it"
    [ "<ab cd>"; "e" ] (ks (Lex.tokenize ~rules:[ ang ] "<ab cd> e"));
  Alcotest.(check (list string)) "without it no token does" [ "<ab"; "cd>"; "e" ]
    (ks (Lex.tokenize "<ab cd> e"));
  let neg = lrule [ LSeq "'"; LRep [ lchars ~neg:true "'" ]; LSeq "'" ] in
  Alcotest.(check (list string)) "_notchars never matches whitespace" [ "'a"; "b'" ]
    (ks (Lex.tokenize ~rules:[ neg ] "'a b'"));
  Alcotest.(check (list string)) "and does match within a word" [ "'ab'" ]
    (ks (Lex.tokenize ~rules:[ neg ] "'ab'"))

let t_newline_inside_raw () =
  let blk = lrule [ LSeq "{"; LRep [ lchars "a\n" ]; LSeq "}" ] in
  let ts = Lex.tokenize ~rules:[ blk ] "{a\na} b\nc" in
  Alcotest.(check (list string)) "a newline inside a raw is no TNL; one between tokens is"
    [ "{a\na}"; "b"; "\n"; "c" ] (ks ts);
  Alcotest.(check (list int)) "the raw's newline advances the following lines" [ 1; 2; 2; 3 ]
    (Array.to_list ts |> List.map (fun t -> t.line));
  Alcotest.(check string) "the sum of sep and raw is the source" "{a\na} b\nc"
    (Array.to_list ts |> List.map (fun t -> t.sep ^ t.raw) |> String.concat "")

let t_tokenize_total () =
  let blk = lrule [ LSeq "<"; LRep [ lchars "ab " ]; LSeq ">" ] in
  Alcotest.(check (list string)) "an unterminated match falls back to the default run"
    [ "<ab"; "ab" ] (ks (Lex.tokenize ~rules:[ blk ] "<ab ab"));
  let opt = lrule [ LOpt [ LSeq "x" ] ] in
  Alcotest.(check (list string)) "a zero-length match is no candidate" [ "abc" ]
    (ks (Lex.tokenize ~rules:[ opt ] "abc"));
  Alcotest.(check (list string)) "no rule: every non-whitespace run is one chunk"
    [ "f(x)"; "//x"; "a<=b"; "\n"; "\n"; "\"t\""; "\xce\xbb\xce\xbb"; "z" ]
    (ks (Lex.tokenize "f(x) //x a<=b\n\n  \"t\" \xce\xbb\xce\xbb\tz"))

let t_group_round_trip () =
  let s = "f(x) +\t-a\n  \xce\xbb<=\xce\xbb 3.14-1\n" in
  let ts = Lex.tokenize ~rules:(group_rules [ ("()", true); ("<=+-", false); ("\xce\xbb", true) ]) s in
  Alcotest.(check string) "the sum of sep and raw is the source" s
    (Array.to_list ts |> List.map (fun t -> t.sep ^ t.raw) |> String.concat "")

let t_group_utf8 () =
  let ts = Lex.tokenize ~rules:(group_rules [ ("\xce\xbb", true) ]) "a\xce\xbbb \xce\xbc\xce\xbc" in
  Alcotest.(check (list string)) "classified by scalar value, raw byte-exact"
    [ "a"; "\xce\xbb"; "b"; "\xce\xbc\xce\xbc" ] (Array.to_list ts |> List.map (fun t -> t.raw))

let t_line_start () =
  let ts = Lex.tokenize ~line:5 "a\nb" in
  Alcotest.(check (list int)) "the first line number is ?line" [ 5; 5; 6 ]
    (Array.to_list ts |> List.map (fun t -> t.line))

(* --- lex: _till, line anchors, trivia rules (T-062) ------------------------------------ *)

let till_block = [ LSeq "/*"; LTill [ LSeq "*/" ]; LSeq "*/" ]
let till_line = [ LSeq "//"; LTill [ LEol ] ]

let t_till_first_occurrence () =
  Alcotest.(check (list int)) "stops at the first */, not the last" [ 7 ]
    (ends (Lex.matches till_block "/* a */ x /* b */" 0));
  Alcotest.(check (list int)) "crosses a newline" [ 9 ]
    (ends (Lex.matches till_block "/* a\nb */" 0));
  Alcotest.(check (list int)) "P is not consumed" [ 2 ]
    (ends (Lex.matches [ LSeq "a"; LTill [ LSeq "c" ] ] "abc" 0))

let t_till_no_p () =
  Alcotest.(check (list int)) "no P ahead: the path dies" [] (ends (Lex.matches till_block "/* a" 0));
  Alcotest.(check (list int)) "P at once: till is nullable" [ 1 ]
    (ends (Lex.matches [ LSeq "a"; LTill [ LSeq "b" ] ] "ab" 0))

let t_leol () =
  Alcotest.(check (list int)) "holds before a newline" [ 1 ] (ends (Lex.matches [ LSeq "a"; LEol ] "a\nb" 0));
  Alcotest.(check (list int)) "holds at the text end" [ 1 ] (ends (Lex.matches [ LSeq "a"; LEol ] "a" 0));
  Alcotest.(check (list int)) "does not hold mid-line" [] (ends (Lex.matches [ LSeq "a"; LEol ] "ab" 0));
  Alcotest.(check (list int)) "a line comment ends before its newline" [ 5 ]
    (ends (Lex.matches till_line "// hi\nx" 0));
  Alcotest.(check (list int)) "…or at the text end" [ 5 ] (ends (Lex.matches till_line "// hi" 0))

let t_lbol () =
  Alcotest.(check (list int)) "holds at position 0" [ 1 ] (ends (Lex.matches [ LBol; LSeq "a" ] "a" 0));
  Alcotest.(check (list int)) "holds after a newline" [ 3 ] (ends (Lex.matches [ LBol; LSeq "a" ] "x\na" 2));
  Alcotest.(check (list int)) "not after indentation" [] (ends (Lex.matches [ LBol; LSeq "a" ] "  a" 2));
  Alcotest.(check (list int)) "not mid-line" [] (ends (Lex.matches [ LBol; LSeq "a" ] "xa" 1));
  Alcotest.(check (list int)) "~bol:false: position 0 is no line start" []
    (ends (Lex.matches ~bol:false [ LBol; LSeq "a" ] "a" 0));
  Alcotest.(check (list int)) "~bol:false still anchors after a newline" [ 3 ]
    (ends (Lex.matches ~bol:false [ LBol; LSeq "a" ] "x\na" 2))

let skip_block = lrule ~kind:Skip till_block
let skip_line = lrule ~kind:Skip till_line

let t_trivia_discarded_in_sep () =
  let ts = Lex.tokenize ~rules:[ skip_block ] "a /* c */ b" in
  Alcotest.(check (list string)) "the trivia is no token" [ "a"; "b" ] (ks ts);
  Alcotest.(check string) "its text lands in the next token's sep" " /* c */ " ts.(1).sep;
  let g = Lex.tokenize ~rules:[ skip_block ] "a/**/b" in
  Alcotest.(check (list string)) "trivia between touching words" [ "a"; "b" ] (ks g);
  Alcotest.(check string) "sep is the trivia text" "/**/" g.(1).sep

let t_trivia_lines () =
  let ts = Lex.tokenize ~rules:[ skip_block ] "a /* x\ny */ b\nc" in
  Alcotest.(check (list string)) "no TNL inside the trivia" [ "a"; "b"; "\n"; "c" ] (ks ts);
  Alcotest.(check (list int)) "the line counter advances over it" [ 1; 2; 2; 3 ]
    (Array.to_list ts |> List.map (fun t -> t.line))

let t_trivia_eol_keeps_tnl () =
  Alcotest.(check (list string)) "a trivia rule ending at EOL leaves the newline to TNL"
    [ "a"; "\n"; "b" ] (ks (Lex.tokenize ~rules:[ skip_line ] "a // c\nb"));
  Alcotest.(check (list string)) "a comment at the text end" [ "a" ]
    (ks (Lex.tokenize ~rules:[ skip_line ] "a //c"))

let t_trivia_first () =
  let longer = lrule [ LSeq "/*a*/xyz" ] in
  Alcotest.(check (list string)) "trivia wins over a longer token rule" [ "xyz" ]
    (ks (Lex.tokenize ~rules:[ longer; skip_block ] "/*a*/xyz"))

let t_trivia_not_cut_by_claim () =
  let star = lrule ~kind:Split ~lv:3 [ lchars "*" ] in
  Alcotest.(check (list string)) "a younger claim does not cut the trivia" [ "x" ]
    (ks (Lex.tokenize ~rules:[ star; skip_block ] "/* a * b */ x"))

let t_trivia_ends_default_run () =
  let ts = Lex.tokenize ~rules:[ skip_block ] "ab/*c*/d" in
  Alcotest.(check (list string)) "a trivia start ends the default run" [ "ab"; "d" ] (ks ts);
  Alcotest.(check string) "…and the trivia is the next sep" "/*c*/" ts.(1).sep

let t_trivia_does_not_cut_rule () =
  let str = lrule [ LSeq "\""; LTill [ LSeq "\"" ]; LSeq "\"" ] in
  Alcotest.(check (list string)) "// inside a string rule's match stays in it" [ "\"a // b\""; "x" ]
    (ks (Lex.tokenize ~rules:[ str; skip_line ] "\"a // b\" x"))

let t_trivia_unterminated () =
  Alcotest.(check (list string)) "an unterminated comment does not match: plain chunks"
    [ "a"; "/*"; "b" ] (ks (Lex.tokenize ~rules:[ skip_block ] "a /* b"))

let t_tokenize_bol () =
  let hash = lrule ~kind:Split [ LBol; LSeq "#" ] in
  Alcotest.(check (list string)) "default: position 0 is a line start" [ "#"; "x" ]
    (ks (Lex.tokenize ~rules:[ hash ] "#x"));
  Alcotest.(check (list string)) "~bol:false: it is not" [ "#x" ]
    (ks (Lex.tokenize ~bol:false ~rules:[ hash ] "#x"));
  Alcotest.(check (list string)) "after a newline BOL holds either way" [ "a"; "\n"; "#"; "x" ]
    (ks (Lex.tokenize ~bol:false ~rules:[ hash ] "a\n#x"))


(* --- lex: the first-char prefilter (T-113) -------------------------------------------- *)

let first_str = function
  | FAny -> "any"
  | FSet cs -> String.concat "," (List.map string_of_int (List.sort_uniq compare cs))

let t_first_sets () =
  let chk msg want pat = Alcotest.(check string) msg want (first_str (Lex.first_of pat)) in
  chk "a class" "97,98" [ lchars "ab" ];
  chk "a literal: its first char" "47" [ LSeq "//"; LTill [ LEol ] ];
  chk "a multi-byte literal: its first codepoint" "955" [ LSeq "\xce\xbbx" ];
  chk "nullable prefixes union with what follows" "35,97,120"
    [ LBol; LOpt [ LSeq "x" ]; LRep [ lchars "a" ]; LCap ("C", [ LOpt [] ]); LSeq "#"; LSeq "y" ];
  chk "an alt unions its branches" "97,98" [ LAlt [ [ LSeq "a" ]; [ LSeq "b"; LSeq "c" ] ] ];
  chk "a nullable alt branch reaches on" "97,99" [ LAlt [ [ LSeq "a" ]; [] ]; LSeq "c" ];
  chk "_till is any" "any" [ LTill [ LSeq "x" ]; LSeq "x" ];
  chk "a negated class is any" "any" [ lchars ~neg:true "'" ];
  chk "a nullable cap reaches on" "98,99" [ LCap ("C", [ LOpt [ LSeq "b" ] ]); lchars "c" ];
  chk "EOL then a literal" "120" [ LEol; LSeq "x" ]

(* Every rule twice, once with its computed set and once with [FAny] (no filtering): the tokens,
   their spans and hits agree. *)
let t_prefilter_same_tokens () =
  let unfiltered (r : lexrule) = { r with lfirst = FAny } in
  let show a = Array.to_list a |> List.map (fun t ->
      t.sep ^ "|" ^ t.raw ^ "|" ^ string_of_int t.line ^ "|"
      ^ (match t.hit with None -> "-" | Some h -> string_of_int h.lr.lv)) in
  let cases =
    [ ( [ lrule ~action:dummy_macro ~lv:1 [ LSeq "'"; LRep [ lchars ~neg:true "'" ]; LSeq "'" ]
        ; lrule ~kind:Split ~lv:2 [ lchars "()" ]
        ; lrule ~action:dummy_macro ~lv:3 [ LOpt [ LSeq "-" ]; lchars "0123456789"; LRep [ lchars "0123456789" ] ] ],
        "x 'a b' (f -12 3-4) 'q\n" )
    ; ( [ lrule ~kind:Skip ~lv:4 [ LSeq "//"; LTill [ LEol ] ]
        ; lrule ~kind:Skip ~lv:5 [ LSeq "/*"; LTill [ LSeq "*/" ]; LSeq "*/" ]
        ; lrule ~kind:Split ~lv:6 [ LBol; LSeq "#" ]
        ; lrule ~action:dummy_macro ~lv:7 [ LSeq "\""; LTill [ LSeq "\"" ]; LSeq "\"" ] ],
        "a // c\n#x b/* y */c \"s t\" #z\n#" )
    ; ( [ lrule ~kind:Split ~lv:8 [ LSeq "\xce\xbb" ]
        ; lrule ~action:dummy_macro ~lv:9 (LCap ("N", [ LOpt [ LSeq "\xc3\xa4" ] ]) :: lrun "ab")
        ; lrule ~kind:Split ~lv:10 [ LAlt [ [ LSeq "+" ]; [ LOpt [ LSeq "*" ]; LSeq "=" ] ] ] ],
        "\xce\xbbx.\xc3\xa4ab ab+=*=c\xce\xbb \xc3\xa4 b" ) ]
  in
  List.iteri
    (fun i (rules, text) ->
      Alcotest.(check (list string)) (Printf.sprintf "case %d" i)
        (show (Lex.tokenize ~rules:(List.map unfiltered rules) text))
        (show (Lex.tokenize ~rules text)))
    cases

let suite =
  [ Alcotest.test_case "numbers" `Quick t_numbers
  ; Alcotest.test_case "integer overflow falls back to a word" `Quick t_overflow_is_a_word
  ; Alcotest.test_case "a stray _end is reported at itself" `Quick t_stray_end_is_located
  ; Alcotest.test_case "a `_` word may contain a digit" `Quick t_digit_in_an_underscore_word
  ; Alcotest.test_case "the old core names are gone" `Quick t_old_names_are_not_core_ops
  ; Alcotest.test_case "newline token" `Quick t_newline_tokens
  ; Alcotest.test_case "matches: classes and offsets" `Quick t_matches_class
  ; Alcotest.test_case "matches: negation" `Quick t_matches_negation
  ; Alcotest.test_case "matches: a class naming whitespace" `Quick t_matches_whitespace_class
  ; Alcotest.test_case "matches: literal sequence" `Quick t_matches_seq
  ; Alcotest.test_case "matches: _opt and _rep ends" `Quick t_matches_opt_rep
  ; Alcotest.test_case "matches: _alt ends" `Quick t_matches_alt
  ; Alcotest.test_case "matches: captures" `Quick t_matches_captures
  ; Alcotest.test_case "matches: absent captures" `Quick t_matches_absent_captures
  ; Alcotest.test_case "matches: path preference" `Quick t_matches_preference
  ; Alcotest.test_case "rules: a join run is one token" `Quick t_group_join
  ; Alcotest.test_case "rules: a single is its own token" `Quick t_group_single
  ; Alcotest.test_case "rules: different joins do not fuse" `Quick t_group_two_joins_split
  ; Alcotest.test_case "rules: the youngest claiming rule wins" `Quick t_group_youngest_wins
  ; Alcotest.test_case "rules: newline and line numbers" `Quick t_group_newline_and_lines
  ; Alcotest.test_case "rules: a number rule's extent" `Quick t_number_rule_extent
  ; Alcotest.test_case "rules: the default run beats a short match" `Quick t_default_run_beats_short_match
  ; Alcotest.test_case "rules: ties go to the youngest" `Quick t_tie_youngest_wins
  ; Alcotest.test_case "rules: a hit carries its captures" `Quick t_hit_carries_captures
  ; Alcotest.test_case "rules: a claim cuts older matches" `Quick t_claim_beats_older_rule_match
  ; Alcotest.test_case "rules: whitespace is crossed only by name" `Quick t_whitespace_crossing
  ; Alcotest.test_case "rules: a newline inside a raw" `Quick t_newline_inside_raw
  ; Alcotest.test_case "rules: the tokenizer is total" `Quick t_tokenize_total
  ; Alcotest.test_case "rules: sep and raw round-trip" `Quick t_group_round_trip
  ; Alcotest.test_case "rules: UTF-8 by scalar value" `Quick t_group_utf8
  ; Alcotest.test_case "a comment is not lexical any more" `Quick t_comment_is_not_lexical
  ; Alcotest.test_case "the number form decides, and cannot fail" `Quick t_number_form
  ; Alcotest.test_case "?line sets the first line" `Quick t_line_start
  ; Alcotest.test_case "span: sep and raw per token" `Quick t_span_simple
  ; Alcotest.test_case "span: number raw keeps leading zeros" `Quick t_span_number_raw
  ; Alcotest.test_case "span: sep is whitespace only" `Quick t_span_is_whitespace_only
  ; Alcotest.test_case "span: leading whitespace of the first token" `Quick t_span_leading_ws
  ; Alcotest.test_case "tokenize ~src stamps every token" `Quick t_tokenize_src
  ; Alcotest.test_case "core arity" `Quick t_core_arity
  ; Alcotest.test_case "_get one arg" `Quick t_get_is_one_arg
  ; Alcotest.test_case "macro block arg" `Quick t_macro_block_arg
  ; Alcotest.test_case "a completed parse ends at EOL" `Quick t_complete_parse_ends_at_eol
  ; Alcotest.test_case "an open parse crosses EOL" `Quick t_open_parse_crosses_eol
  ; Alcotest.test_case "multiline macro keeps TNL" `Quick t_multiline_macro_keeps_tnl
  ; Alcotest.test_case "expr rule one unit" `Quick t_expr_rule_one_unit
  ; Alcotest.test_case "two core ops on one line are one unit" `Quick t_two_core_ops_one_line
  ; Alcotest.test_case "_while core arity (inline macro block)" `Quick t_loop_core_arity
  ; Alcotest.test_case "core keyword table round-trips through opcode_str" `Quick t_core_ops_round_trip
  ; Alcotest.test_case "_while core arity (key operand)" `Quick t_loop_key_operand
  ; Alcotest.test_case "matches: _till stops at the first occurrence" `Quick t_till_first_occurrence
  ; Alcotest.test_case "matches: _till without P, nullable" `Quick t_till_no_p
  ; Alcotest.test_case "matches: EOL anchor" `Quick t_leol
  ; Alcotest.test_case "matches: BOL anchor" `Quick t_lbol
  ; Alcotest.test_case "trivia: discarded, text in sep" `Quick t_trivia_discarded_in_sep
  ; Alcotest.test_case "trivia: lines counted, no TNL inside" `Quick t_trivia_lines
  ; Alcotest.test_case "trivia: an EOL-ended one leaves TNL" `Quick t_trivia_eol_keeps_tnl
  ; Alcotest.test_case "trivia: tried before token rules" `Quick t_trivia_first
  ; Alcotest.test_case "trivia: not cut by a younger claim" `Quick t_trivia_not_cut_by_claim
  ; Alcotest.test_case "trivia: a start ends a default run" `Quick t_trivia_ends_default_run
  ; Alcotest.test_case "trivia: does not cut a rule's match" `Quick t_trivia_does_not_cut_rule
  ; Alcotest.test_case "trivia: unterminated falls back" `Quick t_trivia_unterminated
  ; Alcotest.test_case "tokenize ~bol" `Quick t_tokenize_bol
  ; Alcotest.test_case "prefilter: first-char sets" `Quick t_first_sets
  ; Alcotest.test_case "prefilter: same tokens as unfiltered" `Quick t_prefilter_same_tokens
  ]
