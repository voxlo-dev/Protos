(* Tokenizer — see docs/architecture.md, "Tokenizer".
   Purely lexical (konzept §1.3): where a unit ends is [Parse.parse_unit]'s question, and the
   newline is an ordinary [TNL] token (ADR 0079). *)

open Types

(* --- token classification (fixed, lexical) --------------------------------- *)

(* Heads that open an `_end`-closed block, for whoever balances `_end` over raw tokens
   ([Parse.capture_build], [Parse.is_whole_macro], the REPL). Not a delimiter table (ADR 0080):
   the core's reserved words, which may be lexical. *)
let is_end_opener = function
  | "_macro" | "_pattern" | "_opt" | "_rep" | "_alt" | "_quote" | "_cap" -> true
  | _ -> false


(* The tokenizer knows whitespace and the extent of a chunk; every character class and literal form
   is a lexical rule (ADR 0129/0132), comments too (T-008).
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

(* Every end > [start] at which pattern [pat] can match [text] from [start], ascending, each with
   the captures of its preferred path (`_opt` takes, `_rep` greedy, `_alt` first branch; a capture
   not taken is [None]). A position-set simulation, no backtracking (ADR 0133). *)
let matches (_pat : lexel list) (_text : string) (_start : int) : (int * (string * string option) list) list =
  failwith "not implemented"

(* The lexical-rule chunker (konzept §1.3, ADR 0132): at each non-whitespace position the longest
   match over [rules] (youngest first) wins, the youngest breaks a tie, the default run of
   non-whitespace characters is the oldest candidate, and a claiming rule owns its positions
   against older rules and the default run. Without [rules] every non-whitespace run is one
   chunk. Total. *)
let tokenize ?(src = "") ?(line = 1) ?(rules = []) (text : string) : tok array =
  if rules <> [] then failwith "not implemented";
  let n = String.length text in
  let out = ref [] in
  let ws = Buffer.create 8 in (* whitespace seen since the last emitted token → its [sep] *)
  let line = ref line in
  let take_sep () = let s = Buffer.contents ws in Buffer.clear ws; s in
  let emit k raw l = out := { k; sep = take_sep (); raw; line = l; src; hit = None } :: !out in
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
      let j = ref start in
      while !j < n && not (is_space text.[!j]) do incr j done;
      let raw = String.sub text start (!j - start) in
      emit (classify_chunk raw) raw !line;
      i := !j
    end
  done;
  Array.of_list (List.rev !out)
