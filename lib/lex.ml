(* Tokenizer — see docs/architecture.md, "Tokenizer".
   Purely lexical (behaviour/machine.md, Tokens): where a unit ends is [Parse.parse_unit]'s question, and the
   newline is an ordinary [TNL] token (ADR 0079). *)

open Types

(* --- token classification (fixed, lexical) --------------------------------- *)

(* Heads that open an `_end`-closed block, for whoever balances `_end` over raw tokens
   ([Parse.body_slice], [Parse.is_whole_macro], the REPL). Not a delimiter table (ADR 0080):
   the core's reserved words, which may be lexical. *)
let is_end_opener = function
  | "_macro" | "_pattern" | "_opt" | "_rep" | "_alt" -> true
  | _ -> false


(* The tokenizer knows whitespace and the extent of a chunk; every character class and literal form
   is a lexical rule (ADR 0129/0132), comments too (T-008).
   A token's [sep] is whitespace and trivia text (T-062). *)

let is_digit c = c >= '0' && c <= '9'

(* The one number the kernel reads: `digit+`, as an int. Overflow and every other chunk are words —
   never an error, the tokenizer cannot fail. *)
let num_of_chunk (s : string) : num option =
  if s <> "" && String.for_all is_digit s then Option.map (fun i -> Int i) (int_of_string_opt s)
  else None

(* A number if the chunk matches the form above, otherwise a word. Total: the tokenizer cannot
   fail (behaviour/machine.md, Tokens). *)
let classify_chunk chunk : tkind =
  match num_of_chunk chunk with Some n -> TNum n | None -> TWord chunk

let is_space c = c = ' ' || c = '\t' || c = '\r' || c = '\n'

(* Caps are an assoc list, newest binding first; a capture not taken stays unbound until the end,
   where it reads [None]. *)
type state = int * (string * string option) list

let decode text i =
  let d = String.get_utf_8_uchar text i in
  (Uchar.to_int (Uchar.utf_decode_uchar d), Uchar.utf_decode_length d)

(* The first-char set of a pattern (T-113): the codepoints a non-empty match can start with. A
   nullable element ([LOpt], [LRep], an anchor, a nullable [LCap] or [LAlt]) unions with what follows;
   [LTill] and a negated class are [FAny]. Sound by construction: the first char of a non-empty match is
   consumed by the first element that consumes, and every element before it matched empty. *)
let first_of (pat : lexel list) : first =
  let union a b = match a, b with FAny, _ | _, FAny -> FAny | FSet x, FSet y -> FSet (x @ y) in
  (* (set, nullable) of an element and of a sequence *)
  let rec el = function
    | LChars { cs; neg = false } -> (FSet cs, false)
    | LChars { neg = true; _ } | LTill _ -> (FAny, false)
    | LSeq "" -> (FSet [], true)
    | LSeq s -> (FSet [ fst (decode s 0) ], false)
    | LOpt l | LRep l -> (fst (seq l), true)
    | LCap (_, l) -> seq l
    | LAlt bs ->
        List.fold_left
          (fun (f, nl) b -> let f', nl' = seq b in (union f f', nl || nl'))
          (FSet [], false) bs
    | LBol | LEol -> (FSet [], true)
  and seq = function
    | [] -> (FSet [], true)
    | e :: rest ->
        let f, nl = el e in
        if nl then let f', nl' = seq rest in (union f f', nl') else (f, false)
  in
  match fst (seq pat) with FAny -> FAny | FSet cs -> FSet (List.sort_uniq compare cs)

let rec cap_names acc = function
  | LChars _ | LSeq _ | LBol | LEol -> acc
  | LTill l -> List.fold_left cap_names acc l
  | LOpt l | LRep l -> List.fold_left cap_names acc l
  | LAlt bs -> List.fold_left (List.fold_left cap_names) acc bs
  | LCap (n, l) -> List.fold_left cap_names (if List.mem n acc then acc else acc @ [ n ]) l

(* First state per position, in input (priority) order. *)
let dedupe (sts : state list) : state list =
  let seen = Hashtbl.create 8 in
  List.filter (fun ((p, _) : state) -> if Hashtbl.mem seen p then false else (Hashtbl.add seen p (); true)) sts

(* Every end > [start] at which pattern [pat] can match [text] from [start], ascending, each with
   the captures of its preferred path (`_opt` takes, `_rep` greedy, `_alt` first branch; a capture
   not taken is [None]). A position-set simulation, no backtracking (ADR 0133). *)
let matches ?(bol = true) (pat : lexel list) (text : string) (start : int) : (int * (string * string option) list) list =
  let n = String.length text in
  let rec step_all (els : lexel list) (sts : state list) : state list =
    match els with [] -> sts | e :: rest -> step_all rest (dedupe (step e sts))
  and step (e : lexel) (sts : state list) : state list =
    match e with
    | LChars { cs; neg } ->
        List.filter_map
          (fun ((p, c) : state) ->
            if p >= n then None
            else
              let u, len = decode text p in
              let ok = if neg then not (List.mem u cs) && not (u < 128 && is_space (Char.chr u))
                       else List.mem u cs in
              if ok then Some (p + len, c) else None)
          sts
    | LSeq s ->
        let l = String.length s in
        List.filter_map
          (fun ((p, c) : state) -> if p + l <= n && String.sub text p l = s then Some (p + l, c) else None)
          sts
    | LOpt sub -> List.concat_map (fun st -> step_all sub [ st ] @ [ st ]) sts
    | LRep sub ->
        List.concat_map
          (fun ((p0, _) as st : state) ->
            let seen = Hashtbl.create 8 in
            Hashtbl.add seen p0 ();
            let rec grow frontier acc =
              let fresh =
                List.filter
                  (fun ((p, _) : state) -> if Hashtbl.mem seen p then false else (Hashtbl.add seen p (); true))
                  (step_all sub frontier)
              in
              if fresh = [] then acc else grow fresh (fresh @ acc)
            in
            grow [ st ] [ st ])
          sts
    | LAlt bs -> List.concat_map (fun b -> step_all b sts) bs
    | LTill sub ->
        (* first position q >= p where [sub] matches (zero-width ends included); q is the end *)
        List.filter_map
          (fun ((p0, c) : state) ->
            let rec scan q =
              if step_all sub [ (q, c) ] <> [] then Some (q, c)
              else if q >= n then None
              else scan (q + snd (decode text q))
            in
            scan p0)
          sts
    | LBol -> List.filter (fun ((p, _) : state) -> if p = 0 then bol else text.[p - 1] = '\n') sts
    | LEol -> List.filter (fun ((p, _) : state) -> p >= n || text.[p] = '\n') sts
    | LCap (name, sub) ->
        List.concat_map
          (fun ((p, c) : state) ->
            List.map
              (fun ((p', c') : state) -> (p', (name, Some (String.sub text p (p' - p))) :: c'))
              (step_all sub [ (p, c) ]))
          sts
  in
  let names = List.fold_left cap_names [] pat in
  step_all pat [ (start, []) ]
  |> List.filter (fun ((p, _) : state) -> p > start)
  |> List.sort (fun ((a, _) : state) ((b, _) : state) -> compare a b)
  |> List.map (fun ((p, c) : state) ->
         (p, List.map (fun nm -> (nm, match List.assoc_opt nm c with Some v -> v | None -> None)) names))

(* The lexical-rule chunker (behaviour/parsing.md, Lexing; ADR 0132): at each non-whitespace position the longest
   match over [rules] (youngest first) wins, the youngest breaks a tie, the default run of
   non-whitespace characters is the oldest candidate, and a claiming rule owns its positions
   against older rules and the default run. Without [rules] every non-whitespace run is one
   chunk. Total. *)
let tokenize ?(src = "") ?(line = 1) ?(bol = true) ?(rules = []) (text : string) : tok array =
  let n = String.length text in
  (* [can r p]: the char at [p] is in [r]'s first-char set — else [r] has no match at [p] *)
  let can (r : lexrule) : int -> bool =
    match r.lfirst with
    | FAny -> fun _ -> true
    | FSet cs ->
        let ascii = Bytes.make 128 '\000' in
        let wide = List.filter (fun u -> u >= 128) cs in
        List.iter (fun u -> if u < 128 then Bytes.set ascii u '\001') cs;
        fun p ->
          let c = Char.code text.[p] in
          if c < 128 then Bytes.get ascii c = '\001'
          else wide <> [] && List.mem (fst (decode text p)) wide
  in
  let trivia = List.filter (fun r -> r.lkind = Skip) rules in
  let rules = Array.of_list (List.filter (fun r -> r.lkind <> Skip) rules) in
  let nr = Array.length rules in
  let cans = Array.map can rules in
  let trivia = List.map (fun r -> (r, can r)) trivia in
  let claim_memo = Hashtbl.create 16 in
  (* whether claiming rule [j] matches at [p] *)
  let claims_at j p =
    match Hashtbl.find_opt claim_memo (j, p) with
    | Some b -> b
    | None ->
        let b = rules.(j).lkind = Split && cans.(j) p && matches ~bol rules.(j).lpat text p <> [] in
        Hashtbl.add claim_memo (j, p) b; b
  in
  let any_claim p = let rec go j = j < nr && (claims_at j p || go (j + 1)) in go 0 in
  (* end of the longest trivia match at [p], tried before every token rule and cut by no claim *)
  let trivia_memo = Hashtbl.create 16 in
  let trivia_at p =
    match Hashtbl.find_opt trivia_memo p with
    | Some e -> e
    | None ->
        let e =
          List.fold_left
            (fun acc (r, can_r) ->
              match if can_r p then List.rev (matches ~bol r.lpat text p) else [] with
              | (e, _) :: _ when (match acc with Some a -> e > a | None -> true) -> Some e
              | _ -> acc)
            None trivia
        in
        Hashtbl.add trivia_memo p e; e
  in
  let out = ref [] in
  let ws = Buffer.create 8 in (* whitespace seen since the last emitted token → its [sep] *)
  let line = ref line in
  let take_sep () = let s = Buffer.contents ws in Buffer.clear ws; s in
  let emit k raw l hit = out := { k; sep = take_sep (); raw; line = l; src; hit } :: !out in
  let i = ref 0 in
  while !i < n do
    let c = text.[!i] in
    if c = '
' then begin
      emit TNL "
" !line None; incr line; incr i
    end else if is_space c then begin
      Buffer.add_char ws c; incr i
    end else if trivia_at !i <> None then begin
      let e = Option.get (trivia_at !i) in
      let t = String.sub text !i (e - !i) in
      Buffer.add_string ws t;
      String.iter (fun ch -> if ch = '\n' then incr line) t;
      i := e
    end else begin
      let s = !i in
      (* default run: up to whitespace or the first claimed position past [s] *)
      let dend =
        let j = ref s in
        let stop = ref false in
        while not !stop && !j < n && not (is_space text.[!j]) do
          let _, len = decode text !j in
          j := !j + len;
          if !j < n && not (is_space text.[!j]) && (any_claim !j || trivia_at !j <> None) then stop := true
        done;
        if any_claim s then s else min !j n
      in
      (* best rule candidate: (end, index, caps); longest, then youngest *)
      let best = ref None in
      for r = 0 to nr - 1 do
        let ms = if cans.(r) s then matches ~bol rules.(r).lpat text s else [] in
        if ms <> [] then begin
          let maxe = fst (List.nth ms (List.length ms - 1)) in
          let cut =
            let rec scan p =
              if p >= maxe then None
              else
                let rec younger j = j < r && (claims_at j p || younger (j + 1)) in
                if younger 0 then Some p else scan (p + snd (decode text p))
            in
            scan s
          in
          let ok = match cut with None -> ms | Some p -> List.filter (fun (e, _) -> e <= p) ms in
          match List.rev ok with
          | [] -> ()
          | (e, caps) :: _ ->
              (match !best with
               | Some (be, _, _) when be >= e -> ()
               | Some _ | None -> best := Some (e, r, caps))
        end
      done;
      let e, hit =
        match !best with
        | Some (e, r, caps) when e >= dend ->
            (e, (match rules.(r).action with Nil -> None | _ -> Some { lr = rules.(r); caps }))
        | Some _ | None -> (dend, None)
      in
      let raw = String.sub text s (e - s) in
      emit (classify_chunk raw) raw !line hit;
      String.iter (fun ch -> if ch = '
' then incr line) raw;
      i := e
    end
  done;
  Array.of_list (List.rev !out)
