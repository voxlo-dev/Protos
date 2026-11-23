(* Unit eval, eval_node, coerce, core ops, _exec, _get — see docs/architecture.md, "Evaluator".
   The evaluator. Post-order node evaluation flows results on the interpreter stack (no temps);
   bind coercion realises the lvalue/rvalue split over slot types; the frame result register
   carries the last non-nil unit value. Shares the one dict with build.ml (Build.mem). *)

open Types

let mem = Build.mem

(* Every dict access resolves innermost-out over the running frame's namespaces, then the dict
   (ADR 0101). A write lands where the key lives, else in the dict. *)
let lookup k =
  match Frame.find_cell k with Some c -> Some c.cval | None -> Hashtbl.find_opt mem k

let store k v =
  match Frame.find_cell k with Some c -> c.cval <- v | None -> Build.set_mem k v

let remove k =
  match Frame.find_ns k with Some n -> Frame.ns_remove n k | None -> Build.del_mem k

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
let tokenize_live ?src ?line ?bol text =
  Lex.tokenize ?src ?line ?bol ~rules:!Grammar.current.lex text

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

(* The sort of a value as an error message names it. *)
let sort_name = function
  | Nil -> "nil" | Place _ -> "place" | Macro _ -> "macro" | Pat _ -> "pattern" | NT _ -> "nt" | RuleV _ -> "rule"
  | Val (Int _) -> "int" | Val (Flt _) -> "float" | Val (Chr _) -> "char"
  | VSeq (TChar, _) -> "string" | VSeq _ -> "list"

(* coerce a bound value to a slot type. Used identically at slot-bind and core operands (§6.2).
   [TChar] additionally converts an int in the Unicode scalar range to a char. *)
let coerce ttag value =
  match ttag with
  | TPlace -> (
      match value with
      | Place _ -> value
      | Nil | Val _ | NT _ | Pat _ | Macro _ | RuleV _ | VSeq _ ->
          raise (RunError (Printf.sprintf "expected a place, got a %s" (sort_name value))))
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

