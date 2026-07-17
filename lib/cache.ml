(* Top-Level-Unit-Cache (gv-Abgleich); Rumpf-Cache liegt im Wert — spec-interpreter1.md §5.
   The top-level frame (frame 0) fills its units lazily: unit i is parsed with the current
   grammar on first reach and cached as (gv × unit_parse). On a backward jump, unit i is
   re-parsed only if the grammar version has moved on since (§6.3). Macro bodies do NOT use this
   cache — their parse lives in [macro.parse] and never invalidates (§5.2). *)

open Types

type t = (int, gv * unit_parse) Hashtbl.t

let create () : t = Hashtbl.create 256

(* The one top-level cache for a run (frame 0). [reset] is for test isolation. *)
let top : t = create ()
let reset () = Hashtbl.reset top

(* Cached parse for unit [idx], but only if it was parsed under the same grammar version. *)
let find (c : t) (idx : int) (gv : gv) : unit_parse option =
  match Hashtbl.find_opt c idx with Some (v, p) when v = gv -> Some p | _ -> None

let store (c : t) (idx : int) (gv : gv) (p : unit_parse) : unit =
  Hashtbl.replace c idx (gv, p)
