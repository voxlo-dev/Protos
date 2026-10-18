# T-005 — Collapse the `body` record (housekeeping)

- **Summary:** `type body = { units : node array }` is a one-field record; collapse it to the bare array, or close the ticket if `T-004` gives it real fields
- **Category:** chore
- **Importance:** low
- **Effort:** XS
- **Depends on:** `T-004`

## Why

Collapsing a one-field record is trivial — and pointless to do now: if `T-004` ever lands,
`body` becomes a cursor with more fields and the collapse is undone.

This ticket exists so nobody "cleans it up" in isolation.

## What

After `T-004` is settled either way, collapse `body` to the bare `node array` — or close
this ticket because `T-004` gave the record real fields.

## Links

Old `docs/backlog.md` item 5 ("BACKLOG 5").
