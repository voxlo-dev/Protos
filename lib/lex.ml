(* Tokenizer, Segmentierung, Pre-Scan (Unit-Grenzen, Top-Labels) — spec-interpreter1.md §3.
   Purely lexical: no grammar is consulted (konzept §1.3). The same [segment] function serves
   both the top-level source and macro bodies (§5, "eine Funktion, zwei Aufrufer"). *)

open Types

(* --- token classification (fixed, lexical) --------------------------------- *)

(* Core-op arity for self-segmentation (§3.1). [_label] is arity-1 but handled separately
   (it dispatches to ULabel, not UCore). The meta heads (_macro/_pattern/_expr/_exprright/
   _t/_nt) are not here — a unit with such a head runs to end-of-line (or is a balanced block). *)
let core_arity = function
  | "_store" -> Some 2
  | "_delete" -> Some 1
  | "_add" | "_addf" | "_sub" | "_subf" | "_mul" | "_mulf" | "_div" | "_divf" | "_mod"
  | "_and" | "_or" | "_xor"
  | "_brz" | "_brlz" -> Some 2
  | "_exec" | "_print" | "_read" -> Some 1
  | _ -> None

(* Operand keywords that grab exactly one following token as part of a single argument. *)
let is_operand_kw = function "_get" | "_nt" | "_t" -> true | _ -> false

(* Heads that open an _end-balanced block (§1.4). *)
let is_block_opener = function "_macro" | "_pattern" -> true | _ -> false

(* Heads whose `_end` must be balanced when scanning for a block's extent. Superset of
   [is_block_opener]: `_opt`/`_rep` are pattern-internal `_end`-closed sub-patterns (not
   standalone values/units), so segmentation must count them to find the enclosing `_end`. *)
let is_end_opener = function "_macro" | "_pattern" | "_opt" | "_rep" -> true | _ -> false

(* --- tokenizer ------------------------------------------------------------- *)

let is_digit c = c >= '0' && c <= '9'

(* Classify a whitespace-delimited chunk. First char a digit ⇒ number (sign is a separate NEG
   token, konzept §1.3); otherwise a word. Malformed numbers raise LexError with position. *)
let classify_chunk chunk line col =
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

let tokenize (src : string) : tok array =
  let n = String.length src in
  let out = ref [] in
  let buf = Buffer.create 32 in
  let line = ref 1 and col = ref 1 in
  let chunk_line = ref 1 and chunk_col = ref 1 in
  let flush () =
    if Buffer.length buf > 0 then begin
      out := classify_chunk (Buffer.contents buf) !chunk_line !chunk_col :: !out;
      Buffer.clear buf
    end
  in
  let i = ref 0 in
  while !i < n do
    let c = src.[!i] in
    (match c with
     | '\n' ->
       flush ();
       out := TNL :: !out;
       incr line; col := 0 (* reset; the trailing [incr col] makes the next line start at 1 *)
     | ' ' | '\t' | '\r' -> flush ()
     | ';' ->
       (* comment to end of line: skip, but leave the '\n' for the next iteration *)
       flush ();
       while !i + 1 < n && src.[!i + 1] <> '\n' do incr i; incr col done
     | _ ->
       if Buffer.length buf = 0 then begin chunk_line := !line; chunk_col := !col end;
       Buffer.add_char buf c);
    incr i;
    incr col
  done;
  flush ();
  Array.of_list (List.rev !out)

(* --- segmentation + label table -------------------------------------------- *)

(* Split a token stream (with TNL markers) into units, plus the label table (head = _label →
   name → unit index). TNL are dropped from single-line units but retained *inside* _macro /
   _pattern blocks, so a raw [macro.toks] slice keeps the line boundaries its lazy body
   segmentation needs (§5). Raises ParseError on a duplicate label or unterminated block. *)
let segment (toks : tok array) : tok array array * int StrMap.t =
  let n = Array.length toks in
  let word j = if j < n then match toks.(j) with TWord w -> Some w | _ -> None else None in
  (* skip a balanced _macro/_pattern block starting at j (toks.(j) is the opener) → index past _end *)
  let skip_block j =
    let bal = ref 0 in
    let k = ref j in
    let stop = ref false in
    while (not !stop) && !k < n do
      (match toks.(!k) with
       | TWord w when is_end_opener w -> incr bal
       | TWord "_end" -> decr bal
       | _ -> ());
      incr k;
      if !bal = 0 then stop := true
    done;
    if not !stop then raise (ParseError "unterminated _macro/_pattern block");
    !k
  in
  (* consume one core-op argument starting at j → index past it *)
  let consume_arg j =
    match word j with
    | Some w when is_block_opener w -> skip_block j
    | Some w when is_operand_kw w -> j + 2 (* keyword + 1 token *)
    | _ -> j + 1
  in
  (* consume a unit that runs to end-of-line at balance 0 (§3.1), starting at j → exclusive end.
     TNL inside a block (balance > 0) is kept; the terminating balance-0 TNL is excluded. *)
  let consume_to_eol j =
    let bal = ref 0 in
    let k = ref j in
    let stop = ref false in
    while (not !stop) && !k < n do
      (match toks.(!k) with
       | TNL when !bal = 0 -> stop := true
       | TNL -> incr k
       | TWord w when is_end_opener w -> incr bal; incr k
       | TWord "_end" -> decr bal; incr k
       | _ -> incr k)
    done;
    !k
  in
  let units = ref [] and labels = ref StrMap.empty and idx = ref 0 in
  let emit lo hi =
    units := Array.sub toks lo (hi - lo) :: !units;
    incr idx
  in
  let i = ref 0 in
  while !i < n do
    match toks.(!i) with
    | TNL -> incr i (* unit separator; empty units dropped *)
    | TWord "_label" ->
      (match word (!i + 1) with
       | None -> raise (ParseError "_label: expected a name")
       | Some name ->
         if StrMap.mem name !labels then
           raise (ParseError (Printf.sprintf "duplicate label %S" name));
         labels := StrMap.add name !idx !labels;
         emit !i (!i + 2);
         i := !i + 2)
    | TWord w ->
      (match core_arity w with
       | Some a ->
         let j = ref (!i + 1) in
         for _ = 1 to a do j := consume_arg !j done;
         emit !i !j;
         i := !j
       | None when is_block_opener w ->
         let j = skip_block !i in
         emit !i j;
         i := j
       | None ->
         let j = consume_to_eol !i in
         emit !i j;
         i := j)
    | TNum _ ->
      (* number-headed unit (e.g. a bare `5` expression) → to end of line *)
      let j = consume_to_eol !i in
      emit !i j;
      i := j
  done;
  (Array.of_list (List.rev !units), !labels)
