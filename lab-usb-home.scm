;; -*- mode: scheme; -*-
;; Trimmed Guix Home environment for the persistent lab USB.
;; Derived from khaalidrafi/sensible-config/home-config.scm, focused on
;; dwm + Emacs + Chrome + the work stack + free-model coding agents.

(use-modules (gnu home)
             (gnu packages)
             (gnu services)
             (guix gexp)
             (guix modules)
             (guix channels)
             (gnu home services)
             (gnu home services guix)
             (gnu home services desktop)
             (gnu home services dotfiles)
             (gnu home services fontutils)
             (gnu home services shells)
             (gnu packages node)
             (nongnu packages chrome)
             (khalid-custom))

;; Keep tool-scoped AGENTS.md symlinks pointing at the Guix-managed
;; ~/.config/goose/AGENTS.md without leaking dotfiles-specific root rules.
(define %agents-md-symlink-activation
  (with-imported-modules (source-module-closure '((guix build utils)))
    #~(begin
        (use-modules (guix build utils))
        (let ((source (string-append (getenv "HOME") "/.config/goose/AGENTS.md")))
          (for-each
           (lambda (relative)
             (let ((target (string-append (getenv "HOME") "/" relative)))
               (mkdir-p (dirname target))
               (when (catch 'system-error
                       (lambda () (lstat target) #t)
                       (lambda _ #f))
                 (delete-file target))
               (when (file-exists? source)
                 (symlink source target))))
           '(".codebuddy/AGENTS.md"
             ".config/goose/AGENTS.org"
             ".config/opencode/AGENTS.md"))))))

(define %lab-home-packages
  '("fd" "ripgrep" "github-cli"
    "git" "curl" "jq" "htop" "du-dust" "unzip" "tmux"
    "gnupg" "pinentry" "openssh" "nss-certs"
    "bash" "fish" "inetutils"
    "python" "uv"
    "podman" "podman-compose"
    "emacs-lucid"
    "dmenu" "dunst"
    "gsettings-desktop-schemas"
    "pipewire" "pulseaudio"
    "font-nerd-symbols" "font-google-noto" "font-inter"
    "font-jetbrains-mono" "font-terminus"
    ;; Built-in free-model coding agents (sensible-packages).
    "bun-bin"
    "copilot-cli-bin"
    "google-antigravity-bin"
    "google-antigravity-ide-bin"
    "codebuddy-code-bin"
    "kilocode-bin"
    "opencode2-bin"
    ;; Kept by Owner order.
    "cua-driver-bin"
    "cloudflared"
    "lark-cli-bin"))

(define %lab-home
  (home-environment
 (packages
  (append (specifications->packages %lab-home-packages)
          ;; Packages from (khalid-custom) loaded with -L and from nonguix's
          ;; chrome module are referenced directly: 'guix system' does not add
          ;; -L directories to its package cache, so string specs for them
          ;; would fail with "unknown package".
          ;; node-lts matches the bundled Node 24 runtime and avoids
          ;; conflicting with the bare "node" spec (node-latest).
          (list google-chrome-stable
                khalid-dwm khalid-st khalid-slstatus
                node-lts)))

 (services
  (append
   (list
    (service home-bash-service-type
             (home-bash-configuration
              (aliases '(("grep" . "grep --color=auto")
                         ("ls" . "ls --color=auto")))
              ;; Use the lab-specific minimal bash init so workstation-only
              ;; package paths are not pulled into the course USB image.
              (bashrc (list (local-file "./lab-usb-dotfiles/.bashrc" "lab-bashrc")))
              (bash-profile (list (local-file "./lab-usb-dotfiles/.bash_profile"
                                              "lab-bash-profile")))
              (bash-logout (list (local-file "./sensible-config/bash/.bash_logout" "bash_logout")))))

    (service home-fish-service-type
             (home-fish-configuration
              (config (list (local-file "./sensible-config/fish/config.fish" "config.fish")))))

    (simple-service 'fish-prompt
                    home-xdg-configuration-files-service-type
                    `(("fish/functions/fish_prompt.fish"
                       ,(local-file "./sensible-config/fish/fish_prompt.fish"))))

    ;; Channels match the CI pins so 'guix pull' on the USB reproduces this image.
    (service home-channels-service-type
             (list (channel
                    (name 'nonguix)
                    (url "https://gitlab.com/nonguix/nonguix")
                    (commit "2bd10bd1021455050cd0889e265ed715b9c872d6")
                    (introduction
                     (make-channel-introduction
                      "897c1a470da759236cc11798f4e0a5f7d4d59fbc"
                      (openpgp-fingerprint
                       "2A39 3FFF 68F4 EF7A 3D29  12AF 6F51 20A0 22FB B2D5"))))
                   (channel
                    (name 'guix)
                    (url "https://github.com/sensible-os/sensible.git")
                    (commit "859c26a9a7c037200f7a5b2108fdf4689e1a5f46"))
                   (channel
                    (name 'sensible-packages)
                    (url "https://github.com/sensible-os/sensible-packages")
                    (commit "52ab75256fabf1b03669164c88ae0f76cf643eaf"))))

    ;; Nix is used for Docker / docker-compose (newer than Guix's).
    (simple-service 'nix-config
                    home-xdg-configuration-files-service-type
                    `(("nix/nix.conf"
                       ,(plain-file "nix-config.conf"
                                    "experimental-features = nix-command flakes\n"))
                      ("nixpkgs/config.nix"
                       ,(plain-file "nixpkgs-config.nix"
                                    "{ allowUnfree = true; }\n"))))

    ;; CI stages the pinned dotfiles tree minus an explicit secret denylist,
    ;; then overlays the lab-specific public overrides (see
    ;; .github/workflows/lab-usb.yml).
    (service home-dotfiles-service-type
             (home-dotfiles-configuration
              (directories '("./lab-usb-dotfiles"))
              ;; .bashrc and .bash_profile are owned by home-bash-service-type
              ;; above; installing them twice fails with a duplicate files entry.
              ;; The three AGENTS.md paths below are recreated as live symlinks
              ;; to ~/.config/goose/AGENTS.md by %agents-md-symlink-activation.
              (excluded '(".*~" ".*\\.swp" "/\\.git/.*" "\\.gitignore"
                          "\\.git$" ".*#.*#" "/\\.cloudflared/.*" "/cert\\.pem$"
                          ".*\\.bak.*" ".*\\.pre-.*"
                          "/\\.bashrc$" "/\\.bash_profile$"
                          "/\\.local/bin/\\.env$" "/getgmailpass$"
                          "/\\.ssh/.*" "/\\.authinfo.*" "/\\.netrc$"
                          "/\\.config/isyncrc$" "/\\.config/notmuch/.*"
                          "/\\.config/prosody/.*" "/\\.config/slidge/.*"
                          "/\\.config/pass-git-helper/.*"
                          "/\\.codebuddy/AGENTS\\.md$"
                          "/\\.config/goose/AGENTS\\.org$"
                          "/\\.config/opencode/AGENTS\\.md$"))))

    (simple-service 'agents-md-symlinks
                    home-activation-service-type
                    %agents-md-symlink-activation)

    (simple-service 'additional-fonts-service
                    home-fontconfig-service-type
                    (list "~/.local/share/fonts"
                          '(alias
                            (family "sans-serif")
                            (prefer (family "Noto Sans")
                                    (family "Symbols Nerd Font")))
                          '(alias
                            (family "monospace")
                            (prefer (family "JetBrains Mono")
                                    (family "Symbols Nerd Font Mono")))))

    (service home-dbus-service-type))
   %base-home-services))))
