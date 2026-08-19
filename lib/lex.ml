(* Tokenizer, Segmentierung, Pre-Scan (Unit-Grenzen, Top-Labels) — spec-interpreter1.md §3.
   Purely lexical: no grammar is consulted (konzept §1.3). The same [segment] function serves
   both the top-level source and macro bodies (§5, "eine Funktion, zwei Aufrufer"). *)

open Types

(* --- token classification (fixed, lexical) --------------------------------- *)

(* Core-op arity for self-segmentation (§3.1). The meta heads (_macro/_pattern/_rule/
   _ruleright/_word/_bind) are not here — a unit with such a head runs to end-of-line (or is a
   balanced block). The loop ops are arity-2 like the branches they replaced; their second
   operand is usually an inline `_macro … _end`, which [consume_arg] skips as a block. *)
let core_arity = function
  | "_store" -> Some 2
  | "_del" -> Some 1
  | "_add" | "_sub" | "_mul" | "_div" | "_mod"
  | "_and" | "_or" | "_xor"
  | "_whilenot0" | "_whileneg" -> Some 2
  | "_exec" | "_print" | "_input" | "_len" -> Some 1
  | "_nth" | "_append" | "_read" | "_write" -> Some 2
  | "_setnth" -> Some 3
  | "_typeof" -> Some 2
  | _ -> None

(* Operand keywords that grab exactly one following token as part of a single argument.
   `_float`/`_int` are coercions, not units (ADR 0042): they only ever appear here. *)
let is_operand_kw = function
  | "_get" | "_bind" | "_bindkey" | "_bindmacro" | "_bindchar" | "_binddefer"
  | "_word" | "_float" | "_int" -> true
  | _ -> false

(* Heads that open an _end-balanced block (§1.4). *)
let is_block_opener = function "_macro" | "_pattern" -> true | _ -> false

(* Heads whose `_end` must be balanced when scanning for a block's extent. Superset of
   [is_block_opener]: `_opt`/`_rep`/`_quote` are pattern-internal `_end`-closed sub-patterns (not
   standalone values/units), so segmentation must count them to find the enclosing `_end`. *)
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

(* --- unit extent (pure, index-based) ---------------------------------------- *)

let word (toks : tok array) n j =
  if j < n then match toks.(j).k with TWord w -> Some w | TNum _ | TNL -> None else None

(* skip a balanced _macro/_pattern block starting at j (toks.(j) is the opener) → index past _end *)
let skip_block (toks : tok array) n j =
  let bal = ref 0 in
  let k = ref j in
  let stop = ref false in
  while (not !stop) && !k < n do
    (match toks.(!k).k with
     | TWord w when is_end_opener w -> incr bal
     | TWord "_end" -> decr bal
     | TWord _ | TNum _ | TNL -> ());
    incr k;
    if !bal = 0 then stop := true
  done;
  if not !stop then raise (ParseError "unterminated _macro/_pattern block");
  !k

(* consume one core-op argument starting at j → index past it *)
let consume_arg toks n j =
  match word toks n j with
  | Some w when is_block_opener w -> skip_block toks n j
  | Some w when is_operand_kw w -> j + 2 (* keyword + 1 token *)
  | Some _ | None -> j + 1

(* consume a unit that runs to end-of-line at balance 0 (§3.1), starting at j → exclusive end.
   TNL inside a block (balance > 0) is kept; the terminating balance-0 TNL is excluded.

   An `_end` at balance 0 closes nothing and is reported HERE, at the token itself. Letting the
   balance go negative would silence the end-of-line stop for the rest of the stream: the unit
   would swallow every following line and the error would surface much later, pointing at
   whatever that garbage unit failed on — never at the stray `_end`. The counterpart of
   [skip_block]'s "unterminated block". *)
let consume_to_eol (toks : tok array) n j =
  let bal = ref 0 in
  let k = ref j in
  let stop = ref false in
  while (not !stop) && !k < n do
    (match toks.(!k).k with
     | TNL when !bal = 0 -> stop := true
     | TNL -> incr k
     | TWord w when is_end_opener w -> incr bal; incr k
     | TWord "_end" when !bal = 0 ->
         raise (ParseError (Printf.sprintf "unexpected %s: no _macro/_pattern/_opt/_rep/_quote \
                                            is open here" (describe_tok toks.(!k))))
     | TWord "_end" -> decr bal; incr k
     | TWord _ | TNum _ -> incr k)
  done;
  !k

(* --- segmentation ----------------------------------------------------------- *)

(* A pull cursor over a token stream. Units come out one at a time, *at the moment they are
   asked for* — so the caller may run unit i before unit i+1's extent is even computed. That is
   the whole point (ADR 0033, on 0028): with no jump able to target a unit index (decisions 0024–0027,
   0030), nothing needs the unit table up front any more, and grammar-dependent boundaries
   become possible. The cursor itself is still purely lexical today (konzept §1.3) — this change
   moves *when* boundaries are decided, not *what* decides them. *)
type cursor = { toks : tok array; mutable at : int }

let cursor (toks : tok array) : cursor = { toks; at = 0 }

(* Next unit, or None at end of stream. TNL are dropped between units but retained *inside*
   _macro / _pattern blocks, so a raw [macro.toks] slice keeps the line boundaries its lazy body
   segmentation needs (§5). Raises ParseError on an unterminated block. *)
let next_unit (c : cursor) : tok array option =
  let toks = c.toks in
  let n = Array.length toks in
  while c.at < n && (match toks.(c.at).k with TNL -> true | TWord _ | TNum _ -> false) do
    c.at <- c.at + 1 (* unit separator; empty units dropped *)
  done;
  if c.at >= n then None
  else
    let i = c.at in
    let j =
      match toks.(i).k with
      | TWord w -> (
          match core_arity w with
          | Some a ->
              let j = ref (i + 1) in
              for _ = 1 to a do j := consume_arg toks n !j done;
              !j
          | None -> if is_block_opener w then skip_block toks n i else consume_to_eol toks n i)
      (* number-headed unit (e.g. a bare `5` expression) → to end of line *)
      | TNum _ -> consume_to_eol toks n i
      | TNL -> raise (ParseError "internal: the separator skip above rules this out")
    in
    c.at <- j;
    Some (Array.sub toks i (j - i))

(* Drain a cursor: the eager form, still used for macro bodies (§5.2, one parse cached in the
   value) and by the tests that assert unit boundaries directly. *)
let segment (toks : tok array) : tok array array =
  let c = cursor toks in
  let units = ref [] in
  let rec go () =
    match next_unit c with
    | Some u -> units := u :: !units; go ()
    | None -> ()
  in
  go ();
  Array.of_list (List.rev !units)
