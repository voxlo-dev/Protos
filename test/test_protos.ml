open Protos
open Types

(* --- helpers --------------------------------------------------------------- *)

let tok_str (t : tok) =
  match t.k with
  | TNum (Int i) -> string_of_int i
  | TNum (Flt f) -> Oracle.c99_exponent (Printf.sprintf "%g" f)
  | TNum (Chr c) -> Printf.sprintf "chr:%d" c
  | TWord w -> w
  | TNL -> "\\n"

let contains_sub s sub =
  let n = String.length s and k = String.length sub in
  let rec go i = i + k <= n && (String.sub s i k = sub || go (i + 1)) in
  go 0

let toks_str (a : tok array) = Array.to_list a |> List.map tok_str
(* Unit boundaries are the parser's since ADR 0079, so they are asserted through it: how many
   maximal parses does this source fall into, under this grammar. *)
let units_with g s =
  let toks = Lex.tokenize s in
  let rec go pos acc =
    match Parse.parse_unit g toks pos with
    | None -> List.rev acc
    | Some (node, endp) -> go endp (node :: acc)
  in
  go 0 []

let units_of s = units_with Grammar.empty s

(* No [expect_lex]: since T-012 the tokenizer cannot fail. [LexError] stays in the §10 taxonomy
   and the runners still catch it, but nothing raises it — which is konzept §1.3's claim that
   whitespace chunking is the only hard layer, finally true of the code. *)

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

(* T-008: `//` left the tokenizer. Comment text is now ordinary tokens, and `//` is an ordinary
   word — a terminal a rule may claim, and therefore subject to the one law this layer still has:
   a terminal is a whitespace-delimited chunk, so `//x` is one word and not a comment opener. *)
let t_comment_is_not_lexical () =
  Alcotest.(check (list string)) "the comment text survives tokenization"
    [ "a"; "//"; "a"; "comment"; "here"; "\\n"; "b" ]
    (toks_str (Lex.tokenize "a // a comment here\nb"));
  Alcotest.(check (list string)) "and `//` must be its own chunk to be a terminal"
    [ "//x" ] (toks_str (Lex.tokenize "//x"))

(* T-012: a digit-initial chunk is a number only if it matches the number FORM; otherwise it is
   a word. The tokenizer cannot fail any more — which is konzept §1.3's own claim that whitespace
   chunking is the only hard layer. *)
let t_number_form () =
  Alcotest.(check (list string)) "the forms that are numbers"
    [ "42"; "1.5"; "9e+10"; "255" ] (toks_str (Lex.tokenize "42 1.5 9e10 0xFF"));
  Alcotest.(check (list string)) "and the digit-initial chunks that are words"
    [ "3.4.5"; "0044)"; "1O"; "1,5"; "0x"; "1e" ]
    (toks_str (Lex.tokenize "3.4.5 0044) 1O 1,5 0x 1e"))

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
    [ "1.50"; "1.5" ] (Array.to_list (Lex.tokenize "1.50 1.5") |> List.map (fun t -> t.raw));
  Alcotest.(check (list string)) "…while both classify to the same Flt"
    [ "1.5"; "1.5" ] (toks_str (Lex.tokenize "1.50 1.5"))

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

(* OCaml reads hex as unsigned; a literal above [max_int] is overflow, so a word, not a negative int. *)
let t_hex_overflow_is_a_word () =
  Alcotest.(check (list string)) "max_int is a number, one past it is a word"
    [ string_of_int max_int; "0x4000000000000000" ]
    (toks_str (Lex.tokenize "0x3FFFFFFFFFFFFFFF 0x4000000000000000"));
  match (Lex.tokenize "0x7FFFFFFFFFFFFFFF").(0).k with
  | TWord _ -> ()
  | TNum _ | TNL -> Alcotest.fail "a wrapping hex literal must not become a number"