(* A slot's bind coercion; a [Raw] slot skips it, so a bare word binds as its key. *)
let coerce_slot (s : slot) value = match s.sort with Raw -> value | Sort t -> coerce t value

(* Read/Write path & content operands are strings, checked via the same bind guard as any
   other slot type (§6.2) instead of a second, parallel type check. *)
let as_text value =
  match coerce (TSeq TChar) value with
  | VSeq (TChar, s) -> string_of_seq s
  | _ -> assert false (* coerce already tag-checked TSeq TChar *)

(* --- core-op operand resolution (§6.2) ------------------------------------- *)

(* An operand is a node in one of two positions (ADR 0065/0071), both resolved by [coerce]: value
   position is [value_of] ([coerce TNil], one deref), target position is [target_of] ([coerce TPlace],
   no deref). Both sit in the [let rec] chain below, next to [eval_node]. *)

(* --- sequences (ADR 0036–0038) --------------------------------------------- *)

let empty_seq = { len = 0; elems = IntMap.empty }

let seq_list s = List.init s.len (fun i -> IntMap.find i s.elems)

(* --- value rendering ------------------------------------------------------- *)

(* The one renderer of a value: [Oracle] dumps with it, a plain run streams `_print` with it, and the
   fallback printer shows an uncaught throw with it. *)

let chr_str c =
  if Uchar.is_valid c then (let b = Buffer.create 4 in Buffer.add_utf_8_uchar b (Uchar.of_int c); Buffer.contents b)
  else "?"

(* The C runtime decides the exponent width (mingw writes `9e+010`); dumps use C99's: at least
   two digits, so a dump reads the same on every platform. *)
let c99_exponent s =
  match String.index_opt s 'e' with
  | None -> s
  | Some i ->
      let sign_end = if i + 1 < String.length s && (s.[i + 1] = '+' || s.[i + 1] = '-') then i + 2 else i + 1 in
      let digits = String.sub s sign_end (String.length s - sign_end) in
      let rec strip d = if String.length d > 2 && d.[0] = '0' then strip (String.sub d 1 (String.length d - 1)) else d in
      String.sub s 0 sign_end ^ strip digits

(* A float prints in the fewest digits that read back as the same float, and always shows a
   decimal marker so it can't be mistaken for an int in a diff. *)
let num_str = function
  | Int i -> string_of_int i
  | Chr c -> chr_str c
  | Flt f ->
      let exact p = let s = c99_exponent (Printf.sprintf "%.*g" p f) in
        if Float.is_nan f || float_of_string s = f then Some s else None in
      let s = match exact 15 with Some s -> s | None ->
        (match exact 16 with Some s -> s | None -> c99_exponent (Printf.sprintf "%.17g" f)) in
      if String.contains s '.' || String.contains s 'e'
         || String.contains s 'n' (* nan *) || String.contains s 'i' (* inf *)
      then s
      else s ^ ".0"

let rec ttag_str = function
  | TNil -> "nil" | TPlace -> "place" | TMacro -> "macro"
  | TPattern -> "pattern" | TNT -> "nt" | TRule -> "rule" | TChar -> "char"
  | TSeq TChar -> "string"   (* the char case has a name, not a separate type (ADR 0039) *)
  | TSeq t -> Printf.sprintf "seq(%s)" (ttag_str t)

(* A place prints as its key followed by one [i] per path step. *)
let place_str (p : place) = p.key ^ String.concat "" (List.map (Printf.sprintf "[%d]") p.path)

(* A raw slot coerces nothing, so it prints as the unconstrained sort. *)
let slot_str s = Printf.sprintf "%s@%s" (match s.sort with Sort t -> ttag_str t | Raw -> "nil") s.dst

let rec pelem_str = function
  | PTerm t -> Printf.sprintf "_word %s" t
  | PSlot ({ mode = Body (Some g); _ } as s) ->
      let count m = StrMap.fold (fun _ l n -> n + List.length l) m 0 in
      Printf.sprintf "%s_bindin %d %s" (if s.collect then "_collect " else "")
        (count g.nud_act + count g.led_act + List.length g.lex) (slot_str s)
  | PSlot s ->
      Printf.sprintf "%s%s %s" (if s.collect then "_collect " else "")
        (Build.bind_kw_of (s.sort, s.mode)) (slot_str s)
  | POpt ps -> Printf.sprintf "_opt[ %s ]" (pat_str ps)
  | PRep ps -> Printf.sprintf "_rep[ %s ]" (pat_str ps)
  | PAlt bs -> Printf.sprintf "_alt[ %s ]" (String.concat " | " (List.map pat_str bs))
  | PNotword ws -> Printf.sprintf "_notword[ %s ]" (String.concat " " ws)
  | PCap (x, ps) -> Printf.sprintf "_cap %s[ %s ]" x (pat_str ps)
and pat_str ps = String.concat " " (List.map pelem_str ps)

(* A lexical pattern: `_chars`/`_notchars` with their characters as text, `_word` a literal
   sequence, `_cap X[ … ]` a capture. *)
let rec lexel_str = function
  | LChars { cs; neg } ->
      let b = Buffer.create 16 in
      List.iter (fun c -> Buffer.add_utf_8_uchar b (Uchar.of_int c)) cs;
      Printf.sprintf "%s \"%s\"" (if neg then "_notchars" else "_chars") (Buffer.contents b)
  | LSeq s -> Printf.sprintf "_word %s" s
  | LOpt ls -> Printf.sprintf "_opt[ %s ]" (lex_str ls)
  | LRep ls -> Printf.sprintf "_rep[ %s ]" (lex_str ls)
  | LAlt bs -> Printf.sprintf "_alt[ %s ]" (String.concat " | " (List.map lex_str bs))
  | LCap (x, ls) -> Printf.sprintf "_cap %s[ %s ]" x (lex_str ls)
  | LTill ls -> Printf.sprintf "_till[ %s ]" (lex_str ls)
  | LBol -> "BOL"
  | LEol -> "EOL"
and lex_str ls = String.concat " " (List.map lexel_str ls)

(* A stored pattern value: the layer-neutral elements, in the spelling of [pelem_str] and
   [lexel_str] where the two layers share an element. *)
let rec pel_str = function
  | EStr t -> Printf.sprintf "_word %s" t
  | EChars { cs; neg } -> lexel_str (LChars { cs; neg })
  | ENotword ws -> Printf.sprintf "_notword[ %s ]" (String.concat " " ws)
  | ESlot s -> pelem_str (PSlot s)
  | EOpt ps -> Printf.sprintf "_opt[ %s ]" (pels_str ps)
  | ERep ps -> Printf.sprintf "_rep[ %s ]" (pels_str ps)
  | EAlt bs -> Printf.sprintf "_alt[ %s ]" (String.concat " | " (List.map pels_str bs))
  | ECap (x, ps) -> Printf.sprintf "_cap %s[ %s ]" x (pels_str ps)
  | ETill ps -> Printf.sprintf "_till[ %s ]" (pels_str ps)
and pels_str ps = String.concat " " (List.map pel_str ps)

(* The RHS of a dict entry (after "KEY : "). A macro uses the identity form (§8); every other
   value prints "<type> = <repr>", except Nil which has no payload. A list prints its elements in
   their bare form ([elem_str]) so a whole list stays readable and deterministic. *)
let rec value_str = function
  | Nil -> "nil"
  | Val (Chr _ as n) -> Printf.sprintf "char = %s" (num_str n)
  | Val n -> Printf.sprintf "value = %s" (num_str n)
  | Place p -> Printf.sprintf "place = %s" (place_str p)
  | NT s -> Printf.sprintf "nt = %s" (slot_str s)
  | Pat p ->
      Printf.sprintf "pattern = [ %s ]" (pels_str p.els)
  | Macro m -> Printf.sprintf "macro#%d cap=v%d" m.id m.cap.v
  | RuleV (Syntax r) ->
      Printf.sprintf "rule@v%d %s \"%s\"" r.rv (match r.role with Nud -> "nud" | Led -> "led") r.head
  | RuleV (Lexical l) ->
      Printf.sprintf "lexrule@v%d %s [ %s ]" l.lv (match l.lkind with Chunk -> "token" | Split -> "split" | Skip -> "skip") (lex_str l.lpat)
  | VSeq (TChar, s) -> Printf.sprintf "string = %s" (string_of_seq s)
  | VSeq (((TNil | TPlace | TMacro | TPattern | TNT | TRule | TSeq _) as et), s) ->
      Printf.sprintf "%s = [ %s ]" (ttag_str (TSeq et))
        (String.concat " " (List.map elem_str (seq_list s)))

(* An element inside a list dump: bare (a number is just the number), so `[ 1 2 3 ]` not
   `[ value = 1 … ]`. Non-leaf element types fall back to the full [value_str] form. *)
and elem_str = function
  | Val n -> num_str n
  | Nil -> "nil"
  | Place p -> place_str p
  | VSeq (TChar, s) -> string_of_seq s
  | VSeq (_, s) -> Printf.sprintf "[ %s ]" (String.concat " " (List.map elem_str (seq_list s)))
  | (NT _ | Pat _ | Macro _ | RuleV _) as v -> value_str v

(* A trace line is the bare payload — a printed number is just the number, not "value = n". *)
let trace_line = function
  | Val n -> num_str n
  | Nil -> "nil"
  | Place p -> place_str p
  | VSeq (TChar, s) -> string_of_seq s   (* _print on a string emits text, not codepoints *)
  | v -> value_str v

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
  | Store | Delete | While | If | Sign | Exec | Print | Input | Read | Write
  | Len | Nth | Setnth | Append | Typeof | Get | Cast _ | Rule | Ruleright | Activate | Deactivate | Chars | Notchars | Notword | Cap | Till | Lexrule | Lexsplit | Lexskip | Parse | Bindin | Collect
  | Pattern | Opt | Rep | Alt | Mkslot | Scope | Local | Catch | Throw -> "arithmetic"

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
  | Store | Delete | While | If | Sign | Exec | Print | Input | Read | Write
  | Len | Nth | Setnth | Append | Typeof | Get | Cast _ | Rule | Ruleright | Activate | Deactivate | Chars | Notchars | Notword | Cap | Till | Lexrule | Lexsplit | Lexskip | Parse | Bindin | Collect
  | Pattern | Opt | Rep | Alt | Mkslot | Scope | Local | Catch | Throw ->
      raise (RunError "not an arithmetic opcode")

(* --- truth and sign (ADR 0155) ---------------------------------------------- *)

let num_is_nonzero = function Int 0 | Chr 0 -> false | Int _ | Chr _ -> true | Flt f -> f <> 0.0
(* NaN has no sign: [compare] would call it negative, so it is an error instead *)
let num_sign = function
  | Int i | Chr i -> compare i 0
  | Flt f when Float.is_nan f -> raise (RunError "_sign: NaN has no sign")
  | Flt f -> compare f 0.0

(* --- namespaces (ADR 0101) -------------------------------------------------- *)

(* How a macro is activated: as a rule body with its activation's [Act] namespace, or by
   `_exec`/the loops, which take the site's env or the caller's. *)
type run_mode = Rule_body of ns | Exec_run

(* Declare a key in the innermost scope (the dict with none open); yields the value. *)
let declare_local (k : string) (v : value) : value =
  (match Frame.innermost_scope () with
   | Some n -> Frame.ns_set n k v
   | None -> Build.set_mem k v);
  v

(* Forget a macro's call site: a stored macro is a named helper, a rule body runs in its activation. *)
let unsite (m : macro) : macro = match m.site with None -> m | Some _ -> { m with site = None }

let unsite_v = function Macro m -> Macro (unsite m) | v -> v

(* A macro bound through any sorted slot runs where it was written: it takes the binding step's
   caller env as its site unless it already has one (ADR 0101 point 4, 0104, 0164). A raw slot
   binds the value as it is. *)
let stamp_site sort v =
  match sort, v with
  | Sort _, Macro ({ site = None; _ } as m) -> Macro { m with site = Some (Frame.env ()) }
  | (Sort _ | Raw), _ -> v

(* The place `_get` names: the place a value holds, or the empty-path place a string spells
   (ADR 0113), so a pattern or a store target can be built from words without source text. *)
let get_place = function
  | Place p -> p
  | VSeq (TChar, s) -> { key = string_of_seq s; path = [] }
  | Nil | Val _ | NT _ | Pat _ | Macro _ | RuleV _ | VSeq _ ->
      raise (RunError "_get: expected a key or a string")

(* --- non-local exit (ADR 0154, 0166) ---------------------------------------- *)

(* Whether two tags name the same target: numbers, chars, strings, lists, `NIL` and keys by value, a
   macro by its body id, a rule by identity, a pattern and an NT physically; values of different
   sorts never. *)
let rec tag_equal (a : value) (b : value) : bool =
  match a, b with
  | Nil, Nil -> true
  | Val (Int x), Val (Int y) | Val (Chr x), Val (Chr y) -> x = y
  | Val (Flt x), Val (Flt y) -> Float.equal x y
  | Place p, Place q -> String.equal p.key q.key && p.path = q.path
  | Macro m, Macro n -> m.id = n.id
  | RuleV (Syntax r), RuleV (Syntax s) -> r.rv = s.rv
  | RuleV (Lexical l), RuleV (Lexical k) -> l.lv = k.lv
  | Pat p, Pat q -> p == q
  | NT s, NT t -> s == t
  (* a string is never a list, whatever its elements *)
  | VSeq (et, s), VSeq (ft, t) ->
      (et = TChar) = (ft = TChar) && s.len = t.len
      && List.for_all2 tag_equal (seq_list s) (seq_list t)
  | (Nil | Val _ | Place _ | Macro _ | RuleV _ | Pat _ | NT _ | VSeq _), _ -> false

(* The tags of the `_catch`es now running, innermost first; reset with the run. *)
let catching : value list ref = ref []

(* A kernel error as the value a `_catch ERROR` receives: the list [KIND, MESSAGE, WHERE] of three
   strings. *)
let error_value ~(kind : string) ~(msg : string) ~(where : string) : value =
  seq_of_list TNil (List.map seq_of_string [ kind; msg; where ])

(* The location tail of a kernel error: " (line N in SRC)" from [at] or else the innermost frame 0's
   current unit, then, for a RunError, the frame chain. A unit's line is the user's line even when
   the error comes from a rule body; only a token position names a finer one. *)
let where_ (at : (int * string) option) ~(kind : string) : string =
  let pos =
    match at with
    | Some _ -> at
    | None -> (
        match Frame.innermost_top () with
        | Some f when f.uline > 0 -> Some (f.uline, f.fsrc)
        | Some _ | None -> None)
  in
  (match pos with Some p -> line_suffix p | None -> "")
  ^ (if String.equal kind "RunError" then Frame.context () else "")

(* A kernel error as the throw it becomes (ADR 0166), built where it is caught while the stack is
   still intact: the frames name the unit and the chain. Anything else passes unchanged. *)
let thrown_of_kernel_error (e : exn) : exn =
  let thrown kind msg at =
    let tag = match lookup "ERROR" with Some t -> t | None -> seq_of_string "ERROR" in
    Thrown (tag, error_value ~kind ~msg ~where:(where_ at ~kind))
  in
  match e with
  | RunError m -> thrown "RunError" m None
  | ParseError (m, at) -> thrown "ParseError" m at
  | BuildError m -> thrown "BuildError" m None
  | LexError m -> thrown "LexError" m None
  | e -> e

(* The fallback printer (ADR 0166): a throw that reaches the top leaves as the OCaml exception the
   CLI prints. A [KIND, MESSAGE, WHERE] triple of strings is the class it names with `MESSAGE WHERE`;
   any other value is a RunError showing the value as `_print` renders it. *)
let uncaught_error (v : value) : exn =
  let text = function VSeq (TChar, s) -> Some (string_of_seq s) | _ -> None in
  let triple =
    match v with
    | VSeq (_, s) when s.len = 3 -> (
        match List.map text (seq_list s) with [ Some k; Some m; Some w ] -> Some (k, m ^ w) | _ -> None)
    | _ -> None
  in
  match triple with
  | Some ("LexError", m) -> LexError m
  | Some ("ParseError", m) -> ParseError (m, None)
  | Some ("BuildError", m) -> BuildError m
  | Some ("RunError", m) -> RunError m
  | Some _ | None -> RunError ("uncaught throw to ERROR: " ^ trace_line v)

(* --- the evaluation cluster ------------------------------------------------ *)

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
            | `Val (s, v) -> Some (s.dst, stamp_site s.sort (coerce_slot s v))
            (* an absent slot never overwrites a present one of the same dst *)
            | `Nil s -> if List.mem s.dst present then None else Some (s.dst, Nil)
            | `Collect (s, vs) ->
                let typ, acc =
                  match Hashtbl.find_opt collect_tbl s.dst with
                  | Some (typ, acc) -> (typ, acc)
                  | None ->
                      collect_order := s.dst :: !collect_order;
                      (* raw elements make an untyped list *)
                      ((match s.sort with Raw -> TNil | Sort t -> t), [])
                in
                let sort = match s.sort with Raw -> Raw | Sort _ -> Sort typ in
                Hashtbl.replace collect_tbl s.dst
                  (typ, acc @ List.map (fun v -> stamp_site sort (coerce_slot { s with sort } v)) vs);
                None)
          resolved
      in
      let act = Frame.ns_make Act in
      List.iter (fun (dst, v) -> Frame.ns_set act dst v) scalars;
      List.iter
        (fun dst ->
          let typ, vs = Hashtbl.find collect_tbl dst in
          Frame.ns_set act dst (seq_of_list typ vs))
        (List.rev !collect_order);
      (match r.macro with
       | Macro m -> activate ~mode:(Rule_body act) m
       | _ -> raise (RunError "attempt to activate a non-macro rule value"))

and value_of n = coerce TNil (eval_node n)

(* An effect op's target (konzept §1.4): whatever the operand evaluates to, taken as a place
   unread, as a `_bindplace` slot binds it (§4.4). *)
and target_of n =
  match coerce TPlace (eval_node n) with
  | Place p -> p
  | Nil | Val _ | NT _ | Pat _ | Macro _ | RuleV _ | VSeq _ -> assert false (* coerce TPlace checked *)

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
      | (Nil | Val _ | NT _ | Pat _ | Macro _ | RuleV _ | VSeq _) as av ->
          let _, s = as_seq av in
          let i = as_index (value_of b) in
          in_range s i;
          IntMap.find i s.elems)
  | Setnth, [ a; b; c ] ->
      let p = target_of a in
      let et, s = as_seq (read_place p) in
      let i = as_index (value_of b) in
      in_range s i;
      let old = IntMap.find i s.elems in
      store_place p (VSeq (et, { s with elems = IntMap.add i (coerce et (value_of c)) s.elems }));
      old
  | Append, [ a; b ] ->
      let et, s = as_seq (value_of a) in
      VSeq (et, { len = s.len + 1; elems = IntMap.add s.len (coerce et (value_of b)) s.elems })
  | (Len | Nth | Setnth | Append), _ -> raise (RunError "wrong operand count for a sequence op")
  | (Store | Delete | Add | Sub | Mul | Div | Mod | And | Or | Xor | Shl | Shr
    | While | If | Sign | Exec | Print | Input | Read | Write | Typeof | Get | Cast _
    | Rule | Ruleright | Activate | Deactivate | Chars | Notchars | Notword | Cap | Till | Lexrule | Lexsplit | Lexskip | Parse | Bindin | Collect | Pattern | Opt | Rep | Alt
    | Mkslot | Scope | Local | Catch | Throw), _ ->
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

(* Take a rule out of the live grammar and every frame on the stack; false when it is not
   installed. `_deactivate` and a scope's close share it (ADR 0163). *)
and withdraw (rv : rulev) : bool =
  match rv with
  | Syntax r -> (
      match Grammar.remove !Grammar.current r with
      | Some g ->
          Grammar.current := g;
          Frame.propagate (GRemove r) ~v:g.v;
          true
      | None -> false)
  | Lexical t -> (
      match Grammar.remove_lex !Grammar.current t with
      | Some g -> Grammar.current := g; true
      | None -> false)

(* Close a scope: withdraw the rules activated in it that are still installed, youngest first. *)
and close_scope (n : ns) =
  let rules = n.rules in
  n.rules <- [];
  List.iter (fun rv -> ignore (withdraw rv)) rules

(* Activation (§5.3): push, run the body, pop, return the result register.
   A [Thrown] pops the frame on its way out (ADR 0166), so a `_catch` finds the stack as it left it.
   A kernel error is converted to a [Thrown] by [run] before it leaves, so it takes the same road.
   An exception that is none of the five (an interpreter bug) leaves the frames; [Frame.reset] clears
   them next run. *)
and activate ?(mode = Exec_run) macro =
  let base =
    match mode with
    | Rule_body act -> act :: Frame.env ()
    | Exec_run -> (match macro.site with Some e -> e | None -> Frame.env ())
  in
  let env = if macro.scoped then Frame.ns_make Scope :: base else base in
  let body =
    { btoks = macro.toks; pos = 0; (* shared: a body array is never written, only replaced *)
      gram = Own { g = macro.cap; added = []; removed = [] }; owner = Some macro }
  in
  (* Where the body was written: its first token's line. An empty body has none and reports 0,
     which the formatter then omits. *)
  let dline = if Array.length macro.toks > 0 then macro.toks.(0).line else 0 in
  let f = { fid = macro.id; body; dline; fsrc = ""; uline = 0; env; result = Nil } in
  Frame.push f;
  (* the scope ends with the frame, also when an error unwinds through it (ADR 0163) *)
  if macro.scoped then (
    let n = List.hd env in
    match run f with
    | () -> close_scope n
    | exception (Thrown _ as e) -> close_scope n; Frame.pop (); raise e
    | exception e -> close_scope n; raise e)
  else (try run f with Thrown _ as e -> Frame.pop (); raise e);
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
   | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | RuleV _ | VSeq _ -> ());
  Frame.pop ();
  f.result

(* A body is a plain sequence (ADR 0024–0027): run it straight through. The last unit that HAS a
   value wins (ADR 0073/0087), so a value-less unit such as a trailing comment cannot answer
   "what does this macro yield?". The innermost running frame is where a kernel error becomes a
   throw to `ERROR` (ADR 0166), with the stack still intact. *)
and run f =
  let rec go idx =
    match next_unit f idx with
    | None -> ()
    | Some u ->
        let v = eval_unit u in
        if not (is_nil v) then f.result <- v;
        go (idx + 1)
  in
  try go 0
  with (RunError _ | ParseError _ | BuildError _ | LexError _) as e -> raise (thrown_of_kernel_error e)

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

(* `_while K M`: re-test the key before every iteration and run one full macro activation per
   iteration — the same path as `_exec`, so the depth limit and the result-register semantics are
   unchanged. `break` is writing K from inside the body (ADR 0024). Yields Nil. *)
and do_while args =
  let test k =
    match value_of k with
    | Val n -> num_is_nonzero n
    | _ -> raise (RunError "a loop condition must be a numeric key")
  in
  match args with
  | [ k; m ] ->
      while test k do ignore (exec [ m ]) done;
      Nil
  | _ -> raise (RunError "a loop takes a condition key and a macro")

(* `_if V T E` (ADR 0155): activate T when the number V is non-zero, else E, through [exec] like a
   loop body; yields the branch's result, Nil for a `NIL` branch. *)
and do_if args =
  match args with
  | [ v; t; e ] -> (
      match value_of v with
      | Val n -> exec [ (if num_is_nonzero n then t else e) ]
      | _ -> raise (RunError "_if: the condition must be a number"))
  | _ -> raise (RunError "_if takes a condition and two branches")

(* `_catch T M`: run M with T on the catch stack; yields M's result or the payload of the
   `_throw T` that unwinds to it. *)
and do_catch args : value =
  match args with
  | [ t; m ] -> (
      let tag = value_of t in
      let outer = !catching in
      catching := tag :: outer;
      match exec [ m ] with
      | v -> catching := outer; v
      | exception Thrown (tag', v) when tag_equal tag' tag -> catching := outer; v
      | exception e -> catching := outer; raise e)
  | _ -> raise (RunError "_catch takes a tag and a macro")

(* `_throw T V`: unwind to the innermost `_catch` whose tag equals T; a RunError at the throw site
   when none is, except for `ERROR`, which the fallback printer always catches. *)
and do_throw args : value =
  match args with
  | [ t; v ] ->
      let tag = value_of t in
      let payload = value_of v in
      (* `ERROR` is read now, as a conversion reads it: the fallback printer always catches it *)
      let error_tag = match lookup "ERROR" with Some e -> tag_equal e tag | None -> false in
      if error_tag || List.exists (tag_equal tag) !catching then raise (Thrown (tag, payload))
      else raise (RunError "_throw: no matching _catch is running")
  | _ -> raise (RunError "_throw takes a tag and a value")

and do_sign args =
  match args with
  | [ x ] -> (
      match value_of x with
      | Val n -> Val (Int (num_sign n))
      | _ -> raise (RunError "_sign: expected a number"))
  | _ -> raise (RunError "_sign takes one operand")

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

(* One pattern element's VALUE decides its [pel] (ADR 0077): a string is a terminal, an [NT] a
   slot, a key the plain slot it names, a pattern splices its elements in, and any other sequence
   splices each of its elements. Anything else is a value mismatch (RunError), not a pattern
   shape defect (BuildError). *)
and pel_of_value = function
  | VSeq (TChar, s) -> [ EStr (string_of_seq s) ]
  | VSeq (_, s) -> List.concat_map (fun (_, v) -> pel_of_value v) (IntMap.bindings s.elems)
  | NT slot -> [ ESlot slot ]
  | Place p -> [ ESlot (Build.mk_slot (Sort TNil, Plain) (bare_key p)) ]
  | Pat { els } -> els
  | Nil | Val _ | Macro _ | RuleV _ ->
      raise (RunError "a pattern element must be a string, a bind, a key, a pattern or a list of them")

(* Element nodes to one flat [pel list], STRICTLY left to right — an element may activate a rule
   macro with side effects, and [List.map]'s order is unspecified (docs/dev.md, OCaml gotchas). An
   element is a value position, so a key naming a stored [Pat] splices it in. *)
and pels_of_nodes nodes =
  List.rev
    (List.fold_left (fun acc n -> List.rev_append (pel_of_value (value_of n)) acc) [] nodes)

(* Build a [Pat] from a pattern block's element nodes (ADR 0077, 0136): translate the operands to
   [pel]s, flatten `_alt`, and run the layer-neutral checks only; the layer's own checks run when
   the pattern is installed. *)
and eval_pattern op args =
  let pat els = Pat { els } in
  match op with
  | Pattern -> pat (pels_of_nodes args)
  | Opt -> pat [ EOpt (pels_of_nodes args) ]
  | Rep -> pat [ ERep (pels_of_nodes args) ]
  | Alt ->
      let branches =
        List.rev
          (List.fold_left
             (fun acc n ->
               match pel_of_value (value_of n) with
               | [ EAlt bs ] -> List.rev_append bs acc
               | b -> b :: acc)
             [] args)
      in
      if List.length branches < 2 then raise (BuildError "_alt takes at least two branches");
      pat [ EAlt branches ]
  | Chars | Notchars -> (
      match args with
      | [ s ] ->
          let text = as_text (value_of s) in
          let cs =
            match seq_of_string text with
            | VSeq (_, sq) ->
                List.sort_uniq compare
                  (List.filter_map (function Val (Chr c) -> Some c | _ -> None) (seq_list sq))
            | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | RuleV _ -> []
          in
          if cs = [] then raise (BuildError "_chars/_notchars take at least one character");
          pat [ EChars { cs; neg = (op = Notchars) } ]
      | _ -> raise (RunError "_chars/_notchars take one string"))
  | Notword -> (
      match args with
      | [ w ] ->
          let words =
            match value_of w with
            | VSeq (TChar, s) -> [ string_of_seq s ]
            | VSeq (_, s) -> List.map (fun (_, v) -> as_text v) (IntMap.bindings s.elems)
            | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | RuleV _ ->
                raise (RunError "_notword takes a string or a list of strings")
          in
          if words = [] then raise (BuildError "_notword takes at least one word");
          pat [ ENotword (List.sort_uniq String.compare words) ]
      | _ -> raise (RunError "_notword takes one string or list of strings"))
  | Till -> (
      match args with
      | [ p ] -> pat [ ETill (pel_of_value (value_of p)) ]
      | _ -> raise (BuildError "_till expects one element"))
  | Cap -> (
      match args with
      (* `_cap X P`: X names the capture as `_store` names its target *)
      | [ t; p ] -> pat [ ECap (bare_key (target_of t), pel_of_value (value_of p)) ]
      | _ -> raise (BuildError "_cap expects a key and one element"))
  | Store | Delete | Add | Sub | Mul | Div | Mod | And | Or | Xor | Shl | Shr | While | If | Sign
  | Exec | Print | Input | Read | Write | Len | Nth | Setnth | Append | Typeof | Get
  | Cast _ | Rule | Ruleright | Activate | Deactivate | Lexrule | Lexsplit | Lexskip | Parse | Bindin | Collect | Mkslot | Scope | Local
  | Catch | Throw ->
      raise (RunError "not a pattern opcode")

(* `_lexrule`/`_lexsplit <pattern> <macro or NIL>` (ADR 0132/0133): install on the live grammar and
   yield the rule. No propagation: a lexical rule steers no parse of a running body. *)
and eval_lexrule ~kind args =
  (* a trivia rule takes a pattern only, the others a pattern and a macro or NIL *)
  let operands = match kind, args with
    | Skip, [ p ] -> Some (p, None)
    | (Chunk | Split), [ p; m ] -> Some (p, Some m)
    | (Chunk | Split | Skip), _ -> None
  in
  match operands with
  | Some (pat_n, macro_n) ->
      let lpat =
        match value_of pat_n with
        | Pat { els } -> Build.lexels_of els
        | v -> raise (RunError (Printf.sprintf "_lexrule/_lexsplit: expected a pattern, got a %s" (sort_name v)))
      in
      let action =
        match Option.map value_of macro_n with
        | None -> Nil
        | Some Nil -> Nil
        | Some v -> unsite_v (coerce TMacro v)
      in
      RuleV (Lexical { lpat; action; lkind = kind; lv = Grammar.tick () })
  | None -> raise (RunError "_lexrule/_lexsplit take a pattern and a macro, _lexskip a pattern")

(* An action runs through the rule-activation machinery, one binding per capture: the text, or
   Nil for a capture not taken (ADR 0133). *)
and run_lex_action (r : lexrule) caps text =
  let slot dst = { sort = Sort TNil; dst; collect = false; mode = Plain } in
  let bs =
    List.map
      (function
        | n, Some t -> BVal (slot n, NLit (seq_of_string t))
        | n, None -> BNil (slot n))
      caps
  in
  let rule = { prec = 0; right = false; role = Nud; head = text; pattern = [];
               rv = r.lv; macro = r.action } in
  eval_node (NRule (rule, bs))

(* `_rule`/`_ruleright <prec> <pattern> <macro>`: evaluate the three operands, [coerce] pattern
   and macro (a sort mismatch is a RunError), and build via [Build.build_rule]. The rule is a value;
   `_activate` makes it visible. *)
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
      RuleV (Syntax (Build.build_rule ~right ~prec pattern_v macro_v))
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
  (* `_bind* _get X`: the template carries sort, mode and collect, the operand the name *)
  | Mkslot -> (
      match args with
      | [ NLit (NT tpl); k ] -> (
          match eval_node k with
          | Place p -> NT { tpl with dst = bare_key p }
          | Nil | Val _ | NT _ | Pat _ | Macro _ | RuleV _ | VSeq _ ->
              raise (RunError "a slot name must be a key"))
      | _ -> raise (RunError "_bind* _get expects a key"))
  | Scope -> (
      match args with
      | [ a ] -> (
          match value_of a with
          | Macro m -> Macro { m with scoped = true }
          | Nil | Val _ | Place _ | NT _ | Pat _ | RuleV _ | VSeq _ as v ->
              raise (RunError (Printf.sprintf "_scope: expected a macro, got a %s" (sort_name v))))
      | _ -> raise (RunError "_scope takes one macro"))
  | Local -> (
      match args with
      | [ t; v ] ->
          let vv = unsite_v (value_of v) in
          declare_local (bare_key (target_of t)) vv
      | _ -> raise (RunError "_local needs a target and a value"))
  | Catch -> do_catch args
  | Throw -> do_throw args
  | While -> do_while args
  | If -> do_if args
  | Sign -> do_sign args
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
  | Activate -> (
      match args with
      | [ n ] ->
          let operand = value_of n in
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
          operand
      | _ -> raise (RunError "_activate takes one rule or a list of rules"))
  | Deactivate -> (
      match args with
      | [ n ] ->
          let operand = value_of n in
          List.iter
            (fun rv ->
              if not (withdraw rv) then
                raise
                  (RunError
                     (match rv with
                      | Syntax r -> Printf.sprintf "_deactivate: rule@v%d is not in the current grammar" r.rv
                      | Lexical t ->
                          Printf.sprintf "_deactivate: lexical rule@v%d is not in the current grammar" t.lv)))
            (Build.rules_of_value operand);
          operand
      | _ -> raise (RunError "_deactivate takes one rule or a list of rules"))
  | Chars | Notchars | Notword | Cap | Till | Pattern | Opt | Rep | Alt -> eval_pattern op args
  (* yielding the rule value; installing it is `_activate`'s *)
  | Lexrule -> eval_lexrule ~kind:Chunk args
  | Lexsplit -> eval_lexrule ~kind:Split args
  | Lexskip -> eval_lexrule ~kind:Skip args
  (* `_bindin G X`: the slot X, read under the grammar the rules of G form *)
  | Bindin -> (
      match args with
      | [ g; x ] -> (
          let rules = Build.rules_of_value (value_of g) in
          match eval_node x with
          | NT s -> NT { s with mode = Body (Some (Grammar.of_rules rules)) }
          | Nil | Val _ | Place _ | Pat _ | Macro _ | RuleV _ | VSeq _ -> raise (RunError "_bindin expects a slot name"))
      | _ -> raise (RunError "_bindin takes a grammar and a name"))
  | Collect -> (
      match args with
      | [ n ] -> (
          match eval_node n with
          | NT s -> NT (Build.collect_slot s)
          | (Nil | Val _ | Place _ | Pat _ | Macro _ | RuleV _ | VSeq _) as v ->
              raise (RunError (Printf.sprintf "_collect expects a slot, got a %s" (sort_name v))))
      | _ -> raise (RunError "_collect takes one slot"))
  | Parse -> (
      match args with
      | [ r; t ] -> (
          let text () = as_text (value_of t) in
          match value_of r with
          | RuleV (Lexical rule) -> parse_lexical rule (text ())
          | (RuleV (Syntax _) | VSeq _) as g ->
              (* under exactly G: the text is chunked by G's lexical rules and its units are the
                 raw elements of a `_collect _bindin` slot; a ParseError declines with the text *)
              let g = Grammar.of_rules (Build.rules_of_value g) in
              let text = text () in
              (match Parse.parse_text g text with
               | ns -> seq_of_list TNil (List.map eval_node ns)
               | exception ParseError _ -> seq_of_string text)
          | (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _) as v ->
              raise (RunError (Printf.sprintf "_parse: expected a rule, got a %s" (sort_name v))))
      | _ -> raise (RunError "_parse takes a rule and a text"))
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

(* `_parse L S` for a lexical rule: all of S one match yields the action's value, else S *)
and parse_lexical rule text =
  match List.find_opt (fun (e, _) -> e = String.length text) (Lex.matches rule.lpat text 0) with
  | Some (_, caps) -> (
      match rule.action with
      | Nil -> seq_of_string text
      | Macro _ -> (
          match run_lex_action rule caps text with
          | Nil -> seq_of_string text
          | VSeq (TChar, sq) when String.equal (string_of_seq sq) text -> seq_of_string text
          | (Val _ | Place _ | NT _ | Pat _ | Macro _ | RuleV _ | VSeq _) as v -> v)
      | Val _ | Place _ | NT _ | Pat _ | RuleV _ | VSeq _ -> seq_of_string text)
  | None -> seq_of_string text

(* _exec (§6.5): one deref to a Macro; no slot binding. Nil is a no-op (ADR 0015), so a rule
   macro can `_exec` an absent `_opt` slot. A string (ADR 0053) is tokenized and driven live as a
   nested top level, not a macro body, so its unit i can install a rule its unit i+1 needs. *)
and exec_text ?dir src v = drive_in ?dir ~src (tokenize_live ~src (as_text v))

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
      | Val _ | Place _ | Pat _ | NT _ | RuleV _ | VSeq _ ->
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
   parsed. A kernel error that reaches the stream is thrown to `ERROR` from here, as [run] does for
   an activation (ADR 0166). *)
and drive_in ?dir ~src (toks : tok array) : value =
  let outer_dir = !base_dir in
  (match dir with Some _ -> base_dir := dir | None -> ());
  Fun.protect ~finally:(fun () -> base_dir := outer_dir) (fun () -> drive_stream ~src toks)

(* Re-chunk the unread rest of frame 0's stream under the live lexical rules (ADR 0118): the tokens from
   [pos] on are rebuilt from Σ (sep ^ raw), keeping the first one's line and source. *)
and rechunk_rest (f0 : frame) : unit =
  let b = f0.body in
  let n = Array.length b.btoks in
  if b.pos < n then begin
    let rest = Array.sub b.btoks b.pos (n - b.pos) in
    let rest = Parse.rechunk ~bol:(Parse.starts_line b.btoks b.pos) !Grammar.current.lex rest in
    b.btoks <- Array.append (Array.sub b.btoks 0 b.pos) rest
  end

and drive_stream ~src (toks : tok array) : value =
  let f0 = { fid = 0; body = { btoks = toks; pos = 0; gram = Live; owner = None }; dline = 0; fsrc = src; uline = 0; env = []; result = Nil } in
  Frame.push f0;
  let idx = ref 0 in
  (* the lexical rules the unread tokens were chunked under; a change means they are stale *)
  let chunked_under = ref !Grammar.current.lex in
  (try
     let rec go () =
       let toks = f0.body.btoks in
       let n = Array.length toks in
       (* the line this unit starts on, for [where_] — read before the parse, so a ParseError
          inside it is still located. [parse_unit] skips these separators itself as well. *)
       while f0.body.pos < n && (match toks.(f0.body.pos).k with TNL -> true | TWord _ | TNum _ -> false) do
         f0.body.pos <- f0.body.pos + 1
       done;
       if f0.body.pos < n then begin
         f0.uline <- toks.(f0.body.pos).line;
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
   | (RunError _ | ParseError _ | BuildError _ | LexError _) as e ->
       let t = thrown_of_kernel_error e in
       Frame.pop ();
       raise t
   | Thrown _ as e -> Frame.pop (); raise e);
  Frame.pop ();
  f0.result

(* Public entry and the fallback printer (ADR 0166): a throw nothing caught ends the run here and
   leaves as one of the four §10 classes, so callers see only those. *)
let drive_frame0 ?dir ?(src = "") (toks : tok array) : value =
  try drive_in ?dir ~src toks with Thrown (_, v) -> raise (uncaught_error v)

let run_toplevel ?dir ?(src = "") toks = ignore (drive_frame0 ?dir ~src toks)

(* --- run setup ------------------------------------------------------------- *)

(* Interpreter-predefined dict defaults (konzept §2, §9.1): the prelude uses these unbound. *)
let preload_defaults () =
  store "NIL" Nil;
  store "NIL_KEY" (Place { key = "NIL"; path = [] }); (* key-typed default; makes VAR key-typed, derefs to NIL *)
  (* The newline terminal (ADR 0081): as a pattern element it becomes [PTerm "\n"], a head no
     chunk can spell. Overridable like [NIL]. *)
  store "EOL" (seq_of_string "\n");
  (* The line-start anchor of lexical patterns: a one-character string no source text holds. *)
  store "BOL" (seq_of_string Build.bol_string);
  (* The two empty sequences, which hand-written core has no other way to spell. *)
  store "EMPTY_STRING" (VSeq (TChar, empty_seq));
  store "EMPTY_LIST" (VSeq (TNil, empty_seq));
  (* The tag a kernel error is thrown to, and the one the fallback printer always catches
     (ADR 0166). Overridable like [NIL]. *)
  store "ERROR" (seq_of_string "ERROR")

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
  Grammar.reset_clock ();
  Frame.reset ();
  catching := [];
  printed := [];
  parse_log := []
