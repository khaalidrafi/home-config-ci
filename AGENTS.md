# Repository Guide (home-config-ci)

## Purpose
Public GitHub Actions runner for the private `khaalidrafi/home-config` repo,
because the private repo's Actions minutes are blocked by the account spending
limit while public repos run Actions without that cap.

## Layout
- `.github/workflows/home-config.yml` — `workflow_dispatch` only; checks out
  `khaalidrafi/home-config` with the `HOME_CONFIG_TOKEN` Actions secret,
  installs Guix (using the install-guix action from the checked-out private
  repo), fetches the public suckless submodules, stages an empty `dotfiles/`
  placeholder, and runs the dry-run home evaluation (or the full build when
  `full_build` is true).

## Invariants
- Never commit secrets or private source here; the token lives only in
  repository Actions secrets.
- `dotfiles/` is a local-only submodule in home-config and tracks machine
  secrets; CI must keep using an empty placeholder for it.
- The Guix channel list here must stay in sync with
  `khaalidrafi/home-config/.github/workflows/home-config.yml`.