let lex_suite =
  [ Alcotest.test_case "numbers" `Quick t_numbers
  ; Alcotest.test_case "hex overflow falls back to a word" `Quick t_hex_overflow_is_a_word
  ; Alcotest.test_case "a stray _end is reported at itself" `Quick t_stray_end_is_located
  ; Alcotest.test_case "a core name may contain a digit" `Quick t_digit_in_a_core_name
  ; Alcotest.test_case "the old core names are gone" `Quick t_old_names_are_not_core_ops
  ; Alcotest.test_case "newline token" `Quick t_newline_tokens
  ; Alcotest.test_case "a comment is not lexical any more" `Quick t_comment_is_not_lexical
  ; Alcotest.test_case "the number form decides, and cannot fail" `Quick t_number_form
  ; Alcotest.test_case "span: sep and raw per token" `Quick t_span_simple
  ; Alcotest.test_case "span: number raw keeps trailing zeros" `Quick t_span_number_raw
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

(* --- grammar: install, lookup, slot precedence ----------------------------- *)

let mk_rule ?(prec = 50) ?(right = false) ~role ~head () : rule =
  { prec; right; role; head; pattern = [ PTerm head ]; is_unit = false; rv = 0; macro = Nil }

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
  (* a terminal re-anchors the slot, so it parses at the loosest floor — low enough that even a
     precedence-0 operator (`=`) folds inside it, e.g. `( x = 1 )` (ADR 0020) *)
  Alcotest.(check int) "followed by terminal ⇒ loosest" Grammar.loosest
    (Grammar.slot_prec ~prec:60 ~right:false ~next_is_term:true ~atom:false);
  Alcotest.(check bool) "loosest is below every installable precedence" true (Grammar.loosest < 0);
  Alcotest.(check int) "left-assoc ⇒ prec" 60
    (Grammar.slot_prec ~prec:60 ~right:false ~next_is_term:false ~atom:false);
  Alcotest.(check int) "right-assoc ⇒ prec-1" 59
    (Grammar.slot_prec ~prec:60 ~right:true ~next_is_term:false ~atom:false);
  (* an unseparated `_rep` element has no anchor at all and parses as one atom (ADR 0069) *)
  Alcotest.(check int) "atom ⇒ tightest" Grammar.tightest
    (Grammar.slot_prec ~prec:2 ~right:false ~next_is_term:false ~atom:true);
  Alcotest.(check bool) "tightest is above every installable precedence" true
    (Grammar.tightest > 1_000_000)

(* --- grammar: follow_of (spec_follow-gate.md) ------------------------------- *)

let a_slot = PSlot { typ = TNil; dst = "S"; collect = false; mode = Plain }

let t_follow_of_decidable () =
  Alcotest.(check (option string)) "terminal ⇒ itself" (Some "+")
    (Grammar.follow_of ~outer:None [ PTerm "+"; a_slot ]);
  Alcotest.(check (option string)) "_quote ⇒ its opener" (Some "\"")
    (Grammar.follow_of ~outer:None
       [ PQuote ("\"", { typ = TSeq TChar; dst = "Q"; collect = false; mode = Plain }, "\"") ]);
  Alcotest.(check (option string)) "_rep is transparent ⇒ recurse into what follows it" (Some ";")
    (Grammar.follow_of ~outer:None [ PRep [ a_slot ]; PTerm ";" ]);
  Alcotest.(check (option string)) "a _rep at the tail ⇒ outer" (Some "$")
    (Grammar.follow_of ~outer:(Some "$") [ PRep [ a_slot ] ]);
  Alcotest.(check (option string)) "empty tail ⇒ outer, Some" (Some "$")
    (Grammar.follow_of ~outer:(Some "$") []);
  Alcotest.(check (option string)) "empty tail ⇒ outer, None (end of unit)" None
    (Grammar.follow_of ~outer:None [])

let t_follow_of_undecidable () =
  let raises f = try ignore (f ()); false with BuildError _ -> true in
  Alcotest.(check bool) "a slot tail is undecidable" true
    (raises (fun () -> Grammar.follow_of ~outer:None [ a_slot ]));
  Alcotest.(check bool) "an _opt tail is undecidable" true
    (raises (fun () -> Grammar.follow_of ~outer:None [ POpt [ PTerm "x" ] ]))

let grammar_suite =
  [ Alcotest.test_case "install bumps version" `Quick t_install_bumps_version
  ; Alcotest.test_case "redefine prepends" `Quick t_redefine_prepends
  ; Alcotest.test_case "lookup miss" `Quick t_lookup_miss
  ; Alcotest.test_case "nud/led separate" `Quick t_nud_led_separate
  ; Alcotest.test_case "slot precedence" `Quick t_slot_prec
  ; Alcotest.test_case "follow_of: every decidable shape" `Quick t_follow_of_decidable
  ; Alcotest.test_case "follow_of: slot tail and _opt tail are BuildError" `Quick
      t_follow_of_undecidable
  ]

(* --- parse: Pratt + pattern match + dispatch ------------------------------- *)

let sl typ dst = PSlot { typ; dst; collect = false; mode = Plain }
let mk ~prec ~right ~role ~head ~pattern : rule =
  { prec; right; role; head; pattern; is_unit = false; rv = 0; macro = Nil }

(* a small prelude-like grammar for parser tests *)
let g_test =
  let open Grammar in
  List.fold_left install empty
    [ mk ~prec:60 ~right:false ~role:Led ~head:"+" ~pattern:[ sl TNil "ACC"; PTerm "+"; sl TNil "OP" ]
    ; mk ~prec:61 ~right:false ~role:Led ~head:"*" ~pattern:[ sl TNil "ACC"; PTerm "*"; sl TNil "OP" ]
    ; mk ~prec:80 ~right:false ~role:Nud ~head:"-" ~pattern:[ PTerm "-"; sl TNil "ACC" ]
    ; mk ~prec:90 ~right:false ~role:Nud ~head:"(" ~pattern:[ PTerm "("; sl TNil "ACC"; PTerm ")" ]
    ; mk ~prec:0 ~right:true ~role:Led ~head:"=" ~pattern:[ sl TKey "VAR"; PTerm "="; sl TNil "VAL" ]
    ]

let op_str = function
  | Store -> "_store" | Delete -> "_del" | Add -> "_add"
  | Sub -> "_sub" | Mul -> "_mul" | Div -> "_div" | Mod -> "_mod"
  | And -> "_and" | Or -> "_or" | Xor -> "_xor"
  | Whilenz -> "_whilenot0" | Whilelz -> "_whileneg" | Exec -> "_exec" | Print -> "_print" | Input -> "_input"
  | Read -> "_read" | Write -> "_write"
  | Len -> "_len" | Nth -> "_nth" | Setnth -> "_setnth" | Append -> "_append"
  | Typeof -> "_typeof"
  | Get -> "_get" | Cast ToFloat -> "_float" | Cast ToInt -> "_int" | Cast ToChar -> "_char"
  | Rule -> "_rule" | Ruleright -> "_ruleright" | Unrule -> "_unrule"
  | Pattern -> "_pattern" | Opt -> "_opt" | Rep -> "_rep" | Quote -> "_quote"
  | Unitmark -> "_unit" | Mkslot -> "_bind*"

let rec node_str = function
  | NCore (op, args) ->
      "(" ^ op_str op
      ^ (match args with [] -> "" | _ -> " " ^ String.concat " " (List.map node_str args))
      ^ ")"
  | NLit (Val (Int i)) -> string_of_int i
  | NLit (Val (Flt f)) -> Printf.sprintf "%g" f
  | NLit _ -> "lit?"
  | NKey k -> k
  | NRule (r, bs) -> "(" ^ String.concat " " (r.head :: List.map bnode_str bs) ^ ")"
  | NBuild (toks, _, _) ->
      (match toks with { k = TWord w; _ } :: _ -> "<" ^ w ^ ">" | _ -> "<build?>")

and bnode_str = function
  | BVal (_, n) -> node_str n
  | BNil _ -> "nil"
  | BCollect (_, ns) -> "[" ^ String.concat " " (List.map node_str ns) ^ "]"

let pe s = node_str (Parse.parse_expr g_test (Lex.tokenize s))

let t_atoms () =
  Alcotest.(check string) "number literal" "42" (pe "42");
  Alcotest.(check string) "bare identifier ⇒ key atom" "ACC" (pe "ACC");
  Alcotest.(check string) "float literal" "1.5" (pe "1.5")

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
  (* NLit 5 cannot bind to the TKey VAR slot — the guard still judges what it can see *)
  expect_parse (fun () -> Parse.parse_expr g_test (Lex.tokenize "5 = 3"));
  (* ADR 0064: an NRule is statically unknown, so it reaches the same TKey slot. The type error
     does not disappear, it moves to the runtime coerce (see the eval suite). *)
  Alcotest.(check string) "a rule expression passes the guard" "(= (+ 1 1) 5)" (pe "1 + 1 = 5")

let t_trailing_tokens () =
  expect_parse (fun () -> Parse.parse_expr g_test (Lex.tokenize "3 4"))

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

(* --- the operand precedence (ADR 0075) ------------------------------------- *)

(* [g_test] plus the tightest shape a program can install: ProScript's `[ ]` getter at 92, the
   upper end of its band. Nothing above it exists to test against — that is the point of
   [tightest] being [max_int] rather than a number picked from these tiers. *)
let g_tight =
  Grammar.install g_test
    (mk ~prec:92 ~right:false ~role:Led ~head:"["
       ~pattern:[ sl TNil "ARR"; PTerm "["; sl TNil "I"; PTerm "]" ])

(* parse ONE operand off the front and report where it stopped — the juxtaposition case: what
   follows is the next operand, not a continuation of this one *)
let operand s =
  let toks = Lex.tokenize s in
  let st = { Parse.toks; pos = 0; g = g_tight; pending = []; body_floor = 0; unit_head = false } in
  let n = Parse.parse st Grammar.tightest in
  (node_str n, st.Parse.pos)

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
     TKey slot instead. *)
  let g_key = Grammar.install g_test (mk ~prec:90 ~right:false ~role:Nud ~head:"@"
    ~pattern:[ PTerm "@"; sl TKey "K" ]) in
  expect_parse (fun () -> Parse.parse_expr g_key (Lex.tokenize "@ _macro _end"))

(* T-026: the meta layer lost its own reader, so there is no more dispatch to speak of — every
   unit, `_rule`/`_macro`/`_store`/plain arithmetic alike, is one Pratt parse. What used to be
   [t_dispatch_core]/[t_dispatch_meta]/[t_dispatch_expr] collapses into node-shape assertions:
   `_get`/`_float`/`_int` among the operands as ordinary unary ops, `_rule` as an ordinary
   NCore(Rule, …), an inline `_macro` operand as an NBuild — one tree, no separate meta form. *)
let t_core_op_shapes () =
  Alcotest.(check string) "store simple" "(_store ACC 0)" (pe "_store ACC 0");
  Alcotest.(check string) "store through _get" "(_store (_get VAR) VAL)" (pe "_store _get VAR VAL");
  Alcotest.(check string) "operand cast" "(_div (_float A) 2)" (pe "_div _float A 2");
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

let parse_suite =
  [ Alcotest.test_case "atoms" `Quick t_atoms
  ; Alcotest.test_case "precedence" `Quick t_precedence
  ; Alcotest.test_case "left associativity" `Quick t_left_assoc
  ; Alcotest.test_case "prefix and parens" `Quick t_prefix_and_parens
  ; Alcotest.test_case "right associativity" `Quick t_right_assoc
  ; Alcotest.test_case "type guard" `Quick t_type_guard
  ; Alcotest.test_case "trailing tokens" `Quick t_trailing_tokens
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
  ]

(* --- build: pattern/macro construction, rule install (T-026) ---------------- *)

let val_str = function
  | Nil -> "nil"
  | Val (Int i) -> "int:" ^ string_of_int i
  | Val (Flt f) -> "flt:" ^ Printf.sprintf "%g" f
  | Val (Chr c) -> "chr:" ^ string_of_int c
  | Key k -> "key:" ^ k
  | NT s -> "nt:" ^ s.dst
  | Pat _ -> "pat"
  | RuleV r -> Printf.sprintf "rule@v%d" r.rv
  | Macro m -> Printf.sprintf "macro#%d" m.id
  | VSeq (_, s) -> Printf.sprintf "list[%d]" s.len

(* One unit, parsed and evaluated directly (no [drive_frame0]/[drive_located] location
   decoration) — the same "raw exception" shape [Build.eval_build] used to have, now that the
   Pratt parser is the only reader (T-026): parse against the current grammar, evaluate the node. *)
let eb s = Eval.eval_node (Parse.parse_expr !Grammar.current (Lex.tokenize s))
let fresh () = Build.reset (); Grammar.current := Grammar.empty
let find k = Hashtbl.find Build.mem k

let expect_build f =
  try ignore (f ()); Alcotest.fail "expected BuildError" with BuildError _ -> ()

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
        [ "_add"; "ACC"; "OP" ] (List.map tok_str m.toks);
      Alcotest.(check bool) "body parse deferred" true (m.parse = None)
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
  ignore (eb "_rule 60 _pattern _bind ACC _word + _bind OP _end ADD_M");
  let after = !Grammar.current in
  Alcotest.(check int) "install bumps version" (before.v + 1) after.v;
  Alcotest.(check int) "led rule for + installed" 1 (List.length (Grammar.find_led after "+"));
  match Grammar.find_led after "+" with
  | { pattern = PSlot s :: _; _ } :: _ ->
      Alcotest.(check bool) "ACC slot snapshotted as TNil" true (s.typ = TNil)
  | _ -> Alcotest.fail "expected a led rule with a leading slot"

let t_capture_grammar () =
  fresh ();
  ignore (eb "_store M1 _macro _add ACC OP _end");
  ignore (eb "_rule 60 _pattern _bind ACC _word + _bind OP _end M1");
  ignore (eb "_store M2 _macro _add ACC OP _end");
  let capv k = match find k with Macro m -> m.cap.v | _ -> -99 in
  Alcotest.(check int) "M1 captured the pre-rule grammar (v0)" 0 (capv "M1");
  Alcotest.(check int) "M2 captured the post-rule grammar (v1)" 1 (capv "M2")

(* build_pattern parses an `_opt [ … ]` sub-pattern into a POpt pelem. *)
let install_opt_rule () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 10 _pattern _word mark _bind A _opt _word plus _bind B _end _end NOOP_M")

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
  ignore (eb "_rule 10 _pattern _word mark _bind A _opt _bind B _end _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* slot-led, FOLLOW = a trailing terminal — decidable, builds *)
  ignore (eb "_rule 10 _pattern _word mark _bind A _opt _bind B _end _word ! _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* a bare slot directly follows the _opt in the enclosing pattern — undecidable FOLLOW *)
  expect_build (fun () ->
      eb "_rule 10 _pattern _word mark _opt _bind A _end _bind B _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* two adjacent _opt's — the first one's FOLLOW is the second _opt itself, undecidable *)
  expect_build (fun () ->
      eb "_rule 10 _pattern _word mark _opt _bind A _end _opt _bind B _end _end NOOP_M")

(* build_pattern parses a `_rep _collect _bind … _end` into a PRep with a collect slot. *)
let t_rep_build () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 90 _pattern _word [ _rep _collect _bind E _end _word ] _end NOOP_M");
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
  ignore (eb "_rule 90 _pattern _word x _collect _bind E _end NOOP_M");
  (* plain _bind inside _rep *)
  setup ();
  expect_build (fun () -> eb "_rule 90 _pattern _word [ _rep _bind E _end _word ] _end NOOP_M");
  (* a _rep may now end a pattern (spec_follow-gate.md): its stop is end-of-unit *)
  setup ();
  ignore (eb "_rule 90 _pattern _word [ _rep _collect _bind E _end _end NOOP_M");
  (* two adjacent _rep's — no gate exists between them, stays a BuildError *)
  setup ();
  expect_build (fun () ->
      eb "_rule 90 _pattern _word [ _rep _collect _bind E _end _rep _collect _bind F _end _word ] _end NOOP_M");
  (* an _opt with a terminal-only body IS allowed inside _rep (optional separator, e.g. comma) *)
  setup ();
  ignore (eb "_rule 90 _pattern _word [ _rep _collect _bind E _opt _word , _end _end _word ] _end NOOP_M");
  (* but an _opt that introduces a slot inside _rep breaks the flat rep body -> BuildError *)
  setup ();
  expect_build (fun () -> eb "_rule 90 _pattern _word [ _rep _collect _bind E _opt _word , _bind E _end _end _word ] _end NOOP_M")

(* P2 (spec_follow-gate.md delta 6): a `dst` bound by both a collect slot and a scalar slot in the
   same pattern is undecidable at the binder and rejected at build time (check_dst_sorts). Two
   collect slots, or two scalar slots, sharing a `dst` are both left alone. *)
let t_collect_scalar_dst_mix_is_build_error () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  expect_build (fun () ->
      eb "_rule 90 _pattern _word tag _collect _bind X _word mid _bind X _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* order reversed: scalar first, collect second — still rejected *)
  expect_build (fun () ->
      eb "_rule 90 _pattern _word tag _bind X _word mid _collect _bind X _end NOOP_M");
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  (* two collect slots on one dst: fine, that is the feature (concatenation, tested at eval level) *)
  ignore (eb "_rule 90 _pattern _word tag _collect _bind X _word mid _collect _bind X _end NOOP_M")

(* `_binddefer` always yields TMacro (deferred), regardless of anything the key currently holds. *)
let t_ntdefer_build () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 30 _pattern _word lazily _binddefer D _end NOOP_M");
  match Grammar.find_nud !Grammar.current "lazily" with
  | { pattern = [ PTerm _; PSlot s ]; _ } :: _ ->
      Alcotest.(check bool) "slot is deferred" true (s.mode = Defer);
      Alcotest.(check bool) "deferred slot is macro-typed" true (s.typ = TMacro)
  | _ -> Alcotest.fail "lazily rule not installed with a deferred slot"

let t_ntdefer_gating () =
  let setup () = fresh (); ignore (eb "_store NOOP_M _macro _end") in
  (* a led rule's lead slot is parsed before the rule is known — its extent is unrecoverable *)
  setup ();
  expect_build (fun () -> eb "_rule 30 _pattern _binddefer D _word zz _end NOOP_M");
  (* deferring inside _rep would break walk_rep's flat one-value-per-iteration contract *)
  setup ();
  expect_build (fun () -> eb "_rule 30 _pattern _word qq _rep _binddefer D _end _word ww _end NOOP_M")

(* ADR 0065: all five _bind* keywords are standalone build values, matching _bind (which already
   did this). Reuses bind_kw_typ/mk_slot, so this pins the (typ, defer) table once for the value
   position rather than re-deriving it. *)
let t_bindkw_standalone_values () =
  fresh ();
  let typ_of s =
    ignore (eb s);
    match find "X" with NT s -> (s.typ, s.mode) | v -> Alcotest.failf "not an NT: %s" (val_str v)
  in
  Alcotest.(check bool) "_bind -> TNil, strict" true (typ_of "_store X _bind K" = (TNil, Plain));
  Alcotest.(check bool) "_bindkey -> TKey, strict" true (typ_of "_store X _bindkey K" = (TKey, Plain));
  Alcotest.(check bool) "_bindmacro -> TMacro, strict" true (typ_of "_store X _bindmacro K" = (TMacro, Plain));
  Alcotest.(check bool) "_bindchar -> TChar, strict" true (typ_of "_store X _bindchar K" = (TChar, Plain));
  Alcotest.(check bool) "_binddefer -> TMacro, deferred" true (typ_of "_store X _binddefer K" = (TMacro, Defer))

(* ADR 0065's whole point: the sort lives on the keyword in the rule, not on the key — so the
   same key spells a different sort in two different rules with no registry to conflict. *)
let t_same_key_different_sorts_in_different_rules () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 90 _pattern _word askey _bindkey K _end NOOP_M");
  ignore (eb "_rule 90 _pattern _word asmacro _bindmacro K _end NOOP_M");
  let typ_at head =
    match Grammar.find_nud !Grammar.current head with
    | { pattern = [ PTerm _; PSlot s ]; _ } :: _ -> s.typ
    | _ -> Alcotest.failf "%s rule not installed with a trailing slot" head
  in
  Alcotest.(check bool) "askey binds K as TKey" true (typ_at "askey" = TKey);
  Alcotest.(check bool) "asmacro binds the same key K as TMacro" true (typ_at "asmacro" = TMacro)

(* Progress needs one consumed token per iteration: a terminal guarantees it as well as a slot, so
   a terminal-only _rep body installs; an empty body is the BuildError. *)
let t_rep_without_collect_slot () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 90 _pattern _word [ _rep _word , _end _word ] _end NOOP_M");
  expect_build (fun () -> eb "_rule 90 _pattern _word [ _rep _end _word ] _end NOOP_M")

(* ADR 0065's `_type` deletion: no meta head reads that word anymore, so a program using it fails
   like any other undefined name. Since T-026 there is no meta cursor left to raise a BuildError
   over it either — `_type` parses as a bare key atom (no installed nud), so the old declaration
   shape is simply too many trailing tokens: a ParseError, same as any other unrecognised head. *)
let t_type_no_longer_a_meta_head () =
  fresh ();
  let msg =
    (* the old declaration syntax verbatim — that is the shape every pre-ADR-0065 program holds *)
    try ignore (eb "_type CMT string"); "no error was raised"
    with ParseError m -> m
  in
  Alcotest.(check bool) ("rejects the old declaration: " ^ msg) true
    (not (contains_sub msg "no error was raised"))

(* delta 5: a _quote slot key needs no prior declaration anywhere — its type is the structural
   fact [TSeq TChar], not something a registry has to know in advance. *)
let t_quote_slot_needs_no_declaration () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 95 _pattern _quote _word \" _bind NEVER_DECLARED _word \" _end _end NOOP_M");
  match Grammar.find_nud !Grammar.current "\"" with
  | { pattern = [ PQuote (_, s, _) ]; _ } :: _ ->
      Alcotest.(check bool) "quote slot key installed with no prior declaration" true
        (s.dst = "NEVER_DECLARED" && s.typ = TSeq TChar)
  | _ -> Alcotest.fail "quote rule not installed"

(* T-007 (P2, ADR 0077): a pattern element is an expression now, so a bare STRING VALUE can serve
   as the head terminal — not just `_word <token>`. `pelem_of_value` turns any string-valued
   element into a [PTerm] of its text, so an installed quote rule's result works exactly the same
   way `_word` always did. This is what `_pattern " foo " _end` needs to install a rule headed
   "foo": the string rule's macro must actually YIELD the bound text (`{ STR }`, ADR 0073's "a
   macro returns its last unit's value") — an empty macro body would bind STR as a side effect but
   return Nil, and the pattern element would see that Nil, not the string. *)
let t_pattern_string_element_is_terminal () =
  fresh ();
  ignore (eb "_store STR_M _macro STR _end");
  ignore (eb "_rule 95 _pattern _quote _word \" _bind STR _word \" _end _end STR_M");
  ignore (eb "_store FOO_M _macro _store OK 1 _end");
  ignore (eb "_rule 90 _pattern \" foo \" _end FOO_M");
  (match Grammar.find_nud !Grammar.current "foo" with
   | { pattern = [ PTerm "foo" ]; _ } :: _ -> ()
   | _ -> Alcotest.fail "expected a nud rule headed foo with a one-element PTerm pattern");
  ignore (eb "foo");
  Alcotest.(check string) "the installed rule actually fires when invoked" "int:1"
    (val_str (find "OK"))

(* A pattern element that evaluates to a [Pat] SPLICES (P2, konzept delta): a named pattern
   fragment's own pelems fold straight into the enclosing pattern, so fragments compose. *)
let t_pattern_element_splices_named_pattern () =
  fresh ();
  ignore (eb "_store FRAG _pattern _word x _end");
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 90 _pattern _word pre FRAG _word post _end NOOP_M");
  match Grammar.find_nud !Grammar.current "pre" with
  | { pattern; _ } :: _ ->
      Alcotest.(check (list string)) "FRAG's one PTerm splices in between the two literal _word's"
        [ "pre"; "x"; "post" ]
        (List.map (function PTerm t -> t | _ -> "?") pattern)
  | [] -> Alcotest.fail "pre rule not installed"

(* P4 (spec_follow-gate.md, T-022): `_rule <prec>` may take a bare `_opt`/`_rep`/`_quote` in
   place of `_pattern … _end` — the wrapper carries no information when the whole pattern is one
   element. A bare `_quote` is terminal-led by construction (its opener is the head) and installs
   exactly like the same `_quote` written inside `_pattern … _end`. *)
let t_bare_quote_rule_installs () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 95 _quote _word \" _bind STR _word \" _end   NOOP_M");
  match Grammar.find_nud !Grammar.current "\"" with
  | { pattern = [ PQuote (_, s, _) ]; _ } :: _ ->
      Alcotest.(check bool) "bare _quote installs with a one-element pattern" true
        (s.dst = "STR" && s.typ = TSeq TChar)
  | _ -> Alcotest.fail "bare _quote rule not installed"

(* Regression: `_pattern … _end` wrapping the same `_quote` still builds identically — the P4
   sugar is an alternative, not a replacement. *)
let t_wrapped_quote_rule_unaffected () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 95 _pattern _quote _word \" _bind STR _word \" _end _end   NOOP_M");
  match Grammar.find_nud !Grammar.current "\"" with
  | { pattern = [ PQuote (_, s, _) ]; _ } :: _ ->
      Alcotest.(check bool) "_pattern … _end wrapper is unaffected by the P4 sugar" true
        (s.dst = "STR" && s.typ = TSeq TChar)
  | _ -> Alcotest.fail "wrapped _quote rule not installed"

(* A bare `_rep`/`_opt` has no head terminal — rules are keyed by head, so it is a BuildError whose
   message states that law, not the generic "need a leading terminal" catch-all. *)
let t_bare_rep_rule_names_missing_head () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  let msg =
    try ignore (eb "_rule 1 _rep _collect _binddefer LINE _end   NOOP_M"); "no error was raised"
    with BuildError m -> m
  in
  Alcotest.(check bool) ("states the head-terminal law: " ^ msg) true
    (contains_sub msg "needs a head terminal" && not (contains_sub msg "T-023"))

let t_bare_opt_rule_names_missing_head () =
  fresh ();
  ignore (eb "_store NOOP_M _macro _end");
  let msg =
    try ignore (eb "_rule 1 _opt _bind A _end   NOOP_M"); "no error was raised"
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

(* --- EOL as a writable terminal, and `_unit` (ADR 0081/0082) --------------- *)

(* The dict default is the only thing `EOL` is: an ordinary string. The pattern path needs no
   code for it — an element is a value position, so a bare key derefs, and a string element has
   always become a [PTerm]. *)
let t_eol_is_a_dict_default () =
  Eval.reset ();
  Eval.preload_defaults ();
  Alcotest.(check string) "EOL holds the newline" "\n"
    (match Hashtbl.find Build.mem "EOL" with
     | VSeq (TChar, s) -> string_of_seq s
     | _ -> "not a string");
  (* and it is writable in a pattern before any rule exists — no string rule needed to spell it *)
  ignore (eb "_store P _pattern _word ! EOL _end");
  match find "P" with
  | Pat { pels = [ PTerm "!"; PTerm nl ]; unitlevel = false } ->
      Alcotest.(check string) "the second element is the newline terminal" "\n" nl
  | v -> Alcotest.fail ("expected a two-terminal pattern, got " ^ val_str v)

(* No source chunk can ever spell this terminal: [Lex.tokenize] splits on whitespace, so the
   newline is only reachable as a [TNL]. That is what makes the head collision-free by
   construction rather than by convention (ADR 0081). *)
let t_eol_terminal_matches_only_a_newline () =
  fresh ();
  Eval.preload_defaults ();
  ignore (eb "_store M _macro _end");
  ignore (eb "_rule 0 _pattern _word done EOL _end M");
  (* the rule fires on a real line break *)
  ignore (Parse.parse_expr !Grammar.current (Lex.tokenize "done\n"));
  (* and cannot be reached by writing the word — `\n` is not a possible chunk, so the closest a
     program can come is a different terminal, which simply does not match *)
  expect_parse (fun () -> Parse.parse_expr !Grammar.current (Lex.tokenize "done n"))

(* `_unit` is a wrapper over a pattern VALUE, so it composes with whatever produced that value —
   `_pattern` and `_quote` alike (ADR 0082). *)
let t_unit_marks_a_pattern () =
  fresh ();
  Eval.preload_defaults ();
  ignore (eb "_store P _unit _pattern _word ! _end");
  (match find "P" with
   | Pat { unitlevel = true; _ } -> ()
   | v -> Alcotest.fail ("expected a marked pattern, got " ^ val_str v));
  ignore (eb "_store Q _unit _quote _word /* _bind C _word */ _end");
  match find "Q" with
  | Pat { pels = [ PQuote _ ]; unitlevel = true } -> ()
  | v -> Alcotest.fail ("expected a marked quote pattern, got " ^ val_str v)

(* Splicing a marked pattern into another would leave the mark with nothing to mean, so it is
   refused rather than dropped (ADR 0082). *)
let t_unit_pattern_cannot_be_spliced () =
  fresh ();
  Eval.preload_defaults ();
  ignore (eb "_store P _unit _pattern _word ! _end");
  expect_build (fun () -> eb "_store Q _pattern P _word ? _end");
  (* the unmarked one splices as it always did *)
  ignore (eb "_store R _pattern _word ! _end");
  ignore (eb "_store S _pattern R _word ? _end");
  match find "S" with
  | Pat { pels = [ PTerm "!"; PTerm "?" ]; _ } -> ()
  | v -> Alcotest.fail ("expected the spliced pattern, got " ^ val_str v)

(* The unit-level policy (ADR 0082): a leftover position is legal exactly where a marked nud
   rule opens. That is the whole difference between a comment behind a statement and a typo. *)
let t_unit_level_policy () =
  fresh ();
  Eval.preload_defaults ();
  ignore (eb "_store M _macro _end");
  ignore (eb "_rule 95 _unit _pattern _word # _end M");
  ignore (eb "_rule 40 _pattern _word shout _bind X _end M");
  let toks = Lex.tokenize "shout 1 #" in
  (match Parse.parse_unit !Grammar.current toks 0 with
   | Some (_, endp) ->
       Alcotest.(check bool) "the statement ends where the marked rule begins" true (endp < Array.length toks)
   | None -> Alcotest.fail "expected a unit");
  (* and the negative half is untouched: an unmarked head is still a trailing token *)
  expect_parse (fun () -> Parse.parse_unit !Grammar.current (Lex.tokenize "shout 1 shout 2") 0)

(* The other half of the mark (ADR 0086): a statement is not an operand either. Without this the
   mark holds only as long as no led happens to follow — `#` below would become the left side of
   `+` and the second unit would vanish into an addition. *)
let t_unit_marked_rule_is_not_an_operand () =
  fresh ();
  Eval.preload_defaults ();
  ignore (eb "_store HASH_M _macro _store hit 1 _end");
  ignore (eb "_store PLUS_M _macro _store plus 1 _end");
  ignore (eb "_store TEN_M _macro 10 _end");
  ignore (eb "_store ADD_M _macro _add ACC 1 _end");
  (* exactly brainfck's shape over ProScript: `+` is a statement head AND a binary operator *)
  ignore (eb "_rule 3 _unit _pattern _word # _end HASH_M");
  ignore (eb "_rule 3 _unit _pattern _word + _end PLUS_M");
  ignore (eb "_rule 60 _pattern _bind ACC _word + _end ADD_M");
  ignore (eb "_rule 3 _pattern _word @ _end TEN_M");
  Eval.run_toplevel (Lex.tokenize "# +\n");
  Alcotest.(check string) "the marked head ran as its own statement" "int:1" (val_str (find "hit"));
  Alcotest.(check string) "and so did the marked head behind it" "int:1" (val_str (find "plus"));
  (* the control: an UNMARKED nud in the same position is still an operand and folds *)
  Alcotest.(check string) "an unmarked head still feeds the led" "int:11" (val_str (eb "@ +"))

(* --- `_bindbody` (ADR 0085) ------------------------------------------------ *)

(* The keyword table, and the guards. A body slot's extent is the terminal that follows it, so
   that terminal must exist — and `_opt`/`_rep` cannot supply a fixed one. *)
let t_bindbody_slot_and_guards () =
  fresh ();
  Eval.preload_defaults ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_store X _bindbody K");
  (match find "X" with
   | NT s -> Alcotest.(check bool) "_bindbody -> TMacro, body-read" true (s.typ = TMacro && s.mode = Body)
   | v -> Alcotest.failf "not an NT: %s" (val_str v));
  (* no terminal after it: nothing would end the body *)
  expect_build (fun () -> eb "_rule 30 _pattern _word blk _bindbody B _end NOOP_M");
  (* inside _opt/_rep the FOLLOW is not fixed *)
  expect_build (fun () ->
      eb "_rule 30 _pattern _word blk _opt _bindbody B _word zz _end _end NOOP_M");
  (* a led rule's lead slot is already parsed before the rule is known *)
  expect_build (fun () -> eb "_rule 30 _pattern _bindbody B _word zz _end NOOP_M");
  (* the well-formed shape installs *)
  ignore (eb "_rule 90 _pattern _word blk _bindbody B _word endblk _end NOOP_M")

(* The payoff: inside a body a newline closes the unit, because nothing above it is open. The
   same source read through a `_binddefer` slot is ONE expression and fails. *)
let bodyrule_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_store SEQ_M _macro _store d _add ACC OP _end"
    ; "_rule 61 _pattern _bind ACC _word * _bind OP _end SEQ_M"
    ; "_store RUN_M _macro _exec B _end"
    ; "_rule 90 _pattern _word blk _bindbody B _word endblk _end RUN_M"
    ; ""
    ]

let t_bindbody_reads_units () =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (bodyrule_prelude ^ "blk\n_store a 1\n_store b 2\nendblk\n"));
  Alcotest.(check string) "the first unit ran" "int:1" (val_str (find "a"));
  Alcotest.(check string) "and so did the second" "int:2" (val_str (find "b"))

(* A body is a slot for FOLLOW purposes (spec_follow-gate.md P1b) — its stop terminal reaches a
   nested trailing `_opt` — but not for the newline, which is the whole point of [body_floor]. *)
let t_bindbody_is_body_level_not_open () =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel
    (Lex.tokenize (bodyrule_prelude ^ "blk\n_store c 3\n4 * 5\nendblk\n"));
  Alcotest.(check string) "a newline ends the unit inside the body" "int:3" (val_str (find "c"));
  Alcotest.(check string) "and a led rule still folds within one" "int:9" (val_str (find "d"))

(* ADR 0087: a nil unit leaves the result register alone, in a body exactly as at frame 0. Since
   P4 a value-less unit (a comment) can end a body, and it must not answer "what does this macro
   yield?" — the shape that silently emptied ProScript's own `and`/`or` branches. *)
let t_nil_unit_does_not_clobber_the_result () =
  fresh ();
  Eval.preload_defaults ();
  ignore (eb "_store M _macro\n_store a 7\n_exec NIL\n_end");
  Alcotest.(check string) "the last unit WITH a value wins" "int:7" (val_str (eb "_exec M"));
  (* and the register still starts empty: a body of nothing but nil yields nil *)
  ignore (eb "_store N _macro _exec NIL _end");
  Alcotest.(check string) "a body with no value at all is nil" "nil" (val_str (eb "_exec N"))

(* The unit-level policy applies inside a body too, both halves. *)
let t_bindbody_unit_level_policy () =
  fresh ();
  Eval.preload_defaults ();
  ignore (eb "_store NOOP_M _macro _end");
  ignore (eb "_rule 95 _unit _pattern _word # _end NOOP_M");
  ignore (eb "_store RUN_M _macro _exec B _end");
  ignore (eb "_rule 90 _pattern _word blk _bindbody B _word endblk _end RUN_M");
  (* a marked rule may open behind a finished statement, inside the body *)
  ignore (Parse.parse_expr !Grammar.current (Lex.tokenize "blk\n_store e 1 #\nendblk"));
  (* an unmarked one may not — it is a trailing token, not a second unit *)
  expect_parse (fun () ->
      Parse.parse_expr !Grammar.current (Lex.tokenize "blk\n_store e 1 _store f 2\nendblk"))

let build_suite =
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
  ; Alcotest.test_case "the same key carries different sorts in different rules" `Quick
      t_same_key_different_sorts_in_different_rules
  ; Alcotest.test_case "a _rep needs a slot or a terminal, not a collect slot" `Quick
      t_rep_without_collect_slot
  ; Alcotest.test_case "_type is no longer a meta head" `Quick t_type_no_longer_a_meta_head
  ; Alcotest.test_case "_quote slot needs no declaration" `Quick t_quote_slot_needs_no_declaration
  ; Alcotest.test_case "a string-valued pattern element is a terminal (T-007)" `Quick
      t_pattern_string_element_is_terminal
  ; Alcotest.test_case "a pattern-valued element splices" `Quick
      t_pattern_element_splices_named_pattern
  ; Alcotest.test_case "bare _quote rule installs (P4)" `Quick t_bare_quote_rule_installs
  ; Alcotest.test_case "_pattern-wrapped _quote rule unaffected by P4" `Quick
      t_wrapped_quote_rule_unaffected
  ; Alcotest.test_case "bare _rep rule states the head-terminal law" `Quick
      t_bare_rep_rule_names_missing_head
  ; Alcotest.test_case "bare _opt rule states the head-terminal law" `Quick
      t_bare_opt_rule_names_missing_head
  ; Alcotest.test_case "EOL is an ordinary dict default" `Quick t_eol_is_a_dict_default
  ; Alcotest.test_case "the EOL terminal matches only a newline" `Quick
      t_eol_terminal_matches_only_a_newline
  ; Alcotest.test_case "_unit marks a pattern (_pattern and _quote)" `Quick t_unit_marks_a_pattern
  ; Alcotest.test_case "a _unit pattern cannot be spliced" `Quick t_unit_pattern_cannot_be_spliced
  ; Alcotest.test_case "unit-level policy: marked head may follow a statement" `Quick
      t_unit_level_policy
  ; Alcotest.test_case "_unit: a statement is not a led's left operand" `Quick
      t_unit_marked_rule_is_not_an_operand
  ; Alcotest.test_case "_bindbody: keyword and install guards" `Quick t_bindbody_slot_and_guards
  ; Alcotest.test_case "_bindbody reads units, not one expression" `Quick t_bindbody_reads_units
  ; Alcotest.test_case "_bindbody is body level, and still inherits its FOLLOW" `Quick
      t_bindbody_is_body_level_not_open
  ; Alcotest.test_case "a nil unit does not clobber the result register" `Quick
      t_nil_unit_does_not_clobber_the_result
  ; Alcotest.test_case "_bindbody: the unit-level policy applies inside" `Quick
      t_bindbody_unit_level_policy
  ]

(* --- frame: stack, depth limit ---------------------------------------------- *)

let mk_frame ?(dline = 0) fid : frame =
  { fid; body = { units = [||] }; dline; src = ""; result = Nil }

let expect_run f = try ignore (f ()); Alcotest.fail "expected RunError" with RunError _ -> ()

let t_push_pop () =
  Frame.reset ();
  Frame.push (mk_frame 0);
  Frame.push (mk_frame 5);
  Alcotest.(check (list int)) "chain is innermost-first" [ 5; 0 ] (Frame.chain ());
  Alcotest.(check int) "depth 2" 2 !Frame.depth;
  Alcotest.(check string) "context names each frame, top-level last"
    " in macro#5 <- top-level" (Frame.context ());
  Frame.pop ();
  Alcotest.(check (list int)) "back to frame 0" [ 0 ] (Frame.chain ())

let t_depth_limit () =
  Frame.reset ();
  Frame.max_depth := 3;
  Frame.push (mk_frame 0);
  Frame.push (mk_frame 1);
  Frame.push (mk_frame 2);
  Fun.protect ~finally:(fun () -> Frame.max_depth := 10000) (fun () ->
      expect_run (fun () -> Frame.push (mk_frame 3)))

(* ADR 0054: frame 0 names the stream it drives, so nested top-levels (P5) don't collapse into
   indistinguishable "top-level" links. Only frame 0 carries it — a macro frame's tokens speak
   for its origin instead (see [frame.src]'s comment in types.ml). *)
let t_context_names_src () =
  Frame.reset ();
  Frame.push { fid = 0; body = { units = [||] }; dline = 0; src = "x.prs"; result = Nil };
  Alcotest.(check string) "top-level (src)" " in top-level (x.prs)" (Frame.context ());
  Frame.reset ();
  Frame.push (mk_frame 0);
  Alcotest.(check string) "no src ⇒ unchanged" " in top-level" (Frame.context ())

let frame_suite =
  [ Alcotest.test_case "push/pop" `Quick t_push_pop
  ; Alcotest.test_case "depth limit" `Quick t_depth_limit
  ; Alcotest.test_case "context names frame 0's source" `Quick t_context_names_src
  ]

(* --- eval: end-to-end integration ------------------------------------------ *)

let mini_prelude =
  String.concat "\n"
    [ "_store ADD_M _macro _add ACC OP _end"
    ; "_store MUL_M _macro _mul ACC OP _end"
    ; "_store ASSIGN_M _macro
_store _get VAR VAL
VAL
_end"
    ; "_ruleright 0 _pattern _bindkey VAR _word = _bind VAL _end ASSIGN_M"
    ; "_rule 60 _pattern _bind ACC _word + _bind OP _end ADD_M"
    ; "_rule 61 _pattern _bind ACC _word * _bind OP _end MUL_M"
    ; ""
    ]

let run_src extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (mini_prelude ^ extra))

let memv k = match Hashtbl.find_opt Build.mem k with Some v -> v | None -> Nil
let printed_ints () = List.rev_map (function Val (Int i) -> i | _ -> -999) !Eval.printed

let t_coerce () =
  Eval.reset ();
  Eval.store "x" (Val (Int 7));
  Alcotest.(check string) "TKey keeps a key raw" "key:a" (val_str (Eval.coerce TKey (Key "a")));
  Alcotest.(check string) "TNil derefs a key to its value" "int:7" (val_str (Eval.coerce TNil (Key "x")));
  Alcotest.(check string) "TNil rvalue-derefs a key" "int:7" (val_str (Eval.coerce TNil (Key "x")));
  Alcotest.(check string) "TNil keeps a non-key raw" "int:5" (val_str (Eval.coerce TNil (Val (Int 5))));
  expect_run (fun () -> Eval.coerce TKey (Val (Int 5)))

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
    (val_str (Eval.coerce (TSeq TNil) (Key "L")));
  Alcotest.(check bool) "tag_ok: TSeq accepts a matching sequence" true (Eval.tag_ok (TSeq TNil) l);
  Alcotest.(check bool) "tag_ok: the ELEMENT type must match too" false (Eval.tag_ok (TSeq TChar) l);
  Alcotest.(check bool) "tag_ok: TSeq rejects a value" false (Eval.tag_ok (TSeq TNil) (Val (Int 1)));
  expect_run (fun () -> Eval.coerce (TSeq TNil) (Val (Int 5)))

(* Nesting must round-trip through the tag; the element type is part of the value's identity. *)
let t_ttag_parametric () =
  Alcotest.(check string) "flat" "seq(nil)" (Oracle.ttag_str (TSeq TNil));
  Alcotest.(check string) "nested" "seq(seq(nil))" (Oracle.ttag_str (TSeq (TSeq TNil)));
  (* the char case gets its surface name back, so a dump round-trips through `_bindchar`/`_collect` *)
  Alcotest.(check string) "string is the char case" "string" (Oracle.ttag_str (TSeq TChar));
  Alcotest.(check bool) "distinct element types are distinct tags" false
    (TSeq TNil = TSeq TChar)

let t_coerce_char () =
  Eval.reset ();
  Eval.store "c" (Val (Int 65));
  Eval.store "f" (Val (Flt 1.5));
  Alcotest.(check string) "TChar derefs a key and converts an in-range int to a char" "chr:65"
    (val_str (Eval.coerce TChar (Key "c")));
  Alcotest.(check string) "TChar keeps a char" "chr:66" (val_str (Eval.coerce TChar (Val (Chr 66))));
  Alcotest.(check string) "top of the scalar range converts" "chr:1114111"
    (val_str (Eval.coerce TChar (Val (Int 0x10FFFF))));
  Alcotest.(check bool) "tag_ok: TChar rejects a float" false (Eval.tag_ok TChar (Val (Flt 1.5)));
  Alcotest.(check bool) "tag_ok: TChar rejects a bare int" false (Eval.tag_ok TChar (Val (Int 65)));
  expect_run (fun () -> Eval.coerce TChar (Key "f"));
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

(* A bare-key operand is read before any sibling slot is written (T-034): swapping two slot keys
   into each other must not see either write. *)
let t_bind_reads_before_writes () =
  run_src
    (String.concat "
"
       [ "A = 1"; "B = 2"
       ; "_rule 60 _pattern _bind A _word <+> _bind B _end _macro"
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

(* Recursion via a one-shot `_whilenot0` around the recursive `_exec` (ADR 0027): each frame's loop
   checks N once, and since N is shared global state, the deepest call drives it to 0 before any
   ancestor frame re-checks — so every frame's loop naturally runs exactly one iteration. *)
let countdown_whilenz =
  String.concat "\n"
    [ "_store N 3"
    ; "_store COUNT_M _macro"
    ; "    _whilenot0 N _macro"
    ; "        _store N _sub N 1" (* calculators no longer write back (ADR 0072); store explicitly *)
    ; "        _print N"
    ; "        _exec COUNT_M"
    ; "    _end"
    ; "_end"
    ; "_exec COUNT_M"
    ]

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
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word in[ _rep _collect _bind IN _end _word ] _end NOOP_M"
    ; "_rule 90 _pattern _word out[ _rep _collect _collect _bind OUT _end _word ] _end NOOP_M"
    ; "in[ 1 2 ]"; "_store A IN"
    ; "in[ 3 ]"; "_store B IN"
    ; "out[ A B ]"; "_store N OUT"
    ; "" ]));
  Alcotest.(check string) "a sequence of sequences" "seq(seq(nil)) = [ [ 1 2 ] [ 3 ] ]"
    (Oracle.value_str (memv "N"));
  Alcotest.(check bool) "and it tag-checks at the nested type" true
    (Eval.tag_ok (TSeq (TSeq TNil)) (memv "N"));
  Alcotest.(check bool) "one level off is a mismatch" false
    (Eval.tag_ok (TSeq TNil) (memv "N"))

(* type_id (ADR 0067): every value form and the recursive sequence case. *)
let t_type_id_leaves () =
  let g = { Grammar.empty with v = 1 } in
  Alcotest.(check int) "nil" 0 (Eval.type_id Nil);
  Alcotest.(check int) "key" 1 (Eval.type_id (Key "K"));
  Alcotest.(check int) "macro" 2 (Eval.type_id (Macro { id = 1; toks = []; cap = g; parse = None }));
  Alcotest.(check int) "pattern" 3 (Eval.type_id (Pat { pels = []; unitlevel = false }));
  Alcotest.(check int) "nt" 4 (Eval.type_id (NT { typ = TNil; dst = "X"; collect = false; mode = Plain }));
  Alcotest.(check int) "int" 5 (Eval.type_id (Val (Int 0)));
  Alcotest.(check int) "float" 6 (Eval.type_id (Val (Flt 0.0)))

let t_type_id_sequences () =
  Eval.reset (); Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word chars[ _rep _collect _bindchar CH _end _word ] _end NOOP_M"
    ; "_rule 90 _pattern _word macs[ _rep _collect _binddefer D _end _word ] _end NOOP_M"
    ; "_rule 90 _pattern _word in[ _rep _collect _bind IN _end _word ] _end NOOP_M"
    ; "_rule 90 _pattern _word out[ _rep _collect _collect _bind OUT _end _word ] _end NOOP_M"
    ; "chars[ ]"; "_store S CH"
    ; "macs[ ]"; "_store LM D"
    ; "in[ 1 2 ]"; "_store A IN"
    ; "in[ 3 ]"; "_store B IN"
    ; "out[ A B ]"; "_store N OUT"
    ; "" ]));
  Alcotest.(check int) "string" 23 (Eval.type_id (memv "S"));
  Alcotest.(check int) "listof macro" 18 (Eval.type_id (memv "LM"));
  Alcotest.(check int) "listof nil" 16 (Eval.type_id (memv "A"));
  Alcotest.(check int) "listof listof nil" 32 (Eval.type_id (memv "N"))

let t_typeof_leaves_src_untouched () =
  Eval.reset (); Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize "_store X 42\n_store T _typeof X\n");
  Alcotest.(check string) "T holds the id (5, an int)" "value = 5" (Oracle.value_str (memv "T"));
  Alcotest.(check string) "X is untouched" "value = 42" (Oracle.value_str (memv "X"))

let t_typeof_on_bound_key_answers_key () =
  Eval.reset (); Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word askey _bindkey K _end NOOP_M"
    ; "askey Z"
    ; "_store T _typeof K"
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
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word [ _rep _collect _binddefer D _opt _word , _end _end _word ] _end NOOP_M"
    ; ""
    ]

let t_collect_binddefer_distinct_per_iteration () =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (defer_rep_prelude ^ "[ 1 , 2 , 3 ]\n_store BODIES D\n"));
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
   time ([Parse.parse_pattern_block]) — `_rep`/`_opt`/`_quote` are themselves nuds, so each reads
   through its OWN `_end` regardless of what its content turns out to mean. The semantic checks
   (here: `_collect` must be followed by a `_bind*` keyword) only run once every element has been
   evaluated, at `_rule`'s eval — so the source still needs its own closing `_end` for the
   `_pattern` wrapper (one for the `_rep`, one for the `_pattern` itself); a malformed element
   inside does not shortcut that. *)
