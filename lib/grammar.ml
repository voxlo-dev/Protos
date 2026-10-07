(* Persistent nud/led maps, install, slot precedence — see docs/architecture.md, "Grammar".
   The grammar is a persistent (immutable, structurally-shared) nud/led rule map: install
   produces a fresh version in O(log r), old versions stay valid, snapshots are O(1) (§3.1).
   [current] is the interpreter's live grammar ref; [install] itself is pure. *)

open Types

let empty : grammar = { v = 0; nud = StrMap.empty; led = StrMap.empty }

(* The interpreter's current grammar (§2). `_rule`/`_ruleright` bump it via [install]; macro
   values capture a snapshot of it at definition time; top-level units parse against it live. *)
let current : grammar ref = ref empty

(* --- rule shapes and groups ------------------------------------------------ *)

(* Two patterns are equal for the parser when they have the same terminals and structure and each
   slot pair agrees in [mode] and [collect]; slot names and types steer nothing at parse time. *)
let same_slot (a : slot) (b : slot) = a.mode = b.mode && a.collect = b.collect

let rec same_pelem a b =
  match (a, b) with
  | PTerm x, PTerm y -> String.equal x y
  | PSlot x, PSlot y -> same_slot x y
  | POpt x, POpt y | PRep x, PRep y -> same_pels x y
  | PQuote (o1, s1, c1), PQuote (o2, s2, c2) ->
      String.equal o1 o2 && String.equal c1 c2 && same_slot s1 s2
  | (PTerm _ | PSlot _ | POpt _ | PRep _ | PQuote _), _ -> false

and same_pels x y = List.length x = List.length y && List.for_all2 same_pelem x y

(* Same role, head and parser-equal pattern: the younger of two such rules shadows the older. *)
let same_shape (a : rule) (b : rule) =
  a.role = b.role && String.equal a.head b.head && same_pels a.pattern b.pattern

(* The rules of a youngest-first list that are in force: the youngest of each shape. *)
let active (rules : rule list) : rule list =
  match rules with
  | [] | [ _ ] -> rules
  | _ :: _ :: _ ->
      List.rev
        (List.fold_left
           (fun kept r -> if List.exists (same_shape r) kept then kept else r :: kept)
           [] rules)

(* The rule as it is stored by [install] into grammar [g]: stamped with the version it creates. *)
let stamp (g : grammar) (r : rule) : rule = { r with rv = g.v + 1 }

(* Install a rule, yielding version v+1. The per-head value is every rule ever installed under it,
   youngest first; [active] picks the ones in force, so a younger rule of the same shape shadows
   the older and a rule of a different shape joins. *)
let install (g : grammar) (r : rule) : grammar =
  let r = stamp g r in
  let prepend map =
    let existing = match StrMap.find_opt r.head map with Some l -> l | None -> [] in
    StrMap.add r.head (r :: existing) map
  in
  match r.role with
  | Nud -> { v = g.v + 1; nud = prepend g.nud; led = g.led }
  | Led -> { v = g.v + 1; nud = g.nud; led = prepend g.led }

let find_nud (g : grammar) (head : string) : rule list =
  match StrMap.find_opt head g.nud with Some l -> active l | None -> []

let find_led (g : grammar) (head : string) : rule list =
  match StrMap.find_opt head g.led with Some l -> active l | None -> []

(* --- divergence of a group --------------------------------------------------- *)

(* A group member in a lockstep walk: the rule and the part of its pattern not yet consumed. *)
type cand = rule * pelem list

(* What a pattern's next element lets a parser decide on. *)
type branch =
  | Ends                  (* the pattern is over *)
  | Starts of string      (* a terminal (a [PQuote] counts by its opener) *)
  | SlotLed               (* a slot: every token starts it *)
  | Gated                 (* [POpt]/[PRep]: absent or repeated, so no single token decides *)

let branch_of : pelem list -> branch = function
  | [] -> Ends
  | PTerm t :: _ -> Starts t
  | PQuote (opening, _, _) :: _ -> Starts opening
  | PSlot _ :: _ -> SlotLed
  | (POpt _ | PRep _) :: _ -> Gated

(* Split candidates by whether their next element is the same for the parser (all-ended counts as
   one). Several parts mean the group diverges here; one part means the element is shared and
   parsed once. First-appearance order. *)
let partition (cands : cand list) : cand list list =
  let same_first (_, a) (_, b) =
    match (a, b) with
    | [], [] -> true
    | x :: _, y :: _ -> same_pelem x y
    | [], _ :: _ | _ :: _, [] -> false
  in
  let add parts c =
    let rec go = function
      | [] -> [ [ c ] ]
      | (h :: _ as part) :: more when same_first h c -> (part @ [ c ]) :: more
      | part :: more -> part :: go more
    in
    go parts
  in
  List.fold_left add [] cands

(* The loosest possible [min_prec]: strictly below every installable rule precedence, so *every*
   led rule folds. [Eval.eval_rule] rejects a negative precedence, so −1 is below all of them,
   and it is a real min_prec value in use: an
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

(* Whether a terminal anchors the end of a slot that is followed by [rest] — the input to
   [slot_prec]'s [~next_is_term]. [~end_is_term] answers for the end of the pattern list. A
   terminal-led `_opt` counts, a slot-led one does not (its content has no fixed anchor). *)
let next_is_term ~(end_is_term : bool) : pelem list -> bool = function
  | [] -> end_is_term
  | PTerm _ :: _ | PQuote _ :: _ -> true
  | PSlot _ :: _ | PRep _ :: _ -> false
  | POpt sub :: _ -> (
      match sub with
      | PTerm _ :: _ -> true
      | PQuote _ :: _ | PSlot _ :: _ | POpt _ :: _ | PRep _ :: _ | [] -> false)

(* A slot's own FOLLOW, handed down to whatever rule parses it: undecidable shapes (another slot
   or `_opt` right after) have none. *)
let slot_follow ~(outer : string option) (rest : pelem list) : string option =
  match rest with
  | PSlot _ :: _ | POpt _ :: _ -> None
  | [] | PTerm _ :: _ | PQuote _ :: _ | PRep _ :: _ -> follow_of ~outer rest
