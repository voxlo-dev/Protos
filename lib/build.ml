(* eval_build, _macro-Identitaeten, _rule — spec-interpreter1.md §7.
   The meta layer: a small recursive-descent evaluator over the bootstrap sub-language. It
   builds first-class meta values (_macro/_pattern/_word/_bind), handles the binding forms
   (`_store KEY V`, `KEY = V`) and installs grammar rules (`_rule`/`_ruleright`). Lookups go
   against the one dict (no B/D split, §7a). This module also owns the global program state that
   §12 leaves no other home for: the dict [mem] and the body-id counter (§12 keeps [current] in
   grammar.ml). *)

open Types

(* --- global program state -------------------------------------------------- *)

let mem : (string, value) Hashtbl.t = Hashtbl.create 256
let next_body_id = ref 1 (* 0 is reserved for the top-level frame *)
let fresh_body_id () = let i = !next_body_id in incr next_body_id; i

(* Slot-type registry (ADR 0040): `_type <key> <typ>` declares a key's type once and for all.
   Deliberately NOT a field on the dict entry — §1.1 says the dict holds *program* state, and a
   type declaration outlives (and precedes) any value the key ever holds. *)
let types : (string, ttag) Hashtbl.t = Hashtbl.create 64

(* Where a key's string came from: set by `_read`, read only by `_exec` when it names the stream
   it is about to drive (ADR 0061). Diagnostics, not program state — nothing can observe it, the
   same standing `macro.dline` has (ADR 0050). It is NOT a handle table (ADR 0051): it holds no
   resource, and losing an entry costs a good error message, never a semantics. *)
let origin : (string, string) Hashtbl.t = Hashtbl.create 16

(* Every dict write goes through here, so a key that is overwritten by anything other than a
   `_read` loses its origin rather than keeping a stale one. *)
let set_mem k v = Hashtbl.remove origin k; Hashtbl.replace mem k v

(* clear program state (dict + type registry + body-id counter) — fresh run / test isolation *)
let reset () =
  Hashtbl.reset mem; Hashtbl.reset types; Hashtbl.reset origin; next_body_id := 1

(* `_bind k` takes the slot type from k's declaration, not from whatever k happens to hold
   (ADR 0040). The old dict snapshot is why the prelude had to preload slot keys with dummies. *)
let declared k =
  match Hashtbl.find_opt types k with
  | Some t -> t
  | None -> raise (BuildError (Printf.sprintf "_bind %s: no _type declaration for this key" k))

let nt_slot k = { typ = declared k; dst = k; collect = false; defer = false }

(* An `_bindcollect` slot coerces per *element*, so its declared type must be a sequence and the
   slot carries the element type; the dst ends up holding the whole sequence. *)
let collect_slot k =
  match declared k with
  | TSeq et -> { typ = et; dst = k; collect = true; defer = false }
  | TNil | TValue | TKey | TMacro | TPattern | TNT | TChar ->
      raise (BuildError (Printf.sprintf "_bindcollect %s: declared type is not a sequence" k))

(* --- cursor over a meta token stream --------------------------------------- *)

(* [cap] is the grammar every `_macro` built by this cursor freezes (ADR 0031). For a UMeta unit
   it is the grammar current at execution — an executed definition captures where it runs. For an
   inline slice it is the grammar the enclosing unit was parsed under, threaded in by [build_one].
   A nested `_macro` inside the slice runs on the same cursor and therefore inherits it. *)
type bstate = { toks : tok array; mutable pos : int; cap : grammar }

