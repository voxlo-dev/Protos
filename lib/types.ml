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

(* Error taxonomy (§10), each carrying its bare message. [Eval] turns one into a throw to `ERROR`
   where it is caught, with the failing unit's line and source (ADR 0048/0054) and, for a RunError,
   the frame chain as its WHERE (ADR 0166); the fallback printer turns an uncaught one back into the
   exception, `MESSAGE WHERE` as its text. LexError has no raise site: the tokenizer is total. A
   [ParseError] raised at a known token also carries that token's (line, src) — see [parse_error]. *)
exception LexError of string
exception ParseError of string * (int * string) option
exception BuildError of string
exception RunError of string

type role = Nud | Led

(* Type tag: the bind-guard/coercion target (§4.4, §6.2). [TSeq] carries its element type
   (ADR 0036), so `string` is [TSeq TChar]. [TChar] accepts a char, or an int in scalar range
   converted on bind; [TInt] and [TFloat] accept exactly an int resp. a float, no promotion.
   [TNil] is the permissive tag: any value; [TSeq TNil] accepts any sequence (ADR 0176). *)
type ttag =
  | TNil | TPlace | TMacro | TPattern | TNT | TRule
  | TChar | TInt | TFloat
  | TSeq of ttag

(* How a prim's operand is resolved before [run] sees it (ADR 0157): [OValue] is a value position
   ([coerce TNil], one deref), [OPlace] a target ([coerce TPlace], no deref), [ORaw] the value as
   evaluation yields it (the `_collect` operand, a rule's pattern and
   macro). *)
type operand = OValue | OPlace | ORaw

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
  | Native of prim                   (* a core op as a value (ADR 0161): pre-filled under `__NAME__`,
                                        runs only as a rule's body, with no activation *)
  | RuleV of rulev                   (* an installed rule or lexical rule, named by its [rv]/[lv] *)
  | Lam of lambda                    (* a function value (ADR 0196): `_apply` binds its parameters
                                        in front of the environment it captured (ADR 0197) *)
  | VSeq of ttag * seq               (* element-typed sequence (ADR 0036): the tag rides on the
                                        VALUE, not on the slot — an annotation that hung only on
                                        the _store would survive neither the result register nor
                                        a slot bind (behaviour/machine.md) *)

and seq = { len : int; elems : value IntMap.t }

(* A lambda: its parameter names and its body, whose [site] is the environment it captured. *)
and lambda = { params : string list; lbody : macro }

(* One core op (§1.4, ADR 0159): a function over resolved values. [word] is the parser word
   (`_store`), [name] the dict key of its native macro (`__STORE__`; "" for a syntax-only prim),
   [operands] the sort of each operand in order, [None] for a variadic one (a pattern block),
   [pat] the pattern a rule over it reads after its head (ADR 0177): one slot per operand in
   operand order, empty for a variadic prim. The evaluator resolves a node's operands by
   [operands] and calls [run]; the ops themselves live in native.ml. *)
and prim = {
  word : string;
  name : string;
  operands : operand list option;
  pat : pel list;
  run : value list -> value;
}

and macro = {
  id : body_id;                      (* body-parse cache key and frame identity (§1, §5.2) *)
  toks : tok array;                  (* raw, unevaluated body tokens, no wrapper *)
  mutable cap : grammar;
      (* captured grammar (§2, §7): re-parse uses it; cap.v is the dump/cache number. Mutable only
         so [Build.build_rule] can tie a rule's private copy to a grammar holding that rule
         (ADR 0113); nothing else writes it *)
  cache : (int, centry) Hashtbl.t;
      (* position -> the unit parsed there under [cap]; shared by every copy of the macro, filled
         only while a cursor's delta is empty (ADR 0112) *)
  site : ns list option;             (* call-site env the macro runs in (ADR 0101 point 4, 0104) *)
  scope : scope_kind;
  shape : shape ref;
      (* whether the body is one unit, decided at its first rule-body reduction; shared exactly
         like [cache], whose unit 0 it reads (ADR 0206) *)
}

(* A cached unit: its node, its end position, and the code compiled from the node at its first run
   (ADR 0207). The parse is final under the macro's capture, so the code is too, and it reads only
   the node: every copy sharing the cache shares it. *)
and centry = { unode : node; uend : int; mutable ucode : (unit -> value) option }

(* A body of one unit parses under its capture alone, so its cached parse is final and it can run
   in its caller's frame (ADR 0206); [Single] holds that unit's cache entry, [Multi] covers an
   empty body too. *)
and shape = Unknown | Single of centry | Multi

(* What an activation of a macro opens: nothing, a fresh [Scope] (ADR 0105), or a scope that also
   declares the key with a fresh tag and catches throws to it, so the activation is their target
   (ADR 0172). *)
and scope_kind = Unscoped | Scoped | Catching of string

(* A namespace of bindings (ADR 0101): [Act] holds a rule activation's slots, [Scope] the locals
   of a block. A frame's env lists them innermost first. Bindings are a short list compared by
   string equality, not a hash table: a namespace holds a handful of keys and the env is walked on
   every access (T-069). A [Scope] also holds the rules activated while it was innermost,
   youngest first: its close withdraws them (ADR 0163). *)
and nskind = Act | Scope

and ns = { kind : nskind; mutable vars : cell list; mutable rules : rulev list }

and cell = { cname : string; mutable cval : value }

(* How a slot is read (ADR 0085): [Plain] one expression, evaluated at bind; [Defer]
   (`_binddefer`, §4.5) the same extent, wrapped as an inline macro instead; [Body] (`_bindbody`)
   units up to the terminal behind the slot, wrapped the same way ([Body None]; [Body (Some g)] is
   `_bindin`, the same slot read under grammar g plus its own rule). The mode is extent only; how
   the value binds is the [slotsort]. See docs/architecture.md, "Parser". *)
and bindmode = Plain | Defer | Body of grammar option

(* What a slot binds (ADR 0065, 0164): [Sort t] coerces to t (§4.4); [Raw] (`_bindraw`, a
   collected body's elements) binds the value as it is, so a bare word arrives as its [Place]. *)
and slotsort = Sort of ttag | Raw

(* [collect]: a `_collect` slot, which binds a sequence *)
and slot = { sort : slotsort; dst : string; collect : bool; mode : bindmode }

(* The one pattern value (ADR 0136): layer-neutral elements, translated to [pelem]s at `_rule`
   and to [lexel]s at `_lexrule`/`_lexsplit`. *)
and pattern = { els : pel list }

(* A layer-neutral pattern element, what `_pattern` and its kin build. *)
and pel =
  | EStr of string
  | EChars of { cs : int list; neg : bool }
  | ENotword of string list          (* sorted, unique *)
  | ESlot of slot
  | EOpt of pel list
  | ERep of pel list
  | EAlt of pel list list
  | ECap of string * pel list
  | ETill of pel list

and pelem =
  | PTerm of string
  | PSlot of slot
  | POpt of pelem list               (* optional sub-pattern (terminal-gated); absent → slots Nil *)
  | PRep of pelem list               (* zero-or-more repetition (stop-terminal-gated, P3) *)
  | PAlt of pelem list list          (* choice between branches, chosen LL(1) by each branch's first token (T-044) *)
  | PNotword of string list          (* one token matching no terminal in the set; sorted, unique *)
  | PCap of string * pelem list      (* binds the source text of the tokens its sub-pattern matched *)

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

(* What `_rule`/`_lexrule`/`_lexsplit` yield and `_activate`/`_deactivate` take. *)
and rulev = Syntax of rule | Lexical of lexrule

(* A lexical rule (ADR 0129/0132): [action] is a macro or [Nil] (none), [lkind] tells `_lexrule`
   ([Chunk]) from `_lexsplit` ([Split], claims its positions) and `_lexskip` ([Skip], trivia);
   [lv] is its identity (the grammar version its install created); [lfirst] is [Lex.first_of lpat],
   the codepoints a non-empty match can start with, so the tokenizer skips the rule elsewhere.
   [FAny] filters nothing. *)
and lexkind = Chunk | Split | Skip
and lexrule = { lpat : lexel list; action : value; lkind : lexkind; lv : gv; lfirst : first }
and first = FAny | FSet of int list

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
  (* the grammar version this rule's install created: unique per rule, so it is its identity *)
  rv : gv;
  macro : value;                   (* the macro VALUE, snapshot at install time (§3.2) *)
}

and node =
  | NCore of prim * node list        (* core op, operands at [Grammar.tightest]
                                        (ADR 0071/0075): a core op IS an expression *)
  | NLit of value                    (* number literal *)
  | NKey of string                   (* bare identifier: key atom, coerced at bind (§4.4) *)
  | NRule of rule * binding list     (* one binding per slot, in pattern order *)
  | NDispatch of (rule * binding list) list
      (* ≥ 2 candidates of one parser-equal group, youngest first, each with its own re-slotted
         bindings over the same (physically shared) operand nodes; eval picks the first whose
         sorts accept the evaluated operands (ADR 0176) *)
  | NSeq of node list                (* a nested `_rep`'s per-iteration sequence: its elements
                                        evaluate uncoerced, so raw keys stay keys (T-044) *)
  | NBuild of tok array * grammar * value option ref
      (* inline _macro or body slice: the bare body + the grammar it was PARSED under, built once (§7c).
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
   against [cap]: the rvs added, and the rvs of [cap] removed. [todo]: the changes handed down
   from popped frames and not yet applied to [g], newest first (ADR 0204). *)
and gsrc =
  | Live
  | Own of { mutable g : grammar; mutable added : gv list; mutable removed : gv list;
             mutable todo : (gchange * gv) list }

(* The unit cursor over a frame's tokens, top level and macro body alike. [owner] is the macro
   whose cache serves it; [None] at frame 0. *)
and body = { mutable btoks : tok array; mutable pos : int; gram : gsrc; owner : macro option }

(* A grammar change as [Frame.propagate] applies it to the frames' grammars; paired with the
   version it was made at where it waits for a frame below. *)
and gchange = GAdd of rule | GRemove of rule

(* [dline]: the line the activated body was written on (0 = empty body or top level), read only
   by the §10 error context (ADR 0050). [src]: the stream frame 0 drives (ADR 0054); a macro frame
   carries "" — its tokens name their own source. [uline]: the line of frame 0's current unit,
   which a kernel error reports as the user's line (ADR 0166); 0 on a macro frame. [pending]: the
   net grammar changes made while this frame or a callee ran that the frames below have not seen,
   newest first; a pop hands them to the frame below (ADR 0204). *)
and frame = {
  fid : body_id; body : body; dline : int; fsrc : string;
  mutable uline : int;
  mutable env : ns list;             (* namespaces in view, innermost first; a single-unit body swaps it (ADR 0206) *)
  mutable result : value;
  mutable pending : (gchange * gv) list;
}

(* A non-local exit in flight (ADR 0154): the tag and the payload. Raised by `_throw` and by the
   conversion of a kernel error to `ERROR`; caught by `_catch` and the fallback printer. *)
exception Thrown of value * value

(* Name a token in an error message: its source text. Where it is goes into the error's [at]
   ([tok_at]), exact inside a lazily-parsed macro body too, since its tokens still carry where
   they were lexed. *)
let describe_tok (t : tok) =
  match t.k with TNL -> "end of line" | TWord _ | TNum _ -> Printf.sprintf "%S" t.raw

(* The position of a token for [parse_error]; a synthesised token (line 0) has none. *)
let tok_at (t : tok) = if t.line = 0 then None else Some (t.line, t.src)

(* A [ParseError] for a raise site: [at] is the token's (line, src) when the error is about one. *)
let parse_error ?at msg = ParseError (msg, at)

(* " (line N)" or " (line N in SRC)": how a position reads at the end of an error message. *)
let line_suffix (line, src) =
  if src = "" then Printf.sprintf " (line %d)" line else Printf.sprintf " (line %d in %s)" line src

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

(* The one id space for value forms and element tags (ADR 0067/0176), a sequence composing as
   16 + <element id>. A char value and the [TChar] tag share id 7. Here, not in [Eval], because
   [Build] names a typed slot by its id. *)
let rec tag_id = function
  | TNil -> 0
  | TPlace -> 1
  | TMacro -> 2
  | TPattern -> 3
  | TNT -> 4
  | TInt -> 5
  | TFloat -> 6
  | TChar -> 7
  | TRule -> 8
  | TSeq t -> 16 + tag_id t

(* The inverse of [tag_id] over the ids a slot can be typed by: 0–8 but the native (9), and 16 + e
   for a sequence of such an e. *)
let rec tag_of_id id =
  if id < 0 then None
  else if id >= 16 then Option.map (fun t -> TSeq t) (tag_of_id (id - 16))
  else
    match id with
    | 0 -> Some TNil | 1 -> Some TPlace | 2 -> Some TMacro | 3 -> Some TPattern | 4 -> Some TNT
    | 5 -> Some TInt | 6 -> Some TFloat | 7 -> Some TChar | 8 -> Some TRule
    | _ -> None
