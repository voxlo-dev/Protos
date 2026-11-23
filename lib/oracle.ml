(* Dict/trace/parse dumps — see docs/architecture.md, "Oracle / corpus runner".
   Three deterministic artifacts: out.dict (end dict, keys sorted), out.trace (_print outputs
   one per line, in order), out.parse (optional per-unit node dump — a parser regression net,
   not a conformance criterion). Reads the one dict (Build.mem) and the print log (Eval.printed).
   Macro identities (body_id) are run-deterministic in allocation order, so all dumps diff. *)

open Types

(* --- shared value formatting: the renderer lives in [Eval] ---------------------- *)

let chr_str = Eval.chr_str
let c99_exponent = Eval.c99_exponent
let num_str = Eval.num_str
let ttag_str = Eval.ttag_str
let place_str = Eval.place_str
let slot_str = Eval.slot_str
let pelem_str = Eval.pelem_str
let pat_str = Eval.pat_str
let lexel_str = Eval.lexel_str
let lex_str = Eval.lex_str
let pel_str = Eval.pel_str
let pels_str = Eval.pels_str
let value_str = Eval.value_str
let elem_str = Eval.elem_str
let trace_line = Eval.trace_line

(* --- out.dict: sorted end dictionary (§8) --------------------------------- *)

let dump_dict () =
  Hashtbl.fold (fun k v acc -> (k, v) :: acc) Build.mem []
  |> List.sort (fun (a, _) (b, _) -> String.compare a b)
  |> List.map (fun (k, v) -> Printf.sprintf "%s : %s" k (value_str v))
  |> String.concat "\n"

(* --- out.trace: _print log in emission order (§8) ------------------------- *)

let dump_trace () =
  !Eval.printed |> List.rev |> List.map trace_line |> String.concat "\n"

(* --- out.parse: optional node dump (§8) ----------------------------------- *)

let opcode_str = function
  | Store -> "_store" | Delete -> "_del"
  | Add -> "_add" | Sub -> "_sub" | Mul -> "_mul" | Div -> "_div" | Mod -> "_mod"
  | And -> "_and" | Or -> "_or" | Xor -> "_xor" | Shl -> "_lshift" | Shr -> "_rshift"
  | While -> "_while" | If -> "_if" | Sign -> "_sign"
  | Exec -> "_exec" | Eval -> "_eval" | Print -> "_print" | Input -> "_input"
  | Read -> "_read" | Write -> "_write"
  | Len -> "_len" | Nth -> "_nth" | Setnth -> "_setnth" | Append -> "_append"
  | Typeof -> "_typeof"
  | Get -> "_get"
  | Cast ToFloat -> "_float" | Cast ToInt -> "_int" | Cast ToChar -> "_char"
  | Rule -> "_rule" | Ruleright -> "_ruleright" | Activate -> "_activate" | Deactivate -> "_deactivate"
  | Chars -> "_chars" | Notchars -> "_notchars" | Notword -> "_notword" | Cap -> "_cap"
  | Till -> "_till" | Lexskip -> "_lexskip"
  | Lexrule -> "_lexrule" | Lexsplit -> "_lexsplit" | Parse -> "_parse" | Bindin -> "_bindin" | Collect -> "_collect"
  | Pattern -> "_pattern" | Opt -> "_opt" | Rep -> "_rep" | Alt -> "_alt"
  | Mkslot -> "_bind*"
  | Scope -> "_scope"
  | Local -> "_local"
  | Catch -> "_catch"
  | Throw -> "_throw"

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
  | NBuild _ -> "(build _macro)"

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
