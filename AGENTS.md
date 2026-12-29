# Repository Guide (home-config-ci)

## Purpose
Public GitHub Actions runner for the private `khaalidrafi/home-config` repo,
because the private repo's Actions minutes are blocked by the account spending
limit while public repos run Actions without that cap.

## Layout
- `.github/workflows/home-config.yml` — `workflow_dispatch` only; checks out
  `khaalidrafi/home-config` with the `HOME_CONFIG_TOKEN` Actions secret,
  installs Guix (using the install-guix action from the checked-out private
  repo), stages empty placeholders for the local-only submodules, and runs
  the dry-run home evaluation (or the full build when `full_build` is true).

## Invariants
- Never commit secrets or private source here; the token lives only in
  repository Actions secrets.
- Every submodule in home-config is local-only (custom suckless commits and
  the secret-tracking `dotfiles`); CI stages empty placeholders for them.
- The Guix channel list here must stay in sync with
  `khaalidrafi/home-config/.github/workflows/home-config.yml`.
