# T-002 — EOL loses its privileged status

- **Summary:** A grammar-aware segmenter makes "runs to end of line" a default rather than a law, allowing multi-line expressions and rule definitions
- **Category:** decision
- **Importance:** medium
- **Effort:** M–L
- **Depends on:** `T-001`

## Why

ADR 0021 justified EOL-as-instruction-boundary with `Lbl` holding unit indices and
`_brz`/`#jmp` setting the instruction pointer. That mechanism is gone (ADR 0027 says so in its
own consequences). Nothing structural defends EOL any more.

Deferred because the open question is not *how*, but *what terminates a unit instead*.
Answering it before T-001 fixes how blocks are recognised would be answering it twice.

## What

Decide the replacement unit terminator, then implement it.

**Knock-on:** `tok`'s `TNL` pseudo-token (ADR 0005) exists only to keep line boundaries alive
through raw macro bodies. If EOL stops being load-bearing, `TNL` can shrink or go.

## Links

Old `docs/backlog.md` item 2 ("BACKLOG 2"). ADR 0021, ADR 0027, ADR 0005. Knot: `T-001`,
`T-003`, `T-008`.