let t_collect_without_bind_kw_is_build_error () =
  Eval.reset ();
  Eval.preload_defaults ();
  let msg =
    try
      Eval.run_toplevel (Lex.tokenize (String.concat "\n"
        [ "_store NOOP_M _macro _end"
        ; "_rule 90 _pattern _word bad[ _rep _collect _collect _word ] _end _end NOOP_M"
        ; "" ]));
      "no error was raised"
    with LexError m | ParseError m | BuildError m | RunError m -> m
  in
  Alcotest.(check bool) ("names the offending word: " ^ msg) true (contains_sub msg "_word")

(* --- string = the char case of a sequence (ADR 0039) ----------------------- *)

let run_str extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word cs[ _rep _collect _bindchar CS _end _word ] _end NOOP_M"
    ; extra ]))

(* Nothing about it is a special case — only the OUTPUT differs. *)
let t_string_is_a_sequence () =
  run_str "cs[ 72 105 ]\n_store S CS\n_store N S\n_store N _len N\n_store C S\n_store C _nth C 0\n\
           _store T S\n_store T _append T 33\n";
  Alcotest.(check string) "_print/dump decodes to text" "string = Hi" (Oracle.value_str (memv "S"));
  Alcotest.(check string) "_len counts characters" "int:2" (val_str (memv "N"));
  Alcotest.(check string) "_nth yields a char" "chr:72" (val_str (memv "C"));
  Alcotest.(check string) "_append grows it" "string = Hi!" (Oracle.value_str (memv "T"));
  Alcotest.(check string) "value semantics hold here too" "string = Hi" (Oracle.value_str (memv "S"))

