(* Persistent nud/led maps, install, slot precedence — see docs/architecture.md, "Grammar".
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

(* The mirror of [loosest]: strictly above every installable rule precedence, so *no* led rule
   folds and the parse takes exactly one nud atom. This is the precedence of a *juxtaposed*
   operand — one that no terminal separates from what comes after it, so nothing anchors a fold
   and any fold would swallow the neighbour instead of stopping (ADR 0075, konzept §3). Two
   constructs have that shape: an element of an *unseparated* `_rep` (ADR 0069), which reaches
   it through [slot_prec ~atom:true], and an operand written next to its siblings, which passes
   this value to [Parse.parse] directly. Nesting stays free either way — a nud is entered
   regardless of [min_prec], so only the width of a *single* operand is at stake.
   [max_int] rather than a printable constant: rule precedences are ordinary ints read from the
   source, so nothing smaller is safe — least of all a number lifted from ProScript's own tiers,
   which are one program's convention and not the interpreter's (ADR 0058). *)
let tightest = max_int

(* Slot precedence for parsing a PSlot's sub-expression (§2, §4.2): a slot immediately followed
   by a terminal parses at [loosest] — the terminal re-anchors the parse and has no led rule of
   its own, so it stops the fold regardless; capping at 0 instead would only, arbitrarily, lock
   the loosest operators (the statement separator `:`) out of such slots (ADR 0020). Otherwise the slot parses at
   the rule's precedence (prec−1 for right-associative rules, so the operator to the right binds
   tighter). [~atom] overrides both: an unseparated `_rep` element has no anchor at all
   (ADR 0069) and parses at [tightest] — this function is the *slot* entry into that law, not
   the law itself (ADR 0075), which is why a juxtaposed operand outside a pattern uses
   [tightest] directly instead of routing through here. *)
let slot_prec ~(prec : int) ~(right : bool) ~(next_is_term : bool) ~(atom : bool) : int =
  if atom then tightest
  else if next_is_term then loosest
  else if right then prec - 1
  else prec

(* What terminal (if any) follows a position in a pattern (spec_follow-gate.md): the shared
   notion behind both gates — `_opt`'s FIRST/FOLLOW decision and `_rep`'s stop terminal. [~outer]
   is the FOLLOW inherited from the enclosing `_opt`/`_rep`; at top level it is [None], meaning
   the unit ends there. A `_rep` in the tail is transparent — its own stop is whatever follows
   IT, so an `_opt`/`_rep` before a `_rep` gates on the `_rep`'s stop (ADR 0066). A slot or
   another `_opt` in the tail makes the FOLLOW undecidable: a slot's FIRST is effectively every
   token, and an `_opt`'s own gate needs FIRST *and* FOLLOW of what comes after it — out of scope
   (v1), same as two adjacent `_rep`s (`Build.check_follow`'s job, not this function's). *)
let rec follow_of ~(outer : string option) (pels : pelem list) : string option =
  match pels with
  | PTerm t :: _ -> Some t
  | PQuote (opening, _, _) :: _ -> Some opening
  | PRep _ :: rest -> follow_of ~outer rest
  | [] -> outer
  | PSlot _ :: _ -> raise (BuildError "a slot cannot be a FOLLOW (undecidable: FIRST is every token)")
  | POpt _ :: _ -> raise (BuildError "an _opt cannot be a FOLLOW (needs its own FIRST and FOLLOW)")
