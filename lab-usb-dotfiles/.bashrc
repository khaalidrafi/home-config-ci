# Lab USB bash init: minimal, no workstation-specific package paths.
if [[ $- != *i* ]]; then return; fi

export GUIX_HOME_PROFILE="$HOME/.guix-home/profile"
export SSL_CERT_DIR="$GUIX_HOME_PROFILE/etc/ssl/certs"
export SSL_CERT_FILE="$GUIX_HOME_PROFILE/etc/ssl/certs/ca-certificates.crt"
export GIT_SSL_CAINFO="$SSL_CERT_FILE"
export PATH="$HOME/.local/bin:$PATH"
export DOTFILES="$HOME/.config/goose"
export EDITOR="emacs -nw"

if [[ -r /run/current-system/profile/etc/profile.d/nix.sh ]]; then
    source /run/current-system/profile/etc/profile.d/nix.sh
fi

exec fish
