(* CLI + corpus runner — spec-interpreter1.md §9, §12.
   Two modes:
     protos [flags] FILE        run one source, dump out.dict/out.trace (+out.parse) to stdout
     protos --corpus DIR [...]  run every case under DIR, diff against its expected files
   Flags: --parse-dump  emit/check out.parse (the optional node dump, §8)
          --max-depth N  stack-depth ceiling (§5, runaway-recursion guard)
          --test-lbl K   inject Lbl(top-level, label K) into dict key K before the run (§6.4/§9,
                         the unwind hook standing in for the not-yet-implemented _lblof)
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

type flags = { parse_dump : bool; max_depth : int; test_lbl : string option }
let default_flags = { parse_dump = false; max_depth = 10000; test_lbl = None }

let parse_flags ~init args =
  let f = ref init and files = ref [] in
  let rec go = function
    | [] -> ()
    | "--parse-dump" :: r -> f := { !f with parse_dump = true }; go r
    | "--max-depth" :: n :: r -> f := { !f with max_depth = int_of_string n }; go r
    | "--test-lbl" :: k :: r -> f := { !f with test_lbl = Some k }; go r
    | x :: r -> files := x :: !files; go r
  in
  go args;
  (!f, List.rev !files)

(* --- a single run ---------------------------------------------------------- *)

(* [`Ok (dict, trace, parse)] or [`Err (class, message)]; parse is "" unless --parse-dump.
   [prelude] is prepended verbatim (the self-extension bootstrap) before the case source. *)
let run_source ?(prelude = "") flags src =
  Eval.reset ();
  Frame.max_depth := flags.max_depth;
  Eval.log_parses := flags.parse_dump;
  let src = if prelude = "" then src else prelude ^ "\n" ^ src in
  try
    Eval.preload_defaults ();
    let units, labels = Lex.segment (Lex.tokenize src) in
    (match flags.test_lbl with
     | Some name -> (
         match StrMap.find_opt name labels with
         | Some idx -> Eval.store name (Lbl (0, idx))
         | None -> raise (RunError (Printf.sprintf "--test-lbl: no top-level label %S" name)))
     | None -> ());
    Eval.run_toplevel units labels;
    `Ok (Oracle.dump_dict (), Oracle.dump_trace (),
         if flags.parse_dump then Oracle.dump_parse () else "")
  with
  | LexError m -> `Err ("LexError", m)
  | ParseError m -> `Err ("ParseError", m)
  | BuildError m -> `Err ("BuildError", m)
  | RunError m -> `Err ("RunError", m)

(* --- single-file mode ------------------------------------------------------ *)

let run_file ?(prelude = "") flags path =
  let section name body = Printf.printf "=== %s ===\n%s\n" name body in
  match run_source ~prelude flags (read_file path) with
  | `Ok (d, t, p) ->
      section "out.dict" d;
      section "out.trace" t;
      if flags.parse_dump then section "out.parse" p
  | `Err (cls, m) -> Printf.eprintf "%s: %s\n" cls m; exit 1

(* --- corpus mode ----------------------------------------------------------- *)

let error_class s = match String.split_on_char ':' (String.trim s) with c :: _ -> String.trim c | [] -> ""

(* Run one case dir; return (pass?, one-line report). In --bless mode, (re)write expected files.
   A case prepends [prelude] iff it carries a [+prelude] marker file (opt-in to the bootstrap). *)
let run_case ~bless ~global ~prelude dir =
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
  let prelude = if Sys.file_exists (path "+prelude") then prelude else "" in
  match run_source ~prelude flags (read_file (path "in.src")) with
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

let run_corpus ~bless ~global ~prelude root =
  let cases =
    Sys.readdir root |> Array.to_list |> List.sort String.compare
    |> List.map (Filename.concat root)
    |> List.filter (fun d -> Sys.is_directory d && Sys.file_exists (Filename.concat d "in.src"))
  in
  if cases = [] then (Printf.eprintf "no corpus cases (dirs with in.src) under %s\n" root; exit 1);
  let results = List.map (run_case ~bless ~global ~prelude) cases in
  List.iter (fun (_, msg) -> print_endline msg) results;
  let failed = List.filter (fun (ok, _) -> not ok) results in
  Printf.printf "\n%d/%d passed\n" (List.length results - List.length failed) (List.length results);
  if failed <> [] then exit 1

(* --- REPL ------------------------------------------------------------------ *)

(* An input is incomplete while a _macro/_pattern block is still open (unbalanced _end), so the
   REPL keeps reading continuation lines until the block closes. *)
let block_balance src =
  Lex.tokenize src
  |> Array.fold_left
       (fun bal -> function
         | TWord ("_macro" | "_pattern") -> bal + 1
         | TWord "_end" -> bal - 1
         | _ -> bal)
       0

(* Evaluate one complete input against the *persisting* dict/grammar, returning its result.
   Frame + Cache reset each input (fresh control state; unit indices restart), while the dict,
   grammar and body-id counter carry over — that persistence is what makes it a REPL. *)
let eval_input src =
  Frame.reset ();
  Cache.reset ();
  let units, labels = Lex.segment (Lex.tokenize src) in
  Eval.drive_frame0 units labels

let run_repl ~prelude =
  Eval.reset ();
  Eval.preload_defaults ();
  if prelude <> "" then (
    try ignore (eval_input prelude)
    with LexError m | ParseError m | BuildError m | RunError m ->
      Printf.eprintf "prelude failed to load: %s\n" m; exit 1);
  print_endline "protos REPL — Strg-D (bzw. Strg-Z) beendet.";
  let buf = Buffer.create 64 in
  let prompt () =
    print_string (if Buffer.length buf = 0 then "protos> " else "   ...> ");
    flush stdout
  in
  (* show newly-printed values (Eval.printed is newest-first) then the result register *)
  let show src =
    let base = List.length !Eval.printed in
    match eval_input src with
    | exception LexError m -> Printf.printf "! LexError: %s\n" m
    | exception ParseError m -> Printf.printf "! ParseError: %s\n" m
    | exception BuildError m -> Printf.printf "! BuildError: %s\n" m
    | exception RunError m -> Printf.printf "! RunError: %s\n" m
    | result ->
        let now = !Eval.printed in
        let fresh = List.filteri (fun i _ -> i < List.length now - base) now |> List.rev in
        List.iter (fun v -> print_endline (Oracle.trace_line v)) fresh;
        if not (Eval.is_nil result) then Printf.printf "=> %s\n" (Oracle.trace_line result)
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
  prerr_endline "usage: protos [--prelude P] [--parse-dump] [--max-depth N] [--test-lbl K] FILE";
  prerr_endline "       protos --repl [--prelude P]";
  prerr_endline "       protos --corpus DIR [--prelude P] [--bless] [flags]";
  exit 2

(* Pull "--prelude PATH" out of an argv list, returning (prelude-source, rest). *)
let rec take_prelude acc = function
  | "--prelude" :: p :: r -> (read_file p, List.rev_append acc r)
  | x :: r -> take_prelude (x :: acc) r
  | [] -> ("", List.rev acc)

let () =
  let args = Array.to_list Sys.argv |> List.tl in
  let bless = List.mem "--bless" args in
  let repl = List.mem "--repl" args in
  let args = List.filter (fun a -> a <> "--bless" && a <> "--repl") args in
  let prelude, args = take_prelude [] args in
  if repl then run_repl ~prelude
  else
    match args with
    | "--corpus" :: dir :: rest ->
        let global, _ = parse_flags ~init:default_flags rest in
        run_corpus ~bless ~global ~prelude dir
    | _ ->
        let flags, files = parse_flags ~init:default_flags args in
        (match files with [ f ] -> run_file ~prelude flags f | _ -> usage ())
