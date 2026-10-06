# T-035 — Comments in `lib/` and `bin/` describe a system that no longer exists

<!-- Template: ~/.agents/skills/shape/templates/TICKET_TEMPLATE.md -->

- **Summary:** Source comments assert removed mechanisms as fact, narrate history, and run to essay length — correct them, strip the history, and move the long explanations to `docs/`
- **Category:** chore
- **Importance:** medium
- **Effort:** M
- **Depends on:** none

## Why

The code moved faster than its comments, and the comments recorded the moves. Three kinds of
problem, and the first one is caused by the second:

- **False statements.** `parse.ml`'s `parse_pattern_block` comment says a segmenter retains `TNL`
  and that `nud` raises on it — there is no segmenter, and `nud` skips a newline. `grammar.ml`
  justifies non-negative precedences with `Build.read_int`, which is gone, and the claim itself
  no longer holds. `types.ml` says segmentation strips `TNL`, that a pattern body is read by
  Build's meta cursor, and that `slot.collect` is a dead field — none true. `walk_rep` cites
  `build_pattern`; `lex.ml` points to an architecture section ("Lexer & pre-scan") that is now
  called "Tokenizer"; `build.ml` mentions lazy segmentation.
- **History instead of state.** "no longer decides", "used to live in [Lex]", "used to be the stdin
  op", "now lives in types.ml", "is gone with [UCore]", "runs no cursor … any more" — the
  workspace rule is *present state only*. Every one of these is a sentence that goes stale on the
  next change, which is how the false statements above came about.
- **Essays.** Several comments run 14–30 lines (`types.ml`'s `tok`, `eval.ml`'s `drive_located`,
  `parse.ml`'s `pstate` and `parse_unit`). The rule is one level above the code; anything over
  ~5 lines belongs in `docs/` with a one-line pointer.

## What

- Every comment in `lib/` and `bin/` describes the code as it is; the false ones above are
  corrected.
- No history narration. ADR numbers stay as pointers — they are where the history lives.
- Explanations over ~5 lines move to `docs/architecture.md` or `docs/dev.md`, each replaced by a
  one-line pointer; nothing durable is lost in the move.
- No behaviour change: suite and corpus green, no re-bless.

## Links

Found in the 2026-10-06 whole-project review. Global `AGENTS.md`, Code style ("Present state
only", "Comments sit one level above the code"). The negative-precedence *code* fix is not part
of this ticket — it is done directly in the minimal workflow; this ticket only fixes the comment.
