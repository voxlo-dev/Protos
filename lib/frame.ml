(* Frame-Stack, Tiefenlimit, Fehlerkontext — spec-interpreter1.md §5, §10.
   The frame stack is the interpreter's control state (konzept §1.1): not addressable, not in
   the dict. This module holds the stack primitives; the activation loop that pushes/runs/pops a
   frame lives in eval.ml (it needs unit evaluation). Since decisions 0024–0027 a frame has no
   instruction pointer and no label table — a body is a plain sequence, so there is nothing to
   jump to and nothing to unwind. What is left of the stack is the depth guard and the §10 error
   context: [chain] is the only consumer of [frame.fid]. *)

open Types

let max_depth = ref 10000 (* CLI --max-depth; runaway recursion must die as an error, not a crash *)
let stack : frame list ref = ref []
let depth = ref 0

let reset () = stack := []; depth := 0

let push (f : frame) =
  incr depth;
  if !depth > !max_depth then
    raise (RunError (Printf.sprintf "stack depth limit %d exceeded (runaway recursion?)" !max_depth));
  stack := f :: !stack

let pop () =
  match !stack with
  | _ :: rest -> stack := rest; decr depth
  | [] -> raise (RunError "internal: pop on empty frame stack")

(* --- error context (§10) --------------------------------------------------- *)

(* The body_id chain, innermost first. A frame is not reachable from the language, so this is the
   only way a RunError can say *where* it happened — and the only reason [frame.fid] exists. *)
let chain () = List.map (fun f -> f.fid) !stack

(* The RunError context column: " in macro#7 <- macro#3 <- top-level". Empty when no frame is
   active — the evaluator's exported helpers (e.g. [coerce]) are callable without one. Read by
   [Eval.drive_frame0] at the catch site, where the stack is still intact (ADR 0032). *)
let context () =
  match chain () with
  | [] -> ""
  | ids ->
      let one id = if id = 0 then "top-level" else Printf.sprintf "macro#%d" id in
      " in " ^ String.concat " <- " (List.map one ids)
