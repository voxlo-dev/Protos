(* Tokenizer — see docs/architecture.md, "Tokenizer".
   Purely lexical (konzept §1.3): where a unit ends is [Parse.parse_unit]'s question, and the
   newline is an ordinary [TNL] token (ADR 0079). *)

open Types

(* --- token classification (fixed, lexical) --------------------------------- *)

(* Heads that open an `_end`-closed block, for whoever balances `_end` over raw tokens
   ([Parse.capture_build], [Parse.is_whole_macro], the REPL). Not a delimiter table (ADR 0080):
   the core's reserved words, which may be lexical. *)
let is_end_opener = function
  | "_macro" | "_pattern" | "_opt" | "_rep" | "_alt" | "_quote" -> true
  | _ -> false

(* --- tokenizer ------------------------------------------------------------- *)

(* The tokenizer knows whitespace, character classes and the extent of a digit-led literal; every
   literal form beyond `digit+` is grammar (`_lead`, ADR 0123/0124), comments too (T-008).
   INVARIANT (relied on by [Parse.quote_literal]): a token's [sep] is whitespace only. *)

let is_digit c = c >= '0' && c <= '9'

(* The one number the kernel reads: `digit+`, as an int. Overflow and every other chunk are words —
   never an error, the tokenizer cannot fail. *)
let num_of_chunk (s : string) : num option =
  if s <> "" && String.for_all is_digit s then Option.map (fun i -> Int i) (int_of_string_opt s)
  else None

(* A number if the chunk matches the form above, otherwise a word. Total: the tokenizer cannot
   fail (konzept §1.3). *)
let classify_chunk chunk : tkind =
  match num_of_chunk chunk with Some n -> TNum n | None -> TWord chunk

let is_space c = c = ' ' || c = '\t' || c = '\r' || c = '\n'

(* End of the digit-led literal starting at [start] (ADR 0123): a [CWord] run, then a `.` before a
   digit while the chunk is still decimal, then a sign after a final `e`/`E` while the chunk before
   it is a decimal mantissa — each followed by its own [CWord] run. So `3.14`, `1e-5`, `0x_FF` hold
   together under groups that would split them, while `1..10`, `3-1` and `0x1e-5` split. *)
let literal_end (text : string) (start : int) (word_run : int -> int) : int =
  let n = String.length text in
  let only ok a b = let r = ref true in for k = a to b - 1 do if not (ok text.[k]) then r := false done; !r in
  let digit_or_sep c = is_digit c || c = '_' in
  let dots a b = let d = ref 0 in for k = a to b - 1 do if text.[k] = '.' then incr d done; !d in
  let e = word_run start in
  let e =
    if e + 1 < n && text.[e] = '.' && is_digit text.[e + 1] && only digit_or_sep start e
    then word_run (e + 1) else e
  in
  if e + 1 < n && (text.[e] = '+' || text.[e] = '-') && is_digit text.[e + 1]
     && e - 1 > start && (text.[e - 1] = 'e' || text.[e - 1] = 'E')
     && only (fun c -> digit_or_sep c || c = '.') start (e - 1) && dots start (e - 1) <= 1
  then word_run (e + 1) else e

(* Chunking (konzept §1.3): whitespace and newlines split; every other character has a class
   from [classes], and a token is a maximal run of [CWord]s, or of [CJoin]s of one group; a
   [CSingle] is a token of its own. A [CWord] digit at a token's start takes the literal extent
   ([literal_end]); the chunk is a [TNum] only when it is `digit+`.
   Without [classes] every character is a [CWord]: chunks are whitespace-separated runs. *)
let tokenize ?(src = "") ?(line = 1) ?(classes = fun _ -> CWord) (text : string) : tok array =
  let n = String.length text in
  let out = ref [] in
  let ws = Buffer.create 8 in (* whitespace seen since the last emitted token → its [sep] *)
  let line = ref line in
  let take_sep () = let s = Buffer.contents ws in Buffer.clear ws; s in
  let emit k raw l = out := { k; sep = take_sep (); raw; line = l; src } :: !out in
  (* class and byte length of the character at [j] *)
  let cls_at j =
    let d = String.get_utf_8_uchar text j in
    (classes (Uchar.to_int (Uchar.utf_decode_uchar d)), Uchar.utf_decode_length d)
  in
  let i = ref 0 in
  while !i < n do
    let c = text.[!i] in
    if c = '\n' then begin
      emit TNL "
" !line; incr line; incr i
    end else if is_space c then begin
      Buffer.add_char ws c; incr i
    end else begin
      let start = !i in
      let word_run j =
        let j = ref j and go = ref true in
        while !go && !j < n && not (is_space text.[!j]) do
          let cl, l = cls_at !j in
          if cl = CWord then j := !j + l else go := false
        done;
        !j
      in
      let munched =
        if is_digit c && fst (cls_at start) = CWord then begin
          let p = literal_end text start word_run in
          let raw = String.sub text start (p - start) in
          emit (classify_chunk raw) raw !line; i := p; true
        end else false
      in
      if not munched then begin
        let cl0, l0 = cls_at start in
        let j = ref (start + l0) in
        (match cl0 with
         | CSingle -> ()
         | CWord | CJoin _ ->
           let continue = ref true in
           while !continue && !j < n && not (is_space text.[!j]) do
             let cl, l = cls_at !j in
             if cl = cl0 then j := !j + l else continue := false
           done);
        let raw = String.sub text start (!j - start) in
        emit (classify_chunk raw) raw !line;
        i := !j
      end
    end
  done;
  Array.of_list (List.rev !out)
