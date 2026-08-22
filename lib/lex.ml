(* Tokenizer — see docs/architecture.md, "Lexer & pre-scan".
   Purely lexical and nothing more (konzept §1.3): since ADR 0079 this module no longer decides
   where a unit ends. A unit is a maximal Pratt parse, found by [Parse.parse_unit]; the newline is
   an ordinary [TNL] token the parser dispatches on like any other. *)

open Types

(* --- token classification (fixed, lexical) --------------------------------- *)

(* Heads whose `_end` must be balanced when capturing a block's raw extent: `_macro`/`_pattern`
   plus the pattern-internal `_end`-closed sub-patterns `_opt`/`_rep`/`_quote`. Not a delimiter
   table (ADR 0080) — the core's reserved word set, and reserved words may be lexical. Sole
   consumer: [Parse.capture_build]. *)
let is_end_opener = function
  | "_macro" | "_pattern" | "_opt" | "_rep" | "_quote" -> true
  | _ -> false

(* --- tokenizer ------------------------------------------------------------- *)

let is_digit c = c >= '0' && c <= '9'

(* Classify a whitespace-delimited chunk. First char a digit ⇒ number (sign is a separate NEG
   token, konzept §1.3); otherwise a word. Malformed numbers raise LexError with position. *)
let classify_chunk chunk line col : tkind =
  if is_digit chunk.[0] then
    let n =
      try
        if String.length chunk >= 2 && chunk.[0] = '0' && (chunk.[1] = 'x' || chunk.[1] = 'X')
        then Int (int_of_string chunk)
        else if String.contains chunk '.' || String.contains chunk 'e' || String.contains chunk 'E'
        then Flt (float_of_string chunk)
        else Int (int_of_string chunk)
      with Failure _ ->
        raise (LexError (Printf.sprintf "line %d:%d: invalid number %S" line col chunk))
    in
    TNum n
  else TWord chunk

let tokenize ?(src = "") (text : string) : tok array =
  let n = String.length text in
  let out = ref [] in
  let buf = Buffer.create 32 in
  let ws = Buffer.create 8 in (* whitespace seen since the last emitted token → its [sep] *)
  let line = ref 1 and col = ref 1 in
  let chunk_line = ref 1 and chunk_col = ref 1 in
  let take_sep () = let s = Buffer.contents ws in Buffer.clear ws; s in
  let flush () =
    if Buffer.length buf > 0 then begin
      let raw = Buffer.contents buf in
      out :=
        { k = classify_chunk raw !chunk_line !chunk_col; sep = take_sep (); raw;
          line = !chunk_line; src } :: !out;
      Buffer.clear buf
    end
  in
  let i = ref 0 in
  while !i < n do
    let c = text.[!i] in
    (match c with
     | '\n' ->
       flush ();
       out := { k = TNL; sep = take_sep (); raw = "\n"; line = !line; src } :: !out;
       incr line; col := 0 (* reset; the trailing [incr col] makes the next line start at 1 *)
     | ' ' | '\t' | '\r' -> flush (); Buffer.add_char ws c
     | '/' when !i + 1 < n && text.[!i + 1] = '/' ->
       (* `//` comment to end of line: skip, but leave the '\n' for the next iteration.
          `;` is free for the grammar (statement separator); `/*` is untouched — it needs a
          second '/' to trigger here, so the quote-based comment macro still sees its tokens.
          INVARIANT (relied on downstream): [sep] is whitespace and nothing else. The comment
          text is dropped here, and the run restarts after it — so a token's [sep] never carries
          a single character of comment. *)
       flush ();
       ignore (take_sep ());
       while !i + 1 < n && text.[!i + 1] <> '\n' do incr i; incr col done
     | _ ->
       if Buffer.length buf = 0 then begin chunk_line := !line; chunk_col := !col end;
       Buffer.add_char buf c);
    incr i;
    incr col
  done;
  flush ();
  Array.of_list (List.rev !out)
