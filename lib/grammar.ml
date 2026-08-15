(* persistente Maps, install, slotPrec — spec-interpreter1.md §2.
   The grammar is a persistent (immutable, structurally-shared) nud/led rule map: install
   produces a fresh version in O(log r), old versions stay valid, snapshots are O(1) (§3.1).
   [current] is the interpreter's live grammar ref; [install] itself is pure. *)

open Types

let empty : grammar = { v = 0; nud = StrMap.empty; led = StrMap.empty }

(* The interpreter's current grammar (§2). `_rule`/`_ruleright` bump it via [install]; macro
   values capture a snapshot of it at definition time; top-level units parse against it live. *)
let current : grammar ref = ref empty

(* Install a rule, yielding version v+1. A later rule with the same head+role is *prepended*
   (youngest wins — the documented redefinition semantics, §2). The per-head value is a list to
   prepare PEG ordered choice; in the rewrite each list is length 1 until a redefinition. *)
let install (g : grammar) (r : rule) : grammar =
  let prepend map =
    let existing = match StrMap.find_opt r.head map with Some l -> l | None -> [] in
    StrMap.add r.head (r :: existing) map
  in
  match r.role with
  | Nud -> { v = g.v + 1; nud = prepend g.nud; led = g.led }
  | Led -> { v = g.v + 1; nud = g.nud; led = prepend g.led }

let find_nud (g : grammar) (head : string) : rule list =
  match StrMap.find_opt head g.nud with Some l -> l | None -> []

let find_led (g : grammar) (head : string) : rule list =
  match StrMap.find_opt head g.led with Some l -> l | None -> []

(* The loosest possible [min_prec]: strictly below every installable rule precedence, so *every*
   led rule folds. Rule precedences are non-negative by construction — [Build.read_int] only
   accepts a [TNum (Int _)], and the tokenizer classifies a chunk as a number only when it starts
   with a digit (a sign is a separate token, konzept §1.3), so `_rule -1 …` cannot even lex.
   −1 is therefore already below all of them, and it is a real min_prec value in use: an
   `_ruleright 0` rule (ASSIGN_M) parses its trailing slot at prec−1 = −1. Kept as an ordinary
   int rather than [min_int] so the value stays reasonable to print and to do arithmetic on. *)
let loosest = -1

(* Slot precedence for parsing a PSlot's sub-expression (§2, §4.2): a slot immediately followed
   by a terminal parses at [loosest] — the terminal re-anchors the parse and has no led rule of
   its own, so it stops the fold regardless; capping at 0 instead would only, arbitrarily, lock
   the loosest operators (the statement separator `:`) out of such slots (ADR 0020). Otherwise the slot parses at
   the rule's precedence (prec−1 for right-associative rules, so the operator to the right binds
   tighter). *)
let slot_prec ~(prec : int) ~(right : bool) ~(next_is_term : bool) : int =
  if next_is_term then loosest else if right then prec - 1 else prec
