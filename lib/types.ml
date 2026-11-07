(* value/macro/slot/pelem/ttag/rule/grammar/node/body/frame — see docs/architecture.md, Module map.
   Type definitions plus the value-representation constructors every module shares; missing
   element×role×type combinations are meant to be compile errors (AGENTS.md code style). *)

(* Persistent string-keyed map (spec §2, §3.1): O(1) snapshot, structural sharing. *)
module StrMap = Map.Make (String)

(* Sequence backing store (ADR 0037): keys 0 … len-1, O(log n) indexing with structure sharing.
   Hidden behind the four sequence opcodes, so an RRB trie stays a drop-in. *)
module IntMap = Map.Make (Int)

(* --- leaf types (no cycles) ------------------------------------------------ *)

(* [Chr] holds a Unicode scalar value. uint32-packing is out of scope, §11. *)
type num = Int of int | Flt of float | Chr of int

(* Explicit numeric coercion in operand position (ADR 0042): the operand carries the numeric type,
   arithmetic has none. [ToInt] truncates toward zero. *)
type numcast = ToFloat | ToInt | ToChar
type gv = int                          (* grammar version number *)

(* A lexical pattern element (ADR 0129): a regular grammar over characters. [LChars] is one
   character of a class (or, [neg], one non-whitespace character outside it), [LSeq] a literal
   character sequence, [LCap] binds the text its sub-pattern matched. *)
type lexel =
  | LChars of { cs : int list; neg : bool }
  | LSeq of string
  | LOpt of lexel list
  | LRep of lexel list
  | LAlt of lexel list list
  | LCap of string * lexel list
  | LTill of lexel list              (* up to the first position where the sub-pattern matches; not consumed *)
  | LBol                             (* zero-width: at a line start *)
  | LEol                             (* zero-width: before a newline or at the text end *)
(* A place: a key plus an index path into the sequences it holds; a bare key is the empty path. *)
type place = { key : string; path : int list }
type body_id = int                     (* unique per _macro construction; 0 = top-level *)

(* Lexer token kind (§3). Lives here because [macro] holds a raw [tok list]. [TNL] is the newline:
   an ordinary token the parser dispatches on (ADR 0079/0081). *)
type tkind = TNum of num | TWord of string | TNL

(* Error taxonomy (§10), each with a preformatted message. [Eval.drive_located] appends the
   failing unit's line and source (ADR 0048/0054) and, to a RunError, the frame chain (ADR 0032).
   LexError has no raise site: the tokenizer is total. *)
exception LexError of string
exception ParseError of string
exception BuildError of string
exception RunError of string

type role = Nud | Led

(* Type tag: the bind-guard/coercion target (§4.4, §6.2). [TSeq] carries its element type
   (ADR 0036), so `string` is [TSeq TChar]. [TChar] accepts a char, or an int in scalar range
   converted on bind. [TNil] is the permissive tag: any value. *)
type ttag =
  | TNil | TPlace | TMacro | TPattern | TNT | TRule
  | TChar
  | TSeq of ttag

