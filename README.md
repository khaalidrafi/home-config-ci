# home-config-ci

Public GitHub Actions runner for the private `khaalidrafi/sensible-config` repository.

- **Why public**: the private repository's Actions minutes are blocked by the
  account spending limit; public repositories run Actions without that cap.
- **No secrets or private source committed**: only the workflow and docs live
  here. The `HOME_CONFIG_TOKEN` repository secret (read access to
  `khaalidrafi/sensible-config`) is stored in GitHub Actions secrets.
- **`workflow_dispatch` only**: external pull requests and forks cannot trigger
  a run.
- **Workflow**: `.github/workflows/home-config.yml` checks out
  `khaalidrafi/sensible-config` at the requested ref, installs Guix with the same
  channels as home-config's own CI, stages empty placeholders for the
  local-only submodules, and runs the dry-run evaluation (`full_build=true`
  also runs the full `guix home build`, which needs the real submodule
  sources and is not expected to pass with placeholders).

- **Lab USB workflow**: `.github/workflows/lab-usb.yml` builds a persistent
  12 GiB GPT/UEFI image (`lab-usb-system.scm`, `lab-usb-home.scm`) and publishes
  it privately on `khaalidrafi/sensible-config`.  `dry_run: true` validates the
  Guix configuration without building.
