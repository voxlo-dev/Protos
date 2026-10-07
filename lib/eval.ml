(* Unit eval, eval_node, coerce, core ops, _exec, _get — see docs/architecture.md, "Evaluator".
   The evaluator. Post-order node evaluation flows results on the interpreter stack (no temps);
   bind coercion realises the lvalue/rvalue split over slot types; the frame result register
   carries the last non-nil unit value. Shares the one dict with build.ml (Build.mem). *)

open Types

let mem = Build.mem
let lookup k = Hashtbl.find_opt mem k
let store k v = Build.set_mem k v
let is_nil = function Nil -> true | _ -> false

(* _print outputs, collected in order for the trace (§8); oracle formats them. *)
let printed : value list ref = ref []

(* Where a `_print` goes. The default records it for the trace; a plain run and the REPL stream it
   instead (bin/main.ml), so output appears as it happens and survives a later error. *)
let emit : (value -> unit) ref = ref (fun v -> printed := v :: !printed)

(* out.parse log (§8): each top-level parse event (idx, gv-at-parse, result), newest-first.
   Only recorded when [log_parses] is set (the --parse-dump flag), so a normal run pays nothing.
   The gv column is the regression net for "unit i parses under the grammar unit i-1 installed". *)
let log_parses = ref false
let parse_log : (int * gv * node) list ref = ref []

let deref1 k =
  match lookup k with Some v -> v | None -> raise (RunError (Printf.sprintf "%s: undefined key" k))

(* --- bind coercion (§6.2) -------------------------------------------------- *)

(* The element type rides on the value (ADR 0036), so a sequence check is a tag comparison —
   no scan, and an empty sequence still knows what it is a sequence OF. *)
let tag_ok ttag v =
  match ttag, v with
  | TMacro, Macro _ | TPattern, Pat _ | TNT, NT _ | TRule, RuleV _
  | TChar, Val (Chr _) -> true
  | TSeq want, VSeq (got, _) -> want = got
  | (TNil | TKey | TMacro | TPattern | TNT | TRule | TChar | TSeq _), _ -> false

(* Runtime "what is this" (ADR 0067): one id space for value forms and element tags, a sequence
   composing as 16 + <element id>. A char value and the [TChar] tag share id 7. *)
let rec type_id = function
  | Nil -> 0
  | Key _ -> 1
  | Macro _ -> 2
  | Pat _ -> 3
  | NT _ -> 4
  | RuleV _ -> 8
  | Val (Int _) -> 5
  | Val (Flt _) -> 6
  | Val (Chr _) -> 7
  | VSeq (t, _) -> 16 + tag_id t

and tag_id = function
  | TNil -> 0
  | TKey -> 1
  | TMacro -> 2
  | TPattern -> 3
  | TNT -> 4
  | TRule -> 8
  | TChar -> 7
  | TSeq t -> 16 + tag_id t

(* coerce a bound value to a slot type. Used identically at slot-bind and core operands (§6.2).
   [TChar] additionally converts an int in the Unicode scalar range to a char. *)
let coerce ttag value =
  match ttag with
  | TKey -> (match value with Key _ -> value | _ -> raise (RunError "expected a key (lvalue slot)"))
  | TNil -> (match value with Key k -> deref1 k (* rvalue default: one deref, permissive *) | v -> v)
  | TMacro | TPattern | TNT | TRule | TChar | TSeq _ ->
      (* deref a key, keep a raw value; then tag-check (TSeq ← a VList or a sequence-tagged key) *)
      let v = match value with Key k -> deref1 k | v -> v in
      match ttag, v with
      | TChar, Val (Int i) when Uchar.is_valid i -> Val (Chr i)
      | _ -> if tag_ok ttag v then v else raise (RunError "type mismatch on bind")

(* Read/Write path & content operands are strings, checked via the same bind guard as any
   other slot type (§6.2) instead of a second, parallel type check. *)
let as_text value =
  match coerce (TSeq TChar) value with
  | VSeq (TChar, s) -> string_of_seq s
  | _ -> assert false (* coerce already tag-checked TSeq TChar *)

(* --- core-op operand resolution (§6.2) ------------------------------------- *)

(* Since T-003 there is no second operand language: an operand IS a node, and the two positions
   are the two [coerce] targets a slot bind already uses (ADR 0065/0071). Value position is
   [coerce TNil] — one deref on a key atom; target position is [coerce TKey]. Both live below,
   next to their callers, because [value_of] needs [eval_node] and lands in the [let rec] chain.

   [target_of] is the one thing that does NOT fall out of [coerce]: a cast is TRANSPARENT as a
   target (`_div _float A 2` writes into A, ADR 0042), but evaluating it yields a number, and
   [coerce TKey] on a number can only fail. So the target is read STRUCTURALLY, off the node,
   before any evaluation. It dies with the write-back itself (T-027) — without it there is no
   target left to determine. *)

(* The sort of a value as an error message names it. *)
let sort_name = function
  | Nil -> "nil" | Key _ -> "key" | Macro _ -> "macro" | Pat _ -> "pattern" | NT _ -> "nt" | RuleV _ -> "rule"
  | Val (Int _) -> "int" | Val (Flt _) -> "float" | Val (Chr _) -> "char"
  | VSeq (TChar, _) -> "string" | VSeq _ -> "list"

