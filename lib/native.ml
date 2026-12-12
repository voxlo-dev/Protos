(* The δ-set (ADR 0157/0159): every op as a [prim], a function over resolved values. [Eval.eval_core]
   resolves a node's operands by the prim's [operands] and calls [run]; the parser finds a word's
   prim through the table this module fills at initialisation. The one home of an op's semantics. *)

open Types

let sort_name = Eval.sort_name
let coerce = Eval.coerce
let as_text = Eval.as_text
let as_seq = Eval.as_seq
let bare_key = Eval.bare_key

(* --- constructors ------------------------------------------------------------ *)

(* The resolver checks the operand count once, so a [run] never sees another one. *)
let count_bug word = failwith (word ^ ": operand count not checked by the resolver")

(* `_store` -> `__STORE__`: the dict key a δ-op's native macro is pre-filled under. *)
let name_of word = "__" ^ String.uppercase_ascii (String.sub word 1 (String.length word - 1)) ^ "__"

(* The pattern a native reads when it has none of its own (ADR 0177): one `_bindraw` atom per
   operand, named A, B, C ... in operand order; a variadic native has none. *)
let default_pat (operands : operand list option) : pel list =
  match operands with
  | None -> []
  | Some ops ->
      List.mapi (fun i _ -> ESlot (Build.mk_slot (Raw, Plain) (String.make 1 (Char.chr (Char.code 'A' + i))))) ops

let mk ~delta ?pat word operands run =
  { word; name = (if delta then name_of word else ""); operands;
    pat = (match pat with Some p -> p | None -> default_pat operands); run }

let op0 ?(delta = true) word run =
  mk ~delta word (Some []) (function [] -> run () | _ -> count_bug word)

let op1 ?(delta = true) word s run =
  mk ~delta word (Some [ s ]) (function [ a ] -> run a | _ -> count_bug word)

let op2 ?(delta = true) word (s1, s2) run =
  mk ~delta word (Some [ s1; s2 ]) (function [ a; b ] -> run a b | _ -> count_bug word)

let op3 ?(delta = true) word (s1, s2, s3) run =
  mk ~delta word (Some [ s1; s2; s3 ]) (function [ a; b; c ] -> run a b c | _ -> count_bug word)

(* The names a pattern binds, in order of first appearance, one per operand of a native-bodied
   rule (ADR 0161), through `_opt`/`_rep`/`_alt`/`_cap` alike. *)
let rec pel_dsts = function
  | ESlot s -> [ s.dst ]
  | ECap (x, sub) -> x :: List.concat_map pel_dsts sub
  | EOpt sub | ERep sub | ETill sub -> List.concat_map pel_dsts sub
  | EAlt bs -> List.concat_map (List.concat_map pel_dsts) bs
  | EStr _ | EChars _ | ENotword _ -> []

let pat_dsts pat =
  List.fold_left (fun acc d -> if List.mem d acc then acc else acc @ [ d ]) [] (List.concat_map pel_dsts pat)

(* [pat] without the slots binding [d]; a dropped `_cap` leaves its sub-pattern, which still has
   to be read. *)
let rec drop_dst d pat =
  List.concat_map
    (function
      | ESlot s when String.equal s.dst d -> []
      | ECap (x, sub) -> let sub = drop_dst d sub in if String.equal x d then sub else [ ECap (x, sub) ]
      | EOpt sub -> [ EOpt (drop_dst d sub) ]
      | ERep sub -> [ ERep (drop_dst d sub) ]
      | EAlt bs -> [ EAlt (List.map (drop_dst d) bs) ]
      | (ESlot _ | EStr _ | EChars _ | ENotword _ | ETill _) as e -> [ e ])
    pat

(* Partial application (ADR 0175): [p] with operand [i] fixed to [v], so one native serves several
   surface words. The fixed value reaches [run] as it is, past the operand's coercion, and the
   pattern loses the slot of that operand (ADR 0177). The default name stacks `<i>=<v>` onto the
   base's, so the dump tells two fixings apart. *)
let fix ?word ?name (p : prim) i v =
  let label = if p.name = "" then p.word else p.name in
  match p.operands with
  | None -> raise (RunError (Printf.sprintf "_fix: %s takes a variable number of operands" label))
  | Some ops ->
      if i < 0 || i >= List.length ops then
        raise (RunError (Printf.sprintf "_fix: %s has no operand %d" label i));
      let const_str =
        match v with
        | Nil -> "nil"
        | Val n -> Eval.num_str n
        | (Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as v -> Eval.value_str v
      in
      let rec insert j args =
        if j = i then v :: args
        else match args with a :: rest -> a :: insert (j + 1) rest | [] -> count_bug p.word
      in
      { word = Option.value word ~default:p.word;
        name = Option.value name ~default:(Printf.sprintf "%s %d=%s" label i const_str);
        operands = Some (List.filteri (fun j _ -> j <> i) ops);
        pat = (match List.nth_opt (pat_dsts p.pat) i with Some d -> drop_dst d p.pat | None -> p.pat);
        run = (fun args -> p.run (insert 0 args)) }

(* The place an [OPlace] operand resolved to; another sort is the prim's RunError (a rule slot of
   the wrong sort meets it here). *)
let place_arg = function
  | Place p -> p
  | (Nil | Val _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as v ->
      raise (RunError (Printf.sprintf "expected a place, got a %s" (sort_name v)))

(* --- storage ------------------------------------------------------------------ *)

let op_store =
  op2 "_store" (OPlace, OValue) (fun t v ->
      let vv = Eval.unsite_v v in
      Eval.store_place (place_arg t) vv;
      vv)

let op_del =
  op1 "_del" OPlace (fun t ->
      let k = bare_key (place_arg t) in
      let old = Option.value (Eval.lookup k) ~default:Nil in
      Eval.remove k;
      old)

(* Declare a key in the innermost scope (the dict with none open); yields the value. *)
let declare_local (k : string) (v : value) : value =
  (match Frame.innermost_scope () with
   | Some n -> Frame.ns_set n k v
   | None -> Build.set_mem k v);
  v

let op_local =
  op2 "_local" (OPlace, OValue) (fun t v ->
      let vv = Eval.unsite_v v in
      declare_local (bare_key (place_arg t)) vv)

(* `_get X` yields the KEY held in X: the place a value holds, or the empty-path place a string
   spells (ADR 0113), so a pattern or a store target can be built from words without source text.
   The second indirection is [coerce]'s, in value position only (ADR 0071). *)
let get_place = function
  | Place p -> p
  | VSeq (TChar, s) -> { key = string_of_seq s; path = [] }
  | Nil | Val _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
      raise (RunError "_get: expected a key or a string")

let op_get = op1 "_get" OValue (fun v -> Place (get_place v))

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

let div_num x y =
  match x, y with
  | _, (Int 0 | Chr 0) -> raise (RunError "division by zero")
  | (Int a | Chr a), (Int b | Chr b) -> int_result x (a / b)
  | _ -> if to_float y = 0.0 then raise (RunError "division by zero") else Flt (to_float x /. to_float y)

let mod_num x y =
  match x, y with
  | _, (Int 0 | Chr 0) -> raise (RunError "mod by zero")
  | (Int a | Chr a), (Int b | Chr b) -> int_result x (a mod b)
  | _ -> raise (RunError "mod requires integers")

(* `__ARITH__ OP A B`, the arithmetic family (ADR 0175): OP picks the surface op, whose word every
   error names. A calculator (ADR 0072): it computes and yields, nothing else. *)
let arith_op = function
  | 0 -> ("_add", num_binop ( + ) ( +. ))
  | 1 -> ("_sub", num_binop ( - ) ( -. ))
  | 2 -> ("_mul", num_binop ( * ) ( *. ))
  | 3 -> ("_div", div_num)
  | 4 -> ("_mod", mod_num)
  | 5 -> ("_and", int_binop ( land ))
  | 6 -> ("_or", int_binop ( lor ))
  | 7 -> ("_xor", int_binop ( lxor ))
  | 8 -> ("_lshift", int_binop (shift ( lsl )))
  | 9 -> ("_rshift", int_binop (shift ( asr )))
  | _ -> raise (RunError "__ARITH__: op must be one of _ARITH_ADD ... _ARITH_RSHIFT")

(* [arith_op] built once: a call takes its entry instead of a fresh closure (ADR 0207). *)
let arith_tbl = Array.init 10 arith_op

let op_arith =
  op3 "_arith" (OValue, OValue, OValue) (fun op x y ->
      let word, f =
        match op with
        | Val (Int i) when i >= 0 && i < Array.length arith_tbl -> arith_tbl.(i)
        | Val (Int i) -> arith_op i
        | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
            raise (RunError "__ARITH__: op must be one of _ARITH_ADD ... _ARITH_RSHIFT")
      in
      match x, y with
      | Val nx, Val ny -> Val (f nx ny)
      | _ -> raise (RunError (Printf.sprintf "%s: %s and %s" word (sort_name x) (sort_name y))))

(* --- truth, sign, loops (ADR 0155) ------------------------------------------------- *)

let num_is_nonzero = function Int 0 | Chr 0 -> false | Int _ | Chr _ -> true | Flt f -> f <> 0.0

(* NaN has no sign: [compare] would call it negative, so it is an error instead *)
let num_sign = function
  | Int i | Chr i -> compare i 0
  | Flt f when Float.is_nan f -> raise (RunError "_sign: NaN has no sign")
  | Flt f -> compare f 0.0

let op_sign =
  op1 "_sign" OValue (function
    | Val n -> Val (Int (num_sign n))
    | Nil | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ -> raise (RunError "_sign: expected a number"))

(* _exec (§6.5): one deref to a Macro; no slot binding. Nil is a no-op (ADR 0015), so a rule
   macro can `_exec` an absent `_opt` slot. Anything else, a string included, is an error: driving
   text is `_eval`'s job (ADR 0158); a native macro runs only as a rule body (ADR 0161). Also how
   a loop or a branch runs its macro operand. *)
let exec_value = function
  | Macro m -> Eval.activate m
  | Nil -> Nil
  | Native _ -> raise (RunError Eval.native_only_msg)
  | (Val _ | Place _ | Pat _ | NT _ | Lam _ | RuleV _ | VSeq _) as v ->
      raise (RunError (Printf.sprintf "_exec: expected a macro, got a %s" (sort_name v)))

let op_exec = op1 "_exec" OValue exec_value

(* `_lambda PARAMS M` (ADR 0196, 0197): a function value over M with the parameter names PARAMS — a list
   of names or one name; a name is a string or a bare key naming itself. It captures M's call site, else
   the environment it runs in. *)
let op_lambda =
  op2 "_lambda" (OValue, OValue) (fun ps m ->
      let name = function
        | VSeq (TChar, s) -> string_of_seq s
        | Place { key; path = [] } -> key
        | v -> raise (RunError (Printf.sprintf "_lambda: a parameter is a name, got a %s" (sort_name v)))
      in
      let params =
        match ps with
        | VSeq (TChar, _) | Place _ -> [ name ps ]
        | VSeq (_, s) -> List.map name (Eval.seq_list s)
        | Nil | Val _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ ->
            raise (RunError (Printf.sprintf "_lambda: expected a list of names, got a %s" (sort_name ps)))
      in
      let rec dup = function [] -> None | p :: rest -> if List.mem p rest then Some p else dup rest in
      (match dup params with
       | Some p -> raise (RunError (Printf.sprintf "_lambda: parameter %s appears twice" p))
       | None -> ());
      match m with
      | Macro mm ->
          let site = match mm.site with Some e -> e | None -> Frame.env () in
          Lam { params; lbody = { mm with site = Some site } }
      | Nil | Val _ | Place _ | NT _ | Pat _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
          raise (RunError (Printf.sprintf "_lambda: expected a macro, got a %s" (sort_name m))))

(* `_apply F ARGS`: F applied to the list ARGS — see [Eval.apply_value]. *)
let op_apply =
  op2 "_apply" (OValue, OValue) (fun f args ->
      match args with
      | VSeq (TChar, _) | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ ->
          raise (RunError (Printf.sprintf "_apply: expected a list of arguments, got a %s" (sort_name args)))
      | VSeq (_, s) -> Eval.apply_value f (Eval.seq_list s))

(* `_while K M`: re-read the key K holds before every iteration and run one full macro activation
   per iteration — the same path as `_exec`, so the depth limit and the result-register semantics
   are unchanged. `break` is writing K from inside the body (ADR 0024). Yields Nil. *)
let op_while =
  op2 "_while" (OPlace, OValue) (fun k m ->
      let k = place_arg k in
      let test () =
        match coerce TNil (Place k) with
        | Val n -> num_is_nonzero n
        | Nil | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
            raise (RunError "a loop condition must be a numeric key")
      in
      while test () do ignore (exec_value m) done;
      Nil)

(* `_if V T E` (ADR 0155): activate T when the number V is non-zero, else E, through [exec_value]
   like a loop body; yields the branch's result, Nil for a `NIL` branch. *)
let op_if =
  op3 "_if" (OValue, OValue, OValue) (fun v t e ->
      match v with
      | Val n -> exec_value (if num_is_nonzero n then t else e)
      | Nil | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
          raise (RunError "_if: the condition must be a number"))

(* `_catch T M`: run M with T on the catch stack; yields M's result or the payload of the
   `_throw T` that unwinds to it. *)
let op_catch =
  op2 "_catch" (OValue, OValue) (fun tag m ->
      let outer = !Eval.catching in
      Eval.catching := tag :: outer;
      match exec_value m with
      | v -> Eval.catching := outer; v
      | exception Thrown (tag', v) when Eval.tag_equal tag' tag -> Eval.catching := outer; v
      | exception e -> Eval.catching := outer; raise e)

(* `_throw T V`: unwind to the innermost `_catch` whose tag equals T; a RunError at the throw site
   when none is, except for `ERROR`, which the fallback printer always catches. *)
let op_throw =
  op2 "_throw" (OValue, OValue) (fun tag payload ->
      (* `ERROR` is read now, as a conversion reads it: the fallback printer always catches it *)
      if Eval.tag_equal (Eval.error_tag ()) tag || List.exists (Eval.tag_equal tag) !Eval.catching
      then raise (Thrown (tag, payload))
      else raise (RunError "_throw: no matching _catch is running"))

(* `__SCOPE__ K M`, the scope family (ADR 0175). A Nil K — only ever fixed, since a K operand is
   coerced to a place — yields M scoped (`_scope`, ADR 0101/0105; a catching one is scoped
   already); a place K yields M catching: each activation declares K with a fresh tag in its own
   scope and is the target of a throw to it (`_catching`, ADR 0172). *)
let op_scope =
  op2 "_scope" (OPlace, OValue) (fun k m ->
      match k, m with
      | Nil, Macro ({ scope = Unscoped | Scoped; _ } as m) -> Macro { m with scope = Scoped }
      | Nil, Macro ({ scope = Catching _; _ } as m) -> Macro m
      | (Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _), Macro m ->
          Macro { m with scope = Catching (bare_key (place_arg k)) }
      | Nil, ((Nil | Val _ | Place _ | NT _ | Pat _ | Native _ | Lam _ | RuleV _ | VSeq _) as v) ->
          raise (RunError (Printf.sprintf "_scope: expected a macro, got a %s" (sort_name v)))
      | (Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _),
        ((Nil | Val _ | Place _ | NT _ | Pat _ | Native _ | Lam _ | RuleV _ | VSeq _) as v) ->
          raise (RunError (Printf.sprintf "_catching: expected a macro, got a %s" (sort_name v))))

(* --- sequences (ADR 0036–0038) ---------------------------------------------------- *)

(* `_len`/`_nth`/`_append` are calculators (ADR 0072/0078): they compute and yield, nothing more.
   Value semantics (ADR 0037): [_append] builds a NEW seq, so any other key holding the old one
   is untouched; the persistent map makes that free. *)
let op_len =
  op1 "_len" OValue (function
    | VSeq (_, s) -> Val (Int s.len)
    (* a number or a char counts as 1; every other sort is not a length's operand (ADR 0158) *)
    | Val _ -> Val (Int 1)
    | (Nil | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _) as v ->
        raise (RunError (Printf.sprintf "_len: expected a sequence or a scalar, got a %s" (sort_name v))))

(* A place operand yields the element's place, so `_store _nth X I V` writes it (ADR 0171). A place
   holding a sequence is range-checked now; an element that is itself a place (a raw key) is
   yielded as that place, as is a place a key holds (an alias, extended unread). *)
let op_nth =
  op2 "_nth" (ORaw, OValue) (fun a b ->
      let index_place p = Place { p with path = p.path @ [ Eval.as_index b ] } in
      match a with
      | Place p -> (
          match Eval.read_place p with
          | VSeq (_, s) -> (
              let i = Eval.as_index b in
              Eval.in_range s i;
              match IntMap.find i s.elems with
              | Place _ as q -> q
              | Nil | Val _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ -> index_place p)
          | Place q -> index_place q
          | Nil | Val _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ ->
              raise (RunError "expected a sequence"))
      | (Nil | Val _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as av ->
          let _, s = as_seq av in
          let i = Eval.as_index b in
          Eval.in_range s i;
          IntMap.find i s.elems)

(* `__SEQ__ MODE A B`, the sequence builders (ADR 0175 family form): `_SEQ_ELEM` puts B after A's
   elements as one element, `_SEQ_ALL` puts B's elements there; either is coerced to A's element type *)
let concat et (s : seq) (t : seq) =
  VSeq (et, { len = s.len + t.len; elems = IntMap.fold (fun i v acc -> IntMap.add (s.len + i) (coerce et v) acc) t.elems s.elems })

let op_seq =
  op3 "_seq" (OValue, OValue, OValue) (fun mode a b ->
      let et, s = as_seq a in
      match mode with
      | Val (Int 0) -> VSeq (et, { len = s.len + 1; elems = IntMap.add s.len (coerce et b) s.elems })
      | Val (Int 1) -> concat et s (snd (as_seq b))
      | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
          raise (RunError "__SEQ__: mode must be _SEQ_ELEM or _SEQ_ALL"))

(* `_typeof V`: what-is-this-value, ADR 0067 *)
let op_typeof = op1 "_typeof" OValue (fun v -> Val (Int (Eval.type_id v)))

(* `_string V`: V as the fallback printer renders it; coreutils formats on top of it *)
let op_string = op1 "_string" OValue (fun v -> seq_of_string (Eval.trace_line v))

(* `_keys`: every key of the dict, sorted, as a list of strings; coreutils' dumps read it *)
let op_keys =
  op0 "_keys" (fun () ->
      Hashtbl.fold (fun k _ acc -> k :: acc) Build.mem []
      |> List.sort_uniq String.compare |> List.map seq_of_string |> seq_of_list TNil)

(* --- I/O ------------------------------------------------------------------------- *)

(* Whole-file I/O (ADR 0051): a file is a string, read/written all at once. Every [Sys_error]
   becomes a RunError naming the path. *)
let read_file path =
  try
    let ic = open_in_bin path in
    Fun.protect ~finally:(fun () -> close_in ic) (fun () ->
        really_input_string ic (in_channel_length ic))
  with Sys_error m -> raise (RunError (Printf.sprintf "_read %s: %s" path m))

let write_file path s =
  try
    let oc = open_out_bin path in
    Fun.protect ~finally:(fun () -> close_out oc) (fun () -> output_string oc s)
  with Sys_error m -> raise (RunError (Printf.sprintf "_write %s: %s" path m))

(* `__EMIT__ MODE V T`, the output family (ADR 0175): V's text as the stream shows it goes, by
   `_EMIT_OUT`, to the print hook for T nil or onto the string at the key T spells (how a capture
   collects), by `_EMIT_FILE` into the file at path T; yields V *)
let op_emit =
  op3 "_emit" (OValue, OValue, OValue) (fun mode v t ->
      let text () = Eval.trace_line v in
      (match mode, t with
       | Val (Int 0), Nil -> !Eval.emit v
       | Val (Int 0), VSeq (TChar, k) -> (
           let key = string_of_seq k in
           match Eval.deref1 key with
           | VSeq (TChar, s) -> Eval.store key (concat TChar s (snd (as_seq (seq_of_string (text ())))))
           | (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as b ->
               raise (RunError (Printf.sprintf "_emit: %s holds a %s, not a string" key (sort_name b))))
       | Val (Int 1), VSeq (TChar, _) -> write_file (Eval.resolve_path (as_text t)) (text ())
       | Val (Int (0 | 1)), ((Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as b) ->
           raise (RunError (Printf.sprintf "_emit: expected nil or a string as the target, got a %s" (sort_name b)))
       | (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _), _ ->
           raise (RunError "__EMIT__: mode must be _EMIT_OUT or _EMIT_FILE"));
      v)

(* `__READ__ SRC`: the next stdin line for SRC nil, the whole file at path SRC for a string *)
let op_read =
  op1 "_read" OValue (function
    | Nil -> (
        try seq_of_string (input_line stdin) with End_of_file -> raise (RunError "_input: no input"))
    | p -> seq_of_string (read_file (Eval.resolve_path (as_text p))))

(* `_eval TEXT NAME` (ADR 0053): TEXT is tokenized and driven live as a nested top level, not a
   macro body, so its unit i can install a rule its unit i+1 needs. NAME resolves like a `_read`
   path: the stream is labelled `<resolved NAME>` so an error inside it says WHICH source
   (ADR 0061), and driven from that path's directory (ADR 0099). *)
let op_eval =
  op2 "_eval" (OValue, OValue) (fun text name ->
      (match text with
       | VSeq (TChar, _) -> ()
       | Nil | Val _ | Place _ | Pat _ | NT _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
           raise (RunError (Printf.sprintf "_eval: expected a string, got a %s" (sort_name text))));
      (match name with
       | VSeq (TChar, _) -> ()
       | Nil | Val _ | Place _ | Pat _ | NT _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
           raise (RunError (Printf.sprintf "_eval: the name must be a string, got a %s" (sort_name name))));
      let path = Eval.resolve_path (as_text name) in
      let src = "<" ^ path ^ ">" in
      Eval.drive_in ~dir:(Filename.dirname path) ~src (Eval.tokenize_live ~src (as_text text)))

(* --- numeric coercion (ADR 0042, 0125) -------------------------------------------- *)

(* pure: the coercion produces a new value, it does not write the operand back (ADR 0042) *)
let op_float =
  op2 "_float" (OValue, OValue) (fun m e ->
      match m, e with
      | Val m, Val (Int e) -> Val (Flt (float_scaled m e))
      | Val _, v -> raise (RunError (Printf.sprintf "_float: the exponent must be an int, got %s" (sort_name v)))
      | v, _ -> raise (RunError (Printf.sprintf "_float: expected a number, got %s" (sort_name v))))

(* `_int`/`_char` build their type from a number or a char; neither reads text (ADR 0125) *)
let op_int =
  op1 "_int" OValue (function
    | Val (Int _) as v -> v
    | Val (Flt f) -> Val (Int (int_of_float (Float.trunc f)))
    | Val (Chr c) -> Val (Int c)
    | (Nil | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as v ->
        raise (RunError (Printf.sprintf "_int: expected a number or a char, got %s" (sort_name v))))

let op_char =
  op1 "_char" OValue (function
    | Val (Chr _) as v -> v
    | Val (Int i) -> char_of_code i
    | Val (Flt f) -> char_of_code (int_of_float (Float.trunc f))
    | VSeq (TChar, { len = 1; elems }) -> IntMap.find 0 elems
    | VSeq (_, sq) as v ->
        raise (RunError (Printf.sprintf "_char: expected a one-character string, got %s of length %d"
                           (sort_name v) sq.len))
    | (Nil | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _) as v ->
        raise (RunError (Printf.sprintf "_char: cannot convert %s" (sort_name v))))

(* --- patterns (ADR 0077, 0129–0138) -------------------------------------------------- *)

(* One pattern element's VALUE decides its [pel] (ADR 0077): a string is a terminal, an [NT] a
   slot, a key the plain slot it names, a pattern splices its elements in, and any other sequence
   splices each of its elements. Anything else is a value mismatch (RunError), not a pattern
   shape defect (BuildError). *)
let rec pel_of_value = function
  | VSeq (TChar, s) -> [ EStr (string_of_seq s) ]
  | VSeq (_, s) -> List.concat_map (fun (_, v) -> pel_of_value v) (IntMap.bindings s.elems)
  | NT slot -> [ ESlot slot ]
  | Place p -> [ ESlot (Build.mk_slot (Sort TNil, Plain) (bare_key p)) ]
  | Pat { els } -> els
  | Nil | Val _ | Macro _ | Native _ | Lam _ | RuleV _ ->
      raise (RunError "a pattern element must be a string, a bind, a key, a pattern or a list of them")

let pat els = Pat { els }

(* `_alt`'s branches: each element one branch, an `_alt` element spliced in as its branches. The
   pattern blocks run the layer-neutral checks only; the layer's own run when the pattern is
   installed. *)
let alt_of vs =
  let branches =
    List.rev
      (List.fold_left
         (fun acc v ->
           match pel_of_value v with
           | [ EAlt bs ] -> List.rev_append bs acc
           | b -> b :: acc)
         [] vs)
  in
  if List.length branches < 2 then raise (BuildError "_alt takes at least two branches");
  pat [ EAlt branches ]

(* `_chars S` / `_notchars S`: one character of the class, or of everything but it *)
let chars ~neg s =
  let text = as_text s in
  let cs =
    match seq_of_string text with
    | VSeq (_, sq) ->
        List.sort_uniq compare
          (List.filter_map (function Val (Chr c) -> Some c | _ -> None) (Eval.seq_list sq))
    | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ -> []
  in
  if cs = [] then raise (BuildError "_chars/_notchars take at least one character");
  pat [ EChars { cs; neg } ]

let notword w =
  let words =
    match w with
    | VSeq (TChar, s) -> [ string_of_seq s ]
    | VSeq (_, s) -> List.map (fun (_, v) -> as_text v) (IntMap.bindings s.elems)
    | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ ->
        raise (RunError "_notword takes a string or a list of strings")
  in
  if words = [] then raise (BuildError "_notword takes at least one word");
  pat [ ENotword (List.sort_uniq String.compare words) ]

(* `__ELEM__ KIND A`, the unary pattern-element family (ADR 0175): kind 0 is `_chars`,
   1 `_notchars`, 2 `_notword`, 3 `_till`. *)
let op_elem =
  op2 "_elem" (OValue, OValue) (fun kind a ->
      match kind with
      | Val (Int 0) -> chars ~neg:false a
      | Val (Int 1) -> chars ~neg:true a
      | Val (Int 2) -> notword a
      | Val (Int 3) -> pat [ ETill (pel_of_value a) ]
      | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
          raise (RunError "__ELEM__: kind must be _ELEM_CHARS, _ELEM_NOTCHARS, _ELEM_NOTWORD or _ELEM_TILL"))

(* `_cap X P`: X names the capture as `_store` names its target *)
let op_cap = op2 "_cap" (OPlace, OValue) (fun t p -> pat [ ECap (bare_key (place_arg t), pel_of_value p) ])

(* `_collect S`: the slot S collecting (ADR 0164) *)
let op_collect =
  op1 "_collect" ORaw (function
    | NT s -> NT (Build.collect_slot s)
    | (Nil | Val _ | Place _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as v ->
        raise (RunError (Printf.sprintf "_collect expects a slot, got a %s" (sort_name v))))

(* --- the reader natives (ADR 0173, 0177) ------------------------------------------ *)

(* Each reader form is a native carrying the pattern it is read by; `__bootstrap__` turns one into
   the rule of its word. A pattern names one slot per operand, in operand order. *)
let raw_slot dst = ESlot (Build.mk_slot (Raw, Plain) dst)

(* `_macro ... _end`: the body slot's tokens as an inline macro. A raw slot, so the macro keeps no
   call site: it runs where it is used, as the inline literal always did. *)
let op_macro =
  mk ~delta:true "_macro" (Some [ OValue ])
    ~pat:[ ESlot (Build.mk_slot (Raw, Body None) "BODY"); EStr "_end" ]
    (function
      | [ Macro _ as m ] -> m
      | [ v ] -> raise (RunError (Printf.sprintf "_macro: expected a macro body, got a %s" (sort_name v)))
      | _ -> count_bug "_macro")

(* `__PATTERN__ KIND ELEMS`, the four pattern blocks (KIND 0 `_pattern`, 1 `_opt`, 2 `_rep`, 3
   `_alt`) over the element atoms up to `_end`. *)
let op_pattern_family =
  mk ~delta:true "_pattern" (Some [ OValue; OValue ])
    ~pat:[ raw_slot "KIND";
           ERep [ ESlot { (Build.mk_slot (Sort TNil, Plain) "E") with collect = true } ];
           EStr "_end" ]
    (function
      | [ Val (Int kind); VSeq (_, s) ] -> (
          let vs = Eval.seq_list s in
          match kind with
          | 0 -> pat (List.concat_map pel_of_value vs)
          | 1 -> pat [ EOpt (List.concat_map pel_of_value vs) ]
          | 2 -> pat [ ERep (List.concat_map pel_of_value vs) ]
          | 3 -> alt_of vs
          | _ -> raise (RunError "_pattern: the kind must be _PAT_PATTERN, _PAT_OPT, _PAT_REP or _PAT_ALT"))
      | [ _; _ ] -> raise (RunError "_pattern: the kind must be an int and the elements a list")
      | _ -> count_bug "_pattern")

(* `_word T`: the text of the one token after it, as a string (ADR 0056). *)
let op_word =
  mk ~delta:true "_word" (Some [ OValue ])
    ~pat:[ ECap ("X", [ ENotword [ "\n" ] ]) ]
    (function
      | [ VSeq (TChar, _) as v ] -> v
      | _ -> count_bug "_word")

(* `__SLOT__ MODE A NAME KEY`, the slot words (ADR 0177). MODE 0 is a typed slot (A the type id;
   `_bind` is A 0), 1 raw, 2 deferred, 3 a body read under the grammar A names (`_bindbody` is A
   nil). The name is the raw token after the word, or, behind `_get`, the key KEY's value holds. *)
let op_slot =
  mk ~delta:true "_slot" (Some [ OValue; OValue; OValue; OValue ])
    ~pat:[ raw_slot "MODE"; raw_slot "A";
           EAlt [ [ ECap ("NAME", [ ENotword [ "\n"; "_get" ] ]) ]; [ EStr "_get"; raw_slot "KEY" ] ] ]
    (function
      | [ Val (Int mode); a; name; key ] ->
          let dst =
            match name with
            | VSeq (TChar, sq) ->
                let text = string_of_seq sq in
                if Option.is_some (Lex.num_of_chunk text) then
                  raise (RunError (Printf.sprintf "a slot name must be a word, got the number %s" text));
                text
            | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
                bare_key (get_place key)
          in
          let sort, mode =
            match mode, a with
            | 0, Val (Int id) -> (
                match tag_of_id id with
                | Some tag -> (Sort tag, Plain)
                | None -> raise (RunError (Printf.sprintf "_bindtype: no type id %d" id)))
            | 0, _ ->
                raise (RunError (Printf.sprintf "_bindtype: expects an int type id, got a %s" (sort_name a)))
            | 1, _ -> (Raw, Plain)
            | 2, _ -> (Sort TMacro, Defer)
            | 3, Nil -> (Sort TMacro, Body None)
            | 3, g -> (Sort TMacro, Body (Some (Grammar.of_rules (Build.rules_of_value g))))
            | _ -> raise (RunError "_slot: the mode must be _SLOT_TYPE, _SLOT_RAW, _SLOT_DEFER or _SLOT_IN")
          in
          NT (Build.mk_slot (sort, mode) dst)
      | [ _; _; _; _ ] -> raise (RunError "_slot: the mode must be an int")
      | _ -> count_bug "_slot")

(* --- rules (§7) ------------------------------------------------------------------ *)

(* `__RULE__ <assoc> <prec> <pattern> <macro>`, the rule family (ADR 0175): assoc 0 is `_rule`, 1
   `_ruleright`. [coerce] pattern and macro (a sort mismatch is a RunError) and build via
   [Build.build_rule]. The rule is a value; `_activate` makes it visible. *)
let op_rule =
  mk ~delta:true "_rule" (Some [ OValue; OValue; ORaw; ORaw ]) (function
    | [ assoc; prec; pattern; macro ] ->
        let right =
          match assoc with
          | Val (Int 0) -> false
          | Val (Int 1) -> true
          | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
              raise (RunError "_rule/_ruleright: associativity must be _ASSOC_LEFT or _ASSOC_RIGHT")
        in
        let prec =
          (* below [Grammar.loosest] a led rule could never fold *)
          match prec with
          | Val (Int i) when i >= 0 -> i
          | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
              raise (RunError "_rule/_ruleright: precedence must be a non-negative int")
        in
        let pattern_v = coerce TPattern pattern in
        (* a native macro is the one non-[Macro] body a rule takes (ADR 0161) *)
        let macro_v =
          match coerce TNil macro with
          | Native _ as n -> n
          | v -> Eval.unsite_v (coerce TMacro v)
        in
        RuleV (Syntax (Build.build_rule ~right ~prec pattern_v macro_v))
    | _ -> count_bug "_rule")

(* Install / withdraw a rule value, or a list of them, in the current grammar. *)
let op_activate =
  op1 "_activate" OValue (fun operand ->
      let rules = Build.rules_of_value operand in
      (* the check runs for the whole operand before anything installs *)
      List.iter
        (fun rv ->
          if Grammar.is_active !Grammar.current rv then
            raise (RunError (Printf.sprintf "_activate: %s is already active" (match rv with Syntax r -> Printf.sprintf "rule@v%d" r.rv | Lexical l -> Printf.sprintf "lexical rule@v%d" l.lv))))
        rules;
      List.iter
        (function
          | Syntax r ->
              Grammar.current := Grammar.install !Grammar.current r;
              Frame.propagate (GAdd r) ~v:!Grammar.current.v
          | Lexical l -> Grammar.current := Grammar.add_lex !Grammar.current l)
        rules;
      (* the innermost scope owns the activation and withdraws it on close (ADR 0163) *)
      (match Frame.innermost_scope () with
       | Some n -> n.rules <- List.rev_append rules n.rules
       | None -> ());
      operand)

(* `__bootstrap__ K N` (ADR 0173): the nud rule of the word K over the native N, read by N's own
   pattern, at the tightest precedence, installed and yielded. The one rule the interpreter
   writes without a reader: the prelude's first lines install every other reader with it. *)
let op_bootstrap =
  mk ~delta:false "__bootstrap__" (Some [ ORaw; ORaw ]) (function
    | [ VSeq (TChar, k); n ] ->
        let n =
          try coerce TNil n with RunError m -> raise (RunError ("__bootstrap__: " ^ m))
        in
        (match n with
         | Native p ->
             let r =
               Build.build_rule ~right:false ~prec:Grammar.tightest
                 (Pat { els = EStr (string_of_seq k) :: p.pat }) n
             in
             op_activate.run [ RuleV (Syntax r) ]
         | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Lam _ | RuleV _ | VSeq _ ->
             raise (RunError (Printf.sprintf "__bootstrap__: expected a native macro, got a %s" (sort_name n))))
    | _ -> count_bug "__bootstrap__")

let op_deactivate =
  op1 "_deactivate" OValue (fun operand ->
      List.iter
        (fun rv ->
          if not (Eval.withdraw rv) then
            raise
              (RunError
                 (match rv with
                  | Syntax r -> Printf.sprintf "_deactivate: rule@v%d is not in the current grammar" r.rv
                  | Lexical t ->
                      Printf.sprintf "_deactivate: lexical rule@v%d is not in the current grammar" t.lv)))
        (Build.rules_of_value operand);
      operand)

(* --- lexical rules and `_parse` (ADR 0129–0133) ------------------------------------- *)

(* A lexical rule of [kind] (ADR 0132/0133), yielded, not installed — `_activate` does that, on the
   live grammar, with no propagation: a lexical rule steers no parse of a running body. *)
let lexical_rule kind pat_v macro_v =
  let lpat =
    match pat_v with
    | Pat { els } -> Build.lexels_of els
    | (Nil | Val _ | Place _ | NT _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as v ->
        raise (RunError (Printf.sprintf "_lexrule/_lexsplit: expected a pattern, got a %s" (sort_name v)))
  in
  let action =
    match macro_v with
    | None | Some Nil -> Nil
    | Some v -> Eval.unsite_v (coerce TMacro v)
  in
  RuleV (Lexical { lpat; action; lkind = kind; lv = Grammar.tick (); lfirst = Lex.first_of lpat })

(* `__LEXRULE__ <kind> <pattern> <macro or NIL>`, the lexical family (ADR 0175): kind 0 is
   `_lexrule`, 1 `_lexsplit`, 2 `_lexskip`, which takes no action. *)
let op_lexrule =
  op3 "_lexrule" (OValue, OValue, OValue) (fun kind p m ->
      match kind, m with
      | Val (Int 0), _ -> lexical_rule Chunk p (Some m)
      | Val (Int 1), _ -> lexical_rule Split p (Some m)
      | Val (Int 2), Nil -> lexical_rule Skip p None
      | Val (Int 2), (Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) ->
          raise (RunError "_lexskip: a skip rule takes no action")
      | (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _), _ ->
          raise (RunError "_lexrule/_lexsplit/_lexskip: kind must be _LEX_CHUNK, _LEX_SPLIT or _LEX_SKIP"))

(* `_match L S`: a pattern of the lexical rule L covering all of S yields the action's value, or S
   when there is no action or it yields Nil; anything else is a ParseError *)
let parse_lexical (rule : lexrule) text =
  match List.find_opt (fun (e, _) -> e = String.length text) (Lex.matches rule.lpat text 0) with
  | Some (_, caps) -> (
      match rule.action with
      | Macro _ -> (
          match Eval.run_lex_action rule caps text with
          | Nil -> seq_of_string text
          | (Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as v -> v)
      | Native _ -> raise (RunError Eval.native_only_msg)
      | Nil | Val _ | Place _ | NT _ | Pat _ | Lam _ | RuleV _ | VSeq _ -> seq_of_string text)
  | None -> raise (ParseError (Printf.sprintf "_match: no match for \"%s\"" text, None))

(* `__PARSE__ <mode> <rule> <text>` (ADR 0175): mode 0 is `_match`, a string under one lexical
   rule; mode 1 is `_parse`, under exactly a grammar — a syntax rule or a list. There the text is
   chunked by G's lexical rules and its units are the raw elements of a `_collect _bindin` slot; a
   ParseError propagates, so it becomes a throw to ERROR in the innermost frame (ADR 0166). *)
let op_parse =
  op3 "_parse" (OValue, OValue, OValue) (fun mode r t ->
      let text () = as_text t in
      match mode, r with
      | Val (Int 0), RuleV (Lexical rule) -> parse_lexical rule (text ())
      | Val (Int 0), ((Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV (Syntax _) | VSeq _) as v) ->
          raise (RunError (Printf.sprintf "_match: expected a lexical rule, got a %s" (sort_name v)))
      | Val (Int 1), ((RuleV (Syntax _) | VSeq _) as g) ->
          let g = Grammar.of_rules (Build.rules_of_value g) in
          seq_of_list TNil (List.map Eval.eval_node (Parse.parse_text g (text ())))
      | Val (Int 1), ((Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV (Lexical _)) as v) ->
          raise (RunError (Printf.sprintf "_parse: expected a grammar, got a %s" (sort_name v)))
      | (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _), _ ->
          raise (RunError "_match/_parse: mode must be _PARSE_LEX or _PARSE_GRAMMAR"))

(* --- constant operands (ADR 0175) ---------------------------------------------------- *)

(* `_fix N I V`: native N with its operand I fixed to V *)
let op_fix =
  op3 "_fix" (OValue, OValue, OValue) (fun n i v ->
      match n, i with
      | Native p, Val (Int i) -> Native (fix p i v)
      | Native _, (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) ->
          raise (RunError "_fix: the operand index must be an int")
      | (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Lam _ | RuleV _ | VSeq _), _ ->
          raise (RunError (Printf.sprintf "_fix: expected a native macro, got a %s" (sort_name n))))

(* --- the parser table ------------------------------------------------------------- *)

(* The one prim the parser reads (ADR 0173): it builds a node for `__bootstrap__` and no other word. *)
let syntax = [ op_bootstrap ]

(* The natives the prelude installs the reader words over (ADR 0173). *)
let readers = [ op_macro; op_pattern_family; op_word; op_slot ]

(* Every other prim: the prelude gives each its surface rule, through the grammar. *)
let ops =
  [ op_store; op_del; op_get; op_collect; op_activate; op_arith; op_while; op_if; op_sign; op_exec; op_eval; op_emit;
    op_read; op_len; op_nth; op_seq; op_typeof; op_lambda; op_apply; op_string; op_keys; op_deactivate; op_elem;
    op_cap; op_lexrule; op_parse; op_scope; op_local; op_catch;
    op_throw; op_float; op_int; op_char; op_rule; op_fix ]

(* Every prim: [Defaults.preload] stores a [Native] for each one that has a [name]. *)
let all = ops @ readers @ syntax

let () = List.iter Parse.register syntax