let t_string_element_type_is_checked () =
  (* the collect slot coerces per element against TChar, so a float is not a codepoint *)
  expect_run (fun () -> run_str "cs[ 1.5 ]\n");
  (* and a char sequence is not interchangeable with a value sequence *)
  run_str "cs[ 65 ]\n_store S CS\n";
  Alcotest.(check bool) "TSeq TNil does not accept a string" false
    (Eval.tag_ok (TSeq TNil) (memv "S"));
  Alcotest.(check bool) "TSeq TChar does" true (Eval.tag_ok (TSeq TChar) (memv "S"))

let t_string_non_ascii () =
  run_str "cs[ 955 ]\n_store S CS\n";
  Alcotest.(check string) "codepoints are encoded as UTF-8, not truncated to bytes"
    "string = \xce\xbb" (Oracle.value_str (memv "S"))

(* --- char as a value (T-020) ------------------------------------------------ *)

let chr_s = function
  | Val (Chr c) -> "chr:" ^ string_of_int c
  | Val (Int i) -> "int:" ^ string_of_int i
  | Val (Flt f) -> "flt:" ^ Printf.sprintf "%g" f
  | v -> val_str v

(* Every cell of the result-form table, with the left operand deciding int vs char. *)
let t_char_arith_table () =
  let c = Chr 72 and i = Int 2 and f = Flt 2.0 in
  let check name expect x y =
    Alcotest.(check string) name expect (chr_s (Val (Eval.apply_arith Add x y)))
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
      Alcotest.(check string) name expect (chr_s (Val (Eval.apply_arith op c i))))
    [ ("sub", Sub, "chr:70"); ("mul", Mul, "chr:144"); ("div", Div, "chr:36"); ("mod", Mod, "chr:0")
    ; ("and", And, "chr:0"); ("or", Or, "chr:74"); ("xor", Xor, "chr:74") ];
  Alcotest.(check string) "int - char stays int" "int:-70" (chr_s (Val (Eval.apply_arith Sub i c)));
  expect_run (fun () -> Eval.apply_arith And c f);
  expect_run (fun () -> Eval.apply_arith Div c (Chr 0))

let t_char_arith_out_of_range () =
  expect_run (fun () -> Eval.apply_arith Add (Chr 0x10FFFF) (Int 1));
  expect_run (fun () -> Eval.apply_arith Sub (Chr 0) (Int 1));
  expect_run (fun () -> Eval.apply_arith Add (Chr 0xD7FF) (Int 1));
  Alcotest.(check string) "an int result is never range-checked" "int:1114112"
    (chr_s (Val (Eval.apply_arith Add (Int 0x10FFFF) (Chr 1))))

let t_char_nth_typeof () =
  run_str "cs[ 72 105 ]
_store S CS
_store C _nth S 0
_store T _typeof C
";
  Alcotest.(check string) "char dumps as char = H" "char = H" (Oracle.value_str (memv "C"));
  Alcotest.(check string) "_typeof answers 7" "int:7" (val_str (memv "T"))

let t_char_index () =
  fresh ();
  Eval.store "L" (seq_of_list TNil [ Val (Int 10); Val (Int 20); Val (Int 30) ]);
  Eval.store "I" (Val (Chr 1));
  Alcotest.(check string) "a char indexes by its codepoint" "int:20" (val_str (eb "_nth L I"));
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
  Alcotest.(check string) "float truncates" "chr:33" (ch "_char 33.9");
  Alcotest.(check string) "char" "chr:33" (ch "_char C");
  Alcotest.(check string) "one-char string" "chr:33" (ch "_char S1");
  Alcotest.(check string) "last scalar" "chr:1114111" (ch "_char 1114111");
  List.iter (fun src -> expect_run (fun () -> eb src))
    [ "_char S2"; "_char S0"; "_char 55296"; "_char 1114112"; "_char _sub 0 1"; "_char NIL" ];
  Alcotest.(check string) "_int of a char" "int:33" (ch "_int C");
  Alcotest.(check string) "_float of a char" "flt:33" (ch "_float C");
  Alcotest.(check string) "round trip" "int:33" (ch "_int _char 33")

let t_empty_preset_keys () =
  fresh ();
  Eval.preload_defaults ();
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
  run_src (String.concat "\n" [ "_store A 7"; "_store A _div _float A 2"; "" ]);
  Alcotest.(check string) "_float forces float division" "flt:3.5" (val_str (memv "A"));
  run_src (String.concat "\n" [ "_store B 7"; "_store B _div B 2"; "" ]);
  Alcotest.(check string) "without it, int division is unchanged" "int:3" (val_str (memv "B"))

let t_cast_int_truncates_toward_zero () =
  run_src (String.concat "\n"
    [ "_store P 0"; "_store P _add P 35"; "_store P _div _float P 10"; "_store PI _int P"
    ; "_store N 0"; "_store N _sub N 35"; "_store N _div _float N 10"; "_store NI _int N"; "" ]);
  Alcotest.(check string) "3.5 ⇒ 3" "int:3" (val_str (memv "PI"));
  Alcotest.(check string) "-3.5 ⇒ -3, not -4" "int:-3" (val_str (memv "NI"));
  Alcotest.(check string) "the cast does not write the operand back" "flt:-3.5" (val_str (memv "N"))

(* _int/_float on a string operand (ADR 0052): conversion moves into the coercion, optional
   rather than forced on every _input line. *)
let t_cast_int_from_string () =
  run_str "cs[ 32 52 50 32 ]\n_store S CS\n_store R _int S\n";
  Alcotest.(check string) "\" 42 \" trims and parses to Int 42" "int:42" (val_str (memv "R"))

let t_cast_float_from_string () =
  run_str "cs[ 49 46 53 ]\n_store S CS\n_store R _float S\n";
  Alcotest.(check string) "\"1.5\" parses to Flt 1.5" "flt:1.5" (val_str (memv "R"))

let t_cast_int_from_bad_string_names_the_text () =
  let msg =
    try run_str "cs[ 97 98 99 ]\n_store S CS\n_store R _int S\n"; "no error was raised"
    with RunError m -> m
  in
  Alcotest.(check bool) "the error names the unconvertible text" true (contains_sub msg "abc")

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
      Eval.reset (); Eval.preload_defaults ();
      Eval.store "PATH" (seq_of_string path);
      Eval.store "CONTENT" (seq_of_string "café \xce\xbb"); (* é and λ: multibyte both times *)
      let wv = Eval.drive_frame0 (Lex.tokenize "_write CONTENT PATH\n") in
      Alcotest.(check string) "_write yields the content written" "café \xce\xbb" (text_of wv);
      let rv = Eval.drive_frame0 (Lex.tokenize "_read RESULT PATH\n") in
      Alcotest.(check string) "_read yields the read string" "café \xce\xbb" (text_of rv);
      Alcotest.(check string) "and stores it in the target key" "café \xce\xbb" (text_of (memv "RESULT")))

(* ADR 0061: an error inside a driven string names the FILE it was read from, not the key that
   happens to hold its text. Without it, every import error read `<_exec IMPSRC>` — the same
   string for every imported file, which is the one thing the message had to distinguish. *)
let t_exec_names_the_source_file () =
  with_tmp_path (fun path ->
      Eval.reset (); Eval.preload_defaults ();
      let oc = open_out_bin path in output_string oc "_store A 1\n_store B\n"; close_out oc;
      Eval.store "PATH" (seq_of_string path);
      ignore (Eval.drive_frame0 (Lex.tokenize "_read SRC PATH\n"));
      let msg =
        try ignore (Eval.drive_frame0 (Lex.tokenize "_exec SRC\n")); "no error was raised"
        with LexError m | ParseError m | BuildError m | RunError m -> m
      in
      Alcotest.(check bool) ("names the file: " ^ msg) true (contains_sub msg path);
      Alcotest.(check bool) "…and not the key" false (contains_sub msg "_exec SRC"))

(* The origin is dropped as soon as the key holds something else, so it can never name a file the
   text did not come from. Every dict write goes through [Build.set_mem] for exactly this. *)
let t_exec_source_name_is_not_stale () =
  with_tmp_path (fun path ->
      Eval.reset (); Eval.preload_defaults ();
      let oc = open_out_bin path in output_string oc "_store A 1\n"; close_out oc;
      Eval.store "PATH" (seq_of_string path);
      ignore (Eval.drive_frame0 (Lex.tokenize "_read SRC PATH\n"));
      Eval.store "SRC" (seq_of_string "_store B\n"); (* same key, different origin *)
      let msg =
        try ignore (Eval.drive_frame0 (Lex.tokenize "_exec SRC\n")); "no error was raised"
        with LexError m | ParseError m | BuildError m | RunError m -> m
      in
      Alcotest.(check bool) ("falls back to the key: " ^ msg) true (contains_sub msg "_exec SRC");
      Alcotest.(check bool) "…and does not claim the old file" false (contains_sub msg path))

let t_file_read_missing_names_the_path () =
  with_tmp_path (fun path ->
      Eval.reset (); Eval.preload_defaults ();
      Eval.store "PATH" (seq_of_string path);
      let msg =
        try ignore (Eval.drive_frame0 (Lex.tokenize "_read RESULT PATH\n")); "no error was raised"
        with RunError m -> m
      in
      Alcotest.(check bool) "the error names the missing path" true (contains_sub msg path))

let t_file_non_string_path_is_run_error () =
  Eval.reset (); Eval.preload_defaults ();
  Eval.store "PATH" (Val (Int 5)); (* not a string: neither _read nor _write can use it *)
  Eval.store "CONTENT" (seq_of_string "x");
  expect_run (fun () -> ignore (Eval.drive_frame0 (Lex.tokenize "_read RESULT PATH\n")));
  expect_run (fun () -> ignore (Eval.drive_frame0 (Lex.tokenize "_write CONTENT PATH\n")))

let t_file_non_string_content_is_run_error () =
  with_tmp_path (fun path ->
      Eval.reset (); Eval.preload_defaults ();
      Eval.store "PATH" (seq_of_string path);
      Eval.store "CONTENT" (Val (Int 5)); (* not a string *)
      expect_run (fun () -> ignore (Eval.drive_frame0 (Lex.tokenize "_write CONTENT PATH\n"))))

(* --- structured loops: _whilenot0/_whileneg (decisions 0024-0027) ------------- *)

let t_whilenz_zero_iterations () =
  run_src (String.concat "\n"
    [ "_store K 0"; "_store HITS 0"
    ; "_whilenot0 K _macro _store HITS 1 _end"; "" ]);
  Alcotest.(check string) "condition already false ⇒ body never runs"
    "int:0" (val_str (memv "HITS"))

(* Calculators no longer write back (ADR 0072): every counter update needs an explicit _store. *)
let t_whilenz_n_iterations () =
  run_src (String.concat "\n"
    [ "_store K 4"; "_store COUNT 0"
    ; "_whilenot0 K _macro"
    ; "    _store COUNT _add COUNT 1"
    ; "    _store K _sub K 1"
    ; "_end"; "" ]);
  Alcotest.(check string) "condition checked before every iteration, incl. the last (K=1)"
    "int:4" (val_str (memv "COUNT"))

let t_whilenz_break () =
  run_src (String.concat "\n"
    [ "_store K 5"; "_store COUNT 0"
    ; "_whilenot0 K _macro"
    ; "    _store COUNT _add COUNT 1"
    ; "    K = 0"       (* break: writing the condition key stops the loop *)
    ; "_end"; "" ]);
  Alcotest.(check string) "writing the condition key inside the body ends the loop after that iteration"
    "int:1" (val_str (memv "COUNT"))

let t_nested_loops_independent () =
  run_src (String.concat "\n"
    [ "_store OUTER 3"; "_store OUTER_HITS 0"
    ; "_whilenot0 OUTER _macro"
    ; "    _store OUTER_HITS _add OUTER_HITS 1"
    ; "    _store INNER 2"
    ; "    _whilenot0 INNER _macro"
    ; "        _store INNER _sub INNER 1"
    ; "    _end"
    ; "    _store OUTER _sub OUTER 1"
    ; "_end"; "" ]);
  Alcotest.(check string) "the inner loop's own termination does not end the outer loop"
    "int:3" (val_str (memv "OUTER_HITS"))

let t_whilelz_boundaries () =
  run_src (String.concat "\n"
    [ "_store ZP 0"; "_store ZHITS 0"
    ; "_whileneg ZP _macro _store ZHITS 1 _end"
    ; "_store PP 5"; "_store PHITS 0"
    ; "_whileneg PP _macro _store PHITS 1 _end"
    ; "_store NP 0"; "_store NP _sub NP 3"; "_store NHITS 0"
      (* two core ops need two units since B4 — a unit boundary knows no arities any more *)
    ; "_whileneg NP _macro
_store NP _add NP 1
_store NHITS _add NHITS 1
_end"; "" ]);
  Alcotest.(check string) "k = 0 does not trigger _whileneg" "int:0" (val_str (memv "ZHITS"));
  Alcotest.(check string) "k > 0 does not trigger _whileneg" "int:0" (val_str (memv "PHITS"));
  Alcotest.(check string) "k < 0 triggers _whileneg, once per unit toward 0" "int:3" (val_str (memv "NHITS"))

let t_loop_condition_not_numeric () =
  expect_run (fun () ->
      run_src (String.concat "\n"
        [ "_store K NIL"; "_whilenot0 K _macro _end"; "" ]))

(* Same identity check as [t_inline_build_once], but for a loop-body operand: the inline
   `_macro … _end` second operand of a loop op is built once (memoised) and reactivated, not
   rebuilt, across iterations (ADR 0010). Since T-003 that operand is an ordinary [NBuild] — the
   memoisation is the same machinery expression position always used, not a second one. *)
let t_loop_body_build_once () =
  match Parse.parse_expr Grammar.empty (Lex.tokenize "_whilenot0 K _macro _end") with
  | NCore (Whilenz, [ _; (NBuild _ as m) ]) ->
      let idof = function Macro mm -> mm.id | _ -> -1 in
      let id1 = idof (Eval.value_of m) in
      let id2 = idof (Eval.value_of m) in
      Alcotest.(check int) "same loop-body operand ⇒ same identity across reactivations" id1 id2
  | _ -> Alcotest.fail "expected a _whilenot0 expression with an inline macro operand"

(* The REPL foundation: drive_frame0 evaluates a batch against persisting state and returns the
   result register; a later batch (no Eval.reset) sees the earlier dict. *)
let t_drive_persistence () =
  Eval.reset ();
  Eval.preload_defaults ();
  let run s = Eval.drive_frame0 (Lex.tokenize s) in
  ignore (run "_store x 10");
  let r = run "_store x _add x 5" in
  Alcotest.(check string) "dict persists across batches" "int:15" (val_str (memv "x"));
  Alcotest.(check string) "drive_frame0 returns the result register" "int:15" (val_str r)

(* A one-rule nud with an `_opt [ plus _bind B ]` tail, both slots observable in the dict:
   present ⇒ B binds the value, absent ⇒ B binds Nil (AD-2). NOOP_M is a no-op body — the
   binding happens before activation. *)
let opt_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 10 _pattern _word mark _bind A _opt _word plus _bind B _end _end NOOP_M"
    ; ""
    ]

let run_opt extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (opt_prelude ^ extra))

