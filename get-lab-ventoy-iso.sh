#!/usr/bin/env bash
# Retrieve the persistent Ventoy-bootable Guix ISO from the private
# khaalidrafi/sensible-config release and reassemble the final .iso.
#
# Requirements: gh (GitHub CLI), curl, python3, zstd (~5 GiB free disk space).
# Authentication: handled by `gh` — run `gh auth login --web --scopes repo` once.
#   No manual PAT needed; the script uses `gh auth token` internally so curl
#   can resume partial downloads.
#
# Usage:
#   ./get-lab-ventoy-iso.sh
#   ./get-lab-ventoy-iso.sh --out-dir ~/Downloads/lab-usb
#   ./get-lab-ventoy-iso.sh --tag lab-ventoy-iso-<run-id>
#
# Once you have lab-usb-ventoy-iso.iso, copy it directly onto the Ventoy USB
# data partition.  On first boot the system creates 'lab-usb-persist.dat' (8 GiB)
# next to the ISO and mounts persistent overlays for /gnu/store, /etc, /home,
# /var/guix, /var/lib, /var/cache, /var/log and /nix.

set -euo pipefail

REPO="khaalidrafi/sensible-config"
TAG=""
PREFIX="lab-usb-ventoy-iso.iso.zst.part-"
OUT_DIR="$PWD"
KEEP_PARTS=0

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage: ./get-lab-ventoy-iso.sh [OPTIONS]

Options:
  --tag TAG        Release tag (default: latest lab-ventoy-iso-* release)
  --out-dir DIR    Output directory (default: current directory)
  --keep-parts     Keep the downloaded .part-* files
  -h, --help       Show this help

Authentication:
  Uses the GitHub CLI (`gh auth login --web --scopes repo`); no PAT to copy/paste.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)        TAG="${2:?}"; shift 2 ;;
    --out-dir)    OUT_DIR="${2:?}"; shift 2 ;;
    --keep-parts) KEEP_PARTS=1; shift ;;
    -h|--help)    usage; exit 0 ;;
    *)            die "unknown option: $1 (use --help)" ;;
  esac
done

for cmd in gh curl python3; do
  command -v "$cmd" >/dev/null 2>&1 || die "'$cmd' is required"
done
if ! command -v zstd >/dev/null 2>&1; then
  die "'zstd' is required (sudo apt install zstd / brew install zstd / dnf install zstd)"
fi

gh auth status >/dev/null 2>&1 \
  || die "GitHub CLI is not logged in; run: gh auth login --web --scopes repo"
TOKEN="$(gh auth token)" || die "could not read gh credentials"
[[ -n "$TOKEN" ]] || die "gh auth token returned empty credentials"

mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
META="$(mktemp)"
trap 'rm -f "$META" "$META.assets"' EXIT

if [[ -z "$TAG" ]]; then
  echo "==> Finding latest lab-ventoy-iso-* release in $REPO"
  TAG="$(gh release list -R "$REPO" --json tagName \
    | python3 -c 'import json,sys
tags = [r["tagName"] for r in json.load(sys.stdin) if r["tagName"].startswith("lab-ventoy-iso-")]
tags.sort(reverse=True)
if not tags: sys.exit("no lab-ventoy-iso-* release found")
print(tags[0])')" \
    || die "cannot list releases (check gh auth scopes)"
fi

echo "==> Fetching release metadata: $REPO @ $TAG"
curl -fsSL --retry 3 \
  -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/$REPO/releases/tags/$TAG" -o "$META" \
  || die "cannot read release $TAG (check gh auth scopes and tag name)"

python3 - "$META" "$PREFIX" > "$META.assets" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
prefix = sys.argv[2]
assets = sorted((a for a in d.get("assets", []) if a["name"].startswith(prefix)),
                key=lambda a: a["name"])
if not assets:
    sys.exit("no Ventoy ISO parts found in this release (prefix " + prefix + ")")
for a in assets:
    print("%s\t%s\t%s" % (a["name"], a["size"], a["url"]))
PY
[[ -s "$META.assets" ]] || die "no ISO parts found in release $TAG"

echo "==> Checking free disk space (need ~5 GiB for parts + zst + ISO)"
AVAIL="$(df -Pk "$OUT_DIR" | awk 'NR==2{print $4}')"
(( AVAIL > 5500000 )) || echo "WARNING: less than ~5.5 GiB free at $OUT_DIR; download may fail"

while IFS=$'\t' read -r name size url; do
  dest="$OUT_DIR/$name"
  if [[ -f "$dest" && "$(stat -c%s "$dest" 2>/dev/null || stat -f%z "$dest")" == "$size" ]]; then
    echo "    [skip] $name (already complete, $size bytes)"
    continue
  fi
  echo "    [get ] $name ($size bytes)"
  ok=0
  for attempt in 1 2 3; do
    if curl -fL --retry 3 --retry-delay 3 -C - \
        -H "Authorization: Bearer $TOKEN" \
        -H "Accept: application/octet-stream" \
        -o "$dest" "$url"; then
      ok=1
      break
    fi
    echo "    retry $attempt/3 for $name" >&2
    sleep 3
  done
  (( ok == 1 )) || die "failed to download $name"
  actual="$(stat -c%s "$dest" 2>/dev/null || stat -f%z "$dest")"
  [[ "$actual" == "$size" ]] || die "size mismatch for $name: got $actual, expected $size"
done < "$META.assets"

ZST="$OUT_DIR/${PREFIX%.part-}"
ISO="$OUT_DIR/lab-usb-ventoy-iso.iso"

echo "==> Reassembling parts into $ZST"
cat "$OUT_DIR"/"$PREFIX"* > "$ZST"

echo "==> Verifying zstd integrity"
zstd -t "$ZST"

echo "==> Decompressing to final ISO: $ISO"
zstd -d -f -o "$ISO" "$ZST"
ls -lh "$ZST" "$ISO"

if (( KEEP_PARTS == 0 )); then
  echo "==> Removing downloaded parts"
  rm -f "$OUT_DIR"/"$PREFIX"*
fi

echo
echo "Done. Final ISO: $ISO"
echo "Copy it directly onto the Ventoy USB data partition (no flashing, no dd)."
echo "First boot creates lab-usb-persist.dat next to the ISO for persistence."
