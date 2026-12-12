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

(* Record a change on a newest-first list of changes a frame has not seen: a withdrawal cancels
   a pending install of the same rule (both drop), so a rule installed and withdrawn in between
   never reaches the frame. A re-install after a withdrawal is kept beside it: it moves the rule
   to the youngest place. *)
let record (l : (gchange * gv) list) ((c, _) as e) : (gchange * gv) list =
  match c with
  | GAdd _ -> e :: l
  | GRemove r ->
      let rec drop = function
        | [] -> None
        | (GAdd a, _) :: rest when a.rv = r.rv -> Some rest
        | x :: rest -> Option.map (fun rest -> x :: rest) (drop rest)
      in
      (match drop l with Some l -> l | None -> e :: l)

(* Hand oldest-first changes to a frame: it applies them before its next parse ([catch_up]) and
   keeps them for the frames below it. *)
let hand_down (changes : (gchange * gv) list) (f : frame) : unit =
  List.iter
    (fun e ->
      f.pending <- record f.pending e;
      match f.body.gram with Own o -> o.todo <- record o.todo e | Live -> ())
    changes

(* Count an activation against the limit, checked before it is counted, so a refused one leaves the
   depth as it was and a caught depth-limit error finds the stack unchanged (ADR 0166). A frame
   push and a frameless single-unit reduction (ADR 0206) both count. *)
let enter () =
  if !depth >= !max_depth then
    raise (RunError (Printf.sprintf "stack depth limit %d exceeded (runaway recursion?)" !max_depth));
  incr depth

let leave () = decr depth

let push (f : frame) =
  enter ();
  incr pushed;
  stack := f :: !stack

(* The popped frame's pending changes pass to the frame below (ADR 0204), on every pop, an
   unwinding one alike. *)
let pop () =
  match !stack with
  | f :: rest ->
      stack := rest;
      leave ();
      (match rest, f.pending with
       | below :: _, (_ :: _ as p) -> hand_down (List.rev p) below
       | _, [] | [], _ :: _ -> ())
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
let rec find_in (k : string) : ns list -> cell option = function
  | [] -> None
  | n :: rest -> ( match cell_in k n.vars with Some _ as c -> c | None -> find_in k rest)

let find_cell (k : string) : cell option = find_in k (env ())

(* The innermost namespace of the env that holds the key, if any. *)
let find_ns (k : string) : ns option = List.find_opt (fun n -> cell_in k n.vars <> None) (env ())

(* The innermost [Scope] of the env, skipping [Act] namespaces. *)
let innermost_scope () : ns option =
  List.find_opt (fun n -> match n.kind with Scope -> true | Act -> false) (env ())

(* --- grammar propagation (ADR 0112, 0204) ------------------------------------ *)

(* Apply one change to an [Own] grammar at version [v] and update its delta. *)
let apply_own o ((c, v) : gchange * gv) : unit =
  let without x = List.filter (fun y -> y <> x) in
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

(* Bring a frame's grammar up to date with the changes handed down to it; a [Live] frame reads
   [Grammar.current] and has none. *)
let catch_up (f : frame) : unit =
  match f.body.gram with
  | Own ({ todo = _ :: _ as t; _ } as o) ->
      o.todo <- [];
      List.iter (apply_own f.body.gram) (List.rev t)
  | Own { todo = []; _ } | Live -> ()

(* Apply a grammar change, made at global version [v], to the running frame and keep it pending
   for the frames below, which get it once they run again (ADR 0204). The running frame first
   catches up, so changes reach its grammar in the order they were made. *)
let propagate (c : gchange) ~(v : gv) : unit =
  match !stack with
  | [] -> ()
  | f :: rest ->
      catch_up f;
      apply_own f.body.gram (c, v);
      if rest <> [] then f.pending <- record f.pending (c, v)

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
