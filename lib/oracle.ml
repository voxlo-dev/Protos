(* Dict/trace/parse dumps — see docs/architecture.md, "Oracle / corpus runner".
   Three deterministic artifacts: out.dict (end dict, keys sorted), out.trace (the text the
   _print outputs make, in order), out.parse (optional per-unit node dump — a parser regression net,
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

(* What [Defaults.preload] pre-fills is the interpreter's, not the program's: a `__`-prefixed key
   holding a native, or one of the pre-filled constants, is left out, so a dump shows what the
   program (and the prelude) wrote. *)
let prefilled k v =
  match v with
  | Native _ -> String.length k > 2 && String.sub k 0 2 = "__"
  | Nil | Val _ | Place _ | NT _ | Pat _ | Macro _ | RuleV _ | VSeq _ -> Defaults.is_constant k

let dump_dict () =
  Hashtbl.fold (fun k v acc -> if prefilled k v then acc else (k, v) :: acc) Build.mem []
  |> List.sort (fun (a, _) (b, _) -> String.compare a b)
  |> List.map (fun (k, v) -> Printf.sprintf "%s : %s" k (value_str v))
  |> String.concat "\n"

(* --- out.trace: _print log in emission order (§8) ------------------------- *)

(* The text the program printed: `_print` adds no line break, so the outputs join as they are. *)
let dump_trace () =
  !Eval.printed |> List.rev |> List.map trace_line |> String.concat ""

(* --- out.parse: optional node dump (§8) ----------------------------------- *)

(* A core op dumps as its head plus its operand nodes (ADR 0071). *)
let rec node_str = function
  | NCore (p, args) ->
      Printf.sprintf "(core %s%s)" p.word
        (match args with [] -> "" | _ -> " " ^ String.concat " " (List.map node_str args))
  | NLit (Val n) -> Printf.sprintf "(lit %s)" (num_str n)
  | NLit v -> Printf.sprintf "(lit %s)" (value_str v)
  | NKey k -> Printf.sprintf "(key %s)" k
  | NRule (r, bs) ->
      let cs = List.map binding_str bs in
      Printf.sprintf "(rule %s%s)" r.head
        (if cs = [] then "" else " " ^ String.concat " " cs)
  | NDispatch [] -> "(dispatch)"
  | NDispatch (((r0 : rule), bs0) :: _ as cands) ->
      (* the candidates' slot sorts, youngest first, then the operands they share *)
      let sorts (_, bs) =
        List.filter_map
          (function
            | BVal (s, _) | BCollect (s, _) -> Some (match s.sort with Sort t -> ttag_str t | Raw -> "nil")
            | BNil _ -> None)
          bs
      in
      Printf.sprintf "(dispatch %s%s %s)" r0.head
        (String.concat "" (List.map (fun c -> Printf.sprintf " [%s]" (String.concat " " (sorts c))) cands))
        (String.concat " " (List.map binding_str bs0))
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