(* peeks the token KIND — nothing in the meta layer needs a token's source span *)
let bpeek st = if st.pos < Array.length st.toks then Some st.toks.(st.pos).k else None
let badv st = st.pos <- st.pos + 1
let skip_nl st = while (match bpeek st with Some TNL -> true | _ -> false) do badv st done

let read_name st =
  skip_nl st;
  match bpeek st with
  | Some (TWord w) -> badv st; w
  | _ -> raise (BuildError "expected a name")

let read_int st =
  skip_nl st;
  match bpeek st with
  | Some (TNum (Int i)) -> badv st; i
  | _ -> raise (BuildError "expected an integer precedence")

let expect st w =
  skip_nl st;
  match bpeek st with
  | Some (TWord x) when String.equal x w -> badv st
  | _ -> raise (BuildError (Printf.sprintf "expected %S" w))

(* Type expression (ADR 0040): a leaf name, or `listof <typ>` right-recursively. `string` is
   sugar for `listof char` — the char case of a sequence is not a separate type (ADR 0039). *)
let rec read_type st : ttag =
  match read_name st with
  | "nil" -> TNil | "value" -> TValue | "key" -> TKey | "macro" -> TMacro
  | "pattern" -> TPattern | "nt" -> TNT | "char" -> TChar
  | "string" -> TSeq TChar
  | "listof" -> TSeq (read_type st)
  | w -> raise (BuildError (Printf.sprintf "%S is not a type" w))

(* Declare-once: a key has exactly one type, forever — a second `_type` is an error even with an
   identical type, so a slot's meaning cannot drift under an already-installed rule. *)
let declare_type k t =
  if Hashtbl.mem types k then
    raise (BuildError (Printf.sprintf "_type %s: already declared" k));
  Hashtbl.replace types k t

(* Any slot reachable in a pelem sequence — used to keep an `_opt` inside `_rep` slot-free so the
   rep body stays flat (walk_rep binds one value per iteration, konzept §3.4). *)
let rec pattern_has_slot = function
  | [] -> false
  | PSlot _ :: _ | PQuote _ :: _ -> true
  | (POpt sub | PRep sub) :: rest -> pattern_has_slot sub || pattern_has_slot rest
  | PTerm _ :: rest -> pattern_has_slot rest

(* --- value building + rule install ----------------------------------------- *)

let rec build st : value =
  skip_nl st;
  match bpeek st with
  | Some (TNum n) -> badv st; Val n
  | Some (TWord "_macro") -> build_macro st
  | Some (TWord "_pattern") -> Pat (build_pattern st)
  (* value position: a terminal IS its name, i.e. a string (ADR 0056) *)
  | Some (TWord "_word") -> badv st; seq_of_string (read_name st)
  | Some (TWord "_bind") -> badv st; NT (nt_slot (read_name st))
  | Some (TWord "_get") ->
      (* value position ⇒ two derefs, mem[mem[X]] (§1.4) *)
      badv st;
      let k = read_name st in
      (match Hashtbl.find_opt mem k with
       | Some (Key k2) -> (
           match Hashtbl.find_opt mem k2 with
           | Some v -> v
           | None -> raise (BuildError (Printf.sprintf "_get %s: %s is undefined" k k2)))
       | Some _ -> raise (BuildError (Printf.sprintf "_get %s: not a key" k))
       | None -> raise (BuildError (Printf.sprintf "_get %s: undefined" k)))
  | Some (TWord name) ->
      badv st;
      (match Hashtbl.find_opt mem name with
       | Some v -> v
       | None -> raise (BuildError (Printf.sprintf "%s: undefined key" name)))
  | Some TNL -> raise (BuildError "unexpected newline building a value")
  | None -> raise (BuildError "unexpected end of meta unit")

(* `_macro`: assign a fresh body_id, freeze the capture grammar, defer the body parse (§5, §7c).
   The raw body slice keeps its internal TNL for lazy segmentation at first activation. *)
and build_macro st =
  badv st (* past _macro *);
  let start = st.pos in
  let bal = ref 1 in
  while !bal > 0 do
    match bpeek st with
    | None -> raise (BuildError "unterminated _macro")
    | Some (TWord w) when Lex.is_end_opener w -> incr bal; badv st
    | Some (TWord "_end") -> decr bal; badv st
    | Some _ -> badv st
  done;
  let body = Array.sub st.toks start (st.pos - 1 - start) (* excludes the closing _end *) in
  Macro { id = fresh_body_id (); toks = Array.to_list body; cap = st.cap; parse = None }

and build_pattern st =
  badv st (* past _pattern *);
  read_pelems st ~in_rep:false ~top:true

(* `_quote _word <open> _bind <key> _word <close> _end` (ADR 0044). The shape is read literally — any
   deviation is a BuildError, so [PQuote]'s triple can never be built from something else. The
   key must be `string`-declared: the slot always binds a [TSeq TChar] literal, and checking it
   here is what lets [Parse] skip the bind guard entirely. *)
and read_quote st =
  badv st (* past _quote *);
  expect st "_word";
  let opening = read_name st in
  expect st "_bind";
  let key = read_name st in
  (match declared key with
   | TSeq TChar -> ()
   | TNil | TValue | TKey | TMacro | TPattern | TNT | TChar | TSeq _ ->
       raise (BuildError (Printf.sprintf "_quote %s: the slot key must be declared string" key)));
  expect st "_word";
  let closing = read_name st in
  expect st "_end";
  PQuote (opening, { typ = TSeq TChar; dst = key; collect = false; defer = false }, closing)

(* Read a pelem sequence up to its `_end`. `_opt`/`_rep` are `_end`-closed sub-patterns, read by
   recursion (each consumes its own `_end`), analogous to `_pattern … _end` — keeping `[`/`]`
   free as surface terminals. Gating (§ spec, LL(1)): `_opt` must be terminal-led; `_bindcollect`
   only inside `_rep`; a plain `_bind` (like `_binddefer`) not inside `_rep`. [top] is false inside an
   `_opt`/`_rep` sub-pattern — `_quote` is barred there (v1). *)
and read_pelems st ~in_rep ~top =
  let pels = ref [] and stop = ref false in
  while not !stop do
    skip_nl st;
    match bpeek st with
    | Some (TWord "_end") -> badv st; stop := true
    | Some (TWord "_word") -> badv st; pels := PTerm (read_name st) :: !pels
    | Some (TWord "_bind") ->
        badv st;
        if in_rep then raise (BuildError "a plain _bind inside _rep must be _bindcollect");
        pels := PSlot (nt_slot (read_name st)) :: !pels
    | Some (TWord "_binddefer") ->
        badv st;
        if in_rep then raise (BuildError "_binddefer inside _rep is out of scope");
        (* a deferred slot always binds a synthesised macro, so its type is TMacro regardless of
           the key's current dict type; [nt_slot] still enforces "preload the key" (§7b) *)
        pels := PSlot { (nt_slot (read_name st)) with typ = TMacro; defer = true } :: !pels
    | Some (TWord "_bindcollect") ->
        badv st;
        if not in_rep then raise (BuildError "_bindcollect is only valid inside a _rep block");
        pels := PSlot (collect_slot (read_name st)) :: !pels
    | Some (TWord "_quote") ->
        (* v1: no nesting — walk_opt expects a PTerm-led sub-pattern and walk_rep a flat body *)
        if not top then raise (BuildError "_quote inside _opt/_rep is out of scope");
        pels := read_quote st :: !pels
    | Some (TWord "_opt") ->
        badv st;
        let sub = read_pelems st ~in_rep:false ~top:false in
        (match sub with
         | PTerm _ :: _ -> ()
         | _ -> raise (BuildError "_opt sub-pattern must be terminal-led"));
        (* inside _rep an _opt may only gate terminals (e.g. an optional separator), else its
           slot bindings would break walk_rep's flat one-value-per-iteration contract *)
        if in_rep && pattern_has_slot sub then
          raise (BuildError "_opt inside _rep may only contain terminals (no slots)");
        pels := POpt sub :: !pels
    | Some (TWord "_rep") ->
        badv st;
        if in_rep then raise (BuildError "nested _rep is out of scope");
        let sub = read_pelems st ~in_rep:true ~top:false in
        (* ≥1 collect slot ⇒ each iteration consumes ≥1 token ⇒ the loop makes progress *)
        if not (List.exists (function PSlot _ -> true | _ -> false) sub) then
          raise (BuildError "_rep body must contain at least one _bindcollect slot");
        pels := PRep sub :: !pels
    | Some _ -> raise (BuildError "unexpected token in _pattern")
    | None -> raise (BuildError "unterminated _pattern/_opt/_rep (missing _end)")
  done;
  let ordered = List.rev !pels in
  check_rep_stops ordered;
  ordered

(* LL(1) gating: a `_rep` block must be immediately followed by a *stop terminal* in its
   enclosing pattern — the match repeats until it sees that terminal (no backtracking). *)
and check_rep_stops = function
  | PRep _ :: (PTerm _ :: _ as rest) -> check_rep_stops rest
  | PRep _ :: _ -> raise (BuildError "_rep must be immediately followed by a stop terminal")
  | _ :: rest -> check_rep_stops rest
  | [] -> ()

(* `_rule <prec> _pattern … _end <macro>`: resolve the macro argument NOW (snapshot into the
   rule, §3.2), derive nud/led + head from pattern[0], and install (§7). *)
and install_rule st ~right =
  badv st (* past _rule/_ruleright *);
  let prec = read_int st in
  let pattern =
    skip_nl st;
    match bpeek st with
    | Some (TWord "_pattern") -> build_pattern st
    | _ -> raise (BuildError "_rule expects a _pattern")
  in
  let macro_val = build st in
  (match macro_val with Macro _ -> () | _ -> raise (BuildError "_rule argument is not a macro"));
  let role, head =
    match pattern with
    | PTerm t :: _ -> (Nud, t)
    (* a quote is terminal-led by construction, so its opening delimiter is the head *)
    | PQuote (opening, _, _) :: _ -> (Nud, opening)
    | PSlot _ :: PQuote _ :: _ ->
        raise (BuildError "a led rule's head must be a terminal, not a _quote")
    | PSlot s :: PTerm t :: _ ->
        (* a led rule's lead slot is already parsed by [led_loop] before the rule is even known,
           so its token extent is unrecoverable — it cannot be deferred *)
        if s.defer then raise (BuildError "a led rule's leading slot cannot be _binddefer");
        (Led, t)
    | _ -> raise (BuildError "invalid rule pattern: need a leading terminal (nud) or slot+terminal (led)")
  in
  Grammar.current :=
    Grammar.install !Grammar.current { prec; right; role; head; pattern; macro = macro_val }

(* Build one first-class value from a raw token slice (an inline `_macro … _end` / `_pattern … _end`
   captured by the Pratt parser, §7c). A fresh cursor reuses [build] verbatim, so the inline form
   allocates its body_id exactly like a named one — at first eval, not at install. [cap] is passed
   in rather than read from [Grammar.current]: the node froze it at parse time (ADR 0031). *)
let build_one ~(cap : grammar) (toks : tok list) : value =
  let st = { toks = Array.of_list toks; pos = 0; cap } in
  let v = build st in
  skip_nl st;
  if st.pos <> Array.length st.toks then
    raise
      (BuildError
         (Printf.sprintf "trailing token %s after inline meta value"
            (describe_tok st.toks.(st.pos))));
  v

(* Evaluate one UMeta unit's tokens: perform its side effect (bind / install), return its value
   (Nil for bindings and installs, §6.1; the built value for a bare value form). *)
let eval_build (toks : tok list) : value =
  let st = { toks = Array.of_list toks; pos = 0; cap = !Grammar.current } in
  skip_nl st;
  match bpeek st with
  | None -> raise (BuildError "empty meta unit")
  | Some (TWord "_store") ->
      badv st; let k = read_name st in let v = build st in set_mem k v; Nil
  | Some (TWord "_del") -> badv st; let k = read_name st in Hashtbl.remove mem k; Hashtbl.remove origin k; Nil
  | Some (TWord "_type") ->
      (* declaration only — no dict write: a type is not program state (§1.1) *)
      badv st; let k = read_name st in declare_type k (read_type st); Nil
  | Some (TWord "_rule") -> install_rule st ~right:false; Nil
  | Some (TWord "_ruleright") -> install_rule st ~right:true; Nil
  | Some (TWord ("_macro" | "_pattern" | "_word" | "_bind" | "_get")) -> build st
  | Some (TNum _) -> build st
  | Some (TWord _) ->
      (* KEY = VALUE binding form *)
      let k = read_name st in expect st "="; let v = build st in set_mem k v; Nil
  | Some TNL -> raise (BuildError "unreachable: leading newlines already skipped")
