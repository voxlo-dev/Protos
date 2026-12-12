(* Unit eval, eval_node, coerce, operand resolution, activation, the driver — see docs/architecture.md, "Evaluator".
   The evaluator. Post-order node evaluation flows results on the interpreter stack (no temps);
   bind coercion realises the lvalue/rvalue split over slot types; the frame result register
   carries the last non-nil unit value. Shares the one dict with build.ml (Build.mem). *)

open Types

let mem = Build.mem

let tag_id = Types.tag_id
let tag_of_id = Types.tag_of_id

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

(* A key's value, innermost-out then the dict, as [lookup] finds it; walked without an option per
   step, since every key read of a run passes here (ADR 0207). *)
let deref1 k =
  let rec in_env = function
    | [] -> (
        match Hashtbl.find mem k with
        | v -> v
        | exception Not_found -> raise (RunError (Printf.sprintf "%s: undefined key" k)))
    | n :: rest -> in_cells rest n.vars
  and in_cells rest = function
    | [] -> in_env rest
    | c :: cs -> if String.equal c.cname k then c.cval else in_cells rest cs
  in
  in_env (Frame.env ())

(* Text tokenized under the lexical rules in force now. *)
let tokenize_live ?src ?line ?bol text =
  Lex.tokenize ?src ?line ?bol ~rules:!Grammar.current.lex text

(* --- bind coercion (§6.2) -------------------------------------------------- *)

(* The element type rides on the value (ADR 0036), so a sequence check is a tag comparison —
   no scan, and an empty sequence still knows what it is a sequence OF. [TSeq TNil] is the one
   exception: it takes any sequence (ADR 0176). *)
let tag_ok ttag v =
  match ttag, v with
  | TMacro, Macro _ | TPattern, Pat _ | TNT, NT _ | TRule, RuleV _
  | TChar, Val (Chr _) | TInt, Val (Int _) | TFloat, Val (Flt _) -> true
  | TSeq TNil, VSeq _ -> true
  | TSeq want, VSeq (got, _) -> want = got
  | (TNil | TPlace | TMacro | TPattern | TNT | TRule | TChar | TInt | TFloat | TSeq _), _ -> false

