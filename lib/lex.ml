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

(* Whitespace is the only thing this tokenizer knows about besides chunks (T-008): the `//`
   branch is gone, and a line comment is an ordinary rule in `examples/proscript.prs` —
   `_quote _word // _bind C EOL _end`, closable on the newline terminal because ADR 0079 stopped
   the segmenter from cutting the unit there first.
   INVARIANT (relied on downstream, e.g. [Parse.quote_literal]): a token's [sep] is whitespace
   and nothing else. It holds trivially now — nothing else is ever skipped. *)

let is_digit c = c >= '0' && c <= '9'
let is_hexdigit c = is_digit c || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')

(* The Protos number form, spelled out and matched over the WHOLE chunk (T-012, konzept §1.3):

     number := '0' ('x' | 'X') hexdigit+
             | digit+ ( '.' digit+ )? ( ('e' | 'E') ('+' | '-')? digit+ )?

   A digit-initial chunk that does not match is a WORD, not an error. It used to be fatal —
   classification read the first character and then insisted — which made `0044)` inside a
   comment kill the load, and that stopped being a curiosity when T-008 made comment text
   ordinary tokens.

   No fallback-by-exception: "try [int_of_string], catch [Failure]" would define the number/word
   boundary as whatever the OCaml runtime happens to accept (`int_of_string "1_000"` = 1000),
   which is neither ours nor specifiable. The one thing still delegated is the conversion itself,
   and an overflowing literal that matched the grammar falls back to a word rather than raising —
   the only case where the two disagree. *)
let num_of_chunk (s : string) : num option =
  let n = String.length s in
  if n = 0 || not (is_digit s.[0]) then None
  else if n >= 3 && s.[0] = '0' && (s.[1] = 'x' || s.[1] = 'X') then begin
    let ok = ref true in
    for k = 2 to n - 1 do if not (is_hexdigit s.[k]) then ok := false done;
    if !ok then Option.map (fun i -> Int i) (int_of_string_opt s) else None
  end
  else begin
    let i = ref 0 in
    let digits () = let start = !i in
      while !i < n && is_digit s.[!i] do incr i done;
      !i > start
    in
    let ok = ref (digits ()) and isflt = ref false in
    if !ok && !i < n && s.[!i] = '.' then begin
      incr i; isflt := true; ok := digits ()
    end;
    if !ok && !i < n && (s.[!i] = 'e' || s.[!i] = 'E') then begin
      incr i; isflt := true;
      if !i < n && (s.[!i] = '+' || s.[!i] = '-') then incr i;
      ok := digits ()
    end;
    if not (!ok && !i = n) then None
    else if !isflt then Option.map (fun f -> Flt f) (float_of_string_opt s)
    else Option.map (fun i -> Int i) (int_of_string_opt s)
  end

(* Classify a whitespace-delimited chunk: a number if it matches the form above, otherwise a
   word. Total — this tokenizer cannot fail, which is konzept §1.3's own claim that whitespace
   chunking is the only hard layer. [LexError] survives in the §10 taxonomy with nothing left to
   raise it. *)
let classify_chunk chunk : tkind =
  match num_of_chunk chunk with Some n -> TNum n | None -> TWord chunk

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
        { k = classify_chunk raw; sep = take_sep (); raw;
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
     | _ ->
       if Buffer.length buf = 0 then begin chunk_line := !line; chunk_col := !col end;
       Buffer.add_char buf c);
    incr i;
    incr col
  done;
  flush ();
  Array.of_list (List.rev !out)