(* --- sequences (ADR 0036–0038) --------------------------------------------- *)

let empty_seq = { len = 0; elems = IntMap.empty }

(* [seq_of_list] now lives in types.ml (Parse needs it for `_quote` literals) and arrives here
   through [open Types]. *)

let seq_list s = List.init s.len (fun i -> IntMap.find i s.elems)

let as_seq = function
  | VSeq (et, s) -> (et, s)
  | _ -> raise (RunError "expected a sequence")

let as_index = function
  | Val (Int i | Chr i) -> i
  | _ -> raise (RunError "a sequence index must be an integer or a char")

let in_range s i =
  if i < 0 || i >= s.len then
    raise (RunError (Printf.sprintf "sequence index %d out of range (length %d)" i s.len))

(* --- arithmetic (§6.1, ADR 0004: non-f promote, f force float) ------------- *)

let char_of_code i =
  if Uchar.is_valid i then Val (Chr i)
  else raise (RunError (Printf.sprintf "_char: %d is outside the Unicode scalar range" i))

let to_float = function Int i | Chr i -> float_of_int i | Flt f -> f

(* Text to number for `_int`/`_float`: the lexer's own number grammar, plus one optional sign —
   the source has no negative literals, but text read at runtime does. *)
let num_of_text text =
  let t = String.trim text in
  let n = String.length t in
  if n > 1 && (t.[0] = '-' || t.[0] = '+') then
    match Lex.num_of_chunk (String.sub t 1 (n - 1)) with
    | Some (Int i) when t.[0] = '-' -> Some (Int (-i))
    | Some (Flt f) when t.[0] = '-' -> Some (Flt (-.f))
    | r -> r
  else Lex.num_of_chunk t
(* Result form of an integer-valued operation: the left operand decides between int and char
   (float never reaches here — it is contagious and handled by the callers). *)
let int_result left r =
  match left with
  | Chr _ ->
      if Uchar.is_valid r then Chr r
      else raise (RunError (Printf.sprintf "char result %d is outside the Unicode scalar range" r))
  | Int _ | Flt _ -> Int r

let num_binop iop fop x y =
  match x, y with
  | (Int a | Chr a), (Int b | Chr b) -> int_result x (iop a b)
  | Flt _, _ | _, Flt _ -> Flt (fop (to_float x) (to_float y))
let force_float fop x y = Flt (fop (to_float x) (to_float y))
let int_binop iop x y =
  match x, y with
  | (Int a | Chr a), (Int b | Chr b) -> int_result x (iop a b)
  | Flt _, _ | _, Flt _ -> raise (RunError "bitwise op requires integers")

let arith_name = function
  | Add -> "_add" | Sub -> "_sub" | Mul -> "_mul" | Div -> "_div" | Mod -> "_mod"
  | And -> "_and" | Or -> "_or" | Xor -> "_xor"
  | Store | Delete | Whilenz | Whilelz | Exec | Print | Input | Read | Write
  | Len | Nth | Setnth | Append | Typeof | Get | Cast _ | Rule | Ruleright | Unrule | Unitmark
  | Pattern | Opt | Rep | Quote -> "arithmetic"

let apply_arith op x y =
  match op with
  | Add -> num_binop ( + ) ( +. ) x y
  | Sub -> num_binop ( - ) ( -. ) x y
  | Mul -> num_binop ( * ) ( *. ) x y
  | Div -> (
      match x, y with
      | _, (Int 0 | Chr 0) -> raise (RunError "division by zero")
      | (Int a | Chr a), (Int b | Chr b) -> int_result x (a / b)
      | _ -> if to_float y = 0.0 then raise (RunError "division by zero") else Flt (to_float x /. to_float y))
  | Mod -> (
      match x, y with
      | _, (Int 0 | Chr 0) -> raise (RunError "mod by zero")
      | (Int a | Chr a), (Int b | Chr b) -> int_result x (a mod b)
      | _ -> raise (RunError "mod requires integers"))
  | And -> int_binop ( land ) x y
  | Or -> int_binop ( lor ) x y
  | Xor -> int_binop ( lxor ) x y
  | Store | Delete | Whilenz | Whilelz | Exec | Print | Input | Read | Write
  | Len | Nth | Setnth | Append | Typeof | Get | Cast _ | Rule | Ruleright | Unrule | Unitmark
  | Pattern | Opt | Rep | Quote ->
      raise (RunError "not an arithmetic opcode")

(* --- loop conditions (decisions 0024–0027) --------------------------------- *)

let num_is_nonzero = function Int 0 | Chr 0 -> false | Int _ | Chr _ -> true | Flt f -> f <> 0.0
let num_is_neg = function Int i | Chr i -> i < 0 | Flt f -> f < 0.0

(* --- lazy macro-body parse (§5.2) ------------------------------------------ *)

