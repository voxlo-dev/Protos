(* CLI + corpus runner — see docs/architecture.md, "Oracle / corpus runner".
   Two modes:
     protos [flags] FILE        run one source, dump out.dict/out.trace (+out.parse) to stdout
     protos --corpus DIR [...]  run every case under DIR, diff against its expected files
   Flags: --parse-dump  emit/check out.parse (the optional node dump, §8)
          --max-depth N  stack-depth ceiling (§5, runaway-recursion guard)
          --bless        corpus mode only: (re)write each case's expected files from the actual run

   Corpus case = a directory with `in.src`. Optional `args` file holds extra per-case flags.
   Expected outputs: `out.dict`, `out.trace`, optional `out.parse`, optional `out.error`
   (its first token is the expected error class: LexError|ParseError|BuildError|RunError). *)

open Protos
open Types

(* --- file io --------------------------------------------------------------- *)

let read_file path =
  let ic = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in ic) (fun () ->
      really_input_string ic (in_channel_length ic))

let write_file path s =
  let oc = open_out_bin path in
  Fun.protect ~finally:(fun () -> close_out oc) (fun () -> output_string oc s)

(* newline-agnostic comparison: corpus files may be checked out CRLF on Windows (§ dev.md).
   Drop every '\r' and keep the '\n' structure — the earlier split/concat form *inserted* a
   newline per '\r' instead of removing it, so any multi-line CRLF file compared unequal. *)
let norm s = String.split_on_char '\r' s |> String.concat "" |> String.trim
let same a b = String.equal (norm a) (norm b)

(* --- per-run flags --------------------------------------------------------- *)

(* [trace] is single-file mode only: the sectioned `=== out.dict ===` dump is the corpus
   oracle's view, not a program's output. A plain run prints what the program printed. *)
type flags = { parse_dump : bool; trace : bool; max_depth : int }
let default_flags = { parse_dump = false; trace = false; max_depth = 10000 }

let parse_flags ~init args =
  let f = ref init and files = ref [] in
  let rec go = function
    | [] -> ()
    | "--parse-dump" :: r -> f := { !f with parse_dump = true }; go r
    | "--trace" :: r -> f := { !f with trace = true }; go r
    | "--max-depth" :: n :: r -> f := { !f with max_depth = int_of_string n }; go r
    | x :: r -> files := x :: !files; go r
  in
  go args;
  (!f, List.rev !files)

(* --- a single run ---------------------------------------------------------- *)

(* [`Ok (dict, trace, parse)] or [`Err (class, message)]; parse is "" unless --parse-dump.
   [proscript] is the self-extension bootstrap, run BEFORE the case source and as its own token
   stream. Concatenating the two sources instead would make every reported line an offset into
   proscript+src, i.e. useless for locating anything in the case (ADR 0048). Dict, grammar and
   body-id counter persist across the two runs; that persistence is the whole bootstrap, and it
   is a property of [Eval], not of the token stream.

   Only the corpus runner passes it. A program loads ProScript itself (`_read` + `_exec`), which
   is why there is no --prelude switch any more: the language can do it. *)
let proscript_name = "<proscript>"

