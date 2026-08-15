(* Dict-/Trace-/Parse-Dump — spec-interpreter1.md §8.
   Three deterministic artifacts: out.dict (end dict, keys sorted), out.trace (_print outputs
   one per line, in order), out.parse (optional per-unit node dump — a parser regression net,
   not a conformance criterion). Reads the one dict (Build.mem) and the print log (Eval.printed).
   Macro identities (body_id) are run-deterministic in allocation order, so all dumps diff. *)

open Types

(* --- shared value formatting ---------------------------------------------- *)

(* A float always shows a decimal marker so it can't be mistaken for an int in a diff. *)
let num_str = function
  | Int i -> string_of_int i
  | Flt f ->
      let s = Printf.sprintf "%g" f in
      if String.contains s '.' || String.contains s 'e'
         || String.contains s 'n' (* nan *) || String.contains s 'i' (* inf *)
      then s
      else s ^ ".0"

let rec ttag_str = function
  | TNil -> "nil" | TValue -> "value" | TKey -> "key" | TMacro -> "macro"
  | TPattern -> "pattern" | TTerm -> "term" | TNT -> "nt" | TChar -> "char"
  | TSeq TChar -> "string"   (* the char case has a name, not a separate type (ADR 0039) *)
  | TSeq t -> Printf.sprintf "seq(%s)" (ttag_str t)

(* A char sequence is text: decode the codepoints to UTF-8. An element outside Unicode shows as
   '?' rather than raising — a dump must never be the thing that fails a run. *)
let char_seq_text (s : seq) =
  let b = Buffer.create (s.len * 2) in
  List.iter
    (function
      | Val (Int c) when Uchar.is_valid c -> Buffer.add_utf_8_uchar b (Uchar.of_int c)
      | _ -> Buffer.add_char b '?')
    (Eval.seq_list s);
  Buffer.contents b

let slot_str s = Printf.sprintf "%s@%s" (ttag_str s.typ) s.dst

let rec pelem_str = function
  | PTerm t -> Printf.sprintf "_t %s" t
  | PSlot s -> Printf.sprintf "_nt %s" (slot_str s)
  | POpt ps -> Printf.sprintf "_opt[ %s ]" (pat_str ps)
  | PRep ps -> Printf.sprintf "_rep[ %s ]" (pat_str ps)
  | PQuote (o, s, c) -> Printf.sprintf "_quote[ _t %s _nt %s _t %s ]" o (slot_str s) c
and pat_str ps = String.concat " " (List.map pelem_str ps)

(* The RHS of a dict entry (after "KEY : "). A macro uses the identity form (§8); every other
   value prints "<type> = <repr>", except Nil which has no payload. A list prints its elements in
   their bare form ([elem_str]) so a whole list stays readable and deterministic. *)
let rec value_str = function
  | Nil -> "nil"
  | Val n -> Printf.sprintf "value = %s" (num_str n)
  | Key k -> Printf.sprintf "key = %s" k
  | Term t -> Printf.sprintf "term = %s" t
  | NT s -> Printf.sprintf "nt = %s" (slot_str s)
  | Pat ps -> Printf.sprintf "pattern = [ %s ]" (pat_str ps)
  | Macro m -> Printf.sprintf "macro#%d cap=v%d" m.id m.cap.v
  | VSeq (TChar, s) -> Printf.sprintf "string = %s" (char_seq_text s)
  | VSeq (((TNil | TValue | TKey | TMacro | TPattern | TTerm | TNT | TSeq _) as et), s) ->
      Printf.sprintf "%s = [ %s ]" (ttag_str (TSeq et))
        (String.concat " " (List.map elem_str (Eval.seq_list s)))

(* An element inside a list dump: bare (a number is just the number), so `[ 1 2 3 ]` not
   `[ value = 1 … ]`. Non-leaf element types fall back to the full [value_str] form. *)
and elem_str = function
  | Val n -> num_str n
  | Nil -> "nil"
  | Key k -> k
  | VSeq (TChar, s) -> char_seq_text s
  | VSeq (_, s) -> Printf.sprintf "[ %s ]" (String.concat " " (List.map elem_str (Eval.seq_list s)))
  | (Term _ | NT _ | Pat _ | Macro _) as v -> value_str v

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
  | Key k -> k
  | VSeq (TChar, s) -> char_seq_text s   (* _print on a string emits text, not codepoints *)
  | v -> value_str v

let dump_trace () =
  !Eval.printed |> List.rev |> List.map trace_line |> String.concat "\n"

(* --- out.parse: optional node dump (§8) ----------------------------------- *)

let rec node_str = function
  | NLit (Val n) -> Printf.sprintf "(lit %s)" (num_str n)
  | NLit v -> Printf.sprintf "(lit %s)" (value_str v)
  | NKey k -> Printf.sprintf "(key %s)" k
  | NRule (r, bs) ->
      let cs = List.map binding_str bs in
      Printf.sprintf "(rule %s%s)" r.head
        (if cs = [] then "" else " " ^ String.concat " " cs)
  | NBuild (toks, _, _) ->
      let kind = match toks with { k = TWord w; _ } :: _ -> w | _ -> "?" in
      Printf.sprintf "(build %s)" kind

and binding_str = function
  | BVal (_, n) -> node_str n
  | BNil _ -> "(opt-absent)"
  | BCollect (_, ns) -> Printf.sprintf "(collect %s)" (String.concat " " (List.map node_str ns))

let rec arg_str = function
  | AName k -> k
  | ADeref k -> Printf.sprintf "_get %s" k
  | ALit n -> num_str n
  | AMacro _ -> "(inline _macro)"
  | ACast (ToFloat, a) -> Printf.sprintf "_float %s" (arg_str a)
  | ACast (ToInt, a) -> Printf.sprintf "_int %s" (arg_str a)

let opcode_str = function
  | Store -> "_store" | Delete -> "_delete"
  | Add -> "_add" | Sub -> "_sub" | Mul -> "_mul" | Div -> "_div" | Mod -> "_mod"
  | And -> "_and" | Or -> "_or" | Xor -> "_xor"
  | Whilenz -> "_whilenz" | Whilelz -> "_whilelz"
  | Exec -> "_exec" | Print -> "_print" | Read -> "_read"
  | Len -> "_len" | Nth -> "_nth" | Setnth -> "_setnth" | Append -> "_append"

let unit_parse_str = function
  | UCore c ->
      let a = List.map arg_str c.args in
      Printf.sprintf "(core %s%s)" (opcode_str c.op)
        (if a = [] then "" else " " ^ String.concat " " a)
  | UMeta _ -> "(meta ...)"
  | UExpr n -> node_str n

(* One out.parse line: "(unit <idx> gv=<gv> <node>)" (§8). *)
let parse_line ~idx ~gv up =
  Printf.sprintf "(unit %d gv=%d %s)" idx gv (unit_parse_str up)

(* out.parse: every logged top-level parse event, in run order (Eval.parse_log is newest-first). *)
let dump_parse () =
  !Eval.parse_log
  |> List.rev
  |> List.map (fun (idx, gv, up) -> parse_line ~idx ~gv up)
  |> String.concat "\n"