let ensure_body macro =
  match macro.parse with
  | Some body -> body
  | None ->
      (* A body is parsed here, on first activation — never where it was written. Say so: the
         error's own line points into the body, but the unit the caller sees is the activation
         site, and without this note the two look like a contradiction (ADR 0048). *)
      let note m = m ^ " — in a macro body, parsed here on first activation" in
      (* Same reader as the top level (ADR 0079): a body is a sequence of maximal Pratt parses
         out of the raw token slice, not of lexical line slices. *)
      let toks = Array.of_list macro.toks in
      let units =
        let acc = ref [] and pos = ref 0 in
        let rec go () =
          match Parse.parse_unit macro.cap toks !pos with
          | None -> ()
          | Some (node, endp) -> acc := node :: !acc; pos := endp; go ()
        in
        try go (); Array.of_list (List.rev !acc) with
        | ParseError m -> raise (ParseError (note m))
        | BuildError m -> raise (BuildError (note m))
      in
      let body = { units } in
      macro.parse <- Some body;
      body

(* --- the evaluation cluster ------------------------------------------------ *)

(* Transport-only: marks an exception as already decorated by [drive_located] (line + source,
   and for RunError the §10 frame chain), so an outer, enclosing drive does not decorate it a
   second time. Never leaves this module — the §10 taxonomy stays at four classes (types.ml),
   and the corpus runner matches on those, not on this. *)
exception Located of exn

let rec eval_node = function
  | NCore (op, args) -> eval_core op args
  | NLit v -> v
  | NKey k -> Key k (* the binder coerces (§6.3) *)
  | NBuild (_, _, { contents = Some v }) -> v (* warm: build-once identity (§7c) *)
  | NBuild (toks, cap, memo) ->
      (* first eval: build via the meta evaluator (allocates the body_id — the deliberate §4.1
         deviation for inline macros), then memoise. [cap] is the grammar the node was PARSED
         under, not the one current here: the value is built once, so a build-time freeze would
         pin it to whichever activation happened to reach this site first (ADR 0031). *)
      let v = Build.make_macro ~cap toks in
      memo := Some v;
      v
  | NRule (r, bs) ->
      (* §4.2 aliasing invariant: read ALL slot operands before binding ANY slot. Phase 1
         evaluates every binding; phase 2 coerces them — a bare key derefs here, so it sees the
         dict as it was before this step; phase 3 writes the results. *)
      let resolved =
        List.map
          (function
            | BVal (s, n) -> `Val (s, eval_node n)
            | BNil s -> `Nil s
            | BCollect (s, ns) -> `Collect (s, List.map eval_node ns))
          bs
      in
      (* `Collect` results sharing a `dst` concatenate (P2, spec_follow-gate.md delta 6) instead of
         the last one winning: gathered keyed by `dst`, in pattern order, and stored once after the
         scalar slots. `check_dst_sorts` (build.ml) rules out a collect/scalar mix on one `dst`, so
         the two paths never touch the same key. If two collect slots sharing a `dst` carry
         different element sorts (only possible via nested `_collect`), the FIRST slot decides the
         sequence's element sort and every element is coerced to it. *)
      let collect_order = ref [] in
      let collect_tbl : (string, ttag * value list) Hashtbl.t = Hashtbl.create 4 in
      let scalars =
        List.filter_map
          (function
            | `Val (s, v) -> Some (s.dst, coerce s.typ v)
            | `Nil s -> Some (s.dst, Nil)
            | `Collect (s, vs) ->
                let typ, acc =
                  match Hashtbl.find_opt collect_tbl s.dst with
                  | Some (typ, acc) -> (typ, acc)
                  | None ->
                      collect_order := s.dst :: !collect_order;
                      (s.typ, [])
                in
                Hashtbl.replace collect_tbl s.dst (typ, acc @ List.map (coerce typ) vs);
                None)
          resolved
      in
      List.iter (fun (dst, v) -> store dst v) scalars;
      List.iter
        (fun dst ->
          let typ, vs = Hashtbl.find collect_tbl dst in
          store dst (seq_of_list typ vs))
        (List.rev !collect_order);
      activate_value r.macro

and value_of n = coerce TNil (eval_node n)

(* store target, read off the NODE (see the section note above): a bare key names itself,
   `_get X` names the key held in X, and a cast is transparent — it renames nothing, it only
   reads the cell differently. Re-evaluating the inner node here is harmless: both forms that
   reach it are side-effect-free. *)
and target_of = function
  | NKey k -> k
  | NCore (Get, [ n ]) -> (
      match value_of n with
      | Key k -> k
      | _ -> raise (RunError "_get: expected a key, got a non-key value"))
  | NCore (Cast _, [ n ]) -> target_of n
  | NCore _ -> raise (RunError "a store target cannot be a core-op result")
  | NLit _ -> raise (RunError "a store target cannot be a literal")
  | NRule _ -> raise (RunError "a store target cannot be a rule expression")
  | NBuild _ -> raise (RunError "a store target cannot be an inline macro")

(* `_len`/`_nth`/`_append` are calculators (ADR 0072/0078): they compute and yield, nothing more.
   `_setnth` is the one effect op here — it mutates the named list and yields the OLD element it
   displaced (delta 3/4). Value semantics (ADR 0037): [_setnth]/[_append] build a NEW seq either
   way, so any other key holding the old one is untouched; the persistent map makes that free. *)
