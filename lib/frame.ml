(* Frame-Stack, Tiefenlimit — spec-interpreter1.md §5.
   The frame stack is the interpreter's control state (konzept §1.1): not addressable, not in
   the dict. This module holds the stack primitives; the activation loop that pushes/runs/pops a
   frame lives in eval.ml (it needs unit evaluation). Since decisions 0024–0027 a frame has no
   instruction pointer and no label table — a body is a plain sequence, so there is nothing to
   jump to and nothing to unwind. *)

open Types

let max_depth = ref 10000 (* CLI --max-depth; runaway recursion must die as an error, not a crash *)
let stack : frame list ref = ref []
let depth = ref 0

let reset () = stack := []; depth := 0

let current () =
  match !stack with f :: _ -> f | [] -> raise (RunError "no active frame")

let push (f : frame) =
  incr depth;
  if !depth > !max_depth then
    raise (RunError (Printf.sprintf "stack depth limit %d exceeded (runaway recursion?)" !max_depth));
  stack := f :: !stack

let pop () =
  match !stack with
  | _ :: rest -> stack := rest; decr depth
  | [] -> raise (RunError "internal: pop on empty frame stack")

