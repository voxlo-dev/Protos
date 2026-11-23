(* The dict defaults (konzept §2, §9.1; ADR 0159): what the interpreter writes before a program runs,
   so the prelude uses them unbound — the constants, and one native macro per δ-op under its
   `__NAME__` (ADR 0161). Every entry point that runs or parses goes through [preload], which also
   guarantees [Native] is linked and has filled the parser's table. *)

open Types

let preload () =
  Eval.store "NIL" Nil;
  (* The newline terminal (ADR 0081): as a pattern element it becomes [PTerm "\n"], a head no
     chunk can spell. Overridable like [NIL]. *)
  Eval.store "EOL" (seq_of_string "\n");
  (* The line-start anchor of lexical patterns: a one-character string no source text holds. *)
  Eval.store "BOL" (seq_of_string Build.bol_string);
  (* The two empty sequences, which hand-written core has no other way to spell. *)
  Eval.store "EMPTY_STRING" (VSeq (TChar, Eval.empty_seq));
  Eval.store "EMPTY_LIST" (VSeq (TNil, Eval.empty_seq));
  (* The tag a kernel error is thrown to, and the one the fallback printer always catches
     (ADR 0166). Overridable like [NIL]. *)
  Eval.store "ERROR" (seq_of_string "ERROR");
  (* No body id is allocated: a native is not built from tokens. *)
  List.iter (fun (p : prim) -> if p.name <> "" then Eval.store p.name (Native p)) Native.all