and seq_op op args =
  match op, args with
  | Len, [ a ] ->
      (* a scalar has length 1, not an error — keeps "scalar = rank 0" open (sprint plan AD-5) *)
      let n = match value_of a with VSeq (_, s) -> s.len | _ -> 1 in
      Val (Int n)
  | Nth, [ a; b ] ->
      let _, s = as_seq (value_of a) in
      let i = as_index (value_of b) in
      in_range s i;
      IntMap.find i s.elems
  | Setnth, [ a; b; c ] ->
      let et, s = as_seq (value_of a) in
      let i = as_index (value_of b) in
      in_range s i;
      let old = IntMap.find i s.elems in
      store (target_of a) (VSeq (et, { s with elems = IntMap.add i (coerce et (value_of c)) s.elems }));
      old
  | Append, [ a; b ] ->
      let et, s = as_seq (value_of a) in
      VSeq (et, { len = s.len + 1; elems = IntMap.add s.len (coerce et (value_of b)) s.elems })
  | (Len | Nth | Setnth | Append), _ -> raise (RunError "wrong operand count for a sequence op")
  | (Store | Delete | Add | Sub | Mul | Div | Mod | And | Or | Xor
    | Whilenz | Whilelz | Exec | Print | Input | Read | Write | Typeof | Get | Cast _
    | Rule | Ruleright | Unrule | Pattern | Opt | Rep | Quote | Unitmark), _ ->
      raise (RunError "not a sequence opcode")

(* arithmetic is a calculator (ADR 0072): it computes and yields, nothing else. *)
and arith op args =
  match args with
  | [ a; b ] -> (
      let x = value_of a in
      let y = value_of b in
      match x, y with
      | Val nx, Val ny -> Val (apply_arith op nx ny)
      | _ ->
          raise (RunError (Printf.sprintf "%s: %s and %s" (arith_name op) (sort_name x) (sort_name y))))
  | _ -> raise (RunError "an arithmetic op takes exactly two operands")

and activate_value = function
  | Macro m -> activate m
  | _ -> raise (RunError "attempt to activate a non-macro rule value")

(* Activation (§5.3): push, run the body, pop, return the result register.
   Deliberately no pop on the error path: an error aborts the whole run (nothing between here and
   [run_source] catches one), and the *intact* stack is exactly what [drive_frame0] formats into
   the §10 error context. [Frame.reset] at the start of the next run clears it (ADR 0032). *)
and activate macro =
  let body = ensure_body macro in
  (* Where the body was written: its first token's line. Synthesised bodies (defer_wrap) have
     none and report 0, which the formatter then omits. *)
  let dline = match macro.toks with t :: _ -> t.line | [] -> 0 in
  let f = { fid = macro.id; body; dline; src = ""; result = Nil } in
  Frame.push f;
  run f;
  Frame.pop ();
  f.result

(* A body is a plain sequence (decisions 0024–0027): run it straight through. The last unit that
   HAS a value wins (ADR 0073, re-motivated by 0087) — a nil unit leaves the register alone,
   exactly as at frame 0. Since P4 a body segments like the top level, so a value-less unit (a
   comment) can end one; it must not be able to silently answer "what does this macro yield?". *)
and run f =
  Array.iter
    (fun u ->
      let v = eval_unit u in
      if not (is_nil v) then f.result <- v)
    f.body.units

(* Every unit is a node now (T-026: the Pratt parser is the only reader). The bare-atom rule
   survives unchanged — a unit that is nothing but a key derefs as an rvalue (§6.1) — spelled out
   per constructor rather than a catch-all [node -> eval_node node], so a new [node] case is a
   compile error here too (AGENTS.md). *)
and eval_unit = function
  | NKey k -> deref1 k (* bare-atom unit: rvalue default, the bare-VAL trick (§6.1) *)
  | NCore _ as n -> eval_node n
  | NLit _ as n -> eval_node n
  | NRule _ as n -> eval_node n
  | NBuild _ as n -> eval_node n

(* `_whilenot0 K M` / `_whileneg K M`: re-test the condition key before every iteration and run one
   full macro activation per iteration — the same path as `_exec`, so the depth limit and the
   result-register semantics are unchanged. `break` is writing K from inside the body (ADR 0024).
   The instruction itself yields Nil. *)
and do_while cond args =
  let test k =
    match value_of k with
    | Val n -> cond n
    | _ -> raise (RunError "a loop condition must be a numeric key")
  in
  match args with
  | [ k; m ] ->
      while test k do ignore (exec [ m ]) done;
      Nil
  | _ -> raise (RunError "a loop takes a condition key and a macro")

(* Whole-file I/O (ADR 0051): a file is a string, read/written all at once. Mirrors
   bin/main.ml's read_file/write_file, but a Protos value crossed a RunError boundary — every
   Sys_error names the path so the corpus/user sees which file failed, not just "no such file". *)
and read_file path =
  try
    let ic = open_in_bin path in
    Fun.protect ~finally:(fun () -> close_in ic) (fun () ->
        really_input_string ic (in_channel_length ic))
  with Sys_error m -> raise (RunError (Printf.sprintf "_read %s: %s" path m))

