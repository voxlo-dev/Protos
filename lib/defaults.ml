(* The dict defaults (konzept §2, §9.1; ADR 0159, 0170): what the interpreter writes before a
   program runs. [preload] pre-fills `__` names only — the constants and one native macro per δ-op
   under its `__NAME__` (ADR 0161); `kernel/prelude.prs` then gives them their surface names
   (`NIL`) and rules. Every entry point that runs or parses goes through [preload] or [boot], which
   also guarantee [Native] is linked and has filled the parser's table. *)

open Types

(* The pre-filled constants. The prelude aliases each one under its plain name, where a program
   may override it. [__NIL__] is the absent value; [__EOL__] the newline terminal (ADR 0081), as a
   pattern element a head no chunk can spell; [__BOL__] the line-start anchor of lexical patterns,
   a one-character string no source text holds; the two empty sequences are what hand-written core
   has no other way to spell; [__ERROR__] the tag a kernel error is thrown to, the one the
   fallback printer always catches (ADR 0166). *)
let constants : (string * value) list =
  [ ("__NIL__", Nil);
    ("__EOL__", seq_of_string "\n");
    ("__BOL__", seq_of_string Build.bol_string);
    ("__EMPTY_STRING__", VSeq (TChar, Eval.empty_seq));
    ("__EMPTY_LIST__", VSeq (TNil, Eval.empty_seq));
    ("__ERROR__", seq_of_string "ERROR") ]

let is_constant k = List.mem_assoc k constants

let preload () =
  List.iter (fun (k, v) -> Eval.store k v) constants;
  (* No body id is allocated: a native is not built from tokens. *)
  List.iter (fun (p : prim) -> if p.name <> "" then Eval.store p.name (Native p)) Native.all

(* --- the prelude (ADR 0170) ------------------------------------------------------------ *)

(* Where the prelude comes from: the copy beside the binary, an explicit file (`--prelude PATH`),
   or none (`--bare`: the syntax inventory alone). *)
type prelude = Beside | At of string | Bare

(* An error while reading or driving the prelude: fatal, and the text names the file and place. *)
exception Prelude_error of string

let beside_binary () = Filename.concat (Filename.dirname Sys.executable_name) "prelude.prs"

let read_file path =
  try
    let ic = open_in_bin path in
    Fun.protect ~finally:(fun () -> close_in ic) (fun () -> really_input_string ic (in_channel_length ic))
  with Sys_error m -> raise (Prelude_error (Printf.sprintf "cannot read the prelude: %s" m))

(* The prelude runs as its own stream after [preload] and before the program, its relative paths
   resolved against its own directory. Its parses stay out of the parse log: that is the
   program's. *)
let load_prelude = function
  | Bare -> ()
  | (Beside | At _) as p ->
      let path = match p with At f -> f | Beside | Bare -> beside_binary () in
      let text = read_file path in
      let fail cls m = raise (Prelude_error (Printf.sprintf "%s: %s: %s" path cls m)) in
      let logging = !Eval.log_parses in
      Eval.log_parses := false;
      Fun.protect ~finally:(fun () -> Eval.log_parses := logging) (fun () ->
          try Eval.run_toplevel ~dir:(Filename.dirname path) ~src:path (Eval.tokenize_live ~src:path text)
          with
          | LexError m -> fail "LexError" m
          | ParseError (m, _) -> fail "ParseError" m
          | BuildError m -> fail "BuildError" m
          | RunError m -> fail "RunError" m)

(* The interpreter's initial state: the pre-fills, then the prelude. *)
let boot prelude =
  preload ();
  load_prelude prelude
