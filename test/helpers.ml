(* Shared test helpers. *)

open Protos
open Types

(* --- helpers --------------------------------------------------------------- *)

(* A place value: [pk "a"] a bare key, [pk ~path:[0; 1] "a"] a.[0].[1]. *)
let pk ?(path = []) key = Place { key; path }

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

(* No [expect_lex]: since T-012 the tokenizer cannot fail. [LexError] stays in the §10 taxonomy
   and the runners still catch it, but nothing raises it — which is konzept §1.3's claim that
   whitespace chunking is the only hard layer, finally true of the code. *)

let expect_parse f =
  try ignore (f ()); Alcotest.fail "expected ParseError"
  with ParseError _ -> ()

(* --- parse: Pratt + pattern match + dispatch ------------------------------- *)

let sl typ dst = PSlot { typ; dst; collect = false; mode = Plain }

let mk ~prec ~right ~role ~head ~pattern : rule =
  { prec; right; role; head; pattern; rv = Grammar.tick (); macro = Nil }

(* a small prelude-like grammar for parser tests *)

let g_test =
  let open Grammar in
  List.fold_left install empty
    [ mk ~prec:60 ~right:false ~role:Led ~head:"+" ~pattern:[ sl TNil "ACC"; PTerm "+"; sl TNil "OP" ]
    ; mk ~prec:61 ~right:false ~role:Led ~head:"*" ~pattern:[ sl TNil "ACC"; PTerm "*"; sl TNil "OP" ]
    ; mk ~prec:80 ~right:false ~role:Nud ~head:"-" ~pattern:[ PTerm "-"; sl TNil "ACC" ]
    ; mk ~prec:90 ~right:false ~role:Nud ~head:"(" ~pattern:[ PTerm "("; sl TNil "ACC"; PTerm ")" ]
    ; mk ~prec:0 ~right:true ~role:Led ~head:"=" ~pattern:[ sl TPlace "VAR"; PTerm "="; sl TNil "VAL" ]
    ]

let op_str = function
  | Store -> "_store" | Delete -> "_del" | Add -> "_add"
  | Sub -> "_sub" | Mul -> "_mul" | Div -> "_div" | Mod -> "_mod"
  | And -> "_and" | Or -> "_or" | Xor -> "_xor" | Shl -> "_lshift" | Shr -> "_rshift"
  | Whilenz -> "_whilenot0" | Whilelz -> "_whileneg" | Exec -> "_exec" | Print -> "_print" | Input -> "_input"
  | Read -> "_read" | Write -> "_write"
  | Len -> "_len" | Nth -> "_nth" | Setnth -> "_setnth" | Append -> "_append"
  | Typeof -> "_typeof"
  | Get -> "_get" | Cast ToFloat -> "_float" | Cast ToInt -> "_int" | Cast ToChar -> "_char"
  | Rule -> "_rule" | Ruleright -> "_ruleright" | Activate -> "_activate" | Deactivate -> "_deactivate"
  | Chars -> "_chars" | Notchars -> "_notchars" | Notword -> "_notword" | Glued -> "_glued" | Cap -> "_cap"
  | Till -> "_till" | Lexskip -> "_lexskip"
  | Lexrule -> "_lexrule" | Lexsplit -> "_lexsplit" | Parse -> "_parse" | Bindin -> "_bindin"
  | Pattern -> "_pattern" | Opt -> "_opt" | Rep -> "_rep" | Alt -> "_alt"
  | Mkslot -> "_bind*"
  | Scope -> "_scope" | Local -> "_local"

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
  | NSeq ns -> "{" ^ String.concat " " (List.map node_str ns) ^ "}"
  | NBuild (toks, _, _) ->
      (match toks with { k = TWord w; _ } :: _ -> "<" ^ w ^ ">" | _ -> "<build?>")

and bnode_str = function
  | BVal (_, n) -> node_str n
  | BNil _ -> "nil"
  | BCollect (_, ns) -> "[" ^ String.concat " " (List.map node_str ns) ^ "]"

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
  let st = { Parse.toks; pos = 0; g = g_tight; pending = []; body_floor = 0 } in
  let n = Parse.parse st Grammar.tightest in
  (node_str n, st.Parse.pos)

(* --- build: pattern/macro construction, rule install (T-026) ---------------- *)

let val_str = function
  | Nil -> "nil"
  | Val (Int i) -> "int:" ^ string_of_int i
  | Val (Flt f) -> "flt:" ^ Printf.sprintf "%g" f
  | Val (Chr c) -> "chr:" ^ string_of_int c
  | Place p -> "place:" ^ Oracle.place_str p
  | NT s -> "nt:" ^ s.dst
  | Pat _ -> "pat"
  | RuleV (Syntax r) -> Printf.sprintf "rule@v%d" r.rv
  | RuleV (Lexical l) -> Printf.sprintf "lexrule@v%d" l.lv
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

let expect_run f = try ignore (f ()); Alcotest.fail "expected RunError" with RunError _ -> ()

(* A RunError whose message contains [sub]. *)
let expect_run_msg sub f =
  match f () with
  | _ -> Alcotest.fail "expected RunError"
  | exception RunError m ->
      if not (contains_sub m sub) then Alcotest.failf "RunError %S does not mention %S" m sub

(* --- eval: end-to-end integration ------------------------------------------ *)

let mini_prelude =
  String.concat "\n"
    [ "_store ADD_M _macro _add ACC OP _end"
    ; "_store MUL_M _macro _mul ACC OP _end"
    ; "_store ASSIGN_M _macro
_store _get VAR VAL
VAL
_end"
    ; "_activate _ruleright 0 _pattern _bindplace VAR _word = _bind VAL _end ASSIGN_M"
    ; "_activate _rule 60 _pattern _bind ACC _word + _bind OP _end ADD_M"
    ; "_activate _rule 61 _pattern _bind ACC _word * _bind OP _end MUL_M"
    ; ""
    ]

let run_src extra =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize (mini_prelude ^ extra))

let memv k = match Hashtbl.find_opt Build.mem k with Some v -> v | None -> Nil

let printed_ints () = List.rev_map (function Val (Int i) -> i | _ -> -999) !Eval.printed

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

let run_core src =
  Eval.reset ();
  Eval.preload_defaults ();
  Eval.run_toplevel (Lex.tokenize src)

(* --- lexical rules (ADR 0129) ----------------------------------------------- *)

let scalars s =
  let rec go i acc =
    if i >= String.length s then List.rev acc
    else
      let d = String.get_utf_8_uchar s i in
      go (i + Uchar.utf_decode_length d) (Uchar.to_int (Uchar.utf_decode_uchar d) :: acc)
  in
  go 0 []

(* one character of the class [s] (UTF-8), or of everything non-whitespace outside it *)
let lchars ?(neg = false) s = LChars { cs = scalars s; neg }

(* a run of the class [s]: one character, then more *)
let lrun s = [ lchars s; LRep [ lchars s ] ]

let lrule ?(kind = Chunk) ?(action = Nil) ?(lv = Grammar.tick ()) lpat : lexrule = { lpat; action; lkind = kind; lv }

(* a macro value standing for "this rule has an action" where a test never runs it *)
let dummy_macro =
  Macro { id = 0; toks = []; cap = Grammar.empty; cache = Hashtbl.create 1; site = None; scoped = false }

(* the captures of a match, order-independent *)
let sorted_caps caps = List.sort compare caps

(* A BuildError, with [name] saying which case failed. *)
let expect_build_named name f =
  try ignore (f ()); Alcotest.failf "%s: expected BuildError" name with BuildError _ -> ()
