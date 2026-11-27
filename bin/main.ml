(* CLI — see docs/architecture.md. Runs one FILE; the REPL is a program (`kernel/repl.prs`).
   The flags are in docs/dev.md, "CLI flags". *)

open Protos
open Types

(* --- file io --------------------------------------------------------------- *)

let read_file path =
  let ic = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in ic) (fun () ->
      really_input_string ic (in_channel_length ic))

(* --- per-run flags --------------------------------------------------------- *)

(* [trace] adds the sectioned dict and trace dumps after the run, a debug view; a plain run prints
   what the program printed. *)
type flags = { parse_dump : bool; trace : bool; max_depth : int; prelude : Defaults.prelude }
let default_flags = { parse_dump = false; trace = false; max_depth = 10000; prelude = Defaults.Beside }

let parse_flags ~init args =
  let f = ref init and files = ref [] in
  let rec go = function
    | [] -> ()
    | "--parse-dump" :: r -> f := { !f with parse_dump = true }; go r
    | "--trace" :: r -> f := { !f with trace = true }; go r
    | "--max-depth" :: n :: r -> f := { !f with max_depth = int_of_string n }; go r
    | "--prelude" :: p :: r -> f := { !f with prelude = Defaults.At p }; go r
    | "--bare" :: r -> f := { !f with prelude = Defaults.Bare }; go r
    | x :: r -> files := x :: !files; go r
  in
  go args;
  (!f, List.rev !files)

(* --- a single run ---------------------------------------------------------- *)

(* [`Ok (dict, trace, parse)] or [`Err (class, message)]; parse is "" unless --parse-dump.
   [dir] is the directory the source's relative paths resolve against (ADR 0099). *)
let run_source ?dir ~name flags src =
  Eval.reset ();
  Frame.max_depth := flags.max_depth;
  Eval.log_parses := flags.parse_dump;
  try
    Defaults.boot flags.prelude;
    Eval.run_toplevel ?dir ~src:name (Eval.tokenize_live ~src:name src);
    `Ok (Oracle.dump_dict (), Oracle.dump_trace (),
         if flags.parse_dump then Oracle.dump_parse () else "")
  with
  | LexError m -> `Err ("LexError", m)
  | ParseError (m, _) -> `Err ("ParseError", m)
  | BuildError m -> `Err ("BuildError", m)
  | RunError m -> `Err ("RunError", m)
  (* an unfinished stub or an interpreter bug: reported like a kernel error *)
  | Failure m -> `Err ("InternalError", m)

(* --- single-file mode ------------------------------------------------------ *)

(* Write one `_print` to stdout the moment it happens, as is (a line break is the program's `EOL`);
   flushed, so it precedes a later error on stderr and a prompt is visible before `_input` blocks. *)
let stream_print v = print_string (Oracle.trace_line v); flush stdout

(* No bootstrap is prepended: a program says for itself which language it speaks, by reading
   and _eval'ing ProScript (see examples/helloworld.prs). *)
let run_file flags path =
  let section name body = Printf.printf "=== %s ===\n%s\n" name body in
  (* a plain run shows only what the program printed, as it prints it; the dumps need the log *)
  if not (flags.trace || flags.parse_dump) then Eval.emit := stream_print;
  match run_source ~dir:(Filename.dirname path) ~name:path flags (read_file path) with
  | `Ok (d, t, p) ->
      if flags.trace then (section "out.dict" d; section "out.trace" t);
      if flags.parse_dump then section "out.parse" p
  | `Err (cls, m) -> Printf.eprintf "%s: %s\n" cls m; exit 1

(* --- entry ----------------------------------------------------------------- *)

let usage () =
  prerr_endline "usage: protos [--trace] [--parse-dump] [--max-depth N] [--prelude PATH | --bare] FILE";
  exit 2

let main () =
  let args = Array.to_list Sys.argv |> List.tl in
  let flags, files = parse_flags ~init:default_flags args in
  match files with [ f ] -> run_file flags f | _ -> usage ()

(* A broken prelude stops the run before any program: nothing downstream can mean what it says. *)
let () =
  try main ()
  with Defaults.Prelude_error m -> Printf.eprintf "prelude error: %s
" m; exit 1
