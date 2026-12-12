# Release Runbook — Protos

<!-- template: ~/.agents/project_TEMPLATE/docs/release.md -->

## Version

- `dune-project` → `(version x.y.z)`, the one carrier. The tag is `v{x.y.z}`.
- SemVer. While the major is `0`, any release may break programs; `1.0.0` is the first release
  that promises compatibility.

## Targets

1. **GitHub release** of `voxlo-dev/protos`, source only: `gh release create v{x.y.z} --target
   release --notes-file <changelog>`. GitHub attaches the source archives; no binary is built.

### Flow

`main` → push → `git push origin main:release` (first time) → PR `main` → `release`, titled
`Release {x.y.z}`, body = the changelog → merge → `gh release create` from `release`, which creates
the tag.

### CI pipeline

None. The gate is `dune build` and `dune test` run locally on `main` before the PR.

## Environments & data

None. Protos is an interpreter distributed as source; there is no deployment, no production
environment and no persistent state.

### Backup & restore

n/a — no persistent state.

### Migrations

n/a — stateless.

## Security gate

- **Dependencies:** the build needs only OCaml's standard library; `alcotest` is test-only. No
  opam audit tool exists; the check is that `lib/dune` and `bin/dune` name no third-party library
  (`grep -n libraries lib/dune bin/dune`).
- **Secrets:** `gitleaks git --log-opts="<tag>..main"` (whole history for the first release:
  `gitleaks git`); gitleaks 8.18 from apt names the subcommand `detect` instead of `git`, plus `gh api repos/voxlo-dev/protos/secret-scanning/alerts?state=open`.

### Waivers

None.

## Preconditions

- `gh auth status` logged in with push rights on `voxlo-dev/protos`.
- `gitleaks` installed (`winget install Gitleaks.Gitleaks`, on Ubuntu `sudo apt install gitleaks`).
