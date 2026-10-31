(* Unit eval, eval_node, coerce, core ops, _exec, _get — see docs/architecture.md, "Evaluator".
   The evaluator. Post-order node evaluation flows results on the interpreter stack (no temps);
   bind coercion realises the lvalue/rvalue split over slot types; the frame result register
   carries the last non-nil unit value. Shares the one dict with build.ml (Build.mem). *)

open Types

let mem = Build.mem

(* Every dict access resolves innermost-out over the running frame's namespaces, then the dict
   (ADR 0101). A write lands where the key lives, else in the dict. *)
let lookup k =
  match Frame.find_ns k with Some n -> Hashtbl.find_opt n.tbl k | None -> Hashtbl.find_opt mem k

let store k v =
  match Frame.find_ns k with Some n -> Hashtbl.replace n.tbl k v | None -> Build.set_mem k v

let remove k =
  match Frame.find_ns k with Some n -> Hashtbl.remove n.tbl k | None -> Build.del_mem k

let is_nil = function Nil -> true | _ -> false

(* _print outputs, collected in order for the trace (§8); oracle formats them. *)
let printed : value list ref = ref []

(* Where a `_print` goes. The default records it for the trace; a plain run and the REPL stream it
   instead (bin/main.ml), so output appears as it happens and survives a later error. *)
let emit : (value -> unit) ref = ref (fun v -> printed := v :: !printed)

(* The directory of the file whose stream is being driven (ADR 0099): a relative `_read`/`_write`
   path resolves against it, so a library loads its neighbours wherever it is run from. [None]
   (REPL, a string with no file behind it) leaves the path to the process cwd. *)
let base_dir : string option ref = ref None

let resolve_path p =
  match !base_dir with
  | Some d when Filename.is_relative p -> Filename.concat d p
  | Some _ | None -> p

(* out.parse log (§8): each parse event (frame id, unit idx, gv-at-parse, result), newest-first;
   frame id 0 is the top level.
   Only recorded when [log_parses] is set (the --parse-dump flag), so a normal run pays nothing.
   The gv column is the regression net for "unit i parses under the grammar unit i-1 installed". *)
let log_parses = ref false
let parse_log : (body_id * int * gv * node) list ref = ref []

let deref1 k =
  match lookup k with Some v -> v | None -> raise (RunError (Printf.sprintf "%s: undefined key" k))

(* Text tokenized under the lexical rules in force now. *)
let tokenize_live ?src ?line text =
  Lex.tokenize ?src ?line ~rules:!Grammar.current.lex text

(* --- bind coercion (§6.2) -------------------------------------------------- *)

(* The element type rides on the value (ADR 0036), so a sequence check is a tag comparison —
   no scan, and an empty sequence still knows what it is a sequence OF. *)
let tag_ok ttag v =
  match ttag, v with
  | TMacro, Macro _ | TPattern, Pat _ | TNT, NT _ | TRule, RuleV _
  | TChar, Val (Chr _) -> true
  | TSeq want, VSeq (got, _) -> want = got
  | (TNil | TPlace | TMacro | TPattern | TNT | TRule | TChar | TSeq _), _ -> false

(* Runtime "what is this" (ADR 0067): one id space for value forms and element tags, a sequence
   composing as 16 + <element id>. A char value and the [TChar] tag share id 7. *)
let rec type_id = function
  | Nil -> 0
  | Place _ -> 1
  | Macro _ -> 2
  | Pat _ -> 3
  | NT _ -> 4
  | RuleV _ -> 8
  | Lex _ -> 9
  | Val (Int _) -> 5
  | Val (Flt _) -> 6
  | Val (Chr _) -> 7
  | VSeq (t, _) -> 16 + tag_id t

and tag_id = function
  | TNil -> 0
  | TPlace -> 1
  | TMacro -> 2
  | TPattern -> 3
  | TNT -> 4
  | TRule -> 8
  | TChar -> 7
  | TSeq t -> 16 + tag_id t

(* --- sequence access shared by places and the sequence ops ---------------- *)

let as_seq = function
  | VSeq (et, s) -> (et, s)
  | _ -> raise (RunError "expected a sequence")

let as_index = function
  | Val (Int i | Chr i) -> i
  | _ -> raise (RunError "a sequence index must be an integer or a char")

let in_range s i =
  if i < 0 || i >= s.len then
    raise (RunError (Printf.sprintf "sequence index %d out of range (length %d)" i s.len))

(* Read a place: deref the key once, then index along the path. *)
let read_place (p : place) : value =
  List.fold_left
    (fun v i ->
      let _, s = as_seq v in
      in_range s i;
      IntMap.find i s.elems)
    (deref1 p.key) p.path

(* The key of a place that must be bare; a path is an error. *)
let bare_key (p : place) : string =
  match p.path with [] -> p.key | _ :: _ -> raise (RunError "expected a bare key")

(* coerce a bound value to a slot type. Used identically at slot-bind and core operands (§6.2).
   [TChar] additionally converts an int in the Unicode scalar range to a char. *)
let coerce ttag value =
  match ttag with
  | TPlace -> (match value with Place _ -> value | _ -> raise (RunError "expected a place"))
  | TNil -> (match value with Place p -> read_place p (* rvalue default: read through, permissive *) | v -> v)
  | TMacro | TPattern | TNT | TRule | TChar | TSeq _ ->
      (* deref a key, keep a raw value; then tag-check *)
      let v = match value with Place p -> read_place p | v -> v in
      match ttag, v with
      | TChar, Val (Int i) when Uchar.is_valid i -> Val (Chr i)
      | _ -> if tag_ok ttag v then v else raise (RunError "type mismatch on bind")

