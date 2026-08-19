# T-005 — Collapse the `body` record (housekeeping)

- **Summary:** `type body = { units : unit_parse array }` is a one-field record; collapsing it to the bare array is trivial and must wait for `T-004`
- **Category:** chore
- **Importance:** low
- **Effort:** XS
- **Depends on:** `T-004`

## Why

Collapsing a one-field record is trivial — and pointless to do now: if `T-004` ever lands,
`body` becomes a cursor with more fields and the collapse is undone.

This ticket exists so nobody "cleans it up" in isolation.

## What

After `T-004` is settled either way, collapse `body` to the bare `unit_parse array` — or close
this ticket because `T-004` gave the record real fields.

## Links

Old `docs/backlog.md` item 5 ("BACKLOG 5").
