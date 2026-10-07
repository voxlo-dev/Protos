(* value/macro/slot/pelem/ttag/rule/grammar/node/body/frame — see docs/architecture.md, Module map.
   Type definitions (plus [tw], the one smart constructor a type invariant needs): the whole
   point of the ADT-heavy design is that missing element×role×type combinations become compile
   errors (AGENTS.md code style). *)

(* Persistent string-keyed map (spec §2, §3.1): O(1) snapshot, structural sharing. *)
module StrMap = Map.Make (String)

(* Sequence backing store (ADR 0037): keys 0 … len-1. A persistent map buys O(log n) indexing
   and structure sharing — the same property §3.1 already relies on — for zero hand-written tree
   code. An RRB trie would be faster and ~300 lines dearer; it stays a drop-in, because the
   representation lives entirely behind the four sequence opcodes. *)
module IntMap = Map.Make (Int)

(* --- leaf types (no cycles) ------------------------------------------------ *)

(* [Chr] holds a Unicode scalar value. uint32-packing is out of scope, §11. *)
type num = Int of int | Flt of float | Chr of int

(* Explicit numeric coercion in operand position (ADR 0042), replacing the `f` opcode variants:
   arithmetic has no type dimension any more, the operand carries it. [ToInt] truncates toward
   zero (C/OCaml convention). *)
type numcast = ToFloat | ToInt | ToChar
type gv = int                          (* grammar version number *)
type body_id = int                     (* unique per _macro construction; 0 = top-level *)

(* Lexer token (§3). Lives here, not in lex.ml, because [macro] holds a raw [tok list].
   [TNL] is the newline pseudo-token (§3): needed because macro bodies are segmented lazily
   (§5) and expression units run "to end of line", so a raw [macro.toks] must keep line
   boundaries. Segmentation strips TNL from each per-unit [tok array]; only raw bodies keep it. *)
type tkind = TNum of num | TWord of string | TNL

(* A token carries its source span (ADR 0043), so a grammar rule can reconstruct original text
   that the token stream would otherwise destroy. [raw] is the chunk's exact source text — for
   [TWord w] that is [w], for [TNum] it is NOT redundant (`1.50` and `1.5` are the same [Flt]
   but different text). [sep] is the contiguous whitespace run immediately BEFORE the token.
   Carried on the token rather than as an offset into a source table because the source string
   is long gone by the time a macro body is parsed (§5.2) — the span survives every [Array.sub]
   into a body without bookkeeping. A record (not a constructor argument) so the ~97 match sites
   keep matching exhaustively on [t.k]. [line] is the 1-based source line the chunk starts on
   (0 = synthesised, no source); it is what lets a ParseError/BuildError name a line at all —
   only LexError could before, because only the tokenizer still had the position. [src] is the
   name of the stream the chunk was lexed from (ADR 0054, "" = synthetic/no source) — same
   reasoning as [line]: a lazily-parsed macro body is an [Array.sub] of the original stream, so
   its origin has to travel with the token, not sit in a side table that an [Array.sub] would
   leave behind. *)
type tok = { k : tkind; sep : string; raw : string; line : int; src : string }

(* Synthesised (non-lexed) tokens: [Parse.defer_wrap]'s `_macro`/`_end` wrapper. One place holds
   the convention that a synthetic word separates with a single space and is its own raw text. *)
let tw w = { k = TWord w; sep = " "; raw = w; line = 0; src = "" }

(* Point at a token in an error message: its source text, line, and (if known) source name. Exact
   even inside a lazily-parsed macro body — the body's tokens are an [Array.sub] of the original
   stream, so they still carry the line and source they were lexed from (ADR 0048, ADR 0054). *)
let describe_tok (t : tok) =
  let what = match t.k with TNL -> "end of line" | TWord _ | TNum _ -> Printf.sprintf "%S" t.raw in
  if t.line = 0 then what
  else if t.src = "" then Printf.sprintf "%s (line %d)" what t.line
  else Printf.sprintf "%s (line %d in %s)" what t.line t.src

(* Error taxonomy (§10). Each carries a preformatted message with its context column:
   LexError = source position; ParseError = unit-index + gv; BuildError = unit-index;
   RunError = frame-chain (body_id stack), appended by [Eval.drive_frame0] (ADR 0032). That same
   function appends the failing unit's source line to all three of the latter (ADR 0048) — the
   only place that sees both the unit and the error. §10's "+ ip" is void since decisions
   0024–0027 — there is no instruction pointer to report.
   Kept here (not a new module) as type-level decls. *)
exception LexError of string
exception ParseError of string
exception BuildError of string
exception RunError of string

type role = Nud | Led