(* Core opcodes (§1.4). `_word`/`_bind*`/`_collect` are not here: they are parse-time literals
   (§7c). Arithmetic promotes on mixed int/float; forcing a type is the operand's job (ADR 0042). *)
type opcode =
  | Store | Delete
  | Add | Sub | Mul | Div | Mod
  | And | Or | Xor | Shl | Shr     (* `_lshift`/`_rshift`: shift right is arithmetic *)
  | Whilenz | Whilelz             (* `_whilenot0`/`_whileneg <key> <macro>` (ADR 0024–0027) *)
  | Exec
  | Print | Input                 (* stdout / one line of stdin *)
  | Read | Write                  (* whole-file I/O (ADR 0051) *)
  | Len | Nth | Setnth | Append   (* sequence core (ADR 0038) *)
  | Typeof                        (* what-is-this-value, ADR 0067 *)
  (* [Get] yields the KEY held in its operand, one indirection; [Cast] is the pure numeric
     coercion of ADR 0042. *)
  | Get
  | Cast of numcast
  (* Install a grammar rule (§7); [right] is folded into the opcode so the arity table stays a
     single lookup. *)
  | Rule | Ruleright
  (* Remove the rule a rule value names from the current grammar (`_unrule <expr>`). *)
  | Unrule
  (* Pattern atoms and rules (ADR 0129–0138, 0145): `_chars S` / `_notchars S` / `_notword W` /
     `_glued` / `_cap X P` build a pattern; `_lexrule`/`_lexsplit PAT MACRO` install a rule; `_parse L TEXT`
     parses a text under a rule or a list of rules; `_bindin G X` is a slot read under grammar G. *)
  | Chars | Notchars | Notword | Glued | Cap | Till | Lexrule | Lexsplit | Lexskip | Parse | Bindin
  (* Mark a pattern value as unit-level (`_unit`, ADR 0082): a wrapper over a pattern rather than
     a head variant, so it stays orthogonal to [right] and composes with `_quote`. *)
  | Unitmark
  (* Build a pattern value from a variable number of element operands (§7, ADR 0077); the
     evaluator turns each element value into a [pel] and runs the layer-neutral checks. *)
  | Pattern | Opt | Rep | Alt | Quote
  (* `_bind* _get X`: a slot named at eval time — the template slot as an [NT] literal, then the
     node yielding its name as a key. *)
  | Mkslot
  (* `_scope M` yields M as a scoped macro; `_local K v` declares K in the innermost scope
     (ADR 0101/0105). *)
  | Scope | Local

(* --- the mutually-recursive core (value ↔ macro ↔ grammar ↔ rule ↔ …) ------- *)

type value =
  | Nil
  | Val of num                       (* active: _get, key atoms (§4.4) *)
  | Place of place
  (* no terminal value: `_word foo` yields the string "foo" (ADR 0056), which a pattern element
     turns into [PTerm] *)
  | NT of slot
  | Pat of pattern
  | Macro of macro
  | RuleV of rulev                   (* an installed rule or lexical rule, named by its [rv]/[lv] *)
  | VSeq of ttag * seq               (* element-typed sequence (ADR 0036): the tag rides on the
                                        VALUE, not on the slot — an annotation that hung only on
                                        the _store would survive neither the result register nor
                                        a slot bind (konzept §2.1, §4.2) *)

and seq = { len : int; elems : value IntMap.t }

and macro = {
  id : body_id;                      (* body-parse cache key and frame identity (§1, §5.2) *)
  toks : tok list;                   (* raw, unevaluated body tokens *)
  mutable cap : grammar;
      (* captured grammar (§2, §7): re-parse uses it; cap.v is the dump/cache number. Mutable only
         so [Build.install_rule] can tie a rule's private copy to a grammar holding that rule
         (ADR 0113); nothing else writes it *)
  cache : (int, node * int) Hashtbl.t;
      (* position -> the unit parsed there under [cap] and its end position; shared by every copy
         of the macro, filled only while a cursor's delta is empty (ADR 0112) *)
  site : ns list option;             (* call-site env the macro runs in (ADR 0101 point 4, 0104) *)
  scoped : bool;                     (* every activation opens a fresh [Scope] (ADR 0105) *)
}

(* A namespace of bindings (ADR 0101): [Act] holds a rule activation's slots, [Scope] the locals
   of a block. A frame's env lists them innermost first. *)
and nskind = Act | Scope

and ns = { kind : nskind; tbl : (string, value) Hashtbl.t }

(* How a slot is read (ADR 0085): [Plain] one expression, evaluated at bind; [Defer]
   (`_binddefer`, §4.5) the same extent, wrapped as an inline macro instead; [Body] (`_bindbody`)
   units up to the terminal behind the slot, wrapped the same way ([Body None]; [Body (Some g)] is
   `_bindin`, the same slot read under grammar g plus its own rule). [Defer] and [Body] always have
   typ = TMacro. [Raw] (`_bindraw`) reads like [Plain] but binds without the deref, so a bare word
   arrives as its [Place]. See docs/architecture.md, "Parser". *)
and bindmode = Plain | Defer | Body of grammar option | Raw

(* [collect]: a `_collect` slot, which binds a sequence *)
and slot = { typ : ttag; dst : string; collect : bool; mode : bindmode }

(* The one pattern value (ADR 0136): layer-neutral elements, translated to [pelem]s at `_rule`
   and to [lexel]s at `_lexrule`/`_lexsplit`. [unitlevel] is the `_unit` mark (ADR 0082); it rides
   on the value because [Build.install_rule] reads role, head and unit-level-ness off the pattern. *)
and pattern = { els : pel list; unitlevel : bool }

(* A layer-neutral pattern element, what `_pattern` and its kin build. *)
and pel =
  | EStr of string
  | EChars of { cs : int list; neg : bool }
  | ENotword of string list          (* sorted, unique *)
  | EGlued
  | ESlot of slot
  | EOpt of pel list
  | ERep of pel list
  | EAlt of pel list list
  | ECap of string * pel list
  | ETill of pel list
  | EQuote of string * slot * string

and pelem =
  | PTerm of string
  | PSlot of slot
  | POpt of pelem list               (* optional sub-pattern (terminal-gated); absent → slots Nil *)
  | PRep of pelem list               (* zero-or-more repetition (stop-terminal-gated, P3) *)
  | PAlt of pelem list list          (* choice between branches, chosen LL(1) by each branch's first token (T-044) *)
  | PNotword of string list          (* one token matching no terminal in the set; sorted, unique *)
  | PGlued                           (* zero-width: the next token touches the previous one (ADR 0145) *)
  | PCap of string * pelem list      (* binds the source text of the tokens its sub-pattern matched *)
  | PQuote of string * slot * string
      (* verbatim-text literal (ADR 0044): opening terminal, slot, closing terminal. A triple
         rather than a [pelem list] so the gating — exactly one slot, terminal-led AND
         terminal-followed — is structurally impossible to violate instead of runtime-checked. *)

(* [nud]/[led] hold every rule ever installed per head, youngest first; [nud_act]/[led_act] are the
   active group of each head (Grammar.active), recomputed whenever the grammar changes. *)
and grammar = {
  v : gv;
  nud : rule list StrMap.t;
  led : rule list StrMap.t;
  nud_act : rule list StrMap.t;
  led_act : rule list StrMap.t;
  lex : lexrule list;                (* lexical rules, youngest first *)
}

(* What `_rule`/`_lexrule`/`_lexsplit` yield and `_unrule` withdraws. *)
and rulev = Syntax of rule | Lexical of lexrule

(* A lexical rule (ADR 0129/0132): [action] is a macro or [Nil] (none), [lkind] tells `_lexrule`
   ([Chunk]) from `_lexsplit` ([Split], claims its positions) and `_lexskip` ([Skip], trivia);
   [lv] is its identity (the grammar version its install created). *)
and lexkind = Chunk | Split | Skip
and lexrule = { lpat : lexel list; action : value; lkind : lexkind; lv : gv }

(* The rule that chunked a token and the text of each capture ([None]: not taken). *)
and lexhit = { lr : lexrule; caps : (string * string option) list }

(* A token with its source span (ADR 0043/0048/0057): [raw] is the exact chunk text, [sep] the
   whitespace before it, [line] its 1-based line and [src] its stream name (0 / "" = synthesised).
   The span rides on the token because a macro body is parsed long after its source string is
   gone — see docs/architecture.md, "Tokenizer". [hit] is the lexical rule with an action that
   won the chunk, if any. *)
and tok = { k : tkind; sep : string; raw : string; line : int; src : string; hit : lexhit option }

and rule = {
  prec : int;
  right : bool;
  role : role;
  head : string;
  pattern : pelem list;
  (* `_unit` (ADR 0082): this rule is a STATEMENT — it ends a unit, and it may begin one where a
     completed parse left off (a comment behind a statement). Named apart from
     [pattern.unitlevel] only because a label may not name two records. *)
  is_unit : bool;
  (* the grammar version this rule's install created: unique per rule, so it is its identity *)
  rv : gv;
  macro : value;                   (* the macro VALUE, snapshot at install time (§3.2) *)
}

and node =
  | NCore of opcode * node list      (* core op, fixed arity, operands at [Grammar.tightest]
                                        (ADR 0071/0075): a core op IS an expression *)
  | NLit of value                    (* number literal *)
  | NKey of string                   (* bare identifier: key atom, coerced at bind (§4.4) *)
  | NRule of rule * binding list     (* one binding per slot, in pattern order *)
  | NSeq of node list                (* a nested `_rep`'s per-iteration sequence: its elements
                                        evaluate uncoerced, so raw keys stay keys (T-044) *)
  | NBuild of tok list * grammar * value option ref
      (* inline _macro/_pattern: raw slice + the grammar it was PARSED under, built once (§7c).
         The captured grammar becomes the built macro's [cap] (ADR 0031): the value is created
         once but its site runs many times, so "first eval" is not a nameable freeze point. *)

(* A rule's match result per slot (§6.3). [BVal] = a normal / present-_opt slot; [BNil] = an
   absent _opt slot → binds Nil (no eval); [BCollect] = a `_collect`-bound slot → binds a sequence
   of the coerced element nodes. *)
and binding =
  | BVal of slot * node
  | BNil of slot
  | BCollect of slot * node list

(* Where a cursor's grammar comes from (ADR 0112): frame 0 reads [Grammar.current] ([Live]); a
   macro frame owns one, starting at its macro's [cap]. [added]/[removed] are the net delta
   against [cap]: the rvs added, and the rvs of [cap] removed. *)
and gsrc =
  | Live
  | Own of { mutable g : grammar; mutable added : gv list; mutable removed : gv list }

(* The unit cursor over a frame's tokens, top level and macro body alike. [owner] is the macro
   whose cache serves it; [None] at frame 0. *)
and body = { mutable btoks : tok array; mutable pos : int; gram : gsrc; owner : macro option }

(* A grammar change as [Frame.propagate] applies it to the frames' grammars. *)
and gchange = GAdd of rule | GRemove of rule

(* [dline]: the line the activated body was written on (0 = synthesised or top level), read only
   by the §10 error context (ADR 0050). [src]: the stream frame 0 drives (ADR 0054); a macro frame
   carries "" — its tokens name their own source. *)
and frame = {
  fid : body_id; body : body; dline : int; fsrc : string;
  env : ns list;                     (* namespaces in view, innermost first *)
  mutable result : value;
}

(* A synthesised word token: the `_macro`/`_end` wrapper [Parse] puts around a deferred slot or a
   body slot. *)
let tw w = { k = TWord w; sep = " "; raw = w; line = 0; src = ""; hit = None }

(* Point at a token in an error message: its source text, line, and (if known) source name. Exact
   inside a lazily-parsed macro body too, since its tokens still carry where they were lexed. *)
let describe_tok (t : tok) =
  let what = match t.k with TNL -> "end of line" | TWord _ | TNum _ -> Printf.sprintf "%S" t.raw in
  if t.line = 0 then what
  else if t.src = "" then Printf.sprintf "%s (line %d)" what t.line
  else Printf.sprintf "%s (line %d in %s)" what t.line t.src

(* Build a sequence value from its elements in order. Here rather than in eval.ml because
   [Parse] builds string literals and cannot depend on the evaluator. *)
let seq_of_list et vs =
  let elems, len =
    List.fold_left (fun (m, i) v -> (IntMap.add i v m, i + 1)) (IntMap.empty, 0) vs
  in
  VSeq (et, { len; elems })

(* UTF-8 codec, shared by [Parse] (string literals), [Eval] (file I/O) and [Oracle] (dumps). *)

(* string -> string literal value. Invalid bytes decode to U+FFFD rather than raising: a
   literal's text is user data, not a lexical error. *)
let seq_of_string s =
  let n = String.length s in
  let rec go i acc =
    if i >= n then List.rev acc
    else
      let d = String.get_utf_8_uchar s i in
      go (i + Uchar.utf_decode_length d)
        (Val (Chr (Uchar.to_int (Uchar.utf_decode_uchar d))) :: acc)
  in
  seq_of_list TChar (go 0 [])

(* char sequence -> UTF-8 string. An element that is not a char shows as '?' rather than
   raising — a dump must never be the thing that fails a run. *)
let string_of_seq (s : seq) =
  let b = Buffer.create (s.len * 2) in
  for i = 0 to s.len - 1 do
    match IntMap.find i s.elems with
    | Val (Chr c) when Uchar.is_valid c -> Buffer.add_utf_8_uchar b (Uchar.of_int c)
    | _ -> Buffer.add_char b '?'
  done;
  Buffer.contents b