let t_opt_present () =
  run_opt "mark 5 plus 7";
  Alcotest.(check string) "leading slot bound" "int:5" (val_str (memv "A"));
  Alcotest.(check string) "opt present ⇒ B bound" "int:7" (val_str (memv "B"))

let t_opt_absent () =
  run_opt "mark 5";
  Alcotest.(check string) "leading slot bound" "int:5" (val_str (memv "A"));
  Alcotest.(check string) "opt absent ⇒ B is Nil" "nil" (val_str (memv "B"))

(* A `[ … ]` list literal via `_rep _collect _bind E _end`: the collect slot E binds a VList of the
   space-separated element values (empty for `[ ]`). *)
let rep_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word [ _rep _collect _bind E _end _word ] _end NOOP_M"
    ; ""
    ]

let run_rep extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (rep_prelude ^ extra))

let t_rep_many () =
  run_rep "[ 1 2 3 ]";
  Alcotest.(check string) "3 elements ⇒ sequence of length 3" "seq(nil) = [ 1 2 3 ]" (Oracle.value_str (memv "E"))

let t_rep_one () =
  run_rep "[ 5 ]";
  Alcotest.(check string) "1 element" "seq(nil) = [ 5 ]" (Oracle.value_str (memv "E"))

let t_rep_empty () =
  run_rep "[ ]";
  Alcotest.(check string) "0 elements ⇒ empty sequence" "seq(nil) = [  ]" (Oracle.value_str (memv "E"))

(* ADR 0068: the strict list grammar. A leading slot-led `_opt` collects the first element (if
   any), then a `_rep` requires a `,` before every further one — so the comma is a mandatory
   separator, not optional sugar. This overturns what this test asserted before P3 (trailing
   comma "tolerated"): it is now a ParseError, same as a missing comma. *)
let comma_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word [ _opt _collect _bind E _end _rep _word , _collect _bind E _end \
       _word ] _end NOOP_M"
    ; ""
    ]

let run_comma extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (comma_prelude ^ extra))

let t_rep_comma () =
  run_comma "[ 1 , 2 , 3 ]";
  Alcotest.(check string) "comma-separated ⇒ sequence of length 3" "seq(nil) = [ 1 2 3 ]" (Oracle.value_str (memv "E"));
  expect_parse (fun () -> run_comma "[ 7 , 8 , ]")

(* P2 (spec_follow-gate.md delta 5): `_collect _bind X` in scalar position — outside any `_rep` —
   binds a one-element sequence when present. Absent (inside an `_opt`) binds the empty sequence,
   matching what walk_rep already does for zero iterations (ADR 0066). *)
let scalar_collect_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word tag _collect _bind X _end NOOP_M"
    ; "_rule 90 _pattern _word opttag _opt _collect _bind Y _end _end NOOP_M"
    ; ""
    ]

let run_scalar_collect extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (scalar_collect_prelude ^ extra))

let t_scalar_collect_present () =
  run_scalar_collect "tag 9";
  Alcotest.(check string) "present scalar-position collect ⇒ one-element sequence"
    "seq(nil) = [ 9 ]" (Oracle.value_str (memv "X"))

let t_scalar_collect_absent () =
  run_scalar_collect "opttag";
  Alcotest.(check string) "absent (inside _opt) ⇒ empty sequence"
    "seq(nil) = [  ]" (Oracle.value_str (memv "Y"))

(* P2 delta 6: two collect slots sharing one `dst` concatenate in pattern order — the eval.ml
   NRule binder groups `Collect resolutions by dst instead of letting the last one win. Two
   distinct values pin down the order (1 before 2, not 2 before 1). *)
let concat_dst_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 90 _pattern _word tag _collect _bind X _word mid _collect _bind X _end NOOP_M"
    ; ""
    ]

let t_collect_concat_by_dst () =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (concat_dst_prelude ^ "tag 1 mid 2"));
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
    [ "_store SEQ_M _macro _end"
    ; "_store BLOCK_M _macro _end"
    ; "_ruleright 0 _pattern _bind STMT _word ; _opt _bind REST _end _end SEQ_M"
    ; "_rule 90 _pattern _word { _bind INNER _word } _end BLOCK_M"
    ; ""
    ]

let run_follow_gate extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (follow_gate_prelude ^ extra))

(* Enclosed, trailing `;`: REST's own FOLLOW is `None` (nothing after it in SEQ_M's pattern), but
   `}` is on [pending] from BLOCK_M's INNER slot, so the gate reads "next is `}`" ⇒ absent — `}`
   itself is left for BLOCK_M's own [PTerm] to consume, not swallowed as if REST were present. *)
let t_follow_gate_enclosed_absent () =
  run_follow_gate "{ 1 ; 2 ; }";
  Alcotest.(check string) "innermost REST absent ⇒ Nil" "nil" (val_str (memv "REST"))

(* The same pattern at true top level: [pending] is empty (nothing pushed — there is no enclosing
   slot), so the gate falls back exactly to P1's "enter iff a token is left". *)
let t_follow_gate_top_level_absent () =
  run_follow_gate "1 ; 2 ;";
  Alcotest.(check string) "top-level REST absent at end of unit ⇒ Nil" "nil" (val_str (memv "REST"))

(* Enclosed, with a real value before the closing `}`: the gate must still enter when the next
   token is neither the unit's end nor the pending `}`. A single level (no nested SEQ_M
   application) keeps REST's binding from being overwritten by a recursive activation's own
   store, so the dict value is unambiguous. *)
let t_follow_gate_enclosed_present () =
  run_follow_gate "{ 1 ; 3 }";
  Alcotest.(check string) "REST present ⇒ bound, not swallowed as absent" "int:3" (val_str (memv "REST"))

(* --- sequence core: _len/_nth/_setnth/_append (ADR 0036-0038) -------------- *)

(* The `[ … ]` literal is what builds a sequence at all, so these run on the rep prelude. *)
let run_seq extra = run_rep ("[ 10 20 30 ]\n_store S E\n" ^ extra)

(* _len/_nth are calculators now (ADR 0072): they yield, they don't write back — explicit _store. *)
let t_seq_read () =
  run_seq "_store A S\n_store A _nth A 1\n_store N S\n_store N _len N\n";
  Alcotest.(check string) "_nth reads through the first operand" "int:20" (val_str (memv "A"));
  Alcotest.(check string) "_len measures" "int:3" (val_str (memv "N"))

let t_seq_len_of_scalar () =
  run_seq "_store K 7\n_store K _len K\n";
  Alcotest.(check string) "a scalar has length 1, it is not an error" "int:1" (val_str (memv "K"))

(* The property a pointer representation would break: the source binding must not move.
   _setnth keeps its write-back (it mutates); _append is a calculator now, so it needs _store. *)
let t_seq_value_semantics () =
  run_seq "_store B S\n_setnth B 0 99\n_store C S\n_store C _append C 40\n";
  Alcotest.(check string) "_setnth produced a new sequence" "seq(nil) = [ 99 20 30 ]"
    (Oracle.value_str (memv "B"));
  Alcotest.(check string) "_append produced a new sequence" "seq(nil) = [ 10 20 30 40 ]"
    (Oracle.value_str (memv "C"));
  Alcotest.(check string) "and the original is untouched by both" "seq(nil) = [ 10 20 30 ]"
    (Oracle.value_str (memv "S"))

let t_seq_bounds () =
  expect_run (fun () -> run_seq "_store A S\n_nth A 3\n");
  expect_run (fun () -> run_seq "_store A S\n_nth A -1\n");
  (* _append is the only way to grow: _setnth past the end is an error, not an extension *)
  expect_run (fun () -> run_seq "_store B S\n_setnth B 3 99\n");
  expect_run (fun () -> run_seq "_store K 7\n_nth K 0\n")

(* `_binddefer` at eval level: the slot binds a *macro* built from the consumed slice rather than
   the slice's value, so the rule body decides whether to run it. `lazily X` never touches X;
   `eagerly X` (plain `_bind`) does — and blows up on an undefined key, which is the contrast. *)
let defer_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 30 _pattern _word lazily _binddefer D _end NOOP_M"
    ; "_rule 30 _pattern _word eagerly _bind V _end NOOP_M"
    ; ""
    ]

let run_defer extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (defer_prelude ^ extra))

let t_defer_binds_macro () =
  run_defer "lazily UNDEFINED_KEY";
  (* bound without ever dereferencing the operand: a plain _bind slot would have raised here *)
  Alcotest.(check string) "deferred slot holds a macro" "macro"
    (match memv "D" with Macro _ -> "macro" | v -> val_str v)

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
  match memv "D" with
  | Macro m -> Alcotest.(check string) "no extra _macro wrapper" "num" (
      match m.toks with [ { k = TNum _; _ } ] -> "num" | _ -> "wrapped")
  | v -> Alcotest.fail ("expected a macro, got " ^ val_str v)

(* Inline `_macro` (P4): a bootstrap with `=` installed, so `M = _macro …` reaches the Pratt
   parser and its RHS is an inline NBuild — built without pre-binding, then executable. *)
let inline_prelude =
  String.concat "\n"
    [ "_store ASSIGN_M _macro
_store _get VAR VAL
VAL
_end"
    ; "_ruleright 0 _pattern _bindkey VAR _word = _bind VAL _end ASSIGN_M"
    ; ""
    ]

let run_inline extra =
  Eval.reset ();
  Eval.preload_defaults ();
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
  Eval.preload_defaults ();
  Grammar.current := Grammar.empty;
  let idof = function Macro m -> m.id | _ -> -1 in
  let node = Parse.parse_expr Grammar.empty (Lex.tokenize "_macro _end") in
  let id1 = idof (Eval.eval_node node) in
  let id2 = idof (Eval.eval_node node) in
  Alcotest.(check int) "same NBuild node ⇒ same identity (build-once)" id1 id2;
  let other = Parse.parse_expr Grammar.empty (Lex.tokenize "_macro _end") in
  Alcotest.(check bool) "a distinct NBuild node ⇒ a fresh identity" true
    (idof (Eval.eval_node other) <> id1)

(* ADR 0031: an inline macro freezes the grammar it was PARSED under, not the one current when it
   happens to be built. The two differ only inside a macro body, where the whole body is parsed at
   first activation but a given site is built when execution reaches it — so a rule installed by an
   earlier body unit sits between the two moments. Under the old build-time freeze the inline macro
   captured that *later* grammar, pinning its meaning to whichever activation reached the site first. *)
let t_inline_cap_is_parse_time () =
  Eval.reset ();
  Eval.preload_defaults ();
  Grammar.current := Grammar.empty;
  let src =
    String.concat "\n"
      [ "_store NOOP_M _macro _end"
      ; "_rule 95 _pattern _word hold _bindmacro SLOT _end NOOP_M"
      ; "_store OUTER _macro"
      ; "_rule 30 _pattern _word zzz _end NOOP_M" (* runs on activation ⇒ bumps gv mid-body *)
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
  Alcotest.(check int) "inline macro captured the enclosing body's parse grammar"
    (capv "OUTER") (capv "SLOT")

(* ADR 0032: a RunError names the frame chain it was raised in. Two nested activations ⇒ both
   body_ids appear, innermost first, with the top level last. The ids themselves are allocation
   order and would make this test a churn magnet, so only the shape is asserted. *)
let t_error_context_chain () =
  Eval.reset ();
  Eval.preload_defaults ();
  Grammar.current := Grammar.empty;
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

(* ADR 0048/0049: a ParseError names the offending token and the line the token was lexed on —
   which for a lazily-parsed macro body is the line INSIDE the body (3), not the activation site
   (6). Without the note, that line looks like it contradicts the unit the caller sees. *)
let t_parse_error_points_into_lazy_body () =
  Eval.reset ();
  Eval.preload_defaults ();
  Grammar.current := Grammar.empty;
  let src =
    String.concat "\n"
      [ "_store BAD _macro"; "  _store a 1"; "  _notacoreop a"; "  a"; "_end"; "_exec BAD"; "" ]
  in
  let msg =
    try Eval.run_toplevel (Lex.tokenize src); "no error was raised" with ParseError m -> m
  in
  Alcotest.(check string) "names the token, its true line, and the lazy parse"
    "trailing token \"a\" (line 3) after expression unit \
     — in a macro body, parsed here on first activation"
    msg

(* The unit-level line is a *fallback*: it is appended only when the message carries no better
   position of its own, so a token-precise error never gains a second, coarser one. *)
let t_error_line_not_doubled () =
  Eval.reset ();
  Eval.preload_defaults ();
  Grammar.current := Grammar.empty;
  let msg =
    try Eval.run_toplevel (Lex.tokenize "_store a 1\na b c\n"); "" with ParseError m -> m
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
  Eval.preload_defaults ();
  Grammar.current := Grammar.empty;
  let msg =
    try Eval.run_toplevel ~src:"x.prs" (Lex.tokenize ~src:"x.prs" "a b c\n"); ""
    with ParseError m -> m
  in
  Alcotest.(check bool) "message names both the line and the source" true
    (let n = String.length msg and s = "(line 1 in x.prs)" in
     let k = String.length s in
     let rec has i = i + k <= n && (String.sub msg i k = s || has (i + 1)) in
     has 0)

(* Regression: without ~src (default ""), the fallback position is unchanged from before P2. *)
let t_error_no_src_unchanged () =
  Eval.reset ();
  Eval.preload_defaults ();
  Grammar.current := Grammar.empty;
  let msg =
    try Eval.run_toplevel (Lex.tokenize "a b c\n"); "" with ParseError m -> m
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

(* Regression: P5 adds a string arm to _exec, alongside Nil/Macro — Macro activation itself must
   stay exactly as before. *)
let t_exec_macro_still_activates () =
  run_src (String.concat "\n" [ "_store M _macro _store DONE 1 _end"; "_exec M"; "" ]);
  Alcotest.(check string) "_exec on a macro still activates it"
    "int:1" (val_str (memv "DONE"))

(* --- _exec on a string: the core of import (ADR 0053) ----------------------
   _exec on a string decodes, tokenizes and drives it live, unit-by-unit — a nested TOP LEVEL,
   not a macro body. That distinction is the whole point: [ensure_body] parses a macro body whole
   under the grammar frozen at first activation (ADR 0031), so a rule installed inside it would
   never apply to the body's own later units. Driving live sidesteps that entirely. *)

let count_sub s sub =
  let n = String.length s and k = String.length sub in
  let rec go i acc = if i + k > n then acc else go (i + 1) (if String.sub s i k = sub then acc + 1 else acc) in
  go 0 0

let exec_str src =
  Eval.reset (); Eval.preload_defaults ();
  Eval.store "SRC" (seq_of_string src);
  Eval.run_toplevel (Lex.tokenize "_exec SRC\n")

let hash_rule =
  (* _add no longer writes back (ADR 0072): store explicitly so LACC still holds the running sum *)
  [ "_store HASH_M _macro _store LACC _add LACC LOP _end"
  ; "_rule 60 _pattern _bind LACC _word # _bind LOP _end HASH_M" ]

(* The core of ADR 0053: a rule installed by an earlier unit of the driven string is already live
   for a LATER unit of that same string — exactly the half a macro-body _exec could never give. *)
let t_exec_string_installs_grammar_live () =
  exec_str (String.concat "\n" (hash_rule @ [ "3 # 4"; "_store LIBSUM LACC"; "" ]));
  Alcotest.(check string) "the later unit already parses under the rule its own earlier unit installed"
    "int:7" (val_str (memv "LIBSUM"))

(* And the installed rule keeps applying afterward to the CALLING stream's own later units —
   behaviour delta 5: dict/grammar/body-id counter are shared state, not stacked/restored. *)
let t_exec_string_grammar_persists_to_caller () =
  Eval.reset (); Eval.preload_defaults ();
  Eval.store "SRC" (seq_of_string (String.concat "\n" (hash_rule @ [ "" ])));
  Eval.run_toplevel (Lex.tokenize (String.concat "\n" [ "_exec SRC"; "5 # 6"; "_store R LACC"; "" ]));
  Alcotest.(check string) "the caller's own later unit uses the rule the exec'd string installed"
    "int:11" (val_str (memv "R"))

(* Regression against double decoration — the reason the driver was split into [drive_located] /
   [Located] / [drive_frame0] in the first place. A RunError raised while driving the string names
   its line AND source (the <_exec KEY> name, ADR 0054's key-not-path decision), and the §10 frame
   chain — rendered by exactly one call to [Frame.context ()] — must appear exactly once: the
   innermost [drive_located] decorates and tags [Located]; the outer drive passes an already-tagged
   [Located] through unchanged rather than decorating it again. *)
let t_exec_string_error_names_source_once () =
  Eval.reset (); Eval.preload_defaults ();
  Eval.store "SRC" (seq_of_string "_add MISSING 1\n");
  let msg =
    try Eval.run_toplevel (Lex.tokenize "_exec SRC\n"); "no error was raised"
    with RunError m -> m
  in
  Alcotest.(check bool) "names the line and the <_exec KEY> source" true
    (contains_sub msg "(line 1 in <_exec SRC>)");
  Alcotest.(check int) "the frame chain appears exactly once (no double decoration)" 1
    (count_sub msg " in top-level")

(* --- _quote: string literals out of the grammar (ADR 0044) ------------------ *)

let quote_prelude =
  String.concat "\n"
    [ "_store NOOP_M _macro _end"
    ; "_rule 95 _pattern _quote _word \" _bind STR _word \" _end _end NOOP_M"
    ; ""
    ]

let run_quote extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (quote_prelude ^ extra))

(* the literal's text, straight out of the dump — [Types.string_of_seq] is the encode direction *)
let quoted src =
  run_quote src;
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
  run_quote "\" \xce\xbb \"";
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
    [ "_store NOOP_M _macro _end"
    ; "_rule 95 _quote _word \" _bind STR _word \" _end   NOOP_M"
    ; "\" hi \""
    ; "" ]));
  match memv "STR" with
  | VSeq (TChar, s) -> Alcotest.(check string) "bare _quote rule captured the text" "hi" (string_of_seq s)
  | v -> Alcotest.failf "STR is not a string (%s)" (val_str v)

let quote_suite =
  [ Alcotest.test_case "content rule: at most one edge space" `Quick t_quote_whitespace
  ; Alcotest.test_case "raw text beats the parsed number" `Quick t_quote_raw_number
  ; Alcotest.test_case "non-ASCII survives" `Quick t_quote_non_ascii
  ; Alcotest.test_case "_quote inside _rep is a BuildError" `Quick t_quote_not_inside_rep
  ; Alcotest.test_case "missing closing delimiter is a ParseError" `Quick t_quote_unterminated
  ; Alcotest.test_case "bare _quote rule (P4) matches end to end" `Quick t_bare_quote_rule_matches
  ]

(* --- the real ProScript: string literals and `/* … */` are RULES -------------
   Everything above runs on a mini prelude; these two run on examples/proscript.prs itself,
   because the claim under test is about that file — the quote and comment delimiters reach
   the language entirely through `_quote`, with no interpreter support at all. *)

let real_proscript =
  let ic = open_in_bin "../examples/proscript.prs" in
  let s = really_input_string ic (in_channel_length ic) in
  close_in ic; s

let run_proscript extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel ~dir:"../examples" (Lex.tokenize (real_proscript ^ "\n" ^ extra))

let t_proscript_string_literal () =
  run_proscript "s = \" Hallo Welt \"\nprint s\n";
  (match memv "s" with
   | VSeq (TChar, sq) ->
       Alcotest.(check string) "the literal round-trips through the ProScript rule"
         "Hallo Welt" (string_of_seq sq)
   | v -> Alcotest.failf "s is not a string (%s)" (val_str v));
  Alcotest.(check string) "…and through ProScript's own print rule"
    "Hallo Welt" (Oracle.dump_trace ())

(* `nop`'s body is empty, so the comment reduces to Nil — and reduces to nothing else:
   the surrounding program is untouched. *)
let t_proscript_block_comment () =
  run_proscript "a = 1\n/* eine ganze Zeile */\nk = /* als Operand */\nb = a + 1\nprint b\n";
  Alcotest.(check string) "a comment expression is nil" "nil" (val_str (memv "k"));
  Alcotest.(check string) "the code around it is unaffected" "int:2" (val_str (memv "b"));
  Alcotest.(check string) "and it prints nothing of its own" "2" (Oracle.dump_trace ())

(* `[ … ]` is an expression WITH a value: LIST_M reduces to LIST, the way IDENT_M reduces to
   ACC. Until this sprint its body was empty — a leftover from `patterns-inline`, where the
   sequence was still inert (ADR 0013) and a result value bought nothing. *)
let t_proscript_list_literal_is_a_value () =
  run_proscript "L = [ 1 , 2 , 3 ]\nn = 0\nfor w in [ 4 , 5 ] do _macro\n  n = n + w\n_end\n";
  (match memv "L" with
   | VSeq (TNil, s) -> Alcotest.(check int) "the literal bound directly" 3 s.len
   | v -> Alcotest.failf "the literal did not bind a sequence (%s)" (val_str v));
  Alcotest.(check string) "…and works straight as an iteration source" "int:9" (val_str (memv "n"))

(* `for … in … do` is a ProScript RULE: `_whilenot0` + `_len` + `_nth`, no opcode of its own. *)
let t_proscript_for_over_list () =
  run_proscript
    "L = [ 10 , 20 , 30 , 40 ]\nsum = 0\nfor x in L do _macro\n  sum = sum + x\n_end\nprint sum\n";
  Alcotest.(check string) "the loop sums the sequence" "int:100" (val_str (memv "sum"));
  Alcotest.(check string) "the loop variable holds the last element" "int:40" (val_str (memv "x"));
  (match memv "L" with
   | VSeq (_, s) ->
       Alcotest.(check (list string)) "the sequence itself is untouched"
         [ "int:10"; "int:20"; "int:30"; "int:40" ]
         (List.map val_str (List.init s.len (fun i -> Types.IntMap.find i s.elems)))
   | v -> Alcotest.failf "L is not a sequence (%s)" (val_str v));
  Alcotest.(check string) "…and only the sum is printed" "100" (Oracle.dump_trace ())

(* ADR 0039's payoff: a string is the char case of a sequence, so the SAME rule iterates it. *)
let t_proscript_for_over_string () =
  run_proscript "n = 0\nfor c in \" Hallo \" do _macro\n  n = n + c\n_end\nprint n\n";
  Alcotest.(check string) "codepoints are ordinary values" "int:496" (val_str (memv "n"));
  Alcotest.(check string) "last codepoint bound" "chr:111" (val_str (memv "c"))

(* An empty sequence runs zero iterations — `_whilenot0` tests before the body. *)
let t_proscript_for_empty () =
  run_proscript "E = [ ]\nn = 0\nfor z in E do _macro\n  n = n + 1\n_end\nprint n\n";
  Alcotest.(check string) "zero iterations" "int:0" (val_str (memv "n"))

(* A scalar has length 1 (ADR 0038), so one iteration starts and `_nth` then rejects it.
   Documented limit, deliberately not caught. *)
let t_proscript_for_scalar () =
  (* the frame chain (ADR 0032) carries ProScript macro ids, so only the reason is asserted *)
  match (try run_proscript "for x in 5 do _macro\n  print x\n_end\n"; None
         with RunError m -> Some m) with
  | Some m ->
      let head = "expected a sequence" in
      Alcotest.(check bool) "for over a scalar dies at _nth" true
        (String.length m >= String.length head
         && String.sub m 0 (String.length head) = head)
  | None -> Alcotest.fail "for over a scalar should have raised"

(* The nud (ADR 0056): `x = _word moin` used to be `ParseError: trailing token "moin"`. It is
   built in rather than a rule, because it must work before any rule exists. *)
let t_proscript_word_nud () =
  run_proscript "x = _word moin\nprint x\n";
  (match memv "x" with
   | VSeq (TChar, s) -> Alcotest.(check string) "the terminal became a string" "moin" (Types.string_of_seq s)
   | v -> Alcotest.failf "_word should bind a string, got %s" (val_str v));
  Alcotest.(check string) "…and prints as one" "moin" (Oracle.dump_trace ())

(* The sprint's acceptance program (T-024), run whole against the real prelude: brainfck.prs is
   the only thing that exercises an unseparated `_rep` of nud rules end to end, and the loop line
   is what ADR 0069 unblocked. Its first two lines load the prelude, which [run_proscript]
   already did — they are dropped, everything else runs verbatim. *)
let brainfck_body =
  let ic = open_in_bin "../examples/brainfck.prs" in
  let s = really_input_string ic (in_channel_length ic) in
  close_in ic;
  match String.split_on_char '
' s with
  | _load :: _exec :: rest -> String.concat "
" rest
  | _ -> Alcotest.fail "examples/brainfck.prs is too short to be the acceptance program"

let t_proscript_brainfck () =
  run_proscript (brainfck_body ^ "
");
  (* Three BF commands per line, each its own unit (ADR 0086): `+ + + + .` = 4 · `> + . < - .`
     = 1 then 3 · then `[ > + + . < - ]` counts cell 0 down from 3, printing cell 1. *)
  Alcotest.(check string) "the acceptance program prints its tape" "4
1
3
3
5
7"
    (Oracle.dump_trace ())

(* ADR 0070: the diagnosis ADR 0064 gave up cannot be bought back even in the narrowest form.
   "A rule never yields a key" looks statically true and is not — a computed lvalue is a real
   capability of the language, not an accident of the hotfix. *)
let t_rule_result_can_be_a_key () =
  run_proscript "_store K _macro NIL_KEY _end
run K = 7
";
  Alcotest.(check string) "the rule expression assigned through to its key" "int:7"
    (val_str (memv "NIL"))

(* End of input is a line end: a `//` comment on the last line needs no trailing newline — the
   REPL never sends one. *)
