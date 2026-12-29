# HUMANS.md

`home-config-ci` is a public wrapper repo so GitHub Actions can run CI for the
private `khaalidrafi/home-config` repository.

## Mental model

- GitHub Actions on private repos is blocked by the account billing/spending
  limit; public repos have free Actions minutes.
- The workflow runs on `workflow_dispatch` only, so the public repo cannot be
  abused by random PRs.
- It checks out `khaalidrafi/home-config` at the requested ref using the
  `HOME_CONFIG_TOKEN` secret, then reuses the private repo's own
  `.github/actions/install-guix` action and runs the same Guix validation as
  home-config's own workflow.

## Data flow

1. Dispatch `home-config.yml` with `ref` (default `ai/main`) and optional
   `full_build`.
2. `actions/checkout` clones the private repo into `home-config/` using
   `HOME_CONFIG_TOKEN`.
3. `home-config/.github/actions/install-guix` installs Guix and pulls the
   sensible channels.
4. All submodules are local-only (custom suckless commits/config.h and the
   secret-tracking `dotfiles`), so empty placeholder directories are staged
   for local-file hashing during dry-run evaluation.
5. `guix home build --dry-run --no-substitutes --no-grafts` validates the
   configuration; with `full_build=true`, `guix home build` runs instead.

## Gotchas

- The `HOME_CONFIG_TOKEN` secret must be a token that can read
  `khaalidrafi/home-config`; rotating it requires updating the repository
  secret.
- Keep the channel list in sync with home-config's workflow.