(* Type tag: the bind-guard/coercion target (§4.4, §6.2). Recursive since ADR 0036: [TSeq]
   carries its element type, so `listof listof value` is expressible and `string` is just
   [TSeq TChar]. [TChar] is a char value ([Chr]); an int in scalar range converts on bind. [TNil] is also the
   permissive/untyped tag (former [TValue], merged per spec_slot-sorts.md P1): "any value". *)
type ttag =
  | TNil | TKey | TMacro | TPattern | TNT | TRule
  | TChar
  | TSeq of ttag

(* Core opcodes (§1.4). `_word`/`_bind*`/`_collect` stay outside this type — they are parse-time
   literals (§7c, T-026), never a runtime operation. `_rule`/`_ruleright` are opcodes since T-026:
   the meta layer lost its own reader, so installing a rule is an ordinary expression like any
   other core op — its operands are nodes, evaluated and coerced exactly like a slot bind.
   `Pattern`/`Opt`/`Rep`/`Quote` join them in P2 (T-007, ADR 0077): a pattern BODY is a sequence of
   element expressions now too, not a token slice `Build` reads on its own — so installing a
   pattern is [eval_core]'s job exactly like installing a rule is. The arithmetic ops
   promote on mixed int/float (forced by the §9 test `1.5 < 2` flowing through `_sub`); forcing
   float is the operand's job now (`_float`, ADR 0042), not a second set of opcodes.
   [Whilenz]/[Whilelz] are the structured loops that replaced `_label`/`_brz`/`_brlz`
   (decisions 0024–0027): `_whilenot0 <key> <macro>` activates the macro while key <> 0.
   [Read]/[Write] (ADR 0051) move a whole file to/from a string — no handles, no streams;
   [Read] used to be the stdin op, renamed to [Input] in P3 and reused here for files. *)
type opcode =
  | Store | Delete
  | Add | Sub | Mul | Div | Mod
  | And | Or | Xor
  | Whilenz | Whilelz
  | Exec
  | Print | Input
  | Read | Write                  (* whole-file I/O (ADR 0051) *)
  | Len | Nth | Setnth | Append   (* sequence core (ADR 0038) *)
  | Typeof                        (* what-is-this-value, ADR 0067 *)
  (* Operand keywords, opcodes since T-003: with core ops parsed as expressions there is no
     second operand language left for them to live in. [Get] is one indirection (`_get X` yields
     the KEY held in X, so value and target position fall out of [coerce] alone); [Cast] is the
     operand-position numeric coercion of ADR 0042. Both are pure. *)
  | Get
  | Cast of numcast
  (* Install a grammar rule (§7, T-026): the meta layer's own reader is gone, so `_rule`/
     `_ruleright` are nuds like any other core op (parse.ml), and installing is [eval_core]'s job.
     [right] is folded into the opcode rather than a node field, so the arity table and the nud
     dispatch stay a single lookup, same as every other core op. *)
  | Rule | Ruleright
  (* Remove the rule a rule value names from the current grammar (`_unrule <expr>`). *)
  | Unrule
  (* Mark a pattern value as unit-level (`_unit`, ADR 0082): a unary nud over a pattern, not a
     head variant — [right] and [unit] are orthogonal, so a keyword per combination would open
     the cross product. Being a wrapper is also what lets it compose with `_quote`, which the
     quote-led comment rule needs. *)
  | Unitmark
  (* Build a pattern value (§7, P2, ADR 0077): `_pattern`/`_opt`/`_rep`/`_quote` read a variable
     number of ELEMENT operands (one nud atom each, ADR 0075) instead of a fixed arity — the same
     shape [NCore] already carries for anything else with a node list. [eval_core]'s
     [pelem_of_value] turns each element's evaluated value into a [pelem] (or splices a [Pat]);
     the pattern-shape checks that used to run while `Build` scanned raw tokens ([check_follow],
     `_rep` needs ≥1 collect slot, …) now run here, over the assembled [pelem list]. *)
  | Pattern | Opt | Rep | Quote

(* --- the mutually-recursive core (value ↔ macro ↔ grammar ↔ rule ↔ …) ------- *)

type value =
  | Nil
  | Val of num                       (* active: _get, key atoms (§4.4) *)
  | Key of string
  (* no [Term]: `_word foo` yields the string "foo" (ADR 0056). A name IS expressible since
     ADR 0039, so a constructor whose whole content is a name carries nothing extra. The
     pattern element [PTerm] stays — a pattern body is read by Build's meta cursor, which
     never runs the grammar, so a bare "foo" there is not an option (ADR 0041). *)
  | NT of slot
  | Pat of pattern
  | Macro of macro
  | RuleV of rule                    (* an installed rule, named by its [rv] *)
  | VSeq of ttag * seq               (* element-typed sequence (ADR 0036): the tag rides on the
                                        VALUE, not on the slot — an annotation that hung only on
                                        the _store would survive neither the result register nor
                                        a slot bind (konzept §2.1, §4.2) *)

and seq = { len : int; elems : value IntMap.t }

