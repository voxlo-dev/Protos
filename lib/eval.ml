(* Unit-Eval, eval_node, coerce, Core-Ops, _exec, _get — spec-interpreter1.md §6.
   The evaluator. Post-order node evaluation flows results on the interpreter stack (no temps);
   bind coercion realises the lvalue/rvalue split over slot types; the frame result register
   carries the last non-nil unit value. Shares the one dict with build.ml (Build.mem). *)

open Types

let mem = Build.mem
let lookup k = Hashtbl.find_opt mem k
let store k v = Hashtbl.replace mem k v
let is_nil = function Nil -> true | _ -> false

(* _print outputs, collected in order for the trace (§8); oracle formats them. *)
let printed : value list ref = ref []

(* out.parse log (§8): each top-level parse event (idx, gv-at-parse, result), newest-first.
   Only recorded when [log_parses] is set (the --parse-dump flag), so a normal run pays nothing.
   A backward jump over a bumped gv re-parses and logs again — that is the intended regression net. *)
let log_parses = ref false
let parse_log : (int * gv * unit_parse) list ref = ref []

let deref1 k =
  match lookup k with Some v -> v | None -> raise (RunError (Printf.sprintf "%s: undefined key" k))

(* --- bind coercion (§6.2) -------------------------------------------------- *)

let tag_ok ttag v =
  match ttag, v with
  | TMacro, Macro _ | TPattern, Pat _ | TTerm, Term _ | TNT, NT _ | TLbl, Lbl _
  | TList, VList _ -> true
  | (TNil | TValue | TKey | TMacro | TPattern | TTerm | TNT | TLbl | TList), _ -> false

(* coerce a bound value to a slot type. Used identically at slot-bind and core operands (§6.2). *)
let coerce ttag value =
  match ttag with
  | TKey -> (match value with Key _ -> value | _ -> raise (RunError "expected a key (lvalue slot)"))
  | TValue -> (
      match value with
      | Key k -> (match deref1 k with Val _ as v -> v | _ -> raise (RunError (Printf.sprintf "%s: not a value" k)))
      | Val _ -> value
      | _ -> raise (RunError "expected a value"))
  | TNil -> (match value with Key k -> deref1 k (* rvalue default: one deref *) | v -> v)
  | TMacro | TPattern | TTerm | TNT | TLbl | TList ->
      (* deref a key, keep a raw value; then tag-check (TList ← VList or a TList-tagged key) *)
      let v = match value with Key k -> deref1 k | v -> v in
      if tag_ok ttag v then v else raise (RunError "type mismatch on bind")

(* --- core-op operand resolution (§6.2) ------------------------------------- *)

(* value position: name → mem[k]; _get k → two derefs mem[mem[k]]; literal → itself *)
let arg_value = function
  | ALit n -> Val n
  | AName k -> deref1 k
  | ADeref k -> (
      match deref1 k with
      | Key k2 -> deref1 k2
      | _ -> raise (RunError (Printf.sprintf "_get %s: expected a key, got a non-key value" k)))

(* store target: name → k; _get k → the key held in k (one indirection) *)
let arg_target = function
  | AName k -> k
  | ADeref k -> (
      match deref1 k with
      | Key k2 -> k2
      | _ -> raise (RunError (Printf.sprintf "_get %s: expected a key, got a non-key value" k)))
  | ALit _ -> raise (RunError "a store target cannot be a literal")

let as_num = function Val n -> n | _ -> raise (RunError "arithmetic on a non-value")

(* --- arithmetic (§6.1, ADR 0004: non-f promote, f force float) ------------- *)

let to_float = function Int i -> float_of_int i | Flt f -> f
let num_binop iop fop x y =
  match x, y with Int a, Int b -> Int (iop a b) | _ -> Flt (fop (to_float x) (to_float y))
let force_float fop x y = Flt (fop (to_float x) (to_float y))
let int_binop iop x y =
  match x, y with Int a, Int b -> Int (iop a b) | _ -> raise (RunError "bitwise op requires integers")

let apply_arith op x y =
  match op with
  | Add -> num_binop ( + ) ( +. ) x y
  | Sub -> num_binop ( - ) ( -. ) x y
  | Mul -> num_binop ( * ) ( *. ) x y
  | Div -> (
      match x, y with
      | _, Int 0 -> raise (RunError "division by zero")
      | Int a, Int b -> Int (a / b)
      | _ -> if to_float y = 0.0 then raise (RunError "division by zero") else Flt (to_float x /. to_float y))
  | Mod -> (
      match x, y with
      | _, Int 0 -> raise (RunError "mod by zero")
      | Int a, Int b -> Int (a mod b)
      | _ -> raise (RunError "mod requires integers"))
  | And -> int_binop ( land ) x y
  | Or -> int_binop ( lor ) x y
  | Xor -> int_binop ( lxor ) x y
  | Addf -> force_float ( +. ) x y
  | Subf -> force_float ( -. ) x y
  | Mulf -> force_float ( *. ) x y
  | Divf -> if to_float y = 0.0 then raise (RunError "division by zero") else force_float ( /. ) x y
  | Store | Delete | Brz | Brlz | Exec | Print | Read -> raise (RunError "not an arithmetic opcode")

