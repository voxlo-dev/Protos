(* Persistent nud/led maps, install, slot precedence — see docs/architecture.md, "Grammar".
   The grammar is a persistent (immutable, structurally-shared) nud/led rule map: install
   produces a fresh version in O(log r), old versions stay valid, snapshots are O(1) (§3.1).
   [current] is the interpreter's live grammar ref; [install] itself is pure. *)

open Types

let empty : grammar =
  { v = 0; nud = StrMap.empty; led = StrMap.empty; nud_act = StrMap.empty; led_act = StrMap.empty;
    lex = [] }

(* The interpreter's current grammar (§2). `_rule`/`_ruleright` bump it via [install]; macro
   values capture a snapshot of it at definition time; top-level units parse against it live. *)
let current : grammar ref = ref empty

(* --- rule shapes and groups ------------------------------------------------ *)

(* Two patterns are equal for the parser when they have the same terminals and structure and each
   slot pair agrees in [mode] and [collect]; slot names and types steer nothing at parse time. *)
let same_mode (a : bindmode) (b : bindmode) =
  match a, b with
  | Plain, Plain | Defer, Defer | Body None, Body None -> true
  | Body (Some g), Body (Some h) -> g == h
  | (Plain | Defer | Body _), _ -> false

let same_slot (a : slot) (b : slot) = same_mode a.mode b.mode && a.collect = b.collect

(* A `_cap` steers nothing (ADR 0138): every lead, FOLLOW and anchor question reads a pattern
   with its leading caps inlined. *)
let rec uncap = function PCap (_, sub) :: rest -> uncap (sub @ rest) | pels -> pels

(* The binding a `_cap X` makes (ADR 0138): a scalar slot of any type, which is how the dst-sort
   check, the absent bindings and [Parse.reslot] see it. *)
let cap_slot (x : string) : slot = { sort = Sort TNil; dst = x; collect = false; mode = Plain }

(* A `_cap` compares by its sub-pattern only: like a slot name, the cap name steers nothing. *)
let rec same_pelem a b =
  match (a, b) with
  | PNotword x, PNotword y -> List.equal String.equal x y
  | PCap (_, x), PCap (_, y) -> same_pels x y
  | PTerm x, PTerm y -> String.equal x y
  | PSlot x, PSlot y -> same_slot x y
  | POpt x, POpt y | PRep x, PRep y -> same_pels x y
  | PAlt x, PAlt y -> List.length x = List.length y && List.for_all2 same_pels x y
  | (PTerm _ | PSlot _ | POpt _ | PRep _ | PAlt _ | PNotword _ | PCap _), _ -> false

and same_pels x y = List.length x = List.length y && List.for_all2 same_pelem x y

(* Same role, head and parser-equal pattern: the younger of two such rules shadows the older. *)
let same_shape (a : rule) (b : rule) =
  a.role = b.role && String.equal a.head b.head && same_pels a.pattern b.pattern

(* Slot [a] covers slot [b]: every value [b] accepts, [a] accepts too (ADR 0176). A raw or nil
   slot takes anything; [TSeq TNil] takes any sequence; else the tags must be the same. *)
let covers (a : slot) (b : slot) : bool =
  match a.sort, b.sort with
  | (Raw | Sort TNil), _ -> true
  | Sort _, Raw -> false
  | Sort ta, Sort tb -> ta = tb || (ta = TSeq TNil && (match tb with TSeq _ -> true | _ -> false))

(* The slots of a pattern in pattern order, nested ones included: parser-equal patterns line up. *)
let rec slots_of (pels : pelem list) : slot list =
  List.concat_map
    (function
      | PSlot s -> [ s ]
      | PTerm _ | PNotword _ -> []
      | PCap (_, sub) | POpt sub | PRep sub -> slots_of sub
      | PAlt bs -> List.concat_map slots_of bs)
    pels

(* Rule [younger] shadows rule [older] of one head and role: same shape, and their [prec] or
   [right] differ or [younger] covers [older] at every slot position (ADR 0176). Same-shape rules
   that shadow nothing of each other form a dispatch group. *)
let shadows (younger : rule) (older : rule) : bool =
  same_shape younger older
  && (younger.prec <> older.prec || younger.right <> older.right
      || List.for_all2 covers (slots_of younger.pattern) (slots_of older.pattern))

(* --- divergence of a group --------------------------------------------------- *)

(* A group member in a lockstep walk: the rule and the part of its pattern not yet consumed. *)
type cand = rule * pelem list

(* What a pattern's next element lets a parser decide on. *)
type branch =
  | Ends                  (* the pattern is over *)
  | Starts of string      (* a terminal *)
  | SlotLed               (* a slot: every token starts it *)
  | Excludes of string list  (* a [PNotword]: every token outside the set *)
  | Gated                 (* [POpt]/[PRep]: absent or repeated, so no single token decides *)

let rec branch_of : pelem list -> branch = function
  | [] -> Ends
  | PNotword ws :: _ -> Excludes ws
  | PCap (_, sub) :: rest -> branch_of (sub @ rest)
  | PTerm t :: _ -> Starts t
  | PSlot _ :: _ -> SlotLed
  | (POpt _ | PRep _ | PAlt _) :: _ -> Gated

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

(* The loosest [min_prec]: below every installable precedence ([Native.op_rule] rejects negative
   ones), so every led rule folds. An `_ruleright 0` rule parses its trailing slot at −1 too. *)
let loosest = -1

(* The mirror of [loosest]: above every installable precedence, so no led rule folds and the parse
   takes exactly one nud atom — the precedence of a juxtaposed operand, which no terminal anchors
   (ADR 0075). [max_int] because precedences are arbitrary source ints. *)
let tightest = max_int

(* Slot precedence (§2, §4.2): a slot followed by a terminal parses at [loosest], since the
   terminal stops the fold anyway (ADR 0020); otherwise at the rule's precedence (prec−1 when
   right-associative). [~atom] — an unseparated `_rep` element, unanchored (ADR 0069) — parses
   at [tightest]. *)
let slot_prec ~(prec : int) ~(right : bool) ~(next_is_term : bool) ~(atom : bool) : int =
  if atom then tightest
  else if next_is_term then loosest
  else if right then prec - 1
  else prec

(* The tokens that may come next (ADR 0137): the terminals of a set, or every token outside one.
   Both lists are sorted and unique. *)
type tset = Only of string list | Except of string list

let tset_none = Only []

let tset_union a b =
  let u = List.sort_uniq String.compare in
  let minus x y = List.filter (fun t -> not (List.mem t y)) x in
  let inter x y = List.filter (fun t -> List.mem t y) x in
  match (a, b) with
  | Only x, Only y -> Only (u (x @ y))
  | Only x, Except y | Except y, Only x -> Except (u (minus y x))
  | Except x, Except y -> Except (u (inter x y))

let tset_mem s t = match s with Only l -> List.mem t l | Except l -> not (List.mem t l)

let tset_disjoint a b =
  let subset x y = List.for_all (fun t -> List.mem t y) x in
  match (a, b) with
  | Only x, Only y -> not (List.exists (fun t -> List.mem t y) x)
  | Only x, Except y | Except y, Only x -> subset x y
  | Except _, Except _ -> false

(* The terminals of an `_alt`'s branches (T-044): the terminal leads, whether a branch is
   slot-led, and whether a branch is empty. Shared by [follow_of], [next_is_term], [slot_anchor]
   and the parser. *)
let alt_leads (branches : pelem list list) : tset * bool * bool =
  let lead (leads, slot_led, empty) b =
    match uncap b with
    | [] -> (leads, slot_led, true)
    | PTerm t :: _ -> (tset_union leads (Only [ t ]), slot_led, empty)
    | PNotword ws :: _ -> (tset_union leads (Except ws), slot_led, empty)
    | (PSlot _ | POpt _ | PRep _ | PAlt _ | PCap _) :: _ -> (leads, true, empty)
  in
  List.fold_left lead (tset_none, false, false) branches

(* The tokens that open an iteration of a `_rep` body ([tset_none] for a slot-led one). *)
let rep_leads (sub : pelem list) : tset =
  match uncap sub with
  | PAlt bs :: _ ->
      let leads, slot_led, _ = alt_leads bs in
      if slot_led then tset_none else leads
  | PTerm t :: _ -> Only [ t ]
  | PNotword ws :: _ -> Except ws
  | [] | (PSlot _ | POpt _ | PRep _ | PCap _) :: _ -> tset_none

(* What terminals follow a position in a pattern: the FOLLOW behind both `_opt`'s gate and
   `_rep`'s stop, a set ([[]]: none, the unit ends). [~outer] is the FOLLOW inherited from the
   enclosing `_opt`/`_rep`/`_alt` ([[]] at top level). A terminal-led `_rep` in the tail adds its
   leads, a slot-led one is transparent (ADR 0066); a slot or an `_opt` there makes the FOLLOW
   undecidable. *)
let rec follow_of ~(outer : tset) (pels : pelem list) : tset =
  match pels with
  | PTerm t :: _ -> Only [ t ]
  | PNotword ws :: _ -> Except ws
  | PCap (_, sub) :: rest -> follow_of ~outer (sub @ rest)
  | PRep sub :: rest -> tset_union (rep_leads sub) (follow_of ~outer rest)
  | PAlt bs :: rest ->
      let leads, slot_led, empty = alt_leads bs in
      if slot_led then
        raise (BuildError "a slot-led _alt cannot be a FOLLOW (undecidable: FIRST is every token)");
      if empty then tset_union leads (follow_of ~outer rest) else leads
  | [] -> outer
  | PSlot _ :: _ -> raise (BuildError "a slot cannot be a FOLLOW (undecidable: FIRST is every token)")
  | POpt _ :: _ -> raise (BuildError "an _opt cannot be a FOLLOW (needs its own FIRST and FOLLOW)")

(* Whether a terminal anchors the end of a slot that is followed by [rest] — the input to
   [slot_prec]'s [~next_is_term]. [~end_is_term] answers for the end of the pattern list. A
   terminal-led `_opt` or `_rep` counts, a slot-led one does not (its content has no fixed anchor). *)
let next_is_term ~(end_is_term : bool) (rest : pelem list) : bool =
  match uncap rest with
  | [] -> end_is_term
  | PTerm _ :: _ | PNotword _ :: _ -> true
  | PSlot _ :: _ | PCap _ :: _ -> false
  | PRep sub :: _ -> rep_leads sub <> tset_none
  | PAlt bs :: _ ->
      let _, slot_led, _ = alt_leads bs in
      not slot_led
  | POpt sub :: _ -> (
      match uncap sub with
      | PTerm _ :: _ | PNotword _ :: _ -> true
      | PSlot _ :: _ | POpt _ :: _ | PRep _ :: _ | PAlt _ :: _ | PCap _ :: _ | [] -> false)

(* A slot's anchoring terminals (ADR 0126): every terminal that can end it, handed down to
   whatever rule parses it and stopping that parse's led fold. [closed]: one of them must follow,
   so the slot keeps its unit open across a newline; an optional anchor (a terminal-led `_opt`, a
   group's divergence) stops folds but leaves the newline a unit boundary. *)
type anchor = { terms : tset; closed : bool }

let no_anchor = { terms = tset_none; closed = false }

(* A terminal- or `_notword`-led `_opt` adds its lead to what follows it; undecidable shapes
   (another slot, a slot-led `_opt`) give none. Where the pattern ends with no [outer], the rule
   ends wherever its own enclosing slot does: [~enclosing], already on the stack and so never
   closed here. *)
let rec slot_anchor ~(outer : tset) ~(enclosing : tset) (rest : pelem list) : anchor =
  let opt_lead sub =
    match uncap sub with
    | PTerm t :: _ -> Some (Only [ t ])
    | PNotword ws :: _ -> Some (Except ws)
    | [] | (PSlot _ | POpt _ | PRep _ | PAlt _ | PCap _) :: _ -> None
  in
  match uncap rest with
  | POpt sub :: after when opt_lead sub <> None ->
      let more = (slot_anchor ~outer ~enclosing after).terms in
      { terms = tset_union (Option.get (opt_lead sub)) more; closed = false }
  | PAlt bs :: after ->
      let leads, slot_led, empty = alt_leads bs in
      if slot_led then no_anchor
      else if not empty then { terms = leads; closed = true }
      else (
        match follow_of ~outer after with
        | exception BuildError _ -> no_anchor
        | ts ->
            let ts = if ts = tset_none then enclosing else ts in
            { terms = tset_union leads ts; closed = false })
  | PSlot _ :: _ | POpt _ :: _ | PCap _ :: _ -> no_anchor
  (* a terminal-led `_rep`'s leads join the anchor; closedness is the anchor behind it *)
  | PRep sub :: after when rep_leads sub <> tset_none -> (
      match follow_of ~outer after with
      | exception BuildError _ -> no_anchor
      | _ ->
          let behind = slot_anchor ~outer ~enclosing after in
          { behind with terms = tset_union (rep_leads sub) behind.terms })
  | ([] | PTerm _ :: _ | PNotword _ :: _ | PRep _ :: _) as rest -> (
      match follow_of ~outer rest with
      | ts when ts = tset_none -> { terms = enclosing; closed = false }
      | ts -> { terms = ts; closed = true }
      | exception BuildError _ -> no_anchor)

(* How a slot shared by a group is anchored — its [next_is_term] and [anchor] — given each
   candidate's tail behind it. Where the tails diverge right there, the divergence reads like an
   `_opt` (ADR 0093): led only by terminals and the pattern end it anchors the slot by every
   branch's lead, optionally; a slot-led tail anchors nothing. *)
let shared_anchor ~(end_is_term : bool) ~(outer : tset) ~(enclosing : tset)
    (tails : cand list) : bool * anchor =
  match partition tails with
  | [] | [ [] ] -> (end_is_term, slot_anchor ~outer ~enclosing [])
  | [ (_, tail) :: _ ] -> (next_is_term ~end_is_term tail, slot_anchor ~outer ~enclosing tail)
  | parts ->
      let slot_led = function (_, rest) :: _ -> branch_of rest = SlotLed | [] -> false in
      if List.exists slot_led parts then (false, no_anchor)
      else
        let lead = function
          | (_, rest) :: _ -> (
              match branch_of rest with
              | Starts t -> Only [ t ]
              | Excludes ws -> Except ws
              | Ends | Gated -> (slot_anchor ~outer ~enclosing rest).terms
              | SlotLed -> tset_none)
          | [] -> tset_none
        in
        (true, { terms = List.fold_left (fun acc p -> tset_union acc (lead p)) tset_none parts; closed = false })

(* The precedence a slot falls back to when its optional anchor is absent (ADR 0187): the open
   precedence of the rule a terminal-led `_opt` follows, or of a divergence's ending branch. [None]
   where no branch may end at the slot, so a missing anchor is the parse error it always was. *)
let reopen_prec (tails : cand list) : int option =
  let open_prec (r : rule) = slot_prec ~prec:r.prec ~right:r.right ~next_is_term:false ~atom:false in
  let opt_led rest =
    match uncap rest with
    | POpt sub :: _ -> (
        match uncap sub with
        | PTerm _ :: _ | PNotword _ :: _ -> true
        | [] | (PSlot _ | POpt _ | PRep _ | PAlt _ | PCap _) :: _ -> false)
    | [] | (PTerm _ | PSlot _ | PRep _ | PAlt _ | PNotword _ | PCap _) :: _ -> false
  in
  match partition tails with
  | [] | [ [] ] -> None
  | [ (r, rest) :: _ ] -> if opt_led rest then Some (open_prec r) else None
  | parts ->
      List.find_map
        (function (r, rest) :: _ when branch_of rest = Ends -> Some (open_prec r) | _ -> None)
        parts

(* Whether two rules of one head and role can never be told apart by the parser (ADR 0093): a
   lockstep walk over their patterns, sharing what is parser-equal and requiring one token to
   decide where they differ. The conflict cases are listed in docs/architecture.md, "Grammar". *)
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
    | Body _ -> (match partition (tails group) with [] | [ _ ] -> () | _ :: _ :: _ -> raise Conflict)
    | Plain | Defer ->
        let next_is_term, _ =
          try shared_anchor ~end_is_term:false ~outer:tset_none ~enclosing:tset_none (tails group)
          with BuildError _ -> (false, no_anchor)
        in
        all_equal (fun ((r : rule), _) -> slot_prec ~prec:r.prec ~right:r.right ~next_is_term ~atom:false) group
  in
  let gate_follow (_, rest) =
    match rest with
    | POpt sub :: _
      when (match uncap sub with PTerm _ :: _ | PNotword _ :: _ -> true | _ -> false) ->
        None
    | (POpt _ | PRep _ | PAlt _) :: tail ->
        (try Some (follow_of ~outer:tset_none tail) with BuildError _ -> None)
    | [] | (PTerm _ | PSlot _ | PNotword _ | PCap _) :: _ -> None
  in
  (* a shared `_cap` is walked as its sub-pattern inlined *)
  let rec walk (cands : cand list) =
    match partition cands with
    | [ ((_, PCap _ :: _) :: _ as group) ] -> walk (List.map (fun (r, rest) -> (r, uncap rest)) group)
    | [] | [ [] ] | [ (_, []) :: _ ] -> ()
    | [ (_, el :: _) :: _ as group ] ->
        (match el with
         | PSlot s -> check_slot s group
         | POpt _ | PRep _ | PAlt _ -> all_equal gate_follow group
         | PTerm _ | PNotword _ -> ()
         | PCap _ -> failwith "internal: a shared _cap is inlined above");
        walk (tails group)
    | parts ->
        let branches =
          List.filter_map
            (function [] -> None | (_, rest) :: _ as part -> Some (branch_of rest, part))
            parts
        in
        check_branches branches;
        List.iter (function _ :: _ :: _ as part -> walk part | [] | [ _ ] -> ()) parts
  and check_branches branches =
        if List.exists (fun (br, _) -> br = Gated) branches then raise Conflict;
        (* a `_notword`-led tail is the one default beside the terminals, and excludes each of them *)
        (match List.filter_map (function (Excludes ws, _) -> Some ws | _ -> None) branches with
         | [] -> ()
         | [ ws ] ->
             let clash (br, _) =
               match br with
               | SlotLed -> true
               | Starts t -> not (List.mem t ws)
               | Ends | Gated | Excludes _ -> false
             in
             if List.exists clash branches then raise Conflict
         | _ :: _ :: _ -> raise Conflict);
        (match List.filter (fun (br, _) -> br = SlotLed) branches with
         | _ :: _ :: _ -> raise Conflict
         | [] | [ _ ] -> ());
        let rec dup = function
          | [] -> ()
          | (Starts t, _) :: more ->
              if List.exists (fun (br, _) -> br = Starts t) more then raise Conflict;
              dup more
          | ((Ends | SlotLed | Gated | Excludes _), _) :: more -> dup more
        in
        dup branches
  in
  a.role = b.role
  && String.equal a.head b.head
  && (try walk [ (a, body a); (b, body b) ]; false with Conflict -> true)

(* The rules of a youngest-first list that are in force: walking from the youngest, a rule stays
   unless a younger active rule shadows it or cannot be told apart from it. *)
let active (rules : rule list) : rule list =
  List.rev
    (List.fold_left
       (fun kept r ->
         if List.exists (fun k -> shadows k r || conflicts k r) kept then kept else r :: kept)
       [] rules)


(* The one monotonic clock: a rule's identity ([rv]/[lv]) and every grammar version come from it,
   so no two differ by accident. Reset with the dictionary. *)
let clock = ref 0
let tick () : int = incr clock; !clock
let reset_clock () = clock := 0

(* The head's active group once [r] is installed as its youngest rule, derived from the group
   before ([act]) without walking the history ([full]) where that is exact: [r] shadows nothing, or
   only rules of its own shape and precedence that it covers, which shadowed exactly what [r] now
   does (ADR 0163, 0176). Any other eviction can revive a rule only an evicted one held back, so
   it takes the full walk. *)
let active_after_add (r : rule) (act : rule list) (full : rule list) : rule list =
  let shadowed k = shadows r k || conflicts r k in
  let same_class k = same_shape r k && r.prec = k.prec && r.right = k.right in
  match List.partition shadowed act with
  | [], _ -> r :: act
  | evicted, kept when List.for_all same_class evicted -> r :: kept
  | _ :: _, _ -> active full

(* Insert an already-stamped rule (it keeps its [rv]) and set the grammar's version to [v]. The
   per-head list keeps every rule installed and not withdrawn, youngest first, so removing a
   younger rule can bring older ones back; the active group of the head is kept here, not on
   lookup. *)
let add_at (g : grammar) (r : rule) ~(v : gv) : grammar =
  let add all act =
    let existing = match StrMap.find_opt r.head all with Some l -> l | None -> [] in
    let group = match StrMap.find_opt r.head act with Some l -> l | None -> [] in
    let full = r :: existing in
    (StrMap.add r.head full all, StrMap.add r.head (active_after_add r group full) act)
  in
  match r.role with
  | Nud -> let nud, nud_act = add g.nud g.nud_act in { g with v; nud; nud_act }
  | Led -> let led, led_act = add g.led g.led_act in { g with v; led; led_act }

(* Remove the rule stamped [r.rv] from the history of its head and role, setting the version to
   [v]; [None] when no such rule is held. A rule outside the active group shadows nothing, so the
   group is recomputed only when the rule was in it. *)
let remove_at (g : grammar) (r : rule) ~(v : gv) : grammar option =
  let drop all act =
    match StrMap.find_opt r.head all with
    | Some l when List.exists (fun x -> x.rv = r.rv) l ->
        let rest = List.filter (fun x -> x.rv <> r.rv) l in
        let group = match StrMap.find_opt r.head act with Some l -> l | None -> [] in
        let group' =
          if List.exists (fun x -> x.rv = r.rv) group then active rest else group
        in
        Some (StrMap.add r.head rest all, StrMap.add r.head group' act)
    | Some _ | None -> None
  in
  match r.role with
  | Nud -> Option.map (fun (nud, nud_act) -> { g with v; nud; nud_act }) (drop g.nud g.nud_act)
  | Led -> Option.map (fun (led, led_act) -> { g with v; led; led_act }) (drop g.led g.led_act)

(* Install a rule, keeping its identity, at a fresh version. *)
let install (g : grammar) (r : rule) : grammar = add_at g r ~v:(tick ())

(* Remove the rule stamped [r.rv] at a fresh version; [None] when no such rule is installed. *)
let remove (g : grammar) (r : rule) : grammar option = remove_at g r ~v:(tick ())

(* Whether the rule (by identity) is installed in [g]. *)
let is_active (g : grammar) (rv : rulev) : bool =
  match rv with
  | Syntax r ->
      let all = match r.role with Nud -> g.nud | Led -> g.led in
      (match StrMap.find_opt r.head all with
       | Some l -> List.exists (fun x -> x.rv = r.rv) l
       | None -> false)
  | Lexical l -> List.exists (fun x -> x.lv = l.lv) g.lex

let find_nud (g : grammar) (head : string) : rule list =
  match StrMap.find_opt head g.nud_act with Some l -> l | None -> []

let find_led (g : grammar) (head : string) : rule list =
  match StrMap.find_opt head g.led_act with Some l -> l | None -> []

(* --- lexical rules (ADR 0129) ------------------------------------------------ *)

(* Add a lexical rule, keeping its [lv], at a fresh version; the rule becomes the youngest. *)
let add_lex (g : grammar) (r : lexrule) : grammar = { g with v = tick (); lex = r :: g.lex }

(* Withdraw the lexical rule stamped [r.lv] at a fresh version; [None] when it is not held. *)
let remove_lex (g : grammar) (r : lexrule) : grammar option =
  if List.exists (fun x -> x.lv = r.lv) g.lex then
    Some { g with v = tick (); lex = List.filter (fun x -> x.lv <> r.lv) g.lex }
  else None

(* --- grammar values (ADR 0141/0146) ------------------------------------------ *)

(* The grammar those rules alone form: a fresh version, active groups computed, lexical rules
   youngest first. The rules keep their identity ([rv]/[lv]). *)
let of_rules (rules : rulev list) : grammar =
  let syn = List.filter_map (function Syntax r -> Some r | Lexical _ -> None) rules in
  let lex = List.filter_map (function Lexical l -> Some l | Syntax _ -> None) rules in
  let by_age_desc_lex = List.sort (fun a b -> compare b.lv a.lv) lex in
  let oldest_first = List.sort (fun a b -> compare a.rv b.rv) syn in
  let top = List.fold_left max 0 (List.map (fun r -> r.rv) syn @ List.map (fun l -> l.lv) lex) in
  let g = List.fold_left (fun g r -> add_at g r ~v:top) { empty with v = top } oldest_first in
  { g with lex = by_age_desc_lex }

(* [g] plus the rules a slot's own pattern holds, keeping their [rv]. *)
let with_rules (g : grammar) (rules : rule list) : grammar =
  let oldest_first = List.sort (fun a b -> compare a.rv b.rv) rules in
  let v = List.fold_left (fun m r -> max m r.rv) g.v rules in
  List.fold_left (fun g r -> add_at g r ~v) g oldest_first
