(* Dict/trace/parse dumps — see docs/architecture.md, "Oracle / corpus runner".
   Three deterministic artifacts: out.dict (end dict, keys sorted), out.trace (_print outputs
   one per line, in order), out.parse (optional per-unit node dump — a parser regression net,
   not a conformance criterion). Reads the one dict (Build.mem) and the print log (Eval.printed).
   Macro identities (body_id) are run-deterministic in allocation order, so all dumps diff. *)

open Types

(* --- shared value formatting ---------------------------------------------- *)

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

let slot_str s = Printf.sprintf "%s@%s" (ttag_str s.typ) s.dst

let rec pelem_str = function
  | PTerm t -> Printf.sprintf "_word %s" t
  | PSlot ({ mode = Body (Some g); _ } as s) ->
      let count m = StrMap.fold (fun _ l n -> n + List.length l) m 0 in
      Printf.sprintf "%s_bindin %d %s" (if s.collect then "_collect " else "")
        (count g.nud_act + count g.led_act + List.length g.lex) (slot_str s)
  | PSlot s ->
      Printf.sprintf "%s%s %s" (if s.collect then "_collect " else "")
        (Build.bind_kw_of (s.typ, s.mode)) (slot_str s)
  | POpt ps -> Printf.sprintf "_opt[ %s ]" (pat_str ps)
  | PRep ps -> Printf.sprintf "_rep[ %s ]" (pat_str ps)
  | PAlt bs -> Printf.sprintf "_alt[ %s ]" (String.concat " | " (List.map pat_str bs))
  | PQuote (o, s, c) -> Printf.sprintf "_quote[ _word %s _bind %s _word %s ]" o (slot_str s) c
  | PNotword ws -> Printf.sprintf "_notword[ %s ]" (String.concat " " ws)
  | PGlued -> "_glued"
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
  | LTill _ -> failwith "not implemented: oracle _till"
  | LBol -> failwith "not implemented: oracle BOL"
  | LEol -> failwith "not implemented: oracle EOL"
and lex_str ls = String.concat " " (List.map lexel_str ls)

(* A stored pattern value: the layer-neutral elements, in the spelling of [pelem_str] and
   [lexel_str] where the two layers share an element. *)
let rec pel_str = function
  | EStr t -> Printf.sprintf "_word %s" t
  | EChars { cs; neg } -> lexel_str (LChars { cs; neg })
  | ENotword ws -> Printf.sprintf "_notword[ %s ]" (String.concat " " ws)
  | EGlued -> "_glued"
  | ESlot s -> pelem_str (PSlot s)
  | EOpt ps -> Printf.sprintf "_opt[ %s ]" (pels_str ps)
  | ERep ps -> Printf.sprintf "_rep[ %s ]" (pels_str ps)
  | EAlt bs -> Printf.sprintf "_alt[ %s ]" (String.concat " | " (List.map pels_str bs))
  | ECap (x, ps) -> Printf.sprintf "_cap %s[ %s ]" x (pels_str ps)
  | ETill _ -> failwith "not implemented: oracle _till"
  | EQuote (o, s, c) -> pelem_str (PQuote (o, s, c))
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
      Printf.sprintf "pattern%s = [ %s ]" (if p.unitlevel then " _unit" else "") (pels_str p.els)
  | Macro m -> Printf.sprintf "macro#%d cap=v%d" m.id m.cap.v
  | RuleV (Syntax r) ->
      Printf.sprintf "rule@v%d %s \"%s\"" r.rv (match r.role with Nud -> "nud" | Led -> "led") r.head
  | RuleV (Lexical l) ->
      Printf.sprintf "lexrule@v%d %s [ %s ]" l.lv (match l.lkind with Chunk -> "token" | Split -> "split" | Skip -> "skip") (lex_str l.lpat)
  | VSeq (TChar, s) -> Printf.sprintf "string = %s" (string_of_seq s)
  | VSeq (((TNil | TPlace | TMacro | TPattern | TNT | TRule | TSeq _) as et), s) ->
      Printf.sprintf "%s = [ %s ]" (ttag_str (TSeq et))
        (String.concat " " (List.map elem_str (Eval.seq_list s)))

(* An element inside a list dump: bare (a number is just the number), so `[ 1 2 3 ]` not
   `[ value = 1 … ]`. Non-leaf element types fall back to the full [value_str] form. *)
and elem_str = function
  | Val n -> num_str n
  | Nil -> "nil"
  | Place p -> place_str p
  | VSeq (TChar, s) -> string_of_seq s
  | VSeq (_, s) -> Printf.sprintf "[ %s ]" (String.concat " " (List.map elem_str (Eval.seq_list s)))
  | (NT _ | Pat _ | Macro _ | RuleV _) as v -> value_str v