(* Runtime "what is this" (ADR 0067): a value's id in the one id space of [Types.tag_id]. *)
let type_id = function
  | Nil -> 0
  | Place _ -> 1
  | Macro _ -> 2
  | Native _ -> 9
  | Lam _ -> 10
  | Pat _ -> 3
  | NT _ -> 4
  | RuleV _ -> 8
  | Val (Int _) -> 5
  | Val (Flt _) -> 6
  | Val (Chr _) -> 7
  | VSeq (t, _) -> 16 + tag_id t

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
  | Nil -> "nil" | Place _ -> "place" | Macro _ -> "macro" | Native _ -> "native macro" | Lam _ -> "lambda" | Pat _ -> "pattern"
  | NT _ -> "nt" | RuleV _ -> "rule"
  | Val (Int _) -> "int" | Val (Flt _) -> "float" | Val (Chr _) -> "char"
  | VSeq (TChar, _) -> "string" | VSeq _ -> "list"

(* A native macro is no macro to activate, bind or hand to a loop (ADR 0161): it only is a rule's body. *)
let native_only_msg = "a native macro runs only as a rule body"

(* coerce a bound value to a slot type. Used identically at slot-bind and core operands (§6.2).
   [TChar] additionally converts an int in the Unicode scalar range to a char. *)
let coerce ttag value =
  match ttag with
  | TPlace -> (
      match value with
      | Place _ -> value
      | Nil | Val _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ ->
          raise (RunError (Printf.sprintf "expected a place, got a %s" (sort_name value))))
  | TNil -> (match value with Place p -> read_place p (* rvalue default: read through, permissive *) | v -> v)
  | TMacro | TPattern | TNT | TRule | TChar | TInt | TFloat | TSeq _ ->
      (* deref a key, keep a raw value; then tag-check *)
      let v = match value with Place p -> read_place p | v -> v in
      match ttag, v with
      | TChar, Val (Int i) when Uchar.is_valid i -> Val (Chr i)
      | _ ->
          if tag_ok ttag v then v
          else
            raise
              (RunError
                 (match ttag, v with TMacro, Native _ -> native_only_msg | _ -> "type mismatch on bind"))

(* Whether [coerce_slot] would bind [value] to the slot, without raising. *)
let accepts (sort : slotsort) (value : value) : bool =
  match sort with
  | Raw -> true
  | Sort TPlace -> (match value with Place _ -> true | _ -> false)
  | Sort t -> (
      let deref = match value with Place p -> (try Some (read_place p) with RunError _ -> None) | v -> Some v in
      match t, deref with
      | _, None -> false
      | TNil, Some _ -> true
      | TChar, Some (Val (Int i)) when Uchar.is_valid i -> true
      | _, Some v -> tag_ok t v)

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

(* An operand is resolved by its sort (ADR 0065/0071/0157), through [coerce] or not at all:
   [resolve_operand] sits in the [let rec] chain below, next to [eval_node]. The ops themselves are
   [Native]'s. *)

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
  | TInt -> "int" | TFloat -> "float"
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
  | Native p -> Printf.sprintf "native %s" (if p.name = "" then p.word else p.name)
  | Lam l -> Printf.sprintf "lambda(%s)" (String.concat ", " l.params)
  | RuleV (Syntax r) ->
      Printf.sprintf "rule@v%d %s \"%s\"" r.rv (match r.role with Nud -> "nud" | Led -> "led") r.head
  | RuleV (Lexical l) ->
      Printf.sprintf "lexrule@v%d %s [ %s ]" l.lv (match l.lkind with Chunk -> "token" | Split -> "split" | Skip -> "skip") (lex_str l.lpat)
  | VSeq (TChar, s) -> Printf.sprintf "string = %s" (string_of_seq s)
  | VSeq (((TNil | TPlace | TMacro | TPattern | TNT | TRule | TInt | TFloat | TSeq _) as et), s) ->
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
  | (NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _) as v -> value_str v

(* A trace line is the bare payload — a printed number is just the number, not "value = n". *)
let trace_line = function
  | Val n -> num_str n
  | Nil -> "nil"
  | Place p -> place_str p
  | VSeq (TChar, s) -> string_of_seq s   (* _print on a string emits text, not codepoints *)
  | v -> value_str v

(* --- namespaces (ADR 0101) -------------------------------------------------- *)

(* How a macro is activated: as a rule body with its activation's [Act] namespace, or by
   `_exec`/the loops, which take the site's env or the caller's. *)
type run_mode = Rule_body of ns | Exec_run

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

(* The value a slot binds: its coercion, then the site stamp. Every bind path shares it, the
   interpreted and the compiled one alike. *)
let slot_value (s : slot) v =
  match s.sort with Raw -> v | Sort t -> stamp_site s.sort (coerce t v)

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
  | Native p, Native q -> String.equal p.word q.word && String.equal p.name q.name
  | RuleV (Syntax r), RuleV (Syntax s) -> r.rv = s.rv
  | RuleV (Lexical l), RuleV (Lexical k) -> l.lv = k.lv
  | Pat p, Pat q -> p == q
  | NT s, NT t -> s == t
  | Lam f, Lam g -> f == g
  (* a string is never a list, whatever its elements *)
  | VSeq (et, s), VSeq (ft, t) ->
      (et = TChar) = (ft = TChar) && s.len = t.len
      && List.for_all2 tag_equal (seq_list s) (seq_list t)
  | (Nil | Val _ | Place _ | Macro _ | Native _ | Lam _ | RuleV _ | Pat _ | NT _ | VSeq _), _ -> false

(* The tags of the `_catch`es now running, innermost first; reset with the run. *)
let catching : value list ref = ref []

(* A `_catching` activation's tag: a string, so it never equals a program's integer tags (ADR 0172). *)
let catch_count = ref 0

let fresh_catch_tag () =
  incr catch_count;
  seq_of_string (Printf.sprintf "catch#%d" !catch_count)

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

(* The tag a kernel error is thrown to: `ERROR` as the program holds it (overridable), else the
   pre-filled `__ERROR__`, so a run without the prelude still has one (ADR 0166, 0170). *)
let error_tag () =
  match lookup "ERROR" with
  | Some t -> t
  | None -> (match lookup "__ERROR__" with Some t -> t | None -> seq_of_string "ERROR")

(* A kernel error as the throw it becomes (ADR 0166), built where it is caught while the stack is
   still intact: the frames name the unit and the chain. Anything else passes unchanged. *)
let thrown_of_kernel_error (e : exn) : exn =
  let thrown kind msg at =
    let tag = error_tag () in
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

(* A prim's operand sort applied to a value already evaluated (ADR 0157): [OValue] is [coerce TNil]
   (one deref), [OPlace] is [coerce TPlace] (a value that is no place is the prim's RunError),
   [ORaw] leaves it. A node's operands and a native-bodied rule's slot values both pass through it. *)
let coerce_operand o v =
  match o with
  | OValue -> coerce TNil v
  | OPlace -> coerce TPlace v
  | ORaw -> v

(* --- the evaluation cluster ------------------------------------------------ *)

(* The collect table of a bind that collects nothing: never written, so one serves every such bind
   and none allocates a table (ADR 0206). *)
let no_collect : (string, ttag * value list) Hashtbl.t = Hashtbl.create 1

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
  (* A native body over plain slots, one operand each: the slot values are the evaluated
     operands, each met by its slot's sort, so the generic path's tables and lists are skipped.
     Same order (all operands first, §4.2), same coercion. *)
  | NRule ({ macro = Native ({ operands = Some ops; _ } as p); _ }, bs) when plain_slots bs ->
      let vs = List.map (function BVal (_, n) -> eval_node n | BNil _ | BCollect _ -> Nil) bs in
      p.run
        (coerce_operands ops
           (List.map2
              (fun b v -> match b with BVal (s, _) -> slot_value s v | BNil _ | BCollect _ -> v)
              bs vs))
  | NRule (r, bs) -> bind_rule r bs (List.map eval_binding bs)
  | NDispatch [] -> raise (RunError "internal: empty dispatch")
  | NDispatch ((_, first) :: _ as cands) ->
      (* the operands are shared by every candidate: evaluate them once, then the first whose
         sorts accept the values binds them *)
      let evaluated = List.map eval_binding first in
      let rebound bs =
        List.map2
          (fun b e ->
            let s = match b with BVal (s, _) | BNil s | BCollect (s, _) -> s in
            match e with
            | `Val (_, v) -> `Val (s, v)
            | `Nil _ -> `Nil s
            | `Collect (_, vs) -> `Collect (s, vs))
          bs evaluated
      in
      let accepting (_, bs) =
        List.for_all
          (function
            | `Val ((s : slot), v) -> accepts s.sort v
            | `Nil _ -> true
            | `Collect ((s : slot), vs) -> List.for_all (accepts s.sort) vs)
          (rebound bs)
      in
      (match List.find_opt accepting cands with
       | Some (r, bs) -> bind_rule r bs (rebound bs)
       | None -> raise (RunError (no_rule_msg cands evaluated)))

(* A binding's operand evaluated, still uncoerced. *)
and eval_binding = function
  | BVal (s, n) -> `Val (s, eval_node n)
  | BNil s -> `Nil s
  | BCollect (s, ns) -> `Collect (s, List.map eval_node ns)

(* The RunError of a dispatch no candidate accepts: the operator, the sorts of the values, the
   sorts each candidate wants. A key is named by the sort of what it holds. *)
and no_rule_msg cands evaluated =
  let value_sort v =
    match v with
    | Place p -> (
        match lookup p.key with
        | None -> "undefined key " ^ p.key
        | Some _ -> (try sort_name (read_place p) with RunError _ -> sort_name v))
    | v -> sort_name v
  in
  let value_sorts =
    List.filter_map
      (function `Val (_, v) -> Some (value_sort v) | `Collect _ -> Some "list" | `Nil _ -> None)
      evaluated
  in
  let slot_sorts bs =
    List.filter_map
      (function
        | BVal (s, _) | BCollect (s, _) -> Some (match s.sort with Sort t -> ttag_str t | Raw -> "nil")
        | BNil _ -> None)
      bs
  in
  let tuple l = "(" ^ String.concat ", " l ^ ")" in
  Printf.sprintf "no rule \"%s\" for %s: %s" (Parse.operator_name (fst (List.hd cands)))
    (tuple value_sorts)
    (String.concat ", " (List.map (fun (_, bs) -> tuple (slot_sorts bs)) cands))

(* Bind the evaluated operands of rule [r] and run its body. *)
and bind_rule r bs resolved =
  match r.macro with
  | Native ({ operands = Some ops; _ } as p) when plain_slots bs ->
      (* the plain-slot fast path of [eval_node], for the candidate a dispatch picked *)
      p.run
        (coerce_operands ops
           (List.map
              (function `Val (s, v) -> slot_value s v | `Nil _ | `Collect _ -> Nil)
              resolved))
  | Macro _ | Native _ | Lam _ | Nil | Val _ | Place _ | NT _ | Pat _ | RuleV _ | VSeq _ -> bind_generic r bs resolved

and bind_generic r bs resolved =
  (* §4.2 aliasing invariant: read ALL slot operands before binding ANY slot. Phase 1
     evaluated every binding; phase 2 coerces them — a bare key derefs here, so it sees the
     dict as it was before this step; phase 3 writes the results. `Collect` results sharing a
     `dst` concatenate in pattern order and are stored once, after the scalars
     ([Build.check_dst_sorts] keeps the two apart). The first such slot decides the element sort. *)
  let collect_order = ref [] in
  let collect_tbl =
    if List.exists (function `Collect _ -> true | `Val _ | `Nil _ -> false) resolved then Hashtbl.create 4
    else no_collect
  in
  let present = List.filter_map (function `Val (s, _) -> Some s.dst | `Nil _ | `Collect _ -> None) resolved in
  let scalars =
    List.filter_map
      (function
        | `Val (s, v) -> Some (s.dst, slot_value s v)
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
              (typ, acc @ List.map (slot_value { s with sort }) vs);
            None)
      resolved
  in
  (match r.macro with
   | Macro m ->
       let act = Frame.ns_make Act in
       List.iter (fun (dst, v) -> Frame.ns_set act dst v) scalars;
       List.iter
         (fun dst ->
           let typ, vs = Hashtbl.find collect_tbl dst in
           Frame.ns_set act dst (seq_of_list typ vs))
         (List.rev !collect_order);
       run_rule_body act m
   | Native p -> run_native p bs scalars collect_tbl
   | Nil | Val _ | Place _ | NT _ | Pat _ | Lam _ | RuleV _ | VSeq _ ->
       raise (RunError "attempt to activate a non-macro rule value"))

(* Whether every binding is a non-collect value slot with a dst of its own, of any sort — the shape
   whose native body takes the evaluated operands one to one. *)
and plain_slots bs =
  match bs with
  | [] -> true
  | BVal ({ dst; _ }, _) :: rest -> (not (dst_in dst rest)) && plain_slots rest
  | (BNil _ | BCollect _) :: _ -> false

(* Whether a binding of [bs] writes [d]; a plain recursion, since this runs on every native
   reduction and a closure per call shows in the allocation profile (ADR 0206). *)
and dst_in d = function
  | [] -> false
  | (BVal (s, _) | BNil s | BCollect (s, _)) :: rest -> String.equal s.dst d || dst_in d rest

(* A native body (ADR 0161): no namespace, no frame. The slot values, one per distinct dst in order
   of first appearance, meet the prim's operand sorts and the prim runs. Kept out of [eval_node]
   so the hot rule path keeps its frame small. *)
and run_native p bs scalars collect_tbl =
  let vals = native_values bs scalars collect_tbl in
  match p.operands with
  | Some ops -> p.run (coerce_operands ops vals)
  | None -> raise (RunError "attempt to activate a variadic native as a rule body")

(* The values a native body takes: one per distinct dst of the bindings, in order of first
   appearance; the last scalar of a dst wins, as in a namespace. *)
and native_values bs scalars collect_tbl =
  let dst_of = function BVal (s, _) | BNil s | BCollect (s, _) -> s.dst in
  let rec go seen acc = function
    | [] -> List.rev acc
    | b :: rest ->
        let d = dst_of b in
        if List.mem d seen then go seen acc rest
        else
          let v =
            match Hashtbl.find_opt collect_tbl d with
            | Some (typ, vs) -> seq_of_list typ vs
            | None -> List.fold_left (fun r (k, v) -> if String.equal k d then v else r) Nil scalars
          in
          go (d :: seen) (v :: acc) rest
  in
  go [] [] bs

and coerce_operands ops vals =
  match ops, vals with
  | [], [] -> []
  | o :: ops, v :: vals -> let v = coerce_operand o v in v :: coerce_operands ops vals
  | [], _ :: _ | _ :: _, [] -> raise (RunError "native macro: wrong operand count")

and value_of n = coerce TNil (eval_node n)

(* Take a rule out of the live grammar and the running frame, pending for the frames below
   (ADR 0204); false when it is not installed. `_deactivate` and a scope's close share it (ADR 0163). *)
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

(* A rule-body or lambda reduction (ADR 0206): an unscoped body of one unit runs in the running
   frame, any other body activates. Without a frame on the stack (a bare [eval_node]) it activates. *)
and run_rule_body act (m : macro) =
  match m.scope, !Frame.stack with
  | Unscoped, f :: _ -> (
      let shape = match !(m.shape) with Unknown -> shape_of m | (Single _ | Multi) as s -> s in
      match shape with
      | Single e -> inline_body act m f (code_of e)
      | Multi | Unknown -> activate ~mode:(Rule_body act) m)
  | (Unscoped | Scoped | Catching _), _ -> activate ~mode:(Rule_body act) m

(* Decide whether the body is one unit: parse unit 0 under the capture as [next_unit] would at an
   activation's start (cached, logged), and look for anything but line breaks after it. A ParseError
   leaves the shape open, so the activation raises it as it always has. *)
and shape_of (m : macro) : shape =
  let first =
    match Hashtbl.find_opt m.cache 0 with
    | Some e -> Ok (Some e)
    | None -> (
        match Parse.parse_unit m.cap m.toks 0 with
        | exception ParseError _ -> Error ()
        | None -> Ok None
        | Some (unode, uend) ->
            if !log_parses then parse_log := (m.id, 0, m.cap.v, unode) :: !parse_log;
            let e = { unode; uend; ucode = None } in
            Hashtbl.replace m.cache 0 e;
            Ok (Some e))
  in
  let rec only_breaks i =
    i >= Array.length m.toks || (match m.toks.(i).k with TNL -> only_breaks (i + 1) | TWord _ | TNum _ -> false)
  in
  let shape =
    match first with
    | Error () -> Unknown
    | Ok None -> Multi
    | Ok (Some e) -> if only_breaks e.uend then Single e else Multi
  in
  m.shape := shape;
  shape

(* A single-unit body's code in the running frame [f]: counted against the depth limit like a push,
   its slot namespace in front of the body's site or [f]'s env while the unit runs, so every key
   resolves and every capture sees what a frame of its own would show; [f]'s env is back on every
   exit. A place into the slot namespace is read through while it is in view, as [activate] does. *)
and inline_body act (m : macro) (f : frame) (c : unit -> value) =
  Frame.enter ();
  let outer = f.env in
  f.env <- act :: (match m.site with Some e -> e | None -> outer);
  match
    match c () with
    | Place ({ path = _ :: _; _ } as p) as v -> (
        match Frame.find_ns p.key with Some ns when ns == act -> read_place p | Some _ | None -> v)
    | (Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _) as v -> v
  with
  | v -> f.env <- outer; Frame.leave (); v
  | exception e -> f.env <- outer; Frame.leave (); raise e

(* Activation (§5.3): push, run the body, pop, return the result register.
   A [Thrown] pops the frame on its way out (ADR 0166), so a `_catch` finds the stack as it left it.
   A kernel error is converted to a [Thrown] by [run] before it leaves, so it takes the same road.
   An exception that is none of the five (an interpreter bug) leaves the frames; [Frame.reset] clears
   them next run. *)
and activate ?(mode = Exec_run) macro =
  let base =
    match mode with
    | Rule_body act -> act :: (match macro.site with Some e -> e | None -> Frame.env ())
    | Exec_run -> (match macro.site with Some e -> e | None -> Frame.env ())
  in
  let scope = match macro.scope with Unscoped -> None | Scoped | Catching _ -> Some (Frame.ns_make Scope) in
  let env = match scope with Some n -> n :: base | None -> base in
  let tag =
    match macro.scope, scope with
    | Catching k, Some n ->
        let t = fresh_catch_tag () in
        Frame.ns_set n k t;
        Some t
    | (Unscoped | Scoped | Catching _), _ -> None
  in
  let body =
    { btoks = macro.toks; pos = 0; (* shared: a body array is never written, only replaced *)
      gram = Own { g = macro.cap; added = []; removed = []; todo = [] }; owner = Some macro }
  in
  (* Where the body was written: its first token's line. An empty body has none and reports 0,
     which the formatter then omits. *)
  let dline = if Array.length macro.toks > 0 then macro.toks.(0).line else 0 in
  let f = { fid = macro.id; body; dline; fsrc = ""; uline = 0; env; result = Nil; pending = [] } in
  Frame.push f;
  (* the scope ends with the frame, also when an error unwinds through it (ADR 0163) *)
  let close () = match scope with Some n -> close_scope n | None -> () in
  (match tag with
   | Some t -> (
       (* a catching activation is its tag's `_catch`: a throw to it ends the run with its payload *)
       let outer = !catching in
       catching := t :: outer;
       match run f with
       | () -> catching := outer; close ()
       | exception Thrown (t', v) when tag_equal t' t -> catching := outer; close (); f.result <- v
       | exception (Thrown _ as e) -> catching := outer; close (); Frame.pop (); raise e
       | exception e -> catching := outer; close (); raise e)
   | None -> (
       match run f with
       | () -> close ()
       | exception (Thrown _ as e) -> close (); Frame.pop (); raise e
       | exception e -> close (); raise e));
  (* Lifetime rule: a place with a path into a namespace this activation closes (its rule
     activation or its `_scope`) is read through while that namespace is still in view. *)
  let closing =
    Option.to_list scope @ (match mode with Rule_body act -> [ act ] | Exec_run -> [])
  in
  (match f.result with
   | Place ({ path = _ :: _; _ } as p) -> (
       match Frame.find_ns p.key with
       | Some n when List.memq n closing -> f.result <- read_place p
       | Some _ | None -> ())
   | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | Native _ | Lam _ | RuleV _ | VSeq _ -> ());
  Frame.pop ();
  f.result

(* `_apply F ARGS` (ADR 0196): a lambda binds its parameters in a fresh namespace in front of the
   environment it captured and runs its body as a rule body; a macro runs as by `_exec`, with no
   argument; a native takes ARGS as its operands. *)
and apply_value (f : value) (args : value list) : value =
  let got = List.length args in
  let plural n = if n = 1 then "" else "s" in
  match f with
  | Lam l ->
      let want = List.length l.params in
      if want <> got then
        raise (RunError (Printf.sprintf "_apply: lambda takes %d argument%s, got %d" want (plural want) got));
      let act = Frame.ns_make Act in
      List.iter2 (fun p v -> Frame.ns_set act p v) l.params args;
      run_rule_body act l.lbody
  | Macro m ->
      if got <> 0 then raise (RunError (Printf.sprintf "_apply: a macro takes no argument, got %d" got));
      activate m
  | Native p -> (
      let name = if p.name = "" then p.word else p.name in
      match p.operands with
      | None -> raise (RunError (Printf.sprintf "_apply: %s takes a variable number of operands" name))
      | Some ops ->
          let want = List.length ops in
          if want <> got then
            raise (RunError (Printf.sprintf "_apply: %s takes %d argument%s, got %d" name want (plural want) got));
          p.run (coerce_operands ops args))
  | Nil | Val _ | Place _ | NT _ | Pat _ | RuleV _ | VSeq _ ->
      raise (RunError (Printf.sprintf "_apply: expected a lambda, macro or native, got a %s" (sort_name f)))

(* A body is a plain sequence (ADR 0024–0027): run it straight through. The last unit that HAS a
   value wins (ADR 0073/0087), so a value-less unit such as a trailing comment cannot answer
   "what does this macro yield?". The innermost running frame is where a kernel error becomes a
   throw to `ERROR` (ADR 0166), with the stack still intact. *)
and run f =
  let rec go idx =
    match next_code f idx with
    | None -> ()
    | Some c ->
        let v = c () in
        if not (is_nil v) then f.result <- v;
        go (idx + 1)
  in
  try go 0
  with (RunError _ | ParseError _ | BuildError _ | LexError _) as e -> raise (thrown_of_kernel_error e)

(* The next unit of the frame's cursor, parsed under the cursor's grammar and logged as unit [idx]
   when it is a real parse; [None] at the end (ADR 0108). Under an empty delta a macro's unit is
   served from and stored to its shared cache; under a non-empty one it is parsed fresh and not
   stored (ADR 0112). The changes handed down to the frame apply first (ADR 0204). *)
and next_unit (f : frame) (idx : int) : node option =
  let b = f.body in
  (match b.gram with Own { todo = _ :: _; _ } -> Frame.catch_up f | Own { todo = []; _ } | Live -> ());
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
    | Own { g; added = []; removed = []; todo = _ }, Some owner -> (
        match Hashtbl.find_opt owner.cache b.pos with
        | Some e -> Some (e.unode, e.uend)
        | None ->
            let r = parse g in
            (match r with
             | Some (unode, uend) -> Hashtbl.replace owner.cache b.pos { unode; uend; ucode = None }
             | None -> ());
            r)
    | Own { g; _ }, _ -> parse g
  in
  match step with
  | None -> None
  | Some (node, endp) ->
      b.pos <- endp;
      Some node

(* The next unit of the frame's cursor as code (ADR 0207): a unit served from its macro's cache runs
   the entry's compiled code; any other (frame 0, a non-empty delta) is evaluated as parsed. A miss
   goes through [next_unit], which parses, logs and stores the entry as before. *)
and next_code (f : frame) (idx : int) : (unit -> value) option =
  let b = f.body in
  let interpreted = function None -> None | Some n -> Some (fun () -> eval_unit n) in
  match b.gram, b.owner with
  | Own { added = []; removed = []; todo = []; _ }, Some owner -> (
      match Hashtbl.find_opt owner.cache b.pos with
      | Some e -> b.pos <- e.uend; Some (code_of e)
      | None -> (
          let at = b.pos in
          match next_unit f idx with
          | None -> None
          | Some n as unit -> (
              match Hashtbl.find_opt owner.cache at with
              | Some e when e.unode == n -> Some (code_of e)
              | Some _ | None -> interpreted unit)))
  | (Live | Own _), _ -> interpreted (next_unit f idx)

(* A cache entry's code, compiled at its first run. *)
and code_of (e : centry) =
  match e.ucode with
  | Some c -> c
  | None -> let c = compile_unit e.unode in e.ucode <- Some c; c

(* A unit's code: a bare key derefs, as [eval_unit] does. *)
and compile_unit = function
  | NKey k -> fun () -> deref1 k
  | (NCore _ | NLit _ | NRule _ | NDispatch _ | NSeq _ | NBuild _) as n -> compile n

(* A node's code, [eval_node] with every decision that depends only on the node taken here: a
   key's place made once, operand sorts and arity, whether a rule's slots are plain. A shape not
   worth specialising runs [eval_node], so a case left out costs speed, never meaning. *)
and compile (n : node) : unit -> value =
  match n with
  | NLit v -> fun () -> v
  | NKey k -> let p = Place { key = k; path = [] } in fun () -> p
  | NCore (p, args) -> compile_core n p args
  | NRule ({ macro = Native ({ operands = Some ops; _ } as p); _ }, bs) when plain_slots bs ->
      compile_native n p ops bs
  | NRule ({ macro = Macro m; _ }, bs) when plain_slots bs -> compile_rule n m bs
  | NRule _ | NDispatch _ | NSeq _ | NBuild _ -> fun () -> eval_node n

(* [resolve_operand] decided once; a key in a value position reads the key, no place between. *)
and compile_operand o a =
  match o, a with
  | OValue, NKey k -> fun () -> deref1 k
  | OValue, _ -> let c = compile a in fun () -> coerce TNil (c ())
  | OPlace, _ -> let c = compile a in fun () -> coerce TPlace (c ())
  | ORaw, _ -> compile a

(* [eval_core] for the arities that dominate; operands resolved strictly left to right. *)
and compile_core n p args =
  match p.operands, args with
  | Some [], [] -> fun () -> p.run []
  | Some [ o ], [ a ] -> let c = compile_operand o a in fun () -> p.run [ c () ]
  | Some [ o1; o2 ], [ a1; a2 ] ->
      let c1 = compile_operand o1 a1 and c2 = compile_operand o2 a2 in
      fun () -> let x = c1 () in let y = c2 () in p.run [ x; y ]
  | (Some _ | None), _ -> fun () -> eval_node n

(* [eval_node]'s native fast path in its three phases: every operand evaluated, then each slot's
   value, then each operand's sort, so aliasing and the error raised are the interpreter's. *)
and compile_native n p ops bs =
  match bs, ops with
  | [ BVal (s1, n1) ], [ o1 ] ->
      let c1 = compile n1 in
      fun () -> let v1 = slot_value s1 (c1 ()) in p.run [ coerce_operand o1 v1 ]
  | [ BVal (s1, n1); BVal (s2, n2) ], [ o1; o2 ] ->
      let c1 = compile n1 and c2 = compile n2 in
      fun () ->
        let v1 = c1 () in let v2 = c2 () in
        let v1 = slot_value s1 v1 in let v2 = slot_value s2 v2 in
        let v1 = coerce_operand o1 v1 in let v2 = coerce_operand o2 v2 in
        p.run [ v1; v2 ]
  | [ BVal (s1, n1); BVal (s2, n2); BVal (s3, n3) ], [ o1; o2; o3 ] ->
      let c1 = compile n1 and c2 = compile n2 and c3 = compile n3 in
      fun () ->
        let v1 = c1 () in let v2 = c2 () in let v3 = c3 () in
        let v1 = slot_value s1 v1 in let v2 = slot_value s2 v2 in let v3 = slot_value s3 v3 in
        let v1 = coerce_operand o1 v1 in let v2 = coerce_operand o2 v2 in let v3 = coerce_operand o3 v3 in
        p.run [ v1; v2; v3 ]
  | _, _ -> fun () -> eval_node n

(* [bind_generic] over plain slots of a macro body: every operand evaluated, then each slot's
   value, then the slot namespace built as [Frame.ns_set] would (distinct dsts, youngest first)
   and the body reduced by [run_rule_body]. *)
and compile_rule n m bs =
  let cell (s : slot) v = { cname = s.dst; cval = v } in
  match bs with
  | [ BVal (s1, n1) ] ->
      let c1 = compile n1 in
      fun () ->
        let v1 = slot_value s1 (c1 ()) in
        run_rule_body { kind = Act; vars = [ cell s1 v1 ]; rules = [] } m
  | [ BVal (s1, n1); BVal (s2, n2) ] ->
      let c1 = compile n1 and c2 = compile n2 in
      fun () ->
        let v1 = c1 () in let v2 = c2 () in
        let v1 = slot_value s1 v1 in let v2 = slot_value s2 v2 in
        run_rule_body { kind = Act; vars = [ cell s2 v2; cell s1 v1 ]; rules = [] } m
  | [ BVal (s1, n1); BVal (s2, n2); BVal (s3, n3) ] ->
      let c1 = compile n1 and c2 = compile n2 and c3 = compile n3 in
      fun () ->
        let v1 = c1 () in let v2 = c2 () in let v3 = c3 () in
        let v1 = slot_value s1 v1 in let v2 = slot_value s2 v2 in let v3 = slot_value s3 v3 in
        run_rule_body { kind = Act; vars = [ cell s3 v3; cell s2 v2; cell s1 v1 ]; rules = [] } m
  | _ -> fun () -> eval_node n

(* A unit that is nothing but a key derefs as an rvalue (§6.1); every other node evaluates.
   Spelled out per constructor so a new [node] case is a compile error here. *)
and eval_unit = function
  | NKey k -> deref1 k (* bare-atom unit: rvalue default, the bare-VAL trick (§6.1) *)
  | NCore _ as n -> eval_node n
  | NLit _ as n -> eval_node n
  | NRule _ as n -> eval_node n
  | NDispatch _ as n -> eval_node n
  | NSeq _ as n -> eval_node n
  | NBuild _ as n -> eval_node n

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

(* An operand resolved by its sort (ADR 0157): [OValue] is [value_of] ([coerce TNil], one deref),
   [OPlace] is [coerce TPlace] with no deref, [ORaw] is the value as it is. Each is read at once,
   strictly left to right, so a later operand sees what an earlier one did. A node's operand is
   [coerce_operand] of its evaluation; a native-bodied rule's slot value meets the same coercion. *)
and resolve_operand o n =
  match o with
  | OValue -> value_of n
  | OPlace -> coerce TPlace (eval_node n)
  | ORaw -> eval_node n

(* A core op is an expression (ADR 0071): resolve its operands by the prim's [operands], then run.
   A variadic prim (a pattern block) takes every operand as a value. *)
and eval_core (p : prim) args =
  match p.operands, args with
  | Some [], [] -> p.run []
  | Some [ o ], [ a ] -> p.run [ resolve_operand o a ]
  | Some [ o1; o2 ], [ a1; a2 ] ->
      let x = resolve_operand o1 a1 in
      let y = resolve_operand o2 a2 in
      p.run [ x; y ]
  | Some ops, _ -> p.run (resolve_all p ops args [])
  | None, _ -> p.run (values args [])

(* The general case of [eval_core], one operand at a time in order. *)
and resolve_all p ops args acc =
  match ops, args with
  | [], [] -> List.rev acc
  | o :: ops, a :: args -> let v = resolve_operand o a in resolve_all p ops args (v :: acc)
  | [], _ :: _ | _ :: _, [] -> raise (RunError (Printf.sprintf "%s: wrong operand count" p.word))

and values args acc =
  match args with
  | [] -> List.rev acc
  | a :: rest -> let v = value_of a in values rest (v :: acc)

(* --- top-level driver: frame 0, parse-then-eval per unit (§6.3, §6.6) ------- *)

(* Run a token stream under a fresh frame 0 against the *current* global state, returning its
   result register; the REPL and a nested `_eval` drive it on persisting state.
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
  let f0 = { fid = 0; body = { btoks = toks; pos = 0; gram = Live; owner = None }; dline = 0; fsrc = src; uline = 0; env = []; result = Nil; pending = [] } in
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
  catch_count := 0;
  printed := [];
  parse_log := []
