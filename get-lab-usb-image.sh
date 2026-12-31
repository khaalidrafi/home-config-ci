#!/usr/bin/env bash
# Retrieve the persistent lab USB image from the private
# khaalidrafi/sensible-config release and reassemble the final 12 GiB .img.
#
# Requirements: bash, curl, python3, zstd (~16 GiB free disk space).
# Authentication: a GitHub token with read access to khaalidrafi/sensible-config
#   - exported as GITHUB_TOKEN, or
#   - obtained from `gh auth token` if the GitHub CLI is installed and logged in.
#
# Usage:
#   export GITHUB_TOKEN="ghp_..."
#   ./get-lab-usb-image.sh
#   ./get-lab-usb-image.sh --out-dir ~/Downloads/lab-usb
#   ./get-lab-usb-image.sh --flash /dev/sdX      # DESTRUCTIVE: writes to USB
#
# Default tag: lab-usb-52934595388 (home-config-ci run 52934595388)

set -euo pipefail

REPO="khaalidrafi/sensible-config"
TAG="lab-usb-52934595388"
PREFIX="lab-usb-efi-raw.img.zst.part-"
OUT_DIR="$PWD"
KEEP_PARTS=0
FLASH_DEV=""

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage: ./get-lab-usb-image.sh [OPTIONS]

Options:
  --tag TAG        Release tag (default: lab-usb-52934595388)
  --out-dir DIR    Output directory (default: current directory)
  --keep-parts     Keep the downloaded .part-* files
  --flash DEV      Write the final image to a USB device (DESTRUCTIVE, asks first)
  -h, --help       Show this help

Environment:
  GITHUB_TOKEN     GitHub PAT with access to private repo khaalidrafi/sensible-config
                   (or use `gh auth login` to authenticate via GitHub CLI)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)        TAG="${2:?}"; shift 2 ;;
    --out-dir)    OUT_DIR="${2:?}"; shift 2 ;;
    --keep-parts) KEEP_PARTS=1; shift ;;
    --flash)      FLASH_DEV="${2:?}"; shift 2 ;;
    -h|--help)    usage; exit 0 ;;
    *)            die "unknown option: $1 (use --help)" ;;
  esac
done

for cmd in curl python3; do
  command -v "$cmd" >/dev/null 2>&1 || die "'$cmd' is required"
done
if ! command -v zstd >/dev/null 2>&1; then
  die "'zstd' is required (sudo apt install zstd / brew install zstd / dnf install zstd)"
fi

if [[ -z "${GITHUB_TOKEN:-}" ]] && command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  GITHUB_TOKEN="$(gh auth token)"
fi
[[ -n "${GITHUB_TOKEN:-}" ]] || die "set GITHUB_TOKEN to a PAT that can read $REPO (or run 'gh auth login')"

mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
META="$(mktemp)"
trap 'rm -f "$META"' EXIT

echo "==> Fetching release metadata: $REPO @ $TAG"
curl -fsSL --retry 3 \
  -H "Authorization: Bearer $GITHUB_TOKEN" \
  -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/$REPO/releases/tags/$TAG" -o "$META" \
  || die "cannot read release $TAG (check token permissions and tag name)"

python3 - "$META" "$PREFIX" > "$META.assets" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
prefix = sys.argv[2]
assets = sorted((a for a in d.get("assets", []) if a["name"].startswith(prefix)),
                key=lambda a: a["name"])
if not assets:
    sys.exit("no parts found with prefix " + prefix)
for a in assets:
    print("%s\t%s\t%s" % (a["name"], a["size"], a["url"]))
PY
[[ -s "$META.assets" ]] || die "no parts found in release $TAG"

echo "==> Checking free disk space (need ~16 GiB for parts + zst + raw image)"
AVAIL="$(df -Pk "$OUT_DIR" | awk 'NR==2{print $4}')"
(( AVAIL > 17000000 )) || echo "WARNING: less than ~17 GiB free at $OUT_DIR; download may fail"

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
        -H "Authorization: Bearer $GITHUB_TOKEN" \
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
rm -f "$META.assets"

ZST="$OUT_DIR/${PREFIX%.part-}"
IMG="$OUT_DIR/lab-usb-efi-raw.img"

echo "==> Reassembling parts into $ZST"
cat "$OUT_DIR"/"$PREFIX"* > "$ZST"

echo "==> Verifying zstd integrity"
zstd -t "$ZST"

echo "==> Decompressing to final image: $IMG (12 GiB)"
zstd -d -f -o "$IMG" "$ZST"
ls -lh "$ZST" "$IMG"

if (( KEEP_PARTS == 0 )); then
  echo "==> Removing downloaded parts"
  rm -f "$OUT_DIR"/"$PREFIX"*
fi

if [[ -n "$FLASH_DEV" ]]; then
  [[ -b "$FLASH_DEV" ]] || die "'$FLASH_DEV' is not a block device"
  echo
  echo "WARNING: this will DESTROY ALL DATA on $FLASH_DEV"
  read -r -p "Type the device path to confirm ($FLASH_DEV): " confirm
  [[ "$confirm" == "$FLASH_DEV" ]] || die "confirmation did not match; not flashing"
  sudo dd if="$IMG" of="$FLASH_DEV" bs=4M status=progress conv=fsync
fi

echo
echo "Done. Final image: $IMG"
echo "To flash later: sudo dd if=$IMG of=/dev/sdX bs=4M status=progress conv=fsync"
echo "Or stream the compressed image: cat $ZST | zstd -dc | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync"