(* --- out.dict: sorted end dictionary (§8) --------------------------------- *)

let dump_dict () =
  Hashtbl.fold (fun k v acc -> (k, v) :: acc) Build.mem []
  |> List.sort (fun (a, _) (b, _) -> String.compare a b)
  |> List.map (fun (k, v) -> Printf.sprintf "%s : %s" k (value_str v))
  |> String.concat "\n"

(* --- out.trace: _print log in emission order (§8) ------------------------- *)

(* A trace line is the bare payload — a printed number is just the number, not "value = n". *)
let trace_line = function
  | Val n -> num_str n
  | Nil -> "nil"
  | Place p -> place_str p
  | VSeq (TChar, s) -> string_of_seq s   (* _print on a string emits text, not codepoints *)
  | v -> value_str v

let dump_trace () =
  !Eval.printed |> List.rev |> List.map trace_line |> String.concat "\n"

(* --- out.parse: optional node dump (§8) ----------------------------------- *)

let opcode_str = function
  | Store -> "_store" | Delete -> "_del"
  | Add -> "_add" | Sub -> "_sub" | Mul -> "_mul" | Div -> "_div" | Mod -> "_mod"
  | And -> "_and" | Or -> "_or" | Xor -> "_xor" | Shl -> "_lshift" | Shr -> "_rshift"
  | Whilenz -> "_whilenot0" | Whilelz -> "_whileneg"
  | Exec -> "_exec" | Print -> "_print" | Input -> "_input"
  | Read -> "_read" | Write -> "_write"
  | Len -> "_len" | Nth -> "_nth" | Setnth -> "_setnth" | Append -> "_append"
  | Typeof -> "_typeof"
  | Get -> "_get"
  | Cast ToFloat -> "_float" | Cast ToInt -> "_int" | Cast ToChar -> "_char"
  | Rule -> "_rule" | Ruleright -> "_ruleright" | Unrule -> "_unrule"
  | Chars -> "_chars" | Notchars -> "_notchars" | Notword -> "_notword" | Glued -> "_glued" | Cap -> "_cap"
  | Till -> "_till" | Lexskip -> "_lexskip"
  | Lexrule -> "_lexrule" | Lexsplit -> "_lexsplit" | Parse -> "_parse" | Bindin -> "_bindin"
  | Pattern -> "_pattern" | Opt -> "_opt" | Rep -> "_rep" | Alt -> "_alt" | Quote -> "_quote"
  | Unitmark -> "_unit"
  | Mkslot -> "_bind*"
  | Scope -> "_scope"
  | Local -> "_local"

(* A core op dumps as its head plus its operand nodes (ADR 0071). *)
let rec node_str = function
  | NCore (op, args) ->
      Printf.sprintf "(core %s%s)" (opcode_str op)
        (match args with [] -> "" | _ -> " " ^ String.concat " " (List.map node_str args))
  | NLit (Val n) -> Printf.sprintf "(lit %s)" (num_str n)
  | NLit v -> Printf.sprintf "(lit %s)" (value_str v)
  | NKey k -> Printf.sprintf "(key %s)" k
  | NRule (r, bs) ->
      let cs = List.map binding_str bs in
      Printf.sprintf "(rule %s%s)" r.head
        (if cs = [] then "" else " " ^ String.concat " " cs)
  | NSeq ns -> Printf.sprintf "(seq%s)" (String.concat "" (List.map (fun n -> " " ^ node_str n) ns))
  | NBuild (toks, _, _) ->
      let kind = match toks with { k = TWord w; _ } :: _ -> w | _ -> "?" in
      Printf.sprintf "(build %s)" kind

and binding_str = function
  | BVal (_, n) -> node_str n
  | BNil _ -> "(opt-absent)"
  | BCollect (_, ns) -> Printf.sprintf "(collect %s)" (String.concat " " (List.map node_str ns))

(* One out.parse line: "(unit <idx> gv=<gv> <node>)" at the top level (body id 0), and
   "(body#<id> unit <idx> gv=<gv> <node>)" for a macro body's unit (§8). *)
let parse_line ~body ~idx ~gv node =
  if body = 0 then Printf.sprintf "(unit %d gv=%d %s)" idx gv (node_str node)
  else Printf.sprintf "(body#%d unit %d gv=%d %s)" body idx gv (node_str node)

(* out.parse: every logged parse event, in run order (Eval.parse_log is newest-first). *)
let dump_parse () =
  !Eval.parse_log
  |> List.rev
  |> List.map (fun (body, idx, gv, node) -> parse_line ~body ~idx ~gv node)
  |> String.concat "
"
