(* Persistent nud/led maps, install, slot precedence — see docs/architecture.md, "Grammar".
   The grammar is a persistent (immutable, structurally-shared) nud/led rule map: install
   produces a fresh version in O(log r), old versions stay valid, snapshots are O(1) (§3.1).
   [current] is the interpreter's live grammar ref; [install] itself is pure. *)

open Types

let empty : grammar =
  { v = 0; nud = StrMap.empty; led = StrMap.empty; nud_act = StrMap.empty; led_act = StrMap.empty }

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

(* How a slot shared by a group is anchored — its [next_is_term] and FOLLOW — given each
   candidate's tail behind it. Where the tails diverge right there, the divergence reads like an
   `_opt` (ADR 0093): led only by terminals and the pattern end it anchors the slot as a
   terminal-led `_opt` does, a slot-led tail does not; either way it hands down no FOLLOW. *)
let shared_anchor ~(end_is_term : bool) ~(outer : string option) (tails : cand list) :
    bool * string option =
  match partition tails with
  | [] | [ [] ] -> (end_is_term, outer)
  | [ (_, tail) :: _ ] -> (next_is_term ~end_is_term tail, slot_follow ~outer tail)
  | parts ->
      let slot_led = function (_, rest) :: _ -> branch_of rest = SlotLed | [] -> false in
      (not (List.exists slot_led parts), None)

(* Whether two rules of one head and role can never be told apart by the parser. They are walked
   in lockstep over their patterns (a led rule's leading slot is parsed before the rule is known,
   so the walk starts behind it); elements equal for the parser are shared, and where the rules
   differ one token must decide: distinct terminals, at most one pattern end, at most one
   slot-led rest. They conflict on: two slot-led rests, an `_opt`/`_rep` where they differ, one
   terminal beginning two different elements, a shared slot with another slot precedence in each
   rule ([shared_anchor]) or a shared body slot where they diverge, a shared `_opt`/`_rep` (unless terminal-led `_opt`) with another FOLLOW, and, for
   nud rules, differing `_unit` marks. Pure over patterns; [partition]/[branch_of] are the
   classification the parser's lockstep walk uses too. *)
exception Conflict

let conflicts (a : rule) (b : rule) : bool =
  let body (r : rule) =
    match r.role with
    | Nud -> r.pattern
    | Led -> (match r.pattern with _ :: rest -> rest | [] -> [])
  in
  let all_equal f = function
    | [] -> ()
    | c :: more -> let x = f c in List.iter (fun c' -> if f c' <> x then raise Conflict) more
  in
  let tails = List.map (fun (r, rest) -> (r, match rest with _ :: tail -> tail | [] -> [])) in
  (* a shared slot is parsed once, so every candidate must give it the same precedence; a body
     slot's extent is the one terminal behind it, so its candidates may not diverge there *)
  let check_slot (s : slot) group =
    match s.mode with
    | Body -> (match partition (tails group) with [] | [ _ ] -> () | _ :: _ :: _ -> raise Conflict)
    | Plain | Defer ->
        let next_is_term, _ =
          try shared_anchor ~end_is_term:false ~outer:None (tails group)
          with BuildError _ -> (false, None)
        in
        all_equal (fun ((r : rule), _) -> slot_prec ~prec:r.prec ~right:r.right ~next_is_term ~atom:false) group
  in
  let gate_follow (_, rest) =
    match rest with
    | POpt (PTerm _ :: _) :: _ | POpt (PQuote _ :: _) :: _ -> None
    | (POpt _ | PRep _) :: tail -> (try Some (follow_of ~outer:None tail) with BuildError _ -> None)
    | [] | (PTerm _ | PSlot _ | PQuote _) :: _ -> None
  in
  let rec walk (cands : cand list) =
    match partition cands with
    | [] | [ [] ] | [ (_, []) :: _ ] -> ()
    | [ (_, el :: _) :: _ as group ] ->
        (match el with
         | PSlot s -> check_slot s group
         | POpt _ | PRep _ -> all_equal gate_follow group
         | PTerm _ | PQuote _ -> ());
        walk (tails group)
    | parts ->
        let branches =
          List.filter_map
            (function [] -> None | (_, rest) :: _ as part -> Some (branch_of rest, part))
            parts
        in
        if List.exists (fun (br, _) -> br = Gated) branches then raise Conflict;
        (match List.filter (fun (br, _) -> br = SlotLed) branches with
         | _ :: _ :: _ -> raise Conflict
         | [] | [ _ ] -> ());
        let rec dup = function
          | [] -> ()
          | (Starts t, _) :: more ->
              if List.exists (fun (br, _) -> br = Starts t) more then raise Conflict;
              dup more
          | ((Ends | SlotLed | Gated), _) :: more -> dup more
        in
        dup branches;
        List.iter (function _ :: _ :: _ as part -> walk part | [] | [ _ ] -> ()) parts
  in
  a.role = b.role
  && String.equal a.head b.head
  && ((a.role = Nud && a.is_unit <> b.is_unit)
      || (try walk [ (a, body a); (b, body b) ]; false with Conflict -> true))

(* The rules of a youngest-first list that are in force: walking from the youngest, a rule stays
   unless a younger active rule has its shape or cannot be told apart from it. *)
let active (rules : rule list) : rule list =
  List.rev
    (List.fold_left
       (fun kept r ->
         if List.exists (fun k -> same_shape k r || conflicts k r) kept then kept else r :: kept)
       [] rules)

(* The rule as it is stored by [install] into grammar [g]: stamped with the version it creates. *)
let stamp (g : grammar) (r : rule) : rule = { r with rv = g.v + 1 }

(* Install a rule, yielding version v+1. The per-head list keeps every rule ever installed,
   youngest first, so removing a younger rule can bring older ones back; the active group of the
   head is recomputed here, not on lookup. *)
let install (g : grammar) (r : rule) : grammar =
  let r = stamp g r in
  let add all act =
    let existing = match StrMap.find_opt r.head all with Some l -> l | None -> [] in
    let full = r :: existing in
    (StrMap.add r.head full all, StrMap.add r.head (active full) act)
  in
  match r.role with
  | Nud -> let nud, nud_act = add g.nud g.nud_act in { g with v = g.v + 1; nud; nud_act }
  | Led -> let led, led_act = add g.led g.led_act in { g with v = g.v + 1; led; led_act }

(* Remove the rule stamped [r.rv] from the history of its head and role, as version v+1, and
   recompute that head's active group; [None] when no such rule is installed. *)
let remove (g : grammar) (r : rule) : grammar option =
  let drop all act =
    match StrMap.find_opt r.head all with
    | Some l when List.exists (fun x -> x.rv = r.rv) l ->
        let rest = List.filter (fun x -> x.rv <> r.rv) l in
        Some (StrMap.add r.head rest all, StrMap.add r.head (active rest) act)
    | Some _ | None -> None
  in
  match r.role with
  | Nud -> Option.map (fun (nud, nud_act) -> { g with v = g.v + 1; nud; nud_act }) (drop g.nud g.nud_act)
  | Led -> Option.map (fun (led, led_act) -> { g with v = g.v + 1; led; led_act }) (drop g.led g.led_act)

let find_nud (g : grammar) (head : string) : rule list =
  match StrMap.find_opt head g.nud_act with Some l -> l | None -> []

let find_led (g : grammar) (head : string) : rule list =
  match StrMap.find_opt head g.led_act with Some l -> l | None -> []