(* arithmetic writes its result in place into the first operand's target and returns it (§6.1). *)
let arith op args =
  match args with
  | [ a; b ] ->
      let r = apply_arith op (as_num (arg_value a)) (as_num (arg_value b)) in
      store (arg_target a) (Val r);
      Val r
  | _ -> raise (RunError "an arithmetic op takes exactly two operands")

(* --- branches (§6.4) ------------------------------------------------------- *)

let num_is_zero = function Int 0 -> true | Int _ -> false | Flt f -> f = 0.0
let num_is_neg = function Int i -> i < 0 | Flt f -> f < 0.0

(* Resolution order (§6.4): local label (shadows keys) → lbl-valued key (unwind) → error. *)
let do_branch frame cond args =
  match args with
  | [ k; z ] ->
      if cond (as_num (arg_value k)) then begin
        let name = match z with AName n -> n | _ -> raise (RunError "branch target must be a name") in
        match StrMap.find_opt name frame.body.labels with
        | Some idx -> frame.ip <- idx
        | None -> (
            match lookup name with
            | Some (Lbl (bid, idx)) -> Frame.unwind_to bid idx
            | Some _ ->
                raise (RunError (Printf.sprintf
                  "branch target %S is neither a local label nor an lbl-valued key" name))
            | None ->
                raise (RunError (Printf.sprintf
                  "branch target %S: neither a local label nor a defined key (order: local label, then lbl-key)" name)))
      end
  | _ -> raise (RunError "a branch takes a condition key and a target")

(* --- lazy macro-body parse (§5.2) ------------------------------------------ *)

let ensure_body macro =
  match macro.parse with
  | Some body -> body
  | None ->
      let units_toks, labels = Lex.segment (Array.of_list macro.toks) in
      let units = Array.map (fun u -> Parse.parse_unit macro.cap u) units_toks in
      let body = { units; labels } in
      macro.parse <- Some body;
      body

(* --- the evaluation cluster ------------------------------------------------ *)

let rec eval_node = function
  | NLit v -> v
  | NKey k -> Key k (* the binder coerces (§6.3) *)
  | NBuild (_, { contents = Some v }) -> v (* warm: build-once identity (§7c) *)
  | NBuild (toks, memo) ->
      (* first eval: build via the meta evaluator (allocates body_id, freezes cap = current
         grammar HERE), then memoise — the deliberate §4.1 deviation for inline macros. *)
      let v = Build.build_one toks in
      memo := Some v;
      v
  | NRule (r, bs) ->
      (* §6.3 aliasing invariant: evaluate ALL slot nodes before binding ANY slot. Phase 1
         resolves each binding to its value(s); phase 2 writes the coerced results to the dict. *)
      let resolved =
        List.map
          (function
            | BVal (s, n) -> `Val (s, eval_node n)
            | BNil s -> `Nil s
            | BCollect (s, ns) -> `Collect (s, List.map eval_node ns))
          bs
      in
      List.iter
        (function
          | `Val (s, v) -> store s.dst (coerce s.typ v)
          | `Nil s -> store s.dst Nil
          | `Collect (s, vs) -> store s.dst (VList (List.map (coerce s.typ) vs)))
        resolved;
      activate_value r.macro

and activate_value = function
  | Macro m -> activate m
  | _ -> raise (RunError "attempt to activate a non-macro rule value")

(* Activation (§5.3): push, run the body, pop, return the result register. On a computed jump to
   an ancestor the [Frame.Unwind] propagates through here, popping this frame as it passes. *)
and activate macro =
  let body = ensure_body macro in
  let f = { fid = macro.id; body; ip = 0; result = Nil } in
  Frame.push f;
  (try run f with e -> Frame.pop (); raise e);
  Frame.pop ();
  f.result

and run f =
  let n = Array.length f.body.units in
  while f.ip < n do
    let ip0 = f.ip in
    try
      let v = eval_unit f f.body.units.(ip0) in
      if not (is_nil v) then f.result <- v;
      if f.ip = ip0 then f.ip <- ip0 + 1 (* no branch taken ⇒ advance *)
    with Frame.Unwind (bid, idx) when bid = f.fid -> f.ip <- idx (* a jump targeting us: resume there *)
  done

and eval_unit frame = function
  | ULabel _ -> Nil
  | UMeta toks -> Build.eval_build toks
  | UCore c -> eval_core frame c
  | UExpr (NKey k) -> deref1 k (* bare-atom unit: rvalue default, the bare-VAL trick (§6.1) *)
  | UExpr node -> eval_node node

and eval_core frame c =
  match c.op with
  | Store -> (match c.args with [ t; v ] -> store (arg_target t) (arg_value v); Nil | _ -> raise (RunError "_store needs a target and a value"))
  | Delete -> (match c.args with [ t ] -> Hashtbl.remove mem (arg_target t); Nil | _ -> raise (RunError "_delete needs a target"))
  | Add | Addf | Sub | Subf | Mul | Mulf | Div | Divf | Mod | And | Or | Xor -> arith c.op c.args
  | Brz -> do_branch frame num_is_zero c.args; Nil
  | Brlz -> do_branch frame num_is_neg c.args; Nil
  | Exec -> exec c.args
  | Print -> (match c.args with [ v ] -> printed := arg_value v :: !printed; Nil | _ -> raise (RunError "_print takes one operand"))
  | Read -> (
      match c.args with
      | [ t ] ->
          let line = try input_line stdin with End_of_file -> raise (RunError "_read: no input") in
          let n =
            try Int (int_of_string (String.trim line))
            with _ -> (try Flt (float_of_string (String.trim line)) with _ -> raise (RunError "_read: not a number"))
          in
          store (arg_target t) (Val n); Val n
      | _ -> raise (RunError "_read takes one operand"))

(* _exec (§6.5): one deref to a Macro (_get gives the second indirection); no slot binding.
   Executing Nil is a no-op (ADR 0015): an absent `_opt` slot binds Nil, so a rule macro can
   `_exec` an optional sub-macro unconditionally — the empty/absent macro simply does nothing. *)
and exec args =
  match args with
  | [ AName k ] -> (match deref1 k with Macro m -> activate m | Nil -> Nil | _ -> raise (RunError (Printf.sprintf "%s: _exec on a non-macro" k)))
  | [ ADeref k ] -> (
      match deref1 k with
      | Key k2 -> (match deref1 k2 with Macro m -> activate m | Nil -> Nil | _ -> raise (RunError "_exec _get: not a macro"))
      | _ -> raise (RunError (Printf.sprintf "_exec _get %s: not a key" k)))
  | [ ALit _ ] -> raise (RunError "_exec on a literal")
  | _ -> raise (RunError "_exec takes one operand")

(* --- top-level driver: frame 0, lazy per-unit parse, jumps (§6.3, §6.6) ---- *)

let toplevel_unit units_toks ip =
  let g = !Grammar.current in
  match Cache.find Cache.top ip g.v with
  | Some up -> up
  | None ->
      let up = Parse.parse_unit g units_toks.(ip) in
      Cache.store Cache.top ip g.v up;
      if !log_parses then parse_log := (ip, g.v, up) :: !parse_log;
      up

(* Run a batch of units under a fresh top-level frame 0 against the *current* global state,
   returning its result register. Does not touch the dict/grammar/body-id counter, so a REPL
   can drive it repeatedly on the persisting state (resetting only Frame + Cache between calls,
   since unit indices restart each input). *)
let drive_frame0 (units_toks : tok array array) (labels : int StrMap.t) : value =
  let n = Array.length units_toks in
  let f0 = { fid = 0; body = { units = [||]; labels }; ip = 0; result = Nil } in
  Frame.push f0;
  while f0.ip < n do
    let ip0 = f0.ip in
    (try
       let v = eval_unit f0 (toplevel_unit units_toks ip0) in
       if not (is_nil v) then f0.result <- v;
       if f0.ip = ip0 then f0.ip <- ip0 + 1
     with Frame.Unwind (bid, idx) when bid = 0 -> f0.ip <- idx)
  done;
  Frame.pop ();
  f0.result

let run_toplevel units_toks labels = ignore (drive_frame0 units_toks labels)

(* --- run setup ------------------------------------------------------------- *)

(* Interpreter-predefined dict defaults (konzept §2, §9.1): the prelude uses these unbound. *)
let preload_defaults () =
  store "NIL" Nil;
  store "NIL_KEY" (Key "NIL") (* key-typed default; makes VAR key-typed, derefs to NIL *)

let reset () =
  Build.reset ();
  Grammar.current := Grammar.empty;
  Frame.reset ();
  Cache.reset ();
  printed := [];
  parse_log := []
