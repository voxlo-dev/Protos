(* Frame-Stack, Labeltabellen, Entrollen, Tiefenlimit — spec-interpreter1.md §5, §6.4.
   The frame stack is the interpreter's control state (konzept §1.1): not addressable, not in
   the dict. This module holds the stack primitives and the computed-jump unwind; the activation
   loop that pushes/runs/pops a frame lives in eval.ml (it needs unit evaluation). Frames carry
   their label table via [frame.body.labels]; local-label resolution is done by eval. *)

open Types

(* Raised by a computed jump to a non-current frame; caught by the matching activation's run
   loop, which resumes at the target ip. Intermediate activations pop as it propagates. *)
exception Unwind of body_id * int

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

let has_frame bid = List.exists (fun f -> f.fid = bid) !stack

(* Computed-jump resolution (§6.2, §6.4): a Lbl value's body identity selects the youngest
   matching frame. If it is the current frame, jump locally; otherwise raise [Unwind] to unwind
   the call stack to it (each activation pops itself as the exception passes through). *)
let unwind_to bid idx =
  if not (has_frame bid) then
    raise (RunError "computed jump: no frame with the target body identity is on the stack");
  let cur = current () in
  if cur.fid = bid then cur.ip <- idx else raise (Unwind (bid, idx))
