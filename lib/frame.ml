(* Frame stack, depth limit, error context — see docs/architecture.md, "Frames & activation".
   The frame stack is the interpreter's control state (behaviour/machine.md): not addressable, not in the
   dict. Stack primitives, the depth guard and the error context; the activation loop lives
   in eval.ml. *)

open Types

let max_depth = ref 10000 (* CLI --max-depth; runaway recursion must die as an error, not a crash *)
let stack : frame list ref = ref []
let depth = ref 0

(* Frames pushed since the last [reset]: the activation count the tests and measurements read. *)
let pushed = ref 0

let reset () = stack := []; depth := 0; pushed := 0

(* The limit is checked before the frame is counted, so a refused push leaves the depth as it was and
   a caught depth-limit error finds the stack unchanged (ADR 0166). *)
let push (f : frame) =
  if !depth >= !max_depth then
    raise (RunError (Printf.sprintf "stack depth limit %d exceeded (runaway recursion?)" !max_depth));
  incr depth;
  incr pushed;
  stack := f :: !stack

let pop () =
  match !stack with
  | _ :: rest -> stack := rest; decr depth
  | [] -> raise (RunError "internal: pop on empty frame stack")

(* --- environment (ADR 0101) ------------------------------------------------- *)

(* The namespaces in view of the running frame, innermost first; [] at frame 0 or with no frame. *)
let env () = match !stack with f :: _ -> f.env | [] -> []

(* A namespace's binding for the key, if any. *)
let rec cell_in (k : string) : cell list -> cell option = function
  | [] -> None
  | c :: rest -> if String.equal c.cname k then Some c else cell_in k rest

let ns_make (kind : nskind) : ns = { kind; vars = []; rules = [] }

(* Bind the key in the namespace, overwriting a binding it already holds. *)
let ns_set (n : ns) (k : string) (v : value) : unit =
  match cell_in k n.vars with Some c -> c.cval <- v | None -> n.vars <- { cname = k; cval = v } :: n.vars

let ns_remove (n : ns) (k : string) : unit =
  n.vars <- List.filter (fun c -> not (String.equal c.cname k)) n.vars

(* The innermost binding of the key in the env, if any — one pass, read and written in place. *)
let find_cell (k : string) : cell option =
  let rec go = function
    | [] -> None
    | n :: rest -> ( match cell_in k n.vars with Some _ as c -> c | None -> go rest)
  in
  go (env ())

(* The innermost namespace of the env that holds the key, if any. *)
let find_ns (k : string) : ns option = List.find_opt (fun n -> cell_in k n.vars <> None) (env ())

(* The innermost [Scope] of the env, skipping [Act] namespaces. *)
let innermost_scope () : ns option =
  List.find_opt (fun n -> match n.kind with Scope -> true | Act -> false) (env ())

(* --- grammar propagation (ADR 0112) ----------------------------------------- *)

(* Apply a grammar change to every [Own] frame on the stack, at global version [v], and update its
   delta; a [Live] frame is skipped. *)
let propagate (c : gchange) ~(v : gv) : unit =
  let without x = List.filter (fun y -> y <> x) in
  let apply (o : gsrc) =
    match o with
    | Live -> ()
    | Own o -> (
        match c with
        | GAdd r ->
            o.g <- Grammar.add_at o.g r ~v;
            if List.mem r.rv o.removed then o.removed <- without r.rv o.removed
            else o.added <- r.rv :: o.added
        | GRemove r -> (
            match Grammar.remove_at o.g r ~v with
            | None -> ()
            | Some g' ->
                o.g <- g';
                if List.mem r.rv o.added then o.added <- without r.rv o.added
                else o.removed <- r.rv :: o.removed))
  in
  List.iter (fun f -> apply f.body.gram) !stack

(* --- error context (§10) --------------------------------------------------- *)

(* The innermost frame 0 on the stack: the stream whose unit a kernel error blames (ADR 0166). *)
let innermost_top () : frame option = List.find_opt (fun f -> f.fid = 0) !stack

(* The body_id chain, innermost first. A frame is not reachable from the language, so this is the
   only way a RunError can say *where* it happened — and the only reason [frame.fid] exists. *)
let chain () = List.map (fun f -> f.fid) !stack

(* The RunError context column, innermost first, each macro with the line its body was written on
   (ADR 0050). Empty when no frame is active. [Eval] reads it where a kernel error converts to a
   thrown value, while the stack is still intact (ADR 0166). *)
let context () =
  match !stack with
  | [] -> ""
  | frames ->
      let one f =
        if f.fid = 0 then
          if f.fsrc = "" then "top-level" else Printf.sprintf "top-level (%s)" f.fsrc
        else if f.dline = 0 then Printf.sprintf "macro#%d" f.fid
        else Printf.sprintf "macro#%d (line %d)" f.fid f.dline
      in
      " in " ^ String.concat " <- " (List.map one frames)