and macro = {
  id : body_id;                      (* body-parse cache key and frame identity (§1, §5.2) *)
  toks : tok list;                   (* raw, unevaluated body tokens *)
  cap : grammar;                     (* captured grammar (§2, §7): re-parse uses it; cap.v is the dump/cache number *)
  mutable parse : body option;       (* lazy body parse (§5), cache lives IN the value *)
}

(* How a slot is READ — three modes, and the difference is what decides the slot's extent
   (ADR 0085):
   - [Plain]: one expression, extent decided by precedence, evaluated at bind time.
   - [Defer] (`_binddefer`, §4.5): one expression, same extent — but the consumed token slice is
     re-wrapped as an inline `_macro … _end` instead of being evaluated, so the rule macro decides
     *if* and *how often* it runs (short-circuit, loop conditions).
   - [Body] (`_bindbody`): a *sequence of units*, read until the terminal that follows the slot,
     and wrapped the same way. This is the only mode whose extent is not a precedence question,
     which is exactly the point: inside it a newline has nothing open above it, so "I am on body
     level" is a structural fact rather than a coincidence of [min_prec].
   [Defer] and [Body] always have typ = TMacro. [collect]: dead field, v4. *)
and bindmode = Plain | Defer | Body

and slot = { typ : ttag; dst : string; collect : bool; mode : bindmode }

(* A pattern value: its elements, plus whether `_unit` marked it (ADR 0082). The mark rides on
   the VALUE because that is its only road to [Build.install_rule] — since T-026 `_rule` receives
   its operands already evaluated. It sits on the pattern rather than beside it for the same
   reason role and head do: [install_rule] reads all three off the pattern, and "unit-level" is
   one more property in that row. Splicing a marked pattern into another is refused
   ([Eval.pelem_of_value]): the mark would have nothing left to mean. *)
and pattern = { pels : pelem list; unitlevel : bool }

and pelem =
  | PTerm of string
  | PSlot of slot
  | POpt of pelem list               (* optional sub-pattern (terminal-gated); absent → slots Nil *)
  | PRep of pelem list               (* zero-or-more repetition (stop-terminal-gated, P3) *)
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
}

and rule = {
  prec : int;
  right : bool;
  role : role;
  head : string;
  pattern : pelem list;
  (* `_unit` (ADR 0082): this rule is a STATEMENT — it ends a unit, and it may begin one where a
     completed parse left off. The second half is what lets a comment stand behind a statement
     with no separator between them ([Parse.parse_unit]'s unit-level policy). Spelled differently
     from [pattern.unitlevel] it comes from only because a label may not name two records. *)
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
  | NBuild of tok list * grammar * value option ref
      (* inline _macro/_pattern: raw slice + the grammar it was PARSED under, built once (§7c).
         The captured grammar becomes the built macro's [cap] (ADR 0031): the value is created
         once but its site runs many times, so "first eval" is not a nameable freeze point. *)

(* A rule's match result per slot (§6.3): variable-arity, so a plain node list no longer fits.
   [BVal] = a normal / present-_opt slot; [BNil] = an absent _opt slot → binds Nil (no eval);
   [BCollect] = a `_collect`-bound slot → binds a VList of the coerced element nodes (P3). *)
and binding =
  | BVal of slot * node
  | BNil of slot
  | BCollect of slot * node list

(* A unit's parse, top level and macro body alike (T-026): the Pratt parser is the only reader,
   so a body is nothing more than its nodes — the [UMeta]/[UExpr] split it used to carry is gone
   along with the second reader that motivated it. *)
and body = { units : node array }

(* [dline] is the source line the activated body was WRITTEN on (0 = synthesised or top level),
   carried so the §10 context can say where each macro in the chain lives (ADR 0050). It is not
   control state — nothing reads it but the error formatter. [src] (ADR 0054) is the name of the
   stream this frame drives — only meaningful for frame 0 (the top-level driver, §5), so a macro
   frame carries "" and lets its own tokens' [src] speak for it instead of duplicating the name
   on every activation. *)
and frame = { fid : body_id; body : body; dline : int; src : string; mutable result : value }

(* Build a sequence value from its elements in order. Lives here rather than in eval.ml because
   [Parse]'s `_quote` arm constructs a string literal and cannot depend on the evaluator. *)
let seq_of_list et vs =
  let elems, len =
    List.fold_left (fun (m, i) v -> (IntMap.add i v m, i + 1)) (IntMap.empty, 0) vs
  in
  VSeq (et, { len; elems })

(* UTF-8 codec (ADR 0051 prep): three modules need it now — [Parse]'s `_quote` arm builds a
   string literal, [Oracle] serialises one for the dumps, and [Eval] will read/write one at the
   file-I/O boundary. Same reasoning as [seq_of_list] above: the representation's constructors
   live here, not with any one of its callers. *)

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
