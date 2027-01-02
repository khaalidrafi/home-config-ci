# Repository Guide (home-config-ci)

## Purpose
Public GitHub Actions runner for the private `khaalidrafi/sensible-config` repo,
because the private repo's Actions minutes are blocked by the account spending
limit while public repos run Actions without that cap.

## Layout
- `.github/workflows/home-config.yml` — `workflow_dispatch` only; checks out
  `khaalidrafi/sensible-config` with the `HOME_CONFIG_TOKEN` Actions secret,
  installs Guix (using the install-guix action from the checked-out private
  repo), stages empty placeholders for the local-only submodules, and runs
  the dry-run home evaluation (or the full build when `full_build` is true).

## Invariants
- Never commit secrets or private source here; the token lives only in
  repository Actions secrets.
- In `khaalidrafi/dotfiles`, the `.emacs.d` gitlink tracks the private repo
  `khaalidrafi/khalidmacs`.  There is no `.gitmodules`, so `actions/checkout`
  submodule cleanup fails; clone `khalidmacs` explicitly when Emacs config is
  needed.  Other submodules (custom suckless commits) are local-only and CI
  stages empty placeholders for them.
- The Guix channel list here must stay in sync with
  `khaalidrafi/sensible-config/.github/workflows/home-config.yml`.

## Verify package names and module names before using them
- **Always verify a package or its module's name before using it.**  Never
  guess a package spec, Scheme variable, service type, or `use-modules` entry.
  Check the exact pinned channel sources (`guix`, `nonguix`, `sensible-packages`,
  `khalid-custom`) for the defining `define`/`define-public`, its `#:export`
  list, and the package's `(name "...")` field before adding it to a config.
- Guix resolves string specs by `(package-name ...)`, not by Scheme variable
  name.  When the variable differs from the package name (for example
  `node-lts` has `(name "node")`), reference the imported Scheme variable
  directly instead of putting `"node-lts"` in `specifications->packages` /
  `map specification->package`.
- `guix system` does not reliably expose `-L` directories to Guile's config
  loader or to the package-name cache; set `GUILE_LOAD_PATH` for custom modules
  and import custom/nonguix packages as variables rather than string specs.
- Run a static preflight over every `use-modules`, service type, and package
  spec against the pinned channel trees before dispatching an image build.

## Lab USB image
- `.github/workflows/lab-usb.yml` — `workflow_dispatch` only; builds a persistent
  GPT/UEFI `efi-raw` image from `lab-usb-system.scm` + `lab-usb-home.scm`.
- `lab-usb-system.scm` includes `lab-usb-home.scm` and expects `system/khalid-custom`
  (restored from `ci-inputs-v1`), `sensible-config/` and `lab-usb-dotfiles/` in
  the checkout root.  `lab-usb-dotfiles/` holds only the four small public lab
  overrides needed for Guix evaluation (`local-file`), never secrets.
- `lab-usb.yml` clones `khaalidrafi/dotfiles` at branch `ai/pi-potato-config`
  (matching the submodule pin in `sensible-config`), stages the whole tree
  minus an explicit secret denylist (`.ssh/`, `.cloudflared/`, `*.pem`,
  `.env`, `getgmailpass`, `.authinfo*`, `.netrc`, mail/XMPP configs), and
  overlays the public lab overrides on top.  Tool-scoped `AGENTS.md` files and
  coding-agent configs are kept so the image matches the workstation.
- The finished image is zstd-compressed and uploaded directly to a private
  Google Drive folder via `upload-iso-to-drive.py`; that uploader permanently
  deletes earlier `lab-usb-*` files in the folder first to stay within the
  15 GB free-plan quota.  Never publish as a GitHub Release, Actions artifact,
  or public link.
