(* persistente Maps, install, slotPrec — spec-interpreter1.md §2.
   The grammar is a persistent (immutable, structurally-shared) nud/led rule map: install
   produces a fresh version in O(log r), old versions stay valid, snapshots are O(1) (§3.1).
   [current] is the interpreter's live grammar ref; [install] itself is pure. *)

open Types

let empty : grammar = { v = 0; nud = StrMap.empty; led = StrMap.empty }

(* The interpreter's current grammar (§2). `_expr`/`_exprright` bump it via [install]; macro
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

(* Slot precedence for parsing a PSlot's sub-expression (§2, §4.2): a slot immediately followed
   by a terminal parses at 0 (the terminal re-anchors), otherwise at the rule's precedence
   (prec−1 for right-associative rules, so the operator to the right binds tighter). *)
let slot_prec ~(prec : int) ~(right : bool) ~(next_is_term : bool) : int =
  if next_is_term then 0 else if right then prec - 1 else prec