let run_source ?(proscript = "") ~name flags src =
  Eval.reset ();
  Frame.max_depth := flags.max_depth;
  Eval.log_parses := flags.parse_dump;
  try
    Eval.preload_defaults ();
    if proscript <> "" then
      Eval.run_toplevel ~src:proscript_name (Lex.tokenize ~src:proscript_name proscript);
    Eval.run_toplevel ~src:name (Lex.tokenize ~src:name src);
    `Ok (Oracle.dump_dict (), Oracle.dump_trace (),
         if flags.parse_dump then Oracle.dump_parse () else "")
  with
  | LexError m -> `Err ("LexError", m)
  | ParseError m -> `Err ("ParseError", m)
  | BuildError m -> `Err ("BuildError", m)
  | RunError m -> `Err ("RunError", m)

(* --- single-file mode ------------------------------------------------------ *)

(* Write one `_print` to stdout the moment it happens — flushed, so it precedes a later error on
   stderr and a prompt is visible before `_input` blocks. *)
let stream_print v = print_endline (Oracle.trace_line v); flush stdout

(* No bootstrap is prepended: a program says for itself which language it speaks, by reading
   and _exec'ing ProScript (see examples/helloworld.prs). *)
let run_file flags path =
  let section name body = Printf.printf "=== %s ===\n%s\n" name body in
  (* a plain run shows only what the program printed, as it prints it; the dumps need the log *)
  if not (flags.trace || flags.parse_dump) then Eval.emit := stream_print;
  match run_source ~name:path flags (read_file path) with
  | `Ok (d, t, p) ->
      if flags.trace then (section "out.dict" d; section "out.trace" t);
      if flags.parse_dump then section "out.parse" p
  | `Err (cls, m) -> Printf.eprintf "%s: %s\n" cls m; exit 1

(* --- corpus mode ----------------------------------------------------------- *)

let error_class s = match String.split_on_char ':' (String.trim s) with c :: _ -> String.trim c | [] -> ""

(* Run one case dir; return (pass?, one-line report). In --bless mode, (re)write expected files.
   A case prepends [proscript] iff it carries a [+proscript] marker file (opt-in to the bootstrap).
   A case may read/write fixture files of its own (_read/_write, ADR 0051) resolved against its
   own directory, not the repo root — so the run itself happens under a [chdir] into [dir],
   scoped tightly around [run_source] with [Fun.protect] to always chdir back. Everything else
   (reading in.src/args/+proscript, writing out.*, [name] for error messages) stays relative to
   the original cwd. *)
let run_case ~bless ~global ~proscript dir =
  let path f = Filename.concat dir f in
  let case_args =
    if Sys.file_exists (path "args")
    then String.split_on_char ' ' (String.trim (read_file (path "args"))) |> List.filter (( <> ) "")
    else []
  in
  let flags, _ = parse_flags ~init:global case_args in
  let name = Filename.basename dir in
  let want_parse = flags.parse_dump || Sys.file_exists (path "out.parse") in
  let flags = { flags with parse_dump = want_parse } in
  let proscript = if Sys.file_exists (path "+proscript") then proscript else "" in
  let src = read_file (path "in.src") in
  let abs_dir = if Filename.is_relative dir then Filename.concat (Sys.getcwd ()) dir else dir in
  let outcome =
    let cwd = Sys.getcwd () in
    Sys.chdir abs_dir;
    Fun.protect ~finally:(fun () -> Sys.chdir cwd) (fun () ->
        run_source ~proscript ~name:(path "in.src") flags src)
  in
  let result =
    match outcome with
    | `Err (cls, m) ->
        if bless then (write_file (path "out.error") (cls ^ "\n"); (true, Printf.sprintf "BLESS %s (%s)" name cls))
        else if Sys.file_exists (path "out.error") && error_class (read_file (path "out.error")) = cls
        then (true, Printf.sprintf "PASS  %s (%s)" name cls)
        else (false, Printf.sprintf "FAIL  %s: unexpected %s: %s" name cls m)
    | `Ok (d, t, p) ->
        if bless then begin
          write_file (path "out.dict") (d ^ "\n");
          write_file (path "out.trace") (t ^ "\n");
          if want_parse then write_file (path "out.parse") (p ^ "\n");
          if Sys.file_exists (path "out.error") then Sys.remove (path "out.error");
          (true, Printf.sprintf "BLESS %s" name)
        end
        else if Sys.file_exists (path "out.error") then
          (false, Printf.sprintf "FAIL  %s: expected %s, run succeeded" name (error_class (read_file (path "out.error"))))
        else
          let checks =
            [ ("out.dict", d, true); ("out.trace", t, true); ("out.parse", p, want_parse) ]
            |> List.filter (fun (_, _, on) -> on)
            |> List.filter_map (fun (f, actual, _) ->
                   if not (Sys.file_exists (path f)) then Some (Printf.sprintf "%s missing" f)
                   else if same (read_file (path f)) actual then None
                   else Some (Printf.sprintf "%s differs" f))
          in
          if checks = [] then (true, Printf.sprintf "PASS  %s" name)
          else (false, Printf.sprintf "FAIL  %s: %s" name (String.concat ", " checks))
  in
  (* A case may have _write'd fixtures into its own dir; sweep them so --bless (run from the
     repo root, unlike `dune test`'s _build copy) never checks in run artifacts. *)
  Sys.readdir dir
  |> Array.iter (fun f -> if Filename.check_suffix f ".tmp" then Sys.remove (Filename.concat dir f));
  result

(* TEMPORARY (spec_rename-word.md, BACKLOG): the runner is test infrastructure, so it knows where
   ProScript lives instead of taking a switch. The path is wired here until the planned corpus
   rework moves it — don't let it quietly become the permanent arrangement. *)
let proscript_path = "examples/proscript.prs"

let run_corpus ~bless ~global root =
  let proscript = read_file proscript_path in
  let cases =
    Sys.readdir root |> Array.to_list |> List.sort String.compare
    |> List.map (Filename.concat root)
    |> List.filter (fun d -> Sys.is_directory d && Sys.file_exists (Filename.concat d "in.src"))
  in
  if cases = [] then (Printf.eprintf "no corpus cases (dirs with in.src) under %s\n" root; exit 1);
  let results = List.map (run_case ~bless ~global ~proscript) cases in
  List.iter (fun (_, msg) -> print_endline msg) results;
  let failed = List.filter (fun (ok, _) -> not ok) results in
  Printf.printf "\n%d/%d passed\n" (List.length results - List.length failed) (List.length results);
  if failed <> [] then exit 1

(* --- REPL ------------------------------------------------------------------ *)

(* An input is incomplete while an `_end`-closed block is still open, so the REPL keeps reading
   continuation lines until the block closes. *)
let block_balance src =
  Lex.tokenize src
  |> Array.fold_left
       (fun bal t ->
         match t.k with
         | TWord "_end" -> bal - 1
         | TWord w when Lex.is_end_opener w -> bal + 1
         | _ -> bal)
       0

(* Evaluate one complete input against the *persisting* dict/grammar, returning its result.
   Frame resets each input (fresh control state), while the dict, grammar and body-id counter
   carry over — that persistence is what makes it a REPL. *)
let repl_name = "<repl>"

let eval_input ?(name = repl_name) src =
  Frame.reset ();
  Eval.drive_frame0 ~src:name (Lex.tokenize ~src:name src)

(* The REPL starts bare — core only, no grammar. It gets no back door to a bootstrap the language
   has just stopped needing one for: to speak ProScript, load it like any program would
   (`_read P _word examples/proscript.prs` then `_exec P`). *)
let run_repl () =
  Eval.reset ();
  Eval.preload_defaults ();
  print_endline "protos REPL — Strg-D (bzw. Strg-Z) beendet.";
  let buf = Buffer.create 64 in
  let prompt () =
    print_string (if Buffer.length buf = 0 then "protos> " else "   ...> ");
    flush stdout
  in
  (* `_print` streams as it happens, even ahead of an error; [last] keeps this input's latest
     print for the echo check below *)
  let last = ref None in
  Eval.emit := (fun v -> last := Some v; stream_print v);
  let show src =
    last := None;
    match eval_input src with
    | exception LexError m -> Printf.printf "! LexError: %s\n" m
    | exception ParseError m -> Printf.printf "! ParseError: %s\n" m
    | exception BuildError m -> Printf.printf "! BuildError: %s\n" m
    | exception RunError m -> Printf.printf "! RunError: %s\n" m
    | result ->
        (* Delta 6: every op yields now, so `_print` would otherwise echo twice — once as its
           own output, once here — and `_read`/`_store` would dump their whole value.
           Presentation is the REPL's job (uniform yield is affordable because of this): skip
           the echo when the result IS the value just printed (physical equality — `_print`
           returns the very object it emitted), and cap a long value's line. *)
        let just_printed = match !last with Some v -> v == result | None -> false in
        let max_len = 200 in
        if (not (Eval.is_nil result)) && not just_printed then begin
          let line = Oracle.trace_line result in
          let shown =
            if String.length line > max_len then String.sub line 0 max_len ^ " …" else line
          in
          Printf.printf "=> %s\n" shown
        end
  in
  prompt ();
  (try
     while true do
       let line = input_line stdin in
       if Buffer.length buf > 0 then Buffer.add_char buf '\n';
       Buffer.add_string buf line;
       let src = Buffer.contents buf in
       (* an unterminated block waits for more; a tokenizer error is surfaced by eval below *)
       if (try block_balance src <= 0 with LexError _ -> true) then begin
         if String.trim src <> "" then show src;
         Buffer.clear buf
       end;
       prompt ()
     done
   with End_of_file -> print_newline ())

(* --- entry ----------------------------------------------------------------- *)

let usage () =
  prerr_endline "usage: protos [--trace] [--parse-dump] [--max-depth N] FILE";
  prerr_endline "       protos --repl";
  prerr_endline "       protos --corpus DIR [--bless] [flags]";
  exit 2

let () =
  let args = Array.to_list Sys.argv |> List.tl in
  let bless = List.mem "--bless" args in
  let repl = List.mem "--repl" args in
  let args = List.filter (fun a -> a <> "--bless" && a <> "--repl") args in
  if repl then run_repl ()
  else
    match args with
    | "--corpus" :: dir :: rest ->
        let global, _ = parse_flags ~init:default_flags rest in
        run_corpus ~bless ~global dir
    | _ ->
        let flags, files = parse_flags ~init:default_flags args in
        (match files with [ f ] -> run_file flags f | _ -> usage ())