(* Write a value to a place: an empty path is [store]; a path rewrites the sequences functionally,
   range and element sort checked per level, and writes the new outer sequence back to the key
   (ADR 0078's write-back carried down the path). *)
let store_place (p : place) (v : value) : unit =
  let rec put cur path nv =
    match path with
    | [] -> nv
    | i :: rest ->
        let et, s = as_seq cur in
        in_range s i;
        let inner = put (IntMap.find i s.elems) rest nv in
        VSeq (et, { s with elems = IntMap.add i (coerce et inner) s.elems })
  in
  match p.path with
  | [] -> store p.key v
  | _ :: _ -> store p.key (put (deref1 p.key) p.path v)

(* A slot's bind coercion; a [Raw] slot (`_bindraw`) skips it, so a bare word binds as its key. *)
let coerce_slot (s : slot) value = match s.mode with Raw -> value | Plain | Defer | Body -> coerce s.typ value

(* Read/Write path & content operands are strings, checked via the same bind guard as any
   other slot type (§6.2) instead of a second, parallel type check. *)
let as_text value =
  match coerce (TSeq TChar) value with
  | VSeq (TChar, s) -> string_of_seq s
  | _ -> assert false (* coerce already tag-checked TSeq TChar *)

(* --- core-op operand resolution (§6.2) ------------------------------------- *)

(* An operand is a node in one of two positions (ADR 0065/0071): value position is [value_of]
   ([coerce TNil], one deref), target position is [target_of], which reads the key off the node
   structurally. Both sit in the [let rec] chain below, next to [eval_node]. *)

(* The sort of a value as an error message names it. *)
let sort_name = function
  | Nil -> "nil" | Place _ -> "place" | Macro _ -> "macro" | Pat _ -> "pattern" | NT _ -> "nt" | RuleV _ -> "rule"
  | Lex _ -> "lexical pattern"
  | Val (Int _) -> "int" | Val (Flt _) -> "float" | Val (Chr _) -> "char"
  | VSeq (TChar, _) -> "string" | VSeq _ -> "list"

(* --- sequences (ADR 0036–0038) --------------------------------------------- *)

let empty_seq = { len = 0; elems = IntMap.empty }

let seq_list s = List.init s.len (fun i -> IntMap.find i s.elems)

(* --- arithmetic (§6.1): mixed int/float promotes, a char left operand stays a char -- *)

let char_of_code i =
  if Uchar.is_valid i then Val (Chr i)
  else raise (RunError (Printf.sprintf "_char: %d is outside the Unicode scalar range" i))

let to_float = function Int i | Chr i -> float_of_int i | Flt f -> f

(* `_float M E`: the float nearest M·10^E (ADR 0125). Rounding goes through the decimal text, so
   it is correct where M·10^E in floats would not be; E = 0 is the plain conversion. *)
let float_scaled m e =
  match m with
  | Int i | Chr i -> if e = 0 then float_of_int i else float_of_string (Printf.sprintf "%de%d" i e)
  | Flt f ->
      if e = 0 || not (Float.is_finite f) then f
      else float_of_string (Printf.sprintf "%.17ge%d" f e)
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
let int_binop iop x y =
  match x, y with
  | (Int a | Chr a), (Int b | Chr b) -> int_result x (iop a b)
  | Flt _, _ | _, Flt _ -> raise (RunError "bitwise op requires integers")
(* OCaml leaves a shift by >= int_size unspecified, so the count is range-checked. *)
let shift op a n =
  if n < 0 || n >= Sys.int_size then raise (RunError "shift count out of range") else op a n

let arith_name = function
  | Add -> "_add" | Sub -> "_sub" | Mul -> "_mul" | Div -> "_div" | Mod -> "_mod"
  | And -> "_and" | Or -> "_or" | Xor -> "_xor" | Shl -> "_lshift" | Shr -> "_rshift"
  | Store | Delete | Whilenz | Whilelz | Exec | Print | Input | Read | Write
  | Len | Nth | Setnth | Append | Typeof | Get | Cast _ | Rule | Ruleright | Unrule | Chars | Notchars | Cap | Lexrule | Lexsplit | Lexmatch | Unitmark
  | Pattern | Opt | Rep | Alt | Quote | Mkslot | Scope | Local -> "arithmetic"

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
  | Shl -> int_binop (shift ( lsl )) x y
  | Shr -> int_binop (shift ( asr )) x y
  | Store | Delete | Whilenz | Whilelz | Exec | Print | Input | Read | Write
  | Len | Nth | Setnth | Append | Typeof | Get | Cast _ | Rule | Ruleright | Unrule | Chars | Notchars | Cap | Lexrule | Lexsplit | Lexmatch | Unitmark
  | Pattern | Opt | Rep | Alt | Quote | Mkslot | Scope | Local ->
      raise (RunError "not an arithmetic opcode")

(* --- loop conditions (decisions 0024–0027) --------------------------------- *)

let num_is_nonzero = function Int 0 | Chr 0 -> false | Int _ | Chr _ -> true | Flt f -> f <> 0.0
let num_is_neg = function Int i | Chr i -> i < 0 | Flt f -> f < 0.0

(* --- namespaces (ADR 0101) -------------------------------------------------- *)

(* How a macro is activated: as a rule body with its activation's [Act] namespace, or by
   `_exec`/the loops, which take the site's env or the caller's. *)
type run_mode = Rule_body of ns | Exec_run

(* Declare a key in the innermost scope (the dict with none open); yields the value. *)
let declare_local (k : string) (v : value) : value =
  (match Frame.innermost_scope () with
   | Some n -> Hashtbl.replace n.tbl k v
   | None -> Build.set_mem k v);
  v

(* Forget a macro's call site: a stored macro is a named helper, a rule body runs in its activation. *)
let unsite (m : macro) : macro = match m.site with None -> m | Some _ -> { m with site = None }

let unsite_v = function Macro m -> Macro (unsite m) | v -> v

(* A macro bound through a macro, defer or body slot runs where it was written: it takes the
   binding step's caller env as its site unless it already has one (ADR 0101 point 4, 0104). *)
let stamp_site mode typ v =
  match mode, typ, v with
  | (Plain | Defer | Body), TMacro, Macro ({ site = None; _ } as m) -> Macro { m with site = Some (Frame.env ()) }
  | (Plain | Defer | Body | Raw), _, _ -> v

(* The place `_get` names: the place a value holds, or the empty-path place a string spells
   (ADR 0113), so a pattern or a store target can be built from words without source text. *)
let get_place = function
  | Place p -> p
  | VSeq (TChar, s) -> { key = string_of_seq s; path = [] }
  | Nil | Val _ | NT _ | Pat _ | Macro _ | RuleV _ | Lex _ | VSeq _ ->
      raise (RunError "_get: expected a key or a string")

(* --- the evaluation cluster ------------------------------------------------ *)

(* Marks an exception [drive_located] has already decorated, so an enclosing drive passes it
   through. Never leaves this module: [drive_frame0] unwraps it. *)
exception Located of exn

let rec eval_node = function
  | NCore (op, args) -> eval_core op args
  | NLit v -> v
  | NKey k -> Place { key = k; path = [] } (* the binder coerces (§6.3) *)
  | NSeq ns -> seq_of_list TNil (List.map eval_node ns)
  | NBuild (_, _, { contents = Some v }) -> v (* warm: build-once identity (§7c) *)
  | NBuild (toks, cap, memo) ->
      (* first eval: build (allocating the body_id, §4.1's deliberate deviation), then memoise.
         [cap] is the grammar the node was PARSED under, not whichever is current at the first
         activation that reaches it (ADR 0031). *)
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
      (* `Collect` results sharing a `dst` concatenate in pattern order and are stored once, after
         the scalars ([Build.check_dst_sorts] keeps the two apart). The first such slot decides
         the element sort. *)
      let collect_order = ref [] in
      let collect_tbl : (string, ttag * value list) Hashtbl.t = Hashtbl.create 4 in
      let present = List.filter_map (function `Val (s, _) -> Some s.dst | `Nil _ | `Collect _ -> None) resolved in
      let scalars =
        List.filter_map
          (function
            | `Val (s, v) -> Some (s.dst, stamp_site s.mode s.typ (coerce_slot s v))
            (* an absent slot never overwrites a present one of the same dst *)
            | `Nil s -> if List.mem s.dst present then None else Some (s.dst, Nil)
            | `Collect (s, vs) ->
                let typ, acc =
                  match Hashtbl.find_opt collect_tbl s.dst with
                  | Some (typ, acc) -> (typ, acc)
                  | None ->
                      collect_order := s.dst :: !collect_order;
                      (s.typ, [])
                in
                Hashtbl.replace collect_tbl s.dst
                  (typ, acc @ List.map (fun v -> stamp_site s.mode typ (coerce_slot { s with typ } v)) vs);
                None)
          resolved
      in
      let act = { kind = Act; tbl = Hashtbl.create 8 } in
      List.iter (fun (dst, v) -> Hashtbl.replace act.tbl dst v) scalars;
      List.iter
        (fun dst ->
          let typ, vs = Hashtbl.find collect_tbl dst in
          Hashtbl.replace act.tbl dst (seq_of_list typ vs))
        (List.rev !collect_order);
      (match r.macro with
       | Macro m -> activate ~mode:(Rule_body act) m
       | _ -> raise (RunError "attempt to activate a non-macro rule value"))

and value_of n = coerce TNil (eval_node n)

(* Store target, read off the NODE before any evaluation: a bare key names itself, `_get X` the
   place held in X, and a cast is transparent on its first operand (`_div _float A 0 2` writes into
   A, ADR 0042/0125). *)
and target_of = function
  | NKey k -> { key = k; path = [] }
  | NCore (Get, [ n ]) -> get_place (value_of n)
  | NCore (Cast _, n :: _) -> target_of n
  | NCore _ -> raise (RunError "a store target cannot be a core-op result")
  | NLit _ -> raise (RunError "a store target cannot be a literal")
  | NRule _ -> raise (RunError "a store target cannot be a rule expression")
  | NBuild _ -> raise (RunError "a store target cannot be an inline macro")
  | NSeq _ -> raise (RunError "a store target cannot be a sequence")

(* `_len`/`_nth`/`_append` are calculators (ADR 0072/0078): they compute and yield, nothing more.
   `_setnth` is the one effect op here — it mutates the named list and yields the OLD element it
   displaced. Value semantics (ADR 0037): [_setnth]/[_append] build a NEW seq either
   way, so any other key holding the old one is untouched; the persistent map makes that free. *)
and seq_op op args =
  match op, args with
  | Len, [ a ] ->
      (* a scalar has length 1, not an error — keeps "scalar = rank 0" open *)
      let n = match value_of a with VSeq (_, s) -> s.len | _ -> 1 in
      Val (Int n)
  | Nth, [ a; b ] -> (
      match value_of a with
      | Place p -> Place { p with path = p.path @ [ as_index (value_of b) ] }
      | (Nil | Val _ | NT _ | Pat _ | Macro _ | RuleV _ | Lex _ | VSeq _) as av ->
          let _, s = as_seq av in
          let i = as_index (value_of b) in
          in_range s i;
          IntMap.find i s.elems)
  | Setnth, [ a; b; c ] ->
      let et, s = as_seq (value_of a) in
      let i = as_index (value_of b) in
      in_range s i;
      let old = IntMap.find i s.elems in
      store_place (target_of a) (VSeq (et, { s with elems = IntMap.add i (coerce et (value_of c)) s.elems }));
      old
  | Append, [ a; b ] ->
      let et, s = as_seq (value_of a) in
      VSeq (et, { len = s.len + 1; elems = IntMap.add s.len (coerce et (value_of b)) s.elems })
  | (Len | Nth | Setnth | Append), _ -> raise (RunError "wrong operand count for a sequence op")
  | (Store | Delete | Add | Sub | Mul | Div | Mod | And | Or | Xor | Shl | Shr
    | Whilenz | Whilelz | Exec | Print | Input | Read | Write | Typeof | Get | Cast _
    | Rule | Ruleright | Unrule | Chars | Notchars | Cap | Lexrule | Lexsplit | Lexmatch | Pattern | Opt | Rep | Alt | Quote
    | Unitmark | Mkslot | Scope | Local), _ ->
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

(* Activation (§5.3): push, run the body, pop, return the result register.
   Deliberately no pop on the error path: an error aborts the whole run (nothing between here and
   [run_source] catches one), and the *intact* stack is exactly what [drive_frame0] formats into
   the §10 error context. [Frame.reset] at the start of the next run clears it (ADR 0032). *)
and activate ?(mode = Exec_run) macro =
  let base =
    match mode with
    | Rule_body act -> act :: Frame.env ()
    | Exec_run -> (match macro.site with Some e -> e | None -> Frame.env ())
  in
  let env = if macro.scoped then { kind = Scope; tbl = Hashtbl.create 8 } :: base else base in
  let body =
    { btoks = Array.of_list macro.toks; pos = 0;
      gram = Own { g = macro.cap; added = []; removed = [] }; owner = Some macro }
  in
  (* Where the body was written: its first token's line. Synthesised bodies (defer_wrap) have
     none and report 0, which the formatter then omits. *)
  let dline = match macro.toks with t :: _ -> t.line | [] -> 0 in
  let f = { fid = macro.id; body; dline; fsrc = ""; env; result = Nil } in
  Frame.push f;
  run f;
  (* Lifetime rule: a place with a path into a namespace this activation closes (its rule
     activation or its `_scope`) is read through while that namespace is still in view. *)
  let closing =
    (if macro.scoped then [ List.hd env ] else []) @ (match mode with Rule_body act -> [ act ] | Exec_run -> [])
  in
  (match f.result with
   | Place ({ path = _ :: _; _ } as p) -> (
       match Frame.find_ns p.key with
       | Some n when List.memq n closing -> f.result <- read_place p
       | Some _ | None -> ())
   | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | RuleV _ | Lex _ | VSeq _ -> ());
  Frame.pop ();
  f.result

(* A body is a plain sequence (ADR 0024–0027): run it straight through. The last unit that HAS a
   value wins (ADR 0073/0087), so a value-less unit such as a trailing comment cannot answer
   "what does this macro yield?". *)
and run f =
  (* A body is parsed on first activation, so its error's line points into the body while the
     reported unit is the activation site — the note reconciles the two (ADR 0048). *)
  let note m = m ^ " — in a macro body, parsed here on first activation" in
  let rec go idx =
    match
      try next_unit f idx with
      | ParseError m -> raise (ParseError (note m))
      | BuildError m -> raise (BuildError (note m))
    with
    | None -> ()
    | Some u ->
        let v = eval_unit u in
        if not (is_nil v) then f.result <- v;
        go (idx + 1)
  in
  go 0

(* The next unit of the frame's cursor, parsed under the cursor's grammar and logged as unit [idx]
   when it is a real parse; [None] at the end (ADR 0108). Under an empty delta a macro's unit is
   served from and stored to its shared cache; under a non-empty one it is parsed fresh and not
   stored (ADR 0112). *)
and next_unit (f : frame) (idx : int) : node option =
  let b = f.body in
  let parse g =
    match Parse.parse_unit g b.btoks b.pos with
    | None -> None
    | Some (node, endp) ->
        if !log_parses then parse_log := (f.fid, idx, g.v, node) :: !parse_log;
        Some (node, endp)
  in
  let step =
    match b.gram, b.owner with
    | Live, _ -> parse !Grammar.current
    | Own { g; added = []; removed = [] }, Some owner -> (
        match Hashtbl.find_opt owner.cache b.pos with
        | Some hit -> Some hit
        | None ->
            let r = parse g in
            (match r with Some hit -> Hashtbl.replace owner.cache b.pos hit | None -> ());
            r)
    | Own { g; _ }, _ -> parse g
  in
  match step with
  | None -> None
  | Some (node, endp) ->
      b.pos <- endp;
      Some node

(* A unit that is nothing but a key derefs as an rvalue (§6.1); every other node evaluates.
   Spelled out per constructor so a new [node] case is a compile error here. *)
and eval_unit = function
  | NKey k -> deref1 k (* bare-atom unit: rvalue default, the bare-VAL trick (§6.1) *)
  | NCore _ as n -> eval_node n
  | NLit _ as n -> eval_node n
  | NRule _ as n -> eval_node n
  | NSeq _ as n -> eval_node n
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

(* Whole-file I/O (ADR 0051): a file is a string, read/written all at once. Every [Sys_error]
   becomes a RunError naming the path. *)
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

(* One pattern element's VALUE decides its [pelem] (ADR 0077): a string is a terminal, an [NT] a
   slot, a [Key] the plain slot it names, a [Pat] splices its elements in so a named fragment
   composes, and any other sequence splices each of its elements. Anything else is a value
   mismatch (RunError), not a pattern shape defect (BuildError). *)
and pelem_of_value = function
  | VSeq (TChar, s) -> [ PTerm (string_of_seq s) ]
  | VSeq (_, s) -> List.concat_map (fun (_, v) -> pelem_of_value v) (IntMap.bindings s.elems)
  | NT slot -> [ PSlot slot ]
  | Place p -> [ PSlot (Build.mk_slot ~collect:false (TNil, Plain) (bare_key p)) ]
  (* a spliced mark would mean nothing; refused rather than dropped (ADR 0082) *)
  | Pat { unitlevel = true; _ } ->
      raise (BuildError "a _unit-marked pattern cannot be spliced into another pattern")
  | Pat { pels; unitlevel = false } -> pels
  | Lex _ -> raise (BuildError "a lexical pattern cannot sit inside a list")
  | Nil | Val _ | Macro _ | RuleV _ ->
      raise (RunError "a pattern element must be a string, a bind, a key, a pattern or a list of them")

(* Element nodes to one flat [pelem list], STRICTLY left to right — an element may activate a
   rule macro with side effects, and [List.map]'s order is unspecified (docs/dev.md, OCaml
   gotchas). An element is a value position, so a key naming a stored [Pat] splices it in. *)
and eval_pattern_elems nodes =
  List.rev
    (List.fold_left
       (fun acc n -> List.rev_append (pelem_of_value (value_of n)) acc)
       [] nodes)

(* The same, one item per operand, for a builder that may turn out lexical (ADR 0133): it is as
   soon as one operand is a [Lex], and the syntactic operands then convert. *)
and eval_items nodes : [ `Syn of pelem list | `Lx of lexel list ] list =
  List.rev
    (List.fold_left
       (fun acc n ->
         (match value_of n with
          | Lex l -> `Lx l
          | v -> `Syn (pelem_of_value v))
         :: acc)
       [] nodes)

and items_lexical items = List.exists (function `Lx _ -> true | `Syn _ -> false) items

and items_lexels items =
  List.concat_map (function `Lx l -> l | `Syn p -> Build.lexels_of_pelems p) items

(* a lexical pattern value, checked *)
and mk_lex l = Build.check_lex l; Lex l

(* What a `_rep` body may hold: slots are `_collect`, and an `_opt`/`_alt`/`_rep` may carry
   collect slots. *)
and check_rep_elem = function
  | PSlot s when not s.collect ->
      let kw = Build.bind_kw_of (s.typ, s.mode) in
      raise (BuildError (Printf.sprintf "a plain %s inside _rep must be _collect %s" kw kw))
  | PQuote _ -> raise (BuildError "_quote inside _opt/_rep is out of scope")
  | PRep sub -> List.iter check_rep_elem sub
  | POpt sub -> List.iter check_rep_elem sub
  | PAlt bs -> List.iter (List.iter check_rep_elem) bs
  | PTerm _ | PSlot _ -> ()

(* Build a [Pat] from a pattern block's element nodes (ADR 0077), then run the structural checks
   that block kind needs — here, because the [pelem list] exists only once every element is
   evaluated. *)
and eval_pattern op args =
  match op with
  | Pattern | Opt | Rep | Alt -> (
      let items = eval_items args in
      if items_lexical items then eval_lex_pattern op items else eval_syn_pattern op items)
  | Chars | Notchars -> (
      match args with
      | [ s ] ->
          let text = as_text (value_of s) in
          let cs =
            match seq_of_string text with
            | VSeq (_, sq) ->
                List.sort_uniq compare
                  (List.filter_map (function Val (Chr c) -> Some c | _ -> None) (seq_list sq))
            | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | RuleV _ | Lex _ -> []
          in
          mk_lex [ LChars { cs; neg = (op = Notchars) } ]
      | _ -> raise (RunError "_chars/_notchars take one string"))
  | Cap -> (
      match args with
      | n :: rest ->
          let name = match value_of n with NT s -> s.dst | _ -> raise (BuildError "_cap expects _cap _bind <name> … _end") in
          mk_lex [ LCap (name, items_lexels (eval_items rest)) ]
      | [] -> raise (BuildError "_cap expects _cap _bind <name> … _end"))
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
  | Store | Delete | Add | Sub | Mul | Div | Mod | And | Or | Xor | Shl | Shr | Whilenz | Whilelz
  | Exec | Print | Input | Read | Write | Len | Nth | Setnth | Append | Typeof | Get
  | Cast _ | Rule | Ruleright | Unrule | Lexrule | Lexsplit | Lexmatch | Unitmark | Mkslot | Scope | Local ->
      raise (RunError "not a pattern opcode")

(* The lexical form of a builder: every operand converts to lexical elements. *)
and eval_lex_pattern op items =
  let els = items_lexels items in
  match op with
  | Pattern -> mk_lex els
  | Opt -> mk_lex [ LOpt els ]
  | Rep -> mk_lex [ LRep els ]
  | Alt ->
      let branches =
        List.rev
          (List.fold_left
             (fun acc it ->
               match items_lexels [ it ] with
               | [ LAlt bs ] -> List.rev_append bs acc
               | b -> b :: acc)
             [] items)
      in
      if List.length branches < 2 then raise (BuildError "_alt takes at least two branches");
      mk_lex [ LAlt branches ]
  | Chars | Notchars | Cap | Quote | Store | Delete | Add | Sub | Mul | Div | Mod | And | Or | Xor
  | Shl | Shr | Whilenz | Whilelz | Exec | Print | Input | Read | Write | Len | Nth | Setnth | Append
  | Typeof | Get | Cast _ | Rule | Ruleright | Unrule | Lexrule | Lexsplit | Lexmatch | Unitmark
  | Mkslot | Scope | Local -> raise (RunError "not a pattern opcode")

and eval_syn_pattern op items =
  let syn_elems () =
    List.concat_map (function `Syn p -> p | `Lx _ -> []) items
  in
  match op with
  | Pattern ->
      let pels = syn_elems () in
      Build.check_follow ~outer:[] pels;
      Build.check_dst_sorts pels;
      Build.check_body_slots ~top:true pels;
      Pat { pels; unitlevel = false }
  | Opt ->
      let pels = syn_elems () in
      List.iter
        (function
          | PQuote _ -> raise (BuildError "_quote inside _opt/_rep is out of scope")
          | PTerm _ | PSlot _ | POpt _ | PRep _ | PAlt _ -> ())
        pels;
      (match pels with
       | PAlt _ :: _ -> raise (BuildError "an _opt cannot be led by an _alt")
       | [] | (PTerm _ | PSlot _ | PQuote _ | POpt _ | PRep _) :: _ -> ());
      Pat { pels = [ POpt pels ]; unitlevel = false }
  | Rep ->
      let pels = syn_elems () in
      List.iter check_rep_elem pels;
      (* a slot or a terminal ⇒ each iteration consumes ≥1 token ⇒ the loop makes progress; a
         terminal-only body binds nothing. An `_alt` lead counts unless a branch can be empty. *)
      let consumes =
        match pels with
        | PAlt bs :: _ ->
            let _, _, empty = Grammar.alt_leads bs in
            if empty then raise (BuildError "a _rep body led by an _alt cannot have an empty branch");
            true
        | [] | (PSlot _ | PTerm _ | PQuote _ | POpt _ | PRep _) :: _ ->
            List.exists (function PSlot _ | PTerm _ -> true | _ -> false) pels
      in
      if not consumes then raise (BuildError "_rep body must contain a _collect slot or a terminal");
      Pat { pels = [ PRep pels ]; unitlevel = false }
  | Alt ->
      let branches =
        List.rev
          (List.fold_left
             (fun acc it ->
               match it with
               | `Syn [ PAlt bs ] -> List.rev_append bs acc
               | `Syn b -> b :: acc
               | `Lx _ -> acc)
             [] items)
      in
      Build.check_alt branches;
      List.iter
        (List.iter (function
           | PQuote _ -> raise (BuildError "_quote inside _alt is out of scope")
           | PTerm _ | PSlot _ | POpt _ | PRep _ | PAlt _ -> ()))
        branches;
      Pat { pels = [ PAlt branches ]; unitlevel = false }
  | Quote | Chars | Notchars | Cap | Store | Delete | Add | Sub | Mul | Div | Mod | And | Or | Xor
  | Shl | Shr | Whilenz | Whilelz | Exec | Print | Input | Read | Write | Len | Nth | Setnth | Append
  | Typeof | Get | Cast _ | Rule | Ruleright | Unrule | Lexrule | Lexsplit | Lexmatch | Unitmark
  | Mkslot | Scope | Local -> raise (RunError "not a pattern opcode")

(* `_lexrule`/`_lexsplit <pattern> <macro or NIL>` (ADR 0132/0133): install on the live grammar and
   yield the rule. No propagation: a lexical rule steers no parse of a running body. *)
and eval_lexrule ~claims args =
  match args with
  | [ pat_n; macro_n ] ->
      let lpat =
        match value_of pat_n with
        | Lex l -> Build.check_lex l; l
        | Pat _ -> raise (BuildError "_lexrule/_lexsplit take a lexical pattern, not a syntactic one")
        | v -> raise (RunError (Printf.sprintf "_lexrule/_lexsplit: expected a lexical pattern, got a %s" (sort_name v)))
      in
      let action =
        match value_of macro_n with
        | Nil -> Nil
        | v -> unsite_v (coerce TMacro v)
      in
      Grammar.current := Grammar.add_lex !Grammar.current { lpat; action; claims; lv = 0 };
      RuleV (Lexical (List.hd !Grammar.current.lex))
  | _ -> raise (RunError "_lexrule/_lexsplit take a pattern and a macro")

(* An action runs through the rule-activation machinery, one binding per capture: the text, or
   Nil for a capture not taken (ADR 0133). *)
and run_lex_action (r : lexrule) caps text =
  let slot dst = { typ = TNil; dst; collect = false; mode = Plain } in
  let bs =
    List.map
      (function
        | n, Some t -> BVal (slot n, NLit (seq_of_string t))
        | n, None -> BNil (slot n))
      caps
  in
  let rule = { prec = 0; right = false; role = Nud; head = text; pattern = []; is_unit = false;
               rv = r.lv; macro = r.action } in
  eval_node (NRule (rule, bs))

(* `_rule`/`_ruleright <prec> <pattern> <macro>`: evaluate the three operands, [coerce] pattern
   and macro (a sort mismatch is a RunError), and install via [Build.install_rule] — at eval time,
   so the rule is visible from the next unit on. *)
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
      let macro_v = unsite_v (coerce TMacro (eval_node macro_n)) in
      RuleV (Syntax (Build.install_rule ~right ~prec pattern_v macro_v))
  | _ -> raise (RunError "_rule/_ruleright takes three operands")

and eval_core op args =
  match op with
  | Store -> (
      match args with
      | [ t; v ] ->
          let vv = unsite_v (value_of v) in
          store_place (target_of t) vv;
          vv
      | _ -> raise (RunError "_store needs a target and a value"))
  | Delete -> (
      match args with
      | [ t ] ->
          let k = bare_key (target_of t) in
          let old = Option.value (lookup k) ~default:Nil in
          remove k; old
      | _ -> raise (RunError "_del needs a target"))
  | Add | Sub | Mul | Div | Mod | And | Or | Xor | Shl | Shr -> arith op args
  | Len | Nth | Setnth | Append -> seq_op op args
  | Typeof -> (
      match args with
      | [ v ] -> Val (Int (type_id (value_of v)))
      | _ -> raise (RunError "_typeof needs a value"))
  (* `_unit <pattern>` (ADR 0082): mark, nothing more. The operand is an ordinary value
     position, so `_unit MYPAT` marks a stored pattern just as `_unit _pattern … _end` marks a
     literal one. *)
  (* `_bind* _get X`: the template carries sort, mode and collect, the operand the name *)
  | Mkslot -> (
      match args with
      | [ NLit (NT tpl); k ] -> (
          match eval_node k with
          | Place p -> NT { tpl with dst = bare_key p }
          | Nil | Val _ | NT _ | Pat _ | Macro _ | RuleV _ | Lex _ | VSeq _ ->
              raise (RunError "a slot name must be a key"))
      | _ -> raise (RunError "_bind* _get expects a key"))
  | Unitmark -> (
      match args with
      | [ a ] -> (
          match value_of a with
          | Pat p -> Pat { p with unitlevel = true }
          | Lex _ -> raise (BuildError "_unit marks a syntactic pattern")
          | Nil | Val _ | Place _ | NT _ | Macro _ | RuleV _ | VSeq _ ->
              raise (RunError "_unit marks a pattern"))
      | _ -> raise (RunError "_unit takes one pattern"))
  | Scope -> (
      match args with
      | [ a ] -> (
          match value_of a with
          | Macro m -> Macro { m with scoped = true }
          | Nil | Val _ | Place _ | NT _ | Pat _ | RuleV _ | Lex _ | VSeq _ as v ->
              raise (RunError (Printf.sprintf "_scope: expected a macro, got a %s" (sort_name v))))
      | _ -> raise (RunError "_scope takes one macro"))
  | Local -> (
      match args with
      | [ t; v ] ->
          let vv = unsite_v (value_of v) in
          declare_local (bare_key (target_of t)) vv
      | _ -> raise (RunError "_local needs a target and a value"))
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
          let k = bare_key (target_of t) in
          let path = resolve_path (as_text (value_of p)) in
          let v = seq_of_string (read_file path) in
          store k v;
          (* remember where it came from, so `_exec k` can name the stream after the FILE rather
             than after the key holding its text (ADR 0061). [store] cleared any older entry. *)
          if Frame.find_ns k = None then Hashtbl.replace Build.origin k path;
          v
      | _ -> raise (RunError "_read needs a target and a path"))
  | Write -> (
      match args with
      | [ v; p ] ->
          let vv = value_of v in
          let content = as_text vv and path = resolve_path (as_text (value_of p)) in
          write_file path content; vv
      | _ -> raise (RunError "_write needs a value and a path"))
  (* `_get X` yields the KEY held in X — one indirection; the second is [coerce]'s, in value
     position only (ADR 0071) *)
  | Get -> (
      match args with
      | [ n ] -> Place (get_place (value_of n))
      | _ -> raise (RunError "_get takes one operand"))
  | Rule -> eval_rule ~right:false args
  | Ruleright -> eval_rule ~right:true args
  | Unrule -> (
      match args with
      | [ n ] -> (
          match value_of n with
          | RuleV (Syntax r) -> (
              match Grammar.remove !Grammar.current r with
              | Some g ->
                  Grammar.current := g;
                  Frame.propagate (GRemove r) ~v:g.v;
                  Nil
              | None ->
                  raise (RunError (Printf.sprintf "_unrule: rule@v%d is not in the current grammar" r.rv)))
          | RuleV (Lexical t) -> (
              match Grammar.remove_lex !Grammar.current t with
              | Some g -> Grammar.current := g; Nil
              | None ->
                  raise (RunError (Printf.sprintf "_unrule: lexical rule@v%d is not in the current grammar" t.lv)))
          | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Lex _ | VSeq _ as v ->
              raise (RunError (Printf.sprintf "_unrule: expected a rule, got a %s" (sort_name v))))
      | _ -> raise (RunError "_unrule takes one rule"))
  | Chars | Notchars | Cap | Pattern | Opt | Rep | Alt | Quote -> eval_pattern op args
  (* installed on [Grammar.current] and yielding the rule value (no propagation: a lexical rule
     steers no parse) *)
  | Lexrule -> eval_lexrule ~claims:false args
  | Lexsplit -> eval_lexrule ~claims:true args
  | Lexmatch -> (
      match args with
      | [ r; t ] -> (
          let rule =
            match value_of r with
            | RuleV (Lexical l) -> l
            | v -> raise (RunError (Printf.sprintf "_lexmatch: expected a lexical rule, got a %s" (sort_name v)))
          in
          let text = as_text (value_of t) in
          match
            List.find_opt (fun (e, _) -> e = String.length text) (Lex.matches rule.lpat text 0)
          with
          | Some (_, caps) -> (
              match rule.action with
              | Nil -> seq_of_string text
              | Macro _ -> (
                  match run_lex_action rule caps text with
                  | Nil -> seq_of_string text
                  | VSeq (TChar, sq) when String.equal (string_of_seq sq) text -> seq_of_string text
                  | (Val _ | Place _ | NT _ | Pat _ | Macro _ | RuleV _ | Lex _ | VSeq _) as v -> v)
              | Val _ | Place _ | NT _ | Pat _ | RuleV _ | Lex _ | VSeq _ -> seq_of_string text)
          | None -> seq_of_string text)
      | _ -> raise (RunError "_lexmatch takes a lexical rule and a text"))
  (* pure: the coercion produces a new value, it does not write the operand back (ADR 0042) *)
  | Cast ToFloat -> (
      match args with
      | [ m; e ] -> (
          match value_of m, value_of e with
          | Val m, Val (Int e) -> Val (Flt (float_scaled m e))
          | Val _, v -> raise (RunError (Printf.sprintf "_float: the exponent must be an int, got %s" (sort_name v)))
          | v, _ -> raise (RunError (Printf.sprintf "_float: expected a number, got %s" (sort_name v))))
      | _ -> raise (RunError "_float takes two operands"))
  (* `_int`/`_char` build their type from a number or a char; neither reads text (ADR 0125) *)
  | Cast cast -> (
      match args with
      | [ n ] -> (
          match cast, value_of n with
          | ToInt, (Val (Int _) as v) -> v
          | ToInt, Val (Flt f) -> Val (Int (int_of_float (Float.trunc f)))
          | ToInt, Val (Chr c) -> Val (Int c)
          | ToChar, (Val (Chr _) as v) -> v
          | ToChar, Val (Int i) -> char_of_code i
          | ToChar, Val (Flt f) -> char_of_code (int_of_float (Float.trunc f))
          | ToChar, VSeq (TChar, { len = 1; elems }) -> IntMap.find 0 elems
          | ToChar, (VSeq _ as v) ->
              raise (RunError (Printf.sprintf "_char: expected a one-character string, got %s of length %d"
                                 (sort_name v) (match v with VSeq (_, sq) -> sq.len | _ -> 0)))
          | ToChar, v -> raise (RunError (Printf.sprintf "_char: cannot convert %s" (sort_name v)))
          | ToInt, v -> raise (RunError (Printf.sprintf "_int: expected a number or a char, got %s" (sort_name v)))
          | ToFloat, _ -> raise (RunError "internal: _float has its own arm"))
      | _ -> raise (RunError "_int/_char takes one operand"))

(* _exec (§6.5): one deref to a Macro; no slot binding. Nil is a no-op (ADR 0015), so a rule
   macro can `_exec` an absent `_opt` slot. A string (ADR 0053) is tokenized and driven live as a
   nested top level, not a macro body, so its unit i can install a rule its unit i+1 needs. *)
and exec_text ?dir src v = drive_located ?dir ~src (tokenize_live ~src (as_text v))

(* Name the nested stream after the file the text was read from when that is known, so an error
   inside an imported source says WHICH source (ADR 0061), and drive it from that file's
   directory (ADR 0099). Falls back to the key, which is all `_exec` can see on its own — the text
   is just a string by then. *)
and exec_named k v =
  match (if Frame.find_ns k = None then Hashtbl.find_opt Build.origin k else None) with
  | Some path -> exec_text ~dir:(Filename.dirname path) ("<" ^ path ^ ">") v
  | None -> exec_text ("<_exec " ^ k ^ ">") v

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
            | Place p -> Some (bare_key p)
            | _ -> raise (RunError "_exec _get: not a key"))
        | NCore _ | NLit _ | NRule _ | NSeq _ | NBuild _ -> None
      in
      match value_of n with
      | Macro m -> activate m
      | Nil -> Nil
      | VSeq (TChar, _) as v -> (
          match named with
          | Some k -> exec_named k v
          | None -> exec_text "<_exec>" v)
      | Val _ | Place _ | Pat _ | NT _ | RuleV _ | Lex _ | VSeq _ ->
          raise
            (RunError
               (match named with
                | Some k -> Printf.sprintf "%s: _exec on a non-macro" k
                | None -> "_exec on a non-macro")))
  | _ -> raise (RunError "_exec takes one operand")

(* --- top-level driver: frame 0, parse-then-eval per unit (§6.3, §6.6) ------- *)

(* Run a token stream under a fresh frame 0 against the *current* global state, returning its
   result register; the REPL and a nested `_exec` on a string drive it on persisting state.
   Units are pulled one at a time (ADR 0033): unit i is evaluated before unit i+1's extent is
   parsed. Also the one place that decorates errors with the §10 context, at the innermost drive
   — see docs/architecture.md, "Evaluator". *)
and drive_located ?dir ~src (toks : tok array) : value =
  let outer_dir = !base_dir in
  (match dir with Some _ -> base_dir := dir | None -> ());
  Fun.protect ~finally:(fun () -> base_dir := outer_dir) (fun () -> drive_stream ~src toks)

(* Re-chunk the unread rest of frame 0's stream under the live lexical rules (ADR 0118): the tokens from
   [pos] on are rebuilt from Σ (sep ^ raw), keeping the first one's line and source. *)
and rechunk_rest (f0 : frame) : unit =
  let b = f0.body in
  let n = Array.length b.btoks in
  if b.pos < n then begin
    let first = b.btoks.(b.pos) in
    let buf = Buffer.create 256 in
    for i = b.pos to n - 1 do
      Buffer.add_string buf b.btoks.(i).sep;
      Buffer.add_string buf b.btoks.(i).raw
    done;
    let rest = tokenize_live ~src:first.src ~line:first.line (Buffer.contents buf) in
    b.btoks <- Array.append (Array.sub b.btoks 0 b.pos) rest
  end

and drive_stream ~src (toks : tok array) : value =
  let f0 = { fid = 0; body = { btoks = toks; pos = 0; gram = Live; owner = None }; dline = 0; fsrc = src; env = []; result = Nil } in
  Frame.push f0;
  let idx = ref 0 in
  (* the lexical rules the unread tokens were chunked under; a change means they are stale *)
  let chunked_under = ref !Grammar.current.lex in
  (* The line of the unit being evaluated, for the handlers below. An error inside a macro body
     reports the activating unit's line unless its message names a finer one. *)
  let cur_line = ref 0 in
  (* A message that already names a line (via [describe_tok]'s " (line " prefix) names a better
     one, so the unit's line is only a fallback. *)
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
       let toks = f0.body.btoks in
       let n = Array.length toks in
       (* the line this unit starts on, for [at] above — read before the parse, so a ParseError
          inside it is still located. [parse_unit] skips these separators itself as well. *)
       while f0.body.pos < n && (match toks.(f0.body.pos).k with TNL -> true | TWord _ | TNum _ -> false) do
         f0.body.pos <- f0.body.pos + 1
       done;
       if f0.body.pos < n then begin
         cur_line := toks.(f0.body.pos).line;
         match next_unit f0 !idx with
         | None -> ()
         | Some node ->
             let v = eval_unit node in
             if not (is_nil v) then f0.result <- v;
             incr idx;
             if !Grammar.current.lex != !chunked_under then begin
               rechunk_rest f0;
               chunked_under := !Grammar.current.lex
             end;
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

(* Public entry: unwrap [Located] back to the plain exception, so callers see only the four §10
   classes. *)
let drive_frame0 ?dir ?(src = "") (toks : tok array) : value =
  try drive_located ?dir ~src toks with Located e -> raise e

let run_toplevel ?dir ?(src = "") toks = ignore (drive_frame0 ?dir ~src toks)

(* --- run setup ------------------------------------------------------------- *)

(* Interpreter-predefined dict defaults (konzept §2, §9.1): the prelude uses these unbound. *)
let preload_defaults () =
  store "NIL" Nil;
  store "NIL_KEY" (Place { key = "NIL"; path = [] }); (* key-typed default; makes VAR key-typed, derefs to NIL *)
  (* The newline terminal (ADR 0081): as a pattern element it becomes [PTerm "\n"], a head no
     chunk can spell. Overridable like [NIL]. *)
  store "EOL" (seq_of_string "\n");
  (* The two empty sequences, which hand-written core has no other way to spell. *)
  store "EMPTY_STRING" (VSeq (TChar, empty_seq));
  store "EMPTY_LIST" (VSeq (TNil, empty_seq))

(* Lexical-rule actions run at parse time (ADR 0124/0133), once per (rule, text): with the
   per-macro parse cache that makes a literal in a loop body convert once. A rule's [lv] is its
   identity. *)
let literal_memo : (gv * string, value) Hashtbl.t = Hashtbl.create 64

let () =
  Parse.literal_hook :=
    fun h text ->
      match Hashtbl.find_opt literal_memo (h.lr.lv, text) with
      | Some v -> v
      | None ->
          let v = run_lex_action h.lr h.caps text in
          Hashtbl.replace literal_memo (h.lr.lv, text) v;
          v

let reset () =
  Hashtbl.reset literal_memo;
  Build.reset ();
  Grammar.current := Grammar.empty;
  Frame.reset ();
  printed := [];
  parse_log := []