and write_file path s =
  try
    let oc = open_out_bin path in
    Fun.protect ~finally:(fun () -> close_out oc) (fun () -> output_string oc s)
  with Sys_error m -> raise (RunError (Printf.sprintf "_write %s: %s" path m))

(* One pattern element's VALUE decides the [pelem] it stands for (P2, ADR 0077, T-007): a string
   is a terminal (this is what makes a quoted-string element inside `_pattern … _end` install a
   rule headed by that text — the installed quote rule yields a string like any other, and a
   pattern element reads it the same way an operand does), an [NT] is a slot literally as
   `_bind*` produced it, and a [Pat] SPLICES —
   its own pelems fold straight into the enclosing list, so a named pattern fragment composes.
   Anything else has no pattern meaning: a [RunError], not a [BuildError] — this is a VALUE
   mismatch (§6.2's territory), not a shape defect in an already-built pattern. *)
and pelem_of_value = function
  | VSeq (TChar, s) -> [ PTerm (string_of_seq s) ]
  | NT slot -> [ PSlot slot ]
  (* A marked pattern spliced into another has nothing left to mark — the enclosing rule's
     unit-level-ness is its own business. Refused loudly rather than silently dropped
     (ADR 0082). *)
  | Pat { unitlevel = true; _ } ->
      raise (BuildError "a _unit-marked pattern cannot be spliced into another pattern")
  | Pat { pels; unitlevel = false } -> pels
  | Nil | Val _ | Key _ | Macro _ | RuleV _ | VSeq _ ->
      raise (RunError "a pattern element must be a string, a bind, or a pattern")

(* Evaluate a `_pattern`/`_opt`/`_rep`'s element nodes into one flat [pelem list], STRICTLY left to
   right: a string element can activate a rule macro with side effects (e.g. binding a key), and
   [List.map]'s evaluation order is unspecified — this cost real time earlier in the sprint
   (docs/dev.md's OCaml-gotchas section), so an explicit fold replaces it here on purpose.
   [value_of], not raw [eval_node]: an element is a VALUE position, same as any other operand
   (§6.1) — a bare key derefs to what it holds, which is what lets a stored [Pat] be referenced by
   name and splice in. *)
and eval_pattern_elems nodes =
  List.rev
    (List.fold_left
       (fun acc n -> List.rev_append (pelem_of_value (value_of n)) acc)
       [] nodes)

(* Build a [Pat] from a pattern-block's element nodes (P2, ADR 0077, T-007). The four opcodes
   share [eval_pattern_elems]/[pelem_of_value] for assembling their own [pelem list]; what differs
   is which structural checks apply — the same checks [Build.read_pelems]/[read_subpattern] used
   to make while scanning raw tokens (P1 and earlier), now made here because the [pelem list] only
   exists once every element has been evaluated. *)
and eval_pattern op args =
  match op with
  | Pattern ->
      let pels = eval_pattern_elems args in
      Build.check_follow ~outer:None pels;
      Build.check_dst_sorts pels;
      Build.check_body_slots ~top:true pels;
      Pat { pels; unitlevel = false }
  | Opt ->
      let pels = eval_pattern_elems args in
      List.iter
        (function
          | PQuote _ -> raise (BuildError "_quote inside _opt/_rep is out of scope")
          | PTerm _ | PSlot _ | POpt _ | PRep _ -> ())
        pels;
      Pat { pels = [ POpt pels ]; unitlevel = false }
  | Rep ->
      let pels = eval_pattern_elems args in
      List.iter
        (function
          | PSlot s when not s.collect ->
              let kw = Build.bind_kw_of (s.typ, s.mode) in
              raise (BuildError (Printf.sprintf "a plain %s inside _rep must be _collect %s" kw kw))
          | PQuote _ -> raise (BuildError "_quote inside _opt/_rep is out of scope")
          | PRep _ -> raise (BuildError "nested _rep is out of scope")
          | POpt sub ->
              if Build.pattern_has_slot sub then
                raise (BuildError "_opt inside _rep may only contain terminals (no slots)")
          | PTerm _ | PSlot _ -> ())
        pels;
      (* ≥1 collect slot ⇒ each iteration consumes ≥1 token ⇒ the loop makes progress. Reaching
         this line already means every direct [PSlot] is collect (the loop above rejected the
         other case), so "any slot at all" and "any collect slot" coincide here. *)
      if not (List.exists (function PSlot _ -> true | _ -> false) pels) then
        raise (BuildError "_rep body must contain at least one _collect slot");
      Pat { pels = [ PRep pels ]; unitlevel = false }
  | Quote -> (
      match args with
      | [ a; b; c ] ->
          let mismatch () =
            raise (BuildError "_quote expects _word <opening> _bind <key> _word <closing>")
          in
          let opening = match value_of a with VSeq (TChar, s) -> string_of_seq s | _ -> mismatch () in
          let slot = match value_of b with NT s -> s | _ -> mismatch () in
          let closing = match value_of c with VSeq (TChar, s) -> string_of_seq s | _ -> mismatch () in
          (* the slot is structurally TSeq TChar regardless of which _bind* keyword produced it
             (ADR 0044) — nothing to declare, nothing to check *)
          Pat
            { pels = [ PQuote (opening, { slot with typ = TSeq TChar }, closing) ];
              unitlevel = false }
      | _ -> raise (BuildError "_quote expects exactly three elements"))
  | Store | Delete | Add | Sub | Mul | Div | Mod | And | Or | Xor | Whilenz | Whilelz
  | Exec | Print | Input | Read | Write | Len | Nth | Setnth | Append | Typeof | Get
  | Cast _ | Rule | Ruleright | Unrule | Unitmark ->
      raise (RunError "not a pattern opcode")

(* `_rule`/`_ruleright <prec> <pattern> <macro>` (T-026): the three operands are ordinary nodes
   now — evaluate all three, [coerce] the second to [TPattern] and the third to [TMacro] (a sort
   mismatch is therefore a RunError, [coerce]'s verdict, not a BuildError any more), take the
   first as an int, and hand the evaluated values to [Build.install_rule]. Installing itself still
   happens at eval time, exactly as the old [eval_build] did, so grammar-version sequencing is
   unchanged (behaviour delta 8). *)
and eval_rule ~right args =
  match args with
  | [ prec_n; pattern_n; macro_n ] ->
      let prec =
        (* below [Grammar.loosest] a led rule could never fold *)
        match value_of prec_n with
        | Val (Int i) when i >= 0 -> i
        | _ -> raise (RunError "_rule/_ruleright: precedence must be a non-negative int")
      in
      let pattern_v = coerce TPattern (eval_node pattern_n) in
      let macro_v = coerce TMacro (eval_node macro_n) in
      RuleV (Build.install_rule ~right ~prec pattern_v macro_v)
  | _ -> raise (RunError "_rule/_ruleright takes three operands")

and eval_core op args =
  match op with
  | Store -> (match args with [ t; v ] -> let vv = value_of v in store (target_of t) vv; vv | _ -> raise (RunError "_store needs a target and a value"))
  | Delete -> (
      match args with
      | [ t ] ->
          let k = target_of t in
          let old = Option.value (lookup k) ~default:Nil in
          Build.del_mem k; old
      | _ -> raise (RunError "_del needs a target"))
  | Add | Sub | Mul | Div | Mod | And | Or | Xor -> arith op args
  | Len | Nth | Setnth | Append -> seq_op op args
  | Typeof -> (
      match args with
      | [ v ] -> Val (Int (type_id (value_of v)))
      | _ -> raise (RunError "_typeof needs a value"))
  (* `_unit <pattern>` (ADR 0082): mark, nothing more. The operand is an ordinary value
     position, so `_unit MYPAT` marks a stored pattern just as `_unit _pattern … _end` marks a
     literal one. *)
  | Unitmark -> (
      match args with
      | [ a ] -> (
          match value_of a with
          | Pat p -> Pat { p with unitlevel = true }
          | Nil | Val _ | Key _ | NT _ | Macro _ | RuleV _ | VSeq _ ->
              raise (RunError "_unit marks a pattern"))
      | _ -> raise (RunError "_unit takes one pattern"))
  | Whilenz -> do_while num_is_nonzero args
  | Whilelz -> do_while num_is_neg args
  | Exec -> exec args
  | Print -> (
      match args with
      | [ v ] ->
          let vv = value_of v in
          !emit vv;
          vv
      | _ -> raise (RunError "_print takes one operand"))
  | Input -> (
      match args with
      | [] ->
          let line = try input_line stdin with End_of_file -> raise (RunError "_input: no input") in
          seq_of_string line
      | _ -> raise (RunError "_input takes no operands"))
  | Read -> (
      match args with
      | [ t; p ] ->
          let path = as_text (value_of p) in
          let v = seq_of_string (read_file path) in
          let k = target_of t in
          store k v;
          (* remember where it came from, so `_exec k` can name the stream after the FILE rather
             than after the key holding its text (ADR 0061). [store] cleared any older entry. *)
          Hashtbl.replace Build.origin k path;
          v
      | _ -> raise (RunError "_read needs a target and a path"))
  | Write -> (
      match args with
      | [ v; p ] ->
          let vv = value_of v in
          let content = as_text vv and path = as_text (value_of p) in
          write_file path content; vv
      | _ -> raise (RunError "_write needs a value and a path"))
  (* `_get X` yields the KEY held in X — one indirection, not two. The second one is [coerce]'s
     job and happens only in value position, which is exactly what makes [arg_value]/[arg_target]
     unnecessary (ADR 0071). *)
  | Get -> (
      match args with
      | [ n ] -> (
          match value_of n with
          | Key _ as k -> k
          | _ -> raise (RunError "_get: expected a key, got a non-key value"))
      | _ -> raise (RunError "_get takes one operand"))
  | Rule -> eval_rule ~right:false args
  | Ruleright -> eval_rule ~right:true args
  | Unrule -> (
      match args with
      | [ n ] -> (
          match value_of n with
          | RuleV r -> (
              match Grammar.remove !Grammar.current r with
              | Some g -> Grammar.current := g; Nil
              | None ->
                  raise (RunError (Printf.sprintf "_unrule: rule@v%d is not in the current grammar" r.rv)))
          | Nil | Val _ | Key _ | NT _ | Pat _ | Macro _ | VSeq _ as v ->
              raise (RunError (Printf.sprintf "_unrule: expected a rule, got a %s" (sort_name v))))
      | _ -> raise (RunError "_unrule takes one rule"))
  | Pattern | Opt | Rep | Quote -> eval_pattern op args
  (* pure: the coercion produces a new value, it does not write the operand back (ADR 0042) *)
  | Cast cast -> (
      match args with
      | [ n ] -> (
          match cast, value_of n with
          | ToFloat, Val (Int i) -> Val (Flt (float_of_int i))
          | ToFloat, (Val (Flt _) as v) -> v
          | ToFloat, Val (Chr c) -> Val (Flt (float_of_int c))
          | ToInt, (Val (Int _) as v) -> v
          | ToInt, Val (Flt f) -> Val (Int (int_of_float (Float.trunc f)))
          | ToInt, Val (Chr c) -> Val (Int c)
          | ToInt, VSeq (TChar, sq) -> (
              match num_of_text (string_of_seq sq) with
              | Some (Int i) -> Val (Int i)
              | Some (Flt _ | Chr _) | None ->
                  raise (RunError (Printf.sprintf "_int: %S is not an integer" (string_of_seq sq))))
          | ToFloat, VSeq (TChar, sq) -> (
              match num_of_text (string_of_seq sq) with
              | Some n -> Val (Flt (to_float n))
              | None -> raise (RunError (Printf.sprintf "_float: %S is not a number" (string_of_seq sq))))
          | ToChar, (Val (Chr _) as v) -> v
          | ToChar, Val (Int i) -> char_of_code i
          | ToChar, Val (Flt f) -> char_of_code (int_of_float (Float.trunc f))
          | ToChar, VSeq (TChar, { len = 1; elems }) -> IntMap.find 0 elems
          | ToChar, (VSeq _ as v) ->
              raise (RunError (Printf.sprintf "_char: expected a one-character string, got %s of length %d"
                                 (sort_name v) (match v with VSeq (_, sq) -> sq.len | _ -> 0)))
          | ToChar, v -> raise (RunError (Printf.sprintf "_char: cannot convert %s" (sort_name v)))
          | (ToFloat | ToInt), _ -> raise (RunError "_float/_int expects a number"))
      | _ -> raise (RunError "_float/_int/_char takes one operand"))

(* _exec (§6.5): one deref to a Macro (_get gives the second indirection); no slot binding.
   Executing Nil is a no-op (ADR 0015): an absent `_opt` slot binds Nil, so a rule macro can
   `_exec` an optional sub-macro unconditionally — the empty/absent macro simply does nothing.
   A string operand (ADR 0053) is decoded, tokenized and driven live as a NESTED top-level —
   not activated as a macro body — so unit i of the imported source can install a grammar rule
   unit i+1 of that same source needs (the reason import can't go through [ensure_body], which
   parses a whole macro body up front under one frozen [cap], ADR 0031). *)
and exec_text src v = drive_located ~src (Lex.tokenize ~src (as_text v))

(* Name the nested stream after the file the text was read from when that is known, so an error
   inside an imported source says WHICH source (ADR 0061). Falls back to the key, which is all
   `_exec` can see on its own — the text is just a string by then. *)
and stream_name k =
  match Hashtbl.find_opt Build.origin k with
  | Some path -> "<" ^ path ^ ">"
  | None -> "<_exec " ^ k ^ ">"

and exec args =
  match args with
  | [ n ] -> (
      (* the key an imported stream should be NAMED after, when the operand shape names one at
         all (ADR 0061). Both shapes re-evaluate below; both are side-effect-free. *)
      let named =
        match n with
        | NKey k -> Some k
        | NCore (Get, [ i ]) -> (
            match value_of i with
            | Key k -> Some k
            | _ -> raise (RunError "_exec _get: not a key"))
        | NCore _ | NLit _ | NRule _ | NBuild _ -> None
      in
      match value_of n with
      | Macro m -> activate m
      | Nil -> Nil
      | VSeq (TChar, _) as v -> (
          match named with
          | Some k -> exec_text (stream_name k) v
          | None -> exec_text "<_exec>" v)
      | Val _ | Key _ | Pat _ | NT _ | RuleV _ | VSeq _ ->
          raise
            (RunError
               (match named with
                | Some k -> Printf.sprintf "%s: _exec on a non-macro" k
                | None -> "_exec on a non-macro")))
  | _ -> raise (RunError "_exec takes one operand")

(* --- top-level driver: frame 0, parse-then-eval per unit (§6.3, §6.6) ------- *)

(* Each unit is parsed with the grammar current *at that point* and evaluated immediately (§5.1,
   "top level parses live"): unit i can install the rule unit i+1 needs. Without jumps every unit
   is reached exactly once, so there is nothing to cache and nothing to re-parse.

   In the [let rec] chain (not a plain [let]) because [exec] reaches it via [drive_located] for a
   nested `_exec` on a string. *)
and toplevel_unit idx toks pos =
  let g = !Grammar.current in
  match Parse.parse_unit g toks pos with
  | None -> None
  | Some (node, endp) ->
      if !log_parses then parse_log := (idx, g.v, node) :: !parse_log;
      Some (node, endp)

(* Run a token stream under a fresh top-level frame 0 against the *current* global state,
   returning its result register. Does not touch the dict/grammar/body-id counter, so a REPL
   (or a nested `_exec` on a string, ADR 0053) can drive it repeatedly/recursively on the
   persisting state.

   Segmentation is pulled, not precomputed (ADR 0033): unit i is fully evaluated before unit i+1's
   extent is asked for — and since ADR 0079 that extent is decided by the parser, with the
   grammar current at that moment. The seam is no longer merely available, it is load-bearing:
   the rule unit i installs can change where unit i+1 ends.

   This is also the one place that formats the §10 error context: an error unwinds to here with
   the frame stack intact, because [activate] deliberately does not pop on the error path. Since a
   nested drive (an `_exec`-on-string within this same stream) runs through this very function
   again, its errors are decorated here TOO — first, at the innermost drive. The result is tagged
   [Located] rather than raised bare, and the leading catch-all arm below passes an already-tagged
   [Located] straight through unchanged: the innermost decoration wins, because [Frame.context ()]
   reads the whole stack and so already includes every enclosing drive. [drive_frame0] is the only
   place that unwraps [Located] back to the plain exception. *)
and drive_located ~src (toks : tok array) : value =
  let f0 = { fid = 0; body = { units = [||] }; dline = 0; src; result = Nil } in
  Frame.push f0;
  let n = Array.length toks in
  let pos = ref 0 in
  let idx = ref 0 in
  (* The unit currently being evaluated, so the handlers below can name its source line. A
     lazily-parsed macro body (§5.2) reports the line of the unit that ACTIVATED it, not the line
     inside the body — the token carries the finer position, but reaching it would mean touching
     every raise site instead of this one. *)
  let cur_line = ref 0 in
  (* Fallback only: a message that already names a line names a *better* one (it had a token;
     this has only the unit), so don't append a second, coarser position next to it. The probe is
     for the " (line " prefix that [describe_tok] emits — no other producer of these messages
     exists, and that prefix is unchanged by ADR 0054's source suffix ("(line %d in %s)" still
     starts with it), so the probe still catches every describe_tok-sourced message. *)
  let has_line m =
    let n = String.length m and p = " (line " in
    let k = String.length p in
    let rec scan i = i + k <= n && (String.sub m i k = p || scan (i + 1)) in
    scan 0
  in
  let at m =
    let l = !cur_line in
    if l = 0 || has_line m then ""
    else if src = "" then Printf.sprintf " (line %d)" l
    else Printf.sprintf " (line %d in %s)" l src
  in
  (try
     let rec go () =
       (* the line this unit starts on, for [at] above — read before the parse, so a ParseError
          inside it is still located. [parse_unit] skips these separators itself as well. *)
       while !pos < n && (match toks.(!pos).k with TNL -> true | TWord _ | TNum _ -> false) do
         incr pos
       done;
       if !pos < n then begin
         cur_line := toks.(!pos).line;
         match toplevel_unit !idx toks !pos with
         | None -> ()
         | Some (node, endp) ->
             pos := endp;
             let v = eval_unit node in
             if not (is_nil v) then f0.result <- v;
             incr idx;
             go ()
       end
     in
     go ()
   with
   | Located _ as e -> raise e
   | RunError m -> raise (Located (RunError (m ^ at m ^ Frame.context ())))
   | ParseError m -> raise (Located (ParseError (m ^ at m)))
   | BuildError m -> raise (Located (BuildError (m ^ at m))));
  Frame.pop ();
  f0.result

(* Public entry: unwrap [Located] back to the plain exception. Same signature/behaviour as before
   the P5 driver split — [bin/main.ml] and the tests see exactly what they did before. *)
let drive_frame0 ?(src = "") (toks : tok array) : value =
  try drive_located ~src toks with Located e -> raise e

let run_toplevel ?(src = "") toks = ignore (drive_frame0 ~src toks)

(* --- run setup ------------------------------------------------------------- *)

(* Interpreter-predefined dict defaults (konzept §2, §9.1): the prelude uses these unbound. *)
let preload_defaults () =
  store "NIL" Nil;
  store "NIL_KEY" (Key "NIL"); (* key-typed default; makes VAR key-typed, derefs to NIL *)
  (* The newline terminal, writable (ADR 0081). A pattern element is a VALUE position, so a bare
     `EOL` derefs through [value_of] and [pelem_of_value] turns the string into [PTerm "\n"] —
     no code in the pattern path, and no reserved name: the head is the newline CHARACTER, and
     [Lex.tokenize] splits chunks on whitespace, so no chunk can ever spell it. Overridable like
     [NIL]; installed rules keep the [PTerm] they were built with. *)
  store "EOL" (seq_of_string "\n");
  (* The two empty sequences, which hand-written core has no other way to spell. *)
  store "EMPTY_STRING" (VSeq (TChar, empty_seq));
  store "EMPTY_LIST" (VSeq (TNil, empty_seq))

let reset () =
  Build.reset ();
  Grammar.current := Grammar.empty;
  Frame.reset ();
  printed := [];
  parse_log := []