let t_proscript_comment_at_eof () =
  run_proscript "a = 1 // no newline after this";
  Alcotest.(check string) "the statement before the comment ran" "int:1" (val_str (memv "a"));
  run_proscript "a = 2\n// a last line without newline";
  Alcotest.(check string) "a whole-line comment as the last line" "int:2" (val_str (memv "a"))

(* An explicit `_macro … _end` body passes through whether or not it sits on the brace's line. *)
let t_proscript_body_passthrough_ignores_newlines () =
  run_proscript "M = { _macro _print 7 _end }\nN = {\n  _macro _print 8 _end\n}\n_exec M\n_exec N\n";
  Alcotest.(check (list int)) "both bodies run when executed" [ 7; 8 ] (printed_ints ())

let proscript_suite =
  [ Alcotest.test_case "string literal through ProScript" `Quick t_proscript_string_literal
  ; Alcotest.test_case "a line comment may end the input" `Quick t_proscript_comment_at_eof
  ; Alcotest.test_case "body pass-through ignores surrounding newlines" `Quick t_proscript_body_passthrough_ignores_newlines
  ; Alcotest.test_case "_word binds in expression position" `Quick t_proscript_word_nud
  ; Alcotest.test_case "/* … */ is nil and side-effect free" `Quick t_proscript_block_comment
  ; Alcotest.test_case "a list literal is an expression with a value" `Quick t_proscript_list_literal_is_a_value
  ; Alcotest.test_case "for sums a sequence" `Quick t_proscript_for_over_list
  ; Alcotest.test_case "the same for iterates a string" `Quick t_proscript_for_over_string
  ; Alcotest.test_case "for over an empty sequence" `Quick t_proscript_for_empty
  ; Alcotest.test_case "for over a scalar fails at _nth" `Quick t_proscript_for_scalar
  ; Alcotest.test_case "brainfck.prs runs whole, loop included" `Quick t_proscript_brainfck
  ; Alcotest.test_case "a rule expression may be an lvalue" `Quick t_rule_result_can_be_a_key
  ]

(* ADR 0056/BACKLOG 7: `_word <token>` is one operand carrying that token's text. This is what
   lets the bootstrap loader name a path with no grammar loaded — `"…"` is itself a rule. *)
let t_word_as_core_operand () =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize "_store S _word proscript.prs\n");
  match memv "S" with
  | VSeq (TChar, s) ->
      Alcotest.(check string) "the token's own text" "proscript.prs" (Types.string_of_seq s)
  | v -> Alcotest.failf "_word should bind a string, got %s" (val_str v)

(* A number operand keeps its RAW text: `_word 1.50` is "1.50", not the float's shortest form. *)
let t_word_keeps_raw_text () =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize "_store S _word 1.50\n");
  match memv "S" with
  | VSeq (TChar, s) -> Alcotest.(check string) "raw, not reformatted" "1.50" (Types.string_of_seq s)
  | v -> Alcotest.failf "expected a string, got %s" (val_str v)

(* …but it names no cell, so it is never an lvalue. *)
let t_word_is_not_a_store_target () =
  Eval.reset ();
  Eval.preload_defaults ();
  expect_run (fun () -> Eval.run_toplevel (Lex.tokenize "_store _word foo 1\n"))

let t_word_needs_a_token () =
  Eval.reset ();
  Eval.preload_defaults ();
  (try
     Eval.run_toplevel (Lex.tokenize "_store S _word\n");
     Alcotest.fail "expected a ParseError"
   with ParseError _ -> ())

let run_core src =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize src)

(* Below [Grammar.loosest] a led rule could never fold, so installing one is the error. *)
let t_negative_precedence_rejected () =
  expect_run (fun () -> run_core "_rule _sub 0 5 _pattern _bind A _word ++ _bind B _end _macro _end")

(* `_int`/`_float` read text with the lexer's number grammar (plus a sign), not OCaml's. *)
let t_casts_use_the_number_grammar () =
  run_core "_store A _int _word -42
_store B _float _word 2.5e1
_store C _float _word 0xFF";
  Alcotest.(check string) "signed int" "int:-42" (val_str (memv "A"));
  Alcotest.(check string) "exponent float" "flt:25" (val_str (memv "B"));
  Alcotest.(check string) "hex to float" "flt:255" (val_str (memv "C"));
  List.iter
    (fun src -> expect_run (fun () -> run_core src))
    [ "_int _word 1_000"; "_float _word 0x1p3"; "_float _word nan"; "_int _word 2.5" ]

(* An end-of-line terminal also matches end of input — no trailing newline needed. *)
let t_eol_terminal_at_eof () =
  run_core "_rule 10 _pattern _word say _bind X EOL _end _macro _print X _end
say 5";
  Alcotest.(check (list int)) "the rule matched at end of input" [ 5 ] (printed_ints ())

(* `_del` goes through the dict funnel, so a deleted key loses its read origin too. *)
let t_del_clears_origin () =
  run_core "_store K 1";
  Hashtbl.replace Build.origin "K" "some/path";
  Eval.run_toplevel (Lex.tokenize "_del K");
  Alcotest.(check bool) "origin dropped" false (Hashtbl.mem Build.origin "K");
  Alcotest.(check bool) "key dropped" false (Hashtbl.mem Build.mem "K")

(* EBNF pattern layer (spec_ebnf-patterns.md): a raw slot keeps a bare word as its key, so the
   tests stash keys through this rule. *)
let raw_rule = "_rule 51 _pattern _word raw _bindraw RV _word as _bindkey RT _end _macro _store _get RT RV _end
"
let pat_str k = Oracle.value_str (memv k)

