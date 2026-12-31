# Lab USB bash init: minimal, no workstation-specific package paths.
if [[ $- != *i* ]]; then return; fi

export GUIX_HOME_PROFILE="$HOME/.guix-home/profile"
export SSL_CERT_DIR="$GUIX_HOME_PROFILE/etc/ssl/certs"
export SSL_CERT_FILE="$GUIX_HOME_PROFILE/etc/ssl/certs/ca-certificates.crt"
export GIT_SSL_CAINFO="$SSL_CERT_FILE"
export PATH="$HOME/.local/bin:$PATH"
export DOTFILES="$HOME/.config/goose"
export EDITOR="emacs -nw"

# Guix's startx wrapper calls `xauth` to create a lock file next to XAUTHORITY.
# A stale/root-owned ~/.Xauthority or ~/.Xauthority-l on a freshly flashed USB
# makes xauth fail with "timeout in locking authority file". Use a per-VT file
# in /tmp (sticky bit, flock-capable, always writable by khalid) instead.
export XAUTHORITY="/tmp/.Xauthority-khalid-${XDG_VTNR:-0}"

if [[ -r /run/current-system/profile/etc/profile.d/nix.sh ]]; then
    source /run/current-system/profile/etc/profile.d/nix.sh
fi

exec fish
