(* Tokenizer — see docs/architecture.md, "Tokenizer".
   Purely lexical (konzept §1.3): where a unit ends is [Parse.parse_unit]'s question, and the
   newline is an ordinary [TNL] token (ADR 0079). *)

open Types

(* --- token classification (fixed, lexical) --------------------------------- *)

(* Heads that open an `_end`-closed block, for whoever balances `_end` over raw tokens
   ([Parse.capture_build], [Parse.is_whole_macro], the REPL). Not a delimiter table (ADR 0080):
   the core's reserved words, which may be lexical. *)
let is_end_opener = function
  | "_macro" | "_pattern" | "_opt" | "_rep" | "_quote" -> true
  | _ -> false

(* --- tokenizer ------------------------------------------------------------- *)

(* The tokenizer knows whitespace, character classes and numbers — comments are grammar rules (T-008).
   INVARIANT (relied on by [Parse.quote_literal]): a token's [sep] is whitespace only. *)

let is_digit c = c >= '0' && c <= '9'
let is_hexdigit c = is_digit c || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')

(* The Protos number form, spelled out and matched over a whole chunk or a number prefix (T-012, konzept §1.3):

     number := '0' ('x' | 'X') hexdigit+
             | digit+ ( '.' digit+ )? ( ('e' | 'E') ('+' | '-')? digit+ )?

   A chunk that does not match is a WORD, never an error (comment text is ordinary tokens). The
   form is matched here rather than by trying [int_of_string], which accepts more (`1_000`); only
   the conversion is delegated, and an overflowing literal falls back to a word. *)
let num_of_chunk (s : string) : num option =
  let n = String.length s in
  if n = 0 || not (is_digit s.[0]) then None
  else if n >= 3 && s.[0] = '0' && (s.[1] = 'x' || s.[1] = 'X') then begin
    let ok = ref true in
    for k = 2 to n - 1 do if not (is_hexdigit s.[k]) then ok := false done;
    (* OCaml reads hex as unsigned and wraps values above [max_int] to negative — overflow too *)
    if !ok then
      match int_of_string_opt s with Some i when i >= 0 -> Some (Int i) | Some _ | None -> None
    else None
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

(* A number if the chunk matches the form above, otherwise a word. Total: the tokenizer cannot
   fail (konzept §1.3). *)
let classify_chunk chunk : tkind =
  match num_of_chunk chunk with Some n -> TNum n | None -> TWord chunk

let is_space c = c = ' ' || c = '\t' || c = '\r' || c = '\n'

(* End of the longest number-form prefix of [text] starting at [i] (a digit), or [i] when none. *)
let number_prefix_end (text : string) (i : int) : int =
  let n = String.length text in
  let digits j = let k = ref j in
    while !k < n && is_digit text.[!k] do incr k done; !k in
  if i + 2 < n && text.[i] = '0' && (text.[i + 1] = 'x' || text.[i + 1] = 'X')
     && is_hexdigit text.[i + 2] then begin
    let k = ref (i + 2) in
    while !k < n && is_hexdigit text.[!k] do incr k done;
    !k
  end else begin
    let e = digits i in
    if e = i then i
    else begin
      let e = if e < n && text.[e] = '.' && digits (e + 1) > e + 1 then digits (e + 1) else e in
      if e < n && (text.[e] = 'e' || text.[e] = 'E') then begin
        let s = if e + 1 < n && (text.[e + 1] = '+' || text.[e + 1] = '-') then e + 2 else e + 1 in
        let d = digits s in
        if d > s then d else e
      end else e
    end
  end

(* Chunking (konzept §1.3): whitespace and newlines split; every other character has a class
   from [classes], and a token is a maximal run of [CWord]s, or of [CJoin]s of one group; a
   [CSingle] is a token of its own. A digit at a token's start first takes the longest number
   prefix, which stands as a [TNum] unless a [CWord] follows it (`2nd`, `1e` stay words).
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
      let munched =
        if is_digit c then begin
          let p = number_prefix_end text start in
          let raw = String.sub text start (p - start) in
          match num_of_chunk raw with
          | Some num when p >= n || is_space text.[p] || fst (cls_at p) <> CWord ->
            emit (TNum num) raw !line; i := p; true
          | Some _ | None -> false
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