let t_bindraw_keeps_the_key () =
  run_core (raw_rule ^ "raw FOO as A
raw _word str as B
_store X 5
raw X as C");
  Alcotest.(check string) "a bare word binds as its key" "key = FOO" (pat_str "A");
  Alcotest.(check string) "a value binds as itself" "string = str" (pat_str "B");
  Alcotest.(check string) "a bound key is not dereffed either" "key = X" (pat_str "C")

let t_sequence_and_key_elements () =
  run_core (raw_rule
    ^ "raw ACC as K
_store L _append _append _append EMPTY_LIST _word a _bindkey X _pattern _word b _end
"
    ^ "_store P _pattern L _word c K _end
_store E _pattern EMPTY_LIST _word d _end");
  Alcotest.(check string) "a list splices, a key value is a plain slot"
    "pattern = [ _word a _bindkey key@X _word b _word c _bind nil@ACC ]" (pat_str "P");
  Alcotest.(check string) "the empty list contributes nothing" "pattern = [ _word d ]" (pat_str "E")

let t_collect_raw_builds_a_pattern () =
  run_core (raw_rule
    ^ "_rule 52 _pattern _word cr _rep _collect _bindraw E _end _word ; _end _macro _pattern E _end _end
"
    ^ "_store P cr A _word b _pattern _word c _end ;");
  Alcotest.(check string) "collected raw elements become one pattern"
    "pattern = [ _bind nil@A _word b _word c ]" (pat_str "P")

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
  run_core "_rule 50 _pattern _word zz _rep _word a _end _word yy _end _macro _store HIT 1 _end
zz a a a yy
zz yy";
  Alcotest.(check string) "a slot-free _rep matches its terminals" "int:1" (val_str (memv "HIT"));
  (* a terminal-led _rep ending the pattern stops at a line that does not start with its lead *)
  run_core "_rule 50 _pattern _word beep _rep _word ! _end _end _macro _store B 1 _end
beep ! !
_store C 2";
  Alcotest.(check string) "the next line is its own unit" "int:2" (val_str (memv "C"))

(* ADR 0099: a relative path resolves against the directory of the file being driven, so a file
   read and _exec'd loads its own neighbours; with no file behind the stream, the cwd. *)
let t_read_resolves_against_the_running_file () =
  let dir = Filename.concat (Filename.get_temp_dir_name ()) "protos_t0099" in
  (try Sys.mkdir dir 0o755 with Sys_error _ -> ());
  let put f s = let oc = open_out_bin (Filename.concat dir f) in output_string oc s; close_out oc in
  put "lib.prs" "_read NEIGHBOUR _word data.txt
";
  put "data.txt" "hi";
  let lib = String.map (fun c -> if c = '\\' then '/' else c) (Filename.concat dir "lib.prs") in
  run_core ("_store P _word " ^ lib ^ "
_read L P
_exec L");
  Alcotest.(check string) "the neighbour of lib.prs" "string = hi" (Oracle.value_str (memv "NEIGHBOUR"));
  run_core "_store X 1";
  Alcotest.(check bool) "the base is gone once the stream ends" true (!Eval.base_dir = None)

let eval_suite =
  [ Alcotest.test_case "coerce table" `Quick t_coerce
  ; Alcotest.test_case "_bindraw keeps a bare word as its key" `Quick t_bindraw_keeps_the_key
  ; Alcotest.test_case "a list splices and a key value is a slot" `Quick t_sequence_and_key_elements
  ; Alcotest.test_case "collected raw elements build one pattern" `Quick t_collect_raw_builds_a_pattern
  ; Alcotest.test_case "_bind* _get names the slot at eval" `Quick t_slot_named_at_eval
  ; Alcotest.test_case "a _rep body may be terminals only" `Quick t_terminal_only_rep
  ; Alcotest.test_case "a relative path resolves against the running file" `Quick
      t_read_resolves_against_the_running_file
  ; Alcotest.test_case "a negative rule precedence is rejected" `Quick t_negative_precedence_rejected
  ; Alcotest.test_case "_int/_float use the number grammar" `Quick t_casts_use_the_number_grammar
  ; Alcotest.test_case "an EOL terminal matches end of input" `Quick t_eol_terminal_at_eof
  ; Alcotest.test_case "_del drops the read origin" `Quick t_del_clears_origin
  ; Alcotest.test_case "_word is a core operand" `Quick t_word_as_core_operand
  ; Alcotest.test_case "_word keeps a number's raw text" `Quick t_word_keeps_raw_text
  ; Alcotest.test_case "_word is not a store target" `Quick t_word_is_not_a_store_target
  ; Alcotest.test_case "_word needs exactly one token" `Quick t_word_needs_a_token
  ; Alcotest.test_case "coerce/tag sequence (TSeq)" `Quick t_coerce_list
  ; Alcotest.test_case "ttag is parametric" `Quick t_ttag_parametric
  ; Alcotest.test_case "coerce/tag codepoint (TChar)" `Quick t_coerce_char
  ; Alcotest.test_case "opt present binds slot" `Quick t_opt_present
  ; Alcotest.test_case "opt absent binds Nil" `Quick t_opt_absent
  ; Alcotest.test_case "scalar-position _collect present ⇒ one-element sequence" `Quick
      t_scalar_collect_present
  ; Alcotest.test_case "scalar-position _collect absent ⇒ empty sequence" `Quick
      t_scalar_collect_absent
  ; Alcotest.test_case "two collect slots sharing dst concatenate in pattern order" `Quick
      t_collect_concat_by_dst
  ; Alcotest.test_case "rep collects N elements" `Quick t_rep_many
  ; Alcotest.test_case "rep collects 1 element" `Quick t_rep_one
  ; Alcotest.test_case "rep empty list" `Quick t_rep_empty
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
  ; Alcotest.test_case "_exec on a string installs a rule its own later unit uses" `Quick
      t_exec_string_installs_grammar_live
  ; Alcotest.test_case "_exec on a string: the rule persists to the caller stream" `Quick
      t_exec_string_grammar_persists_to_caller
  ; Alcotest.test_case "_exec on a string: error names line+source, frame chain once" `Quick
      t_exec_string_error_names_source_once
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
  ; Alcotest.test_case "sequence: value semantics" `Quick t_seq_value_semantics
  ; Alcotest.test_case "sequence: bounds + non-sequence" `Quick t_seq_bounds
  ; Alcotest.test_case "nested sequence (listof listof value)" `Quick t_nested_sequence
  ; Alcotest.test_case "type_id: leaf value forms" `Quick t_type_id_leaves
  ; Alcotest.test_case "type_id: sequences, incl. the recursive case" `Quick t_type_id_sequences
  ; Alcotest.test_case "_typeof leaves its operand untouched" `Quick
      t_typeof_leaves_src_untouched
  ; Alcotest.test_case "_typeof on a _bindkey slot answers key, not the pointee" `Quick
      t_typeof_on_bound_key_answers_key
  ; Alcotest.test_case "_typeof's old 2-operand form is a ParseError" `Quick
      t_typeof_old_two_operand_form_is_error
  ; Alcotest.test_case "bare _typeof parses and evaluates" `Quick
      t_typeof_bare_form_parses_and_evaluates
  ; Alcotest.test_case "_input's old 1-operand form is a ParseError" `Quick
      t_input_old_one_operand_form_is_error
  ; Alcotest.test_case "_collect not followed by a _bind* keyword is a BuildError" `Quick
      t_collect_without_bind_kw_is_build_error
  ; Alcotest.test_case "_collect _binddefer: each iteration binds a separately deferred macro" `Quick
      t_collect_binddefer_distinct_per_iteration
  ; Alcotest.test_case "string is the char case of a sequence" `Quick t_string_is_a_sequence
  ; Alcotest.test_case "string element type is enforced" `Quick t_string_element_type_is_checked
  ; Alcotest.test_case "string encodes non-ASCII as UTF-8" `Quick t_string_non_ascii
  ; Alcotest.test_case "char arithmetic result forms" `Quick t_char_arith_table
  ; Alcotest.test_case "char arithmetic range" `Quick t_char_arith_out_of_range
  ; Alcotest.test_case "char nth/typeof/dump" `Quick t_char_nth_typeof
  ; Alcotest.test_case "char as index" `Quick t_char_index
  ; Alcotest.test_case "char oracle" `Quick t_char_oracle
  ; Alcotest.test_case "_char cast and _int/_float on chars" `Quick t_char_cast
  ; Alcotest.test_case "EMPTY_STRING / EMPTY_LIST preset keys" `Quick t_empty_preset_keys
  ; Alcotest.test_case "arithmetic names both sorts" `Quick t_sort_naming_error
  ; Alcotest.test_case "_float in operand position" `Quick t_cast_float
  ; Alcotest.test_case "_int truncates toward zero" `Quick t_cast_int_truncates_toward_zero
  ; Alcotest.test_case "_int on a string" `Quick t_cast_int_from_string
  ; Alcotest.test_case "_float on a string" `Quick t_cast_float_from_string
  ; Alcotest.test_case "_int on an unconvertible string names the text" `Quick
      t_cast_int_from_bad_string_names_the_text
  ; Alcotest.test_case "the f-opcodes are gone" `Quick t_f_opcodes_are_gone
  ; Alcotest.test_case "_write/_read file round-trip (incl. multibyte)" `Quick t_file_roundtrip
  ; Alcotest.test_case "_read on a missing path names it in the error" `Quick
      t_file_read_missing_names_the_path
  ; Alcotest.test_case "_exec names the file its text was read from" `Quick t_exec_names_the_source_file
  ; Alcotest.test_case "…and drops that name when the key is rewritten" `Quick t_exec_source_name_is_not_stale
  ; Alcotest.test_case "_read/_write with a non-string path is a RunError" `Quick
      t_file_non_string_path_is_run_error
  ; Alcotest.test_case "_write with a non-string value is a RunError" `Quick
      t_file_non_string_content_is_run_error
  ; Alcotest.test_case "precedence + aliasing" `Quick t_precedence_eval
  ; Alcotest.test_case "recursion via one-shot _whilenot0" `Quick t_recursion
  ; Alcotest.test_case "depth limit" `Quick t_depth_limit
  ; Alcotest.test_case "drive_frame0 persistence (REPL core)" `Quick t_drive_persistence
  ; Alcotest.test_case "_whilenot0: 0 iterations" `Quick t_whilenz_zero_iterations
  ; Alcotest.test_case "_whilenot0: n iterations" `Quick t_whilenz_n_iterations
  ; Alcotest.test_case "_whilenot0: break via condition-key write" `Quick t_whilenz_break
  ; Alcotest.test_case "nested loops: inner does not end outer" `Quick t_nested_loops_independent
  ; Alcotest.test_case "_whileneg: boundaries at 0/negative/positive" `Quick t_whilelz_boundaries
  ; Alcotest.test_case "loop condition must be numeric ⇒ RunError" `Quick t_loop_condition_not_numeric
  ; Alcotest.test_case "loop-body macro operand is build-once" `Quick t_loop_body_build_once
  ]

(* --- oracle: dict / trace / parse dumps (§8) ------------------------------- *)

let t_dict_sorted_typed () =
  Eval.reset ();
  Eval.store "ACC" (Val (Int 4));
  Eval.store "K" (Key "ACC");
  Eval.store "NIL" Nil;
  Alcotest.(check string) "keys sorted, value/key/nil typed"
    "ACC : value = 4\nK : key = ACC\nNIL : nil"
    (Oracle.dump_dict ())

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
  Eval.store "ADD_M" (Macro { id = 3; toks = []; cap = g; parse = None });
  Alcotest.(check string) "macro identity form (§8)"
    "ADD_M : macro#3 cap=v7"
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
  Alcotest.(check string) "trace is print order, one per line" "2\n1\n0" (Oracle.dump_trace ())

let t_node_str () =
  Alcotest.(check string) "lit/key/rule node dump"
    "(rule + (lit 3) (key a))"
    (Oracle.node_str
       (let s t = { typ = t; dst = "x"; collect = false; mode = Plain } in
        NRule
          ( { prec = 60; right = false; role = Led; head = "+"; pattern = []; is_unit = false; rv = 0;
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

let oracle_suite =
  [ Alcotest.test_case "dict sorted + typed" `Quick t_dict_sorted_typed
  ; Alcotest.test_case "float dump is exact" `Quick t_float_dump_is_exact
  ; Alcotest.test_case "pattern dump names slot keywords" `Quick t_pattern_dump_names_slot_keywords
  ; Alcotest.test_case "dict float marker" `Quick t_dict_float
  ; Alcotest.test_case "dict macro identity" `Quick t_dict_macro
  ; Alcotest.test_case "dict list (VList)" `Quick t_dict_list
  ; Alcotest.test_case "trace emission order" `Quick t_trace_order
  ; Alcotest.test_case "node dump" `Quick t_node_str
  ; Alcotest.test_case "bind reads before writes" `Quick t_bind_reads_before_writes
  ; Alcotest.test_case "print streams before error" `Quick t_print_streams_before_error
  ]

(* --- rule groups: shape, active group, install-time conflicts ---------------- *)

let gslot ?(mode = Plain) ?(collect = false) ?(typ = TNil) dst = PSlot { typ; dst; collect; mode }
let grule ?(prec = 50) ?(role = Nud) head pattern : rule =
  { prec; right = false; role; head; pattern; is_unit = false; rv = 0; macro = Nil }

let t_same_shape () =
  let base = grule "f" [ PTerm "f"; gslot "A"; PTerm ")" ] in
  Alcotest.(check bool) "dst and typ are ignored" true
    (Grammar.same_shape base (grule "f" [ PTerm "f"; gslot ~typ:TKey "Z"; PTerm ")" ]));
  Alcotest.(check bool) "prec is ignored" true (Grammar.same_shape base { base with prec = 7 });
  Alcotest.(check bool) "mode counts" false
    (Grammar.same_shape base (grule "f" [ PTerm "f"; gslot ~mode:Defer "A"; PTerm ")" ]));
  Alcotest.(check bool) "collect counts" false
    (Grammar.same_shape base (grule "f" [ PTerm "f"; gslot ~collect:true "A"; PTerm ")" ]));
  Alcotest.(check bool) "terminals count" false
    (Grammar.same_shape base (grule "f" [ PTerm "f"; gslot "A"; PTerm "]" ]));
  Alcotest.(check bool) "structure counts" false
    (Grammar.same_shape base (grule "f" [ PTerm "f"; POpt [ gslot "A" ]; PTerm ")" ]));
  Alcotest.(check bool) "role counts" false (Grammar.same_shape base { base with role = Led });
  Alcotest.(check bool) "_opt bodies are compared" false
    (Grammar.same_shape (grule "f" [ PTerm "f"; POpt [ PTerm "x" ] ])
       (grule "f" [ PTerm "f"; POpt [ PTerm "y" ] ]))

let t_active () =
  let a = grule ~prec:1 "f" [ PTerm "f" ] and a' = grule ~prec:2 "f" [ PTerm "f" ] in
  let b = grule "f" [ PTerm "f"; gslot "X" ] in
  Alcotest.(check (list int)) "youngest of a shape wins, others join, order kept" [ 2; 50 ]
    (List.map (fun r -> r.prec) (Grammar.active [ a'; b; a ]));
  Alcotest.(check int) "empty" 0 (List.length (Grammar.active []))

let t_install_stamps_rv () =
  let g = Grammar.install Grammar.empty (grule "f" [ PTerm "f" ]) in
  let g = Grammar.install g (grule "g" [ PTerm "g" ]) in
  match (Grammar.find_nud g "f", Grammar.find_nud g "g") with
  | [ f ], [ g' ] ->
      Alcotest.(check (pair int int)) "rv is the version the install created" (1, 2) (f.rv, g'.rv)
  | _ -> Alcotest.fail "expected one rule per head"

let t_shadow_and_join_in_grammar () =
  let g = Grammar.install Grammar.empty (grule ~prec:1 "f" [ PTerm "f" ]) in
  let g = Grammar.install g (grule ~prec:2 "f" [ PTerm "f" ]) in
  Alcotest.(check int) "same shape: one active rule" 1 (List.length (Grammar.find_nud g "f"));
  let g = Grammar.install g (grule "f" [ PTerm "f"; gslot "X" ]) in
  Alcotest.(check int) "different shape joins" 2 (List.length (Grammar.find_nud g "f"))

(* --- conflicts: the younger rule wins, through `_rule` ------------------------ *)

let rule_src ?(prec = 10) src = ignore (eb (Printf.sprintf "_rule %d %s M" prec src))
let groups_fresh () = fresh (); ignore (eb "_store M _macro _end")

(* [first] is installed, then [second]: the younger wins the conflict and is the only active rule *)
let younger_only ?(head = "[") name first second =
  groups_fresh ();
  rule_src ~prec:10 first;
  rule_src ~prec:11 second;
  Alcotest.(check (list int)) (name ^ ": only the younger rule is active") [ 11 ]
    (List.map (fun r -> r.prec) (Grammar.find_nud !Grammar.current head))

let t_group_getter_setter_joins () =
  groups_fresh ();
  rule_src ~prec:92 "_pattern _bind L _word [ _bind I _word ] _end";
  rule_src ~prec:45 "_pattern _bind L _word [ _bind I _word ] _word = _bind V _end";
  Alcotest.(check int) "led getter and setter coexist" 2
    (List.length (Grammar.find_led !Grammar.current "["));
  rule_src "_pattern _word ( _bind A _word ) _end";
  rule_src "_pattern _word ( _bind A _word ) _word , _bind B _end";
  Alcotest.(check int) "so do nud rules" 2 (List.length (Grammar.find_nud !Grammar.current "("))

let t_group_redefinition_shadows () =
  groups_fresh ();
  rule_src ~prec:60 "_pattern _bind A _word + _bind B _end";
  rule_src ~prec:99 "_pattern _bind X _word + _bind Y _end";
  match Grammar.find_led !Grammar.current "+" with
  | [ r ] -> Alcotest.(check int) "the younger rule is the group" 99 r.prec
  | l -> Alcotest.failf "expected one active rule, got %d" (List.length l)

let t_install_rule_returns_stamped () =
  groups_fresh ();
  let v = !Grammar.current.v in
  let r =
    Build.install_rule ~right:false ~prec:5 (eb "_pattern _word w _end") (eb "_store M2 _macro _end")
  in
  Alcotest.(check int) "returned rule carries the new version" (v + 1) r.rv

let t_conflict_two_slot_rests () =
  younger_only "slot-led rests" "_pattern _word [ _bind A _end" "_pattern _word [ _binddefer B _end"

let t_conflict_opt_at_divergence () =
  younger_only "_opt" "_pattern _word [ _bind A _word ] _end" "_pattern _word [ _opt _word x _end _end";
  younger_only "_rep" "_pattern _word [ _word a _end" "_pattern _word [ _rep _collect _bind A _end _end"

let t_conflict_shared_slot_prec () =
  younger_only ~head:"f" "precedence" "_pattern _word f _bind X _bind Y _end"
    "_pattern _word f _bind X _bind Y _word z _end";
  younger_only ~head:"f" "unanchored before a slot-led tail" "_pattern _word f _bind X _end"
    "_pattern _word f _bind X _bind Y _end"

(* A divergence right behind a shared slot reads like an `_opt` there: led by terminals and the
   pattern end, it anchors the slot for every candidate, so neither precedence nor FOLLOW differ. *)
let t_divergence_anchors_shared_slot () =
  let both name first second head =
    groups_fresh ();
    rule_src ~prec:10 first;
    rule_src ~prec:11 second;
    Alcotest.(check int) (name ^ ": both rules active") 2
      (List.length (Grammar.find_nud !Grammar.current head))
  in
  both "end vs terminal" "_pattern _word [ _bind A _end" "_pattern _word [ _bind A _word ] _end" "[";
  both "two terminals" "_pattern _word f _bind X _word ; _word a _end"
    "_pattern _word f _bind X _word : _word b _end" "f";
  groups_fresh ();
  rule_src ~prec:100 "_pattern _word if _bind C _word then _bind T _end";
  rule_src ~prec:100 "_pattern _word if _bind C _word then _bind T _word else _bind F _end";
  let chosen = function
    | NRule (r, _) -> List.length r.pattern
    | NCore _ | NLit _ | NKey _ | NBuild _ -> 0
  in
  Alcotest.(check (list int)) "if beside if-else, each line picks its own" [ 6; 4; 6 ]
    (List.map chosen (units_with !Grammar.current "if 1 then 2 else 3\nif 1 then 2\nif 0 then 4\nelse 6"))

let t_conflict_unit_marks () =
  younger_only ~head:"u" "_unit" "_unit _pattern _word u _end" "_pattern _word u _word v _end"

let t_conflict_same_terminal_two_elements () =
  younger_only ~head:"q" "terminal vs quote" "_pattern _word q _word ' _end"
    "_pattern _word q _quote _word ' _bind S _word ' _end _end"

let t_conflict_older_returns_when_younger_gone () =
  (* the older rule is only shadowed: it stays in the history, so a grammar without the younger
     one (package 3's removal) has it active again *)
  groups_fresh ();
  rule_src ~prec:10 "_pattern _word [ _bind A _end";
  let before = !Grammar.current in
  rule_src ~prec:11 "_pattern _word [ _binddefer B _end";
  Alcotest.(check int) "history keeps both" 2
    (List.length (StrMap.find "[" !Grammar.current.nud));
  Alcotest.(check (list int)) "older grammar still has the older rule" [ 10 ]
    (List.map (fun r -> r.prec) (Grammar.find_nud before "["))

let t_conflict_legal_divergences () =
  groups_fresh ();
  rule_src "_pattern _word h _word a _end";
  rule_src "_pattern _word h _word b _end";
  rule_src "_pattern _word h _bind X _end";
  rule_src "_pattern _word h _end";
  Alcotest.(check int) "terminals, one slot-led rest and the end coexist" 4
    (List.length (Grammar.find_nud !Grammar.current "h"))


(* --- lockstep parsing: the chosen rule of a group (spec_rule-groups.md) ------- *)

(* the chosen rule's precedence, then the tree: which rule was taken and what it bound *)
let gp src =
  match Parse.parse_expr !Grammar.current (Lex.tokenize src) with
  | NRule (r, _) as n -> Printf.sprintf "%d %s" r.prec (node_str n)
  | n -> node_str n

let t_lockstep_distinct_terminals () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _word a _end";
  rule_src ~prec:2 "_pattern _word h _word b _end";
  Alcotest.(check (list string)) "nud: the next token selects" [ "1 (h)"; "2 (h)" ] [ gp "h a"; gp "h b" ];
  groups_fresh ();
  rule_src ~prec:11 "_pattern _bind L _word o _word a _end";
  rule_src ~prec:12 "_pattern _bind L _word o _word b _end";
  Alcotest.(check (list string)) "led: the next token selects" [ "11 (o x)"; "12 (o x)" ]
    [ gp "x o a"; gp "x o b" ]

let t_lockstep_end_vs_terminal () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _end";
  rule_src ~prec:2 "_pattern _word h _word x _end";
  Alcotest.(check (list string)) "nud: continue iff the terminal follows" [ "1 (h)"; "2 (h)" ]
    [ gp "h"; gp "h x" ];
  Alcotest.(check string) "also across a newline, like a terminal-led _opt" "2 (h)" (gp "h
x");
  groups_fresh ();
  rule_src ~prec:11 "_pattern _bind L _word o _end";
  rule_src ~prec:12 "_pattern _bind L _word o _word x _end";
  Alcotest.(check (list string)) "led: continue iff the terminal follows" [ "11 (o y)"; "12 (o y)" ]
    [ gp "y o"; gp "y o x" ]

let t_lockstep_slot_led_rest () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _end";
  rule_src ~prec:2 "_pattern _word h _word a _end";
  rule_src ~prec:3 "_pattern _word h _bind X _end";
  rule_src ~prec:9 "_pattern _word ( _bind A _word ) _end";
  Alcotest.(check (list string)) "nud: terminal first, then the slot branch, else the end"
    [ "1 (h)"; "2 (h)"; "3 (h 5)" ] [ gp "h"; gp "h a"; gp "h 5" ];
  Alcotest.(check string) "the FOLLOW on pending closes the slot branch" "9 (( (h))" (gp "( h )");
  groups_fresh ();
  rule_src ~prec:11 "_pattern _bind L _word o _end";
  rule_src ~prec:12 "_pattern _bind L _word o _word a _end";
  rule_src ~prec:13 "_pattern _bind L _word o _bind X _end";
  Alcotest.(check (list string)) "led: terminal first, then the slot branch, else the end"
    [ "11 (o y)"; "12 (o y)"; "13 (o y 5)" ] [ gp "y o"; gp "y o a"; gp "y o 5" ]

let t_lockstep_no_branch () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _word a _end";
  rule_src ~prec:2 "_pattern _word h _word b _end";
  let err src =
    match gp src with
    | exception ParseError m -> m
    | s -> Alcotest.failf "expected ParseError, parsed %s" s
  in
  Alcotest.(check string) "names the expected terminals, youngest rule first" "expected \"b\" or \"a\"" (err "h c");
  Alcotest.(check string) "also at the end of the unit" "expected \"b\" or \"a\"" (err "h")

let t_lockstep_shared_slot () =
  groups_fresh ();
  rule_src ~prec:92 "_pattern _bind L _word [ _bind I _word ] _end";
  rule_src ~prec:45 "_pattern _bindkey V _word [ _bind I _word ] _word = _bind X _end";
  rule_src ~prec:60 "_pattern _bind A _word + _bind B _end";
  Alcotest.(check (list string)) "the shared index is parsed once, the rest per rule"
    [ "92 ([ a 1)"; "45 ([ a 1 2)"; "45 ([ a (+ 1 2) 3)" ]
    [ gp "a [ 1 ]"; gp "a [ 1 ] = 2"; gp "a [ 1 + 2 ] = 3" ];
  Alcotest.(check string) "a newline before the terminal continues the choice" "45 ([ a 1 2)"
    (gp "a [ 1 ]
= 2");
  Alcotest.(check string) "the chosen rule's lead judges the left operand" "92 ([ 5 1)" (gp "5 [ 1 ]");
  expect_parse (fun () -> gp "5 [ 1 ] = 2")

let t_lockstep_chosen_types () =
  groups_fresh ();
  rule_src ~prec:1 "_pattern _word h _bind X _word ; _end";
  rule_src ~prec:2 "_pattern _word h _bindkey X _word ; _word b _end";
  Alcotest.(check string) "a value binds the _bind rule" "1 (h 5)" (gp "h 5 ;");
  Alcotest.(check string) "a key binds the _bindkey rule" "2 (h k)" (gp "h k ; b");
  expect_parse (fun () -> gp "h 5 ; b")

let t_lockstep_precedence_veto () =
  groups_fresh ();
  rule_src ~prec:92 "_pattern _bind L _word [ _bind I _word ] _end";
  rule_src ~prec:45 "_pattern _bindkey V _word [ _bind I _word ] _word = _bind X _end";
  rule_src ~prec:60 "_pattern _bind A _word + _bind B _end";
  ignore (eb "_ruleright 10 _pattern _bindkey VAR _word = _bind VAL _end M");
  Alcotest.(check string) "the group folds by its maximum: the getter fits under +" "60 (+ x ([ a 1))"
    (gp "x + a [ 1 ]");
  (match gp "x + a [ 1 ] = 2" with
   | exception ParseError m ->
       Alcotest.(check string) "the veto names the operator" "\"[ … =\" binds looser than the enclosing operator" m
   | s -> Alcotest.failf "expected the veto, parsed %s" s);
  Alcotest.(check string) "under a looser context the setter is fine" "10 (= y ([ a 1 2))"
    (gp "y = a [ 1 ] = 2")

(* --- rule values and _unrule ------------------------------------------------- *)

let t_remove_reveals_shadowed () =
  let a = grule ~prec:1 "f" [ PTerm "f" ] and b = grule ~prec:2 "f" [ PTerm "f" ] in
  let g = Grammar.install (Grammar.install Grammar.empty a) b in
  let young = List.hd (Grammar.find_nud g "f") in
  (match Grammar.remove g young with
   | Some g' ->
       Alcotest.(check (list int)) "the shadowed rule is active again" [ 1 ]
         (List.map (fun r -> r.prec) (Grammar.find_nud g' "f"));
       Alcotest.(check int) "removal is a new version" (g.v + 1) g'.v
   | None -> Alcotest.fail "expected the rule to be removed");
  Alcotest.(check int) "the old version is untouched" 1 (List.length (Grammar.find_nud g "f"))

let t_remove_reveals_conflict_shadowed () =
  let a = grule ~prec:1 "f" [ PTerm "f"; gslot "X" ] in
  let b = grule ~prec:2 "f" [ PTerm "f"; gslot ~mode:Defer "X" ] in
  let g = Grammar.install (Grammar.install Grammar.empty a) b in
  Alcotest.(check (list int)) "the younger wins the conflict" [ 2 ]
    (List.map (fun r -> r.prec) (Grammar.find_nud g "f"));
  match Grammar.remove g (List.hd (Grammar.find_nud g "f")) with
  | Some g' ->
      Alcotest.(check (list int)) "the conflict-shadowed rule returns" [ 1 ]
        (List.map (fun r -> r.prec) (Grammar.find_nud g' "f"))
  | None -> Alcotest.fail "expected the rule to be removed"

let t_remove_overload_alternative () =
  let a = grule ~prec:1 "f" [ PTerm "f" ] and b = grule ~prec:2 "f" [ PTerm "f"; PTerm "x" ] in
  let g = Grammar.install (Grammar.install Grammar.empty a) b in
  Alcotest.(check int) "both alternatives active" 2 (List.length (Grammar.find_nud g "f"));
  match Grammar.remove g (List.hd (Grammar.find_nud g "f")) with
  | Some g' ->
      Alcotest.(check (list int)) "only that alternative goes" [ 1 ]
        (List.map (fun r -> r.prec) (Grammar.find_nud g' "f"))
  | None -> Alcotest.fail "expected the rule to be removed"

let t_remove_not_installed () =
  let g = Grammar.install Grammar.empty (grule "f" [ PTerm "f" ]) in
  let r = List.hd (Grammar.find_nud g "f") in
  Alcotest.(check bool) "unknown rule" true (Grammar.remove Grammar.empty r = None);
  match Grammar.remove g r with
  | Some g' -> Alcotest.(check bool) "removed twice" true (Grammar.remove g' r = None)
  | None -> Alcotest.fail "expected the rule to be removed"

let t_rule_yields_rule () =
  groups_fresh ();
  ignore (eb "_store R _rule 10 _pattern _word zz _end M");
  (match memv "R" with
   | RuleV r ->
       Alcotest.(check string) "dump line" (Printf.sprintf "rule@v%d nud \"zz\"" r.rv) (Oracle.value_str (RuleV r))
   | v -> Alcotest.failf "expected a rule, got %s" (val_str v));
  Alcotest.(check string) "_typeof answers 8" "int:8" (val_str (eb "_typeof R"));
  ignore (eb "_store R2 _ruleright 5 _pattern _bind A _word zz2 _bind B _end M");
  match memv "R2" with
  | RuleV r -> Alcotest.(check string) "led dump" (Printf.sprintf "rule@v%d led \"zz2\"" r.rv) (Oracle.value_str (RuleV r))
  | v -> Alcotest.failf "expected a rule, got %s" (val_str v)

let t_unrule_removes () =
  groups_fresh ();
  ignore (eb "_store R _rule 10 _pattern _word zz _end M");
  Alcotest.(check int) "installed" 1 (List.length (Grammar.find_nud !Grammar.current "zz"));
  Alcotest.(check string) "_unrule yields nil" "nil" (val_str (eb "_unrule R"));
  Alcotest.(check int) "gone" 0 (List.length (Grammar.find_nud !Grammar.current "zz"))

let t_unrule_reveals_shadowed () =
  groups_fresh ();
  ignore (eb "_store R1 _rule 1 _pattern _word zz _end M");
  ignore (eb "_store R2 _rule 2 _pattern _word zz _end M");
  ignore (eb "_unrule R2");
  Alcotest.(check (list int)) "the older rule is back" [ 1 ]
    (List.map (fun r -> r.prec) (Grammar.find_nud !Grammar.current "zz"))

let t_unrule_twice_and_non_rule () =
  groups_fresh ();
  ignore (eb "_store R _rule 10 _pattern _word zz _end M");
  ignore (eb "_unrule R");
  expect_run (fun () -> eb "_unrule R");
  expect_run (fun () -> eb "_unrule 5");
  expect_run (fun () -> eb "_unrule M")

let t_unrule_cap_keeps_rule () =
  groups_fresh ();
  ignore (eb "_store M _macro _store HIT 1 _end");
  ignore (eb "_store R _rule 10 _pattern _word zz _end M");
  ignore (eb "_store C _macro zz _end");
  ignore (eb "_unrule R");
  ignore (eb "_store HIT 0");
  ignore (eb "_exec C");
  Alcotest.(check string) "the macro's captured grammar still has the rule" "int:1" (val_str (memv "HIT"))

let groups_suite =
  [ Alcotest.test_case "same_shape" `Quick t_same_shape
  ; Alcotest.test_case "active: youngest per shape" `Quick t_active
  ; Alcotest.test_case "install stamps rv" `Quick t_install_stamps_rv
  ; Alcotest.test_case "shadow and join in the grammar" `Quick t_shadow_and_join_in_grammar
  ; Alcotest.test_case "getter and setter join" `Quick t_group_getter_setter_joins
  ; Alcotest.test_case "a redefinition shadows" `Quick t_group_redefinition_shadows
  ; Alcotest.test_case "install_rule returns the stamped rule" `Quick t_install_rule_returns_stamped
  ; Alcotest.test_case "conflict, younger wins: two slot-led rests" `Quick t_conflict_two_slot_rests
  ; Alcotest.test_case "conflict, younger wins: _opt/_rep at divergence" `Quick t_conflict_opt_at_divergence
  ; Alcotest.test_case "conflict, younger wins: shared slot precedence" `Quick t_conflict_shared_slot_prec
  ; Alcotest.test_case "a divergence anchors the shared slot before it" `Quick t_divergence_anchors_shared_slot
  ; Alcotest.test_case "conflict, younger wins: mixed _unit marks" `Quick t_conflict_unit_marks
  ; Alcotest.test_case "conflict, younger wins: one terminal, two elements" `Quick
      t_conflict_same_terminal_two_elements
  ; Alcotest.test_case "legal divergences" `Quick t_conflict_legal_divergences
  ; Alcotest.test_case "a conflict-shadowed rule stays in the history" `Quick
      t_conflict_older_returns_when_younger_gone
  ; Alcotest.test_case "lockstep: distinct terminals" `Quick t_lockstep_distinct_terminals
  ; Alcotest.test_case "lockstep: pattern end vs terminal" `Quick t_lockstep_end_vs_terminal
  ; Alcotest.test_case "lockstep: slot-led rest" `Quick t_lockstep_slot_led_rest
  ; Alcotest.test_case "lockstep: no branch matches" `Quick t_lockstep_no_branch
  ; Alcotest.test_case "lockstep: shared slot prefix" `Quick t_lockstep_shared_slot
  ; Alcotest.test_case "lockstep: chosen rule's types" `Quick t_lockstep_chosen_types
  ; Alcotest.test_case "lockstep: precedence veto" `Quick t_lockstep_precedence_veto
  ; Alcotest.test_case "remove: shadowed rule revealed" `Quick t_remove_reveals_shadowed
  ; Alcotest.test_case "remove: conflict-shadowed rule revealed" `Quick t_remove_reveals_conflict_shadowed
  ; Alcotest.test_case "remove: overload alternative only" `Quick t_remove_overload_alternative
  ; Alcotest.test_case "remove: not installed" `Quick t_remove_not_installed
  ; Alcotest.test_case "_rule yields a rule value" `Quick t_rule_yields_rule
  ; Alcotest.test_case "_unrule removes" `Quick t_unrule_removes
  ; Alcotest.test_case "_unrule reveals a shadowed rule" `Quick t_unrule_reveals_shadowed
  ; Alcotest.test_case "_unrule twice / non-rule raises" `Quick t_unrule_twice_and_non_rule
  ; Alcotest.test_case "_unrule: cap keeps the rule" `Quick t_unrule_cap_keeps_rule
  ]

let () =
  Alcotest.run "protos"
    [ ("lex", lex_suite)
    ; ("grammar", grammar_suite)
    ; ("parse", parse_suite)
    ; ("build", build_suite)
    ; ("groups", groups_suite)
    ; ("frame", frame_suite)
    ; ("eval", eval_suite)
    ; ("quote", quote_suite)
    ; ("proscript", proscript_suite)
    ; ("oracle", oracle_suite)
    ]
