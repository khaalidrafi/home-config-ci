;; -*- mode: scheme; -*-
;; Persistent lab USB image for a beginner AI course.
;;
;; Build with:
;;   guix system image -t efi-raw --image-size=12GiB \
;;     -L system/khalid-custom lab-usb-system.scm
;;
;; efi-raw produces a GPT disk image (ESP + ext4 ROOT) with
;; volatile-root? #f: /etc, /gnu/store, /home/khalid, Guix generations,
;; Docker/Nix state and student files all survive reboots.  No Ventoy.

(include "lab-usb-home.scm")

(use-modules (gnu)
             (gnu system nss)
             (guix utils)
             (guix packages)
             (guix gexp)
             (gnu services)
             (gnu packages)
             (gnu packages node)
             (gnu packages version-control)
             (nongnu packages linux)
             (nongnu system linux-initrd)
             (srfi srfi-1))

(use-service-modules xorg desktop nix networking avahi shepherd base guix)
(use-package-modules package-management fonts linux)

;;; Terminus font and VT-switch keymap, from khaalidrafi/sensible-config/system-config.scm.
(define %tty1-font
  (cons "tty1" (file-append font-terminus
                            "/share/consolefonts/ter-116n")))

(define %disable-vt-switch-map
  (plain-file "no-vt-switch.map"
   "
keycode 105 = Left
alt keycode 105 = Left
control alt keycode 105 = Decr_Console
keycode 106 = Right
alt keycode 106 = Right
control alt keycode 106 = Incr_Console
keycode 104 = Prior
shift keycode 104 = Prior
keycode 109 = Next
shift keycode 109 = Next
alt keycode  59 = F1
alt keycode  60 = F2
alt keycode  61 = F3
alt keycode  62 = F4
alt keycode  63 = F5
alt keycode  64 = F6
alt keycode  65 = F7
alt keycode  66 = F8
alt keycode  67 = F9
alt keycode  68 = F10
alt keycode  69 = F11
alt keycode  70 = F12
"))

(define %disable-vt-switch-service
  (simple-service 'disable-vt-switch shepherd-root-service-type
    (list (shepherd-service
            (provision '(disable-vt-switch))
            (requirement '(user-processes file-systems))
            (one-shot? #t)
            (documentation "Disable VT-switching keybinds for Emacs on TTY.")
            (start #~(make-forkexec-constructor
                      (list #$(file-append kbd "/bin/loadkeys")
                            #$%disable-vt-switch-map)))))))

;;; Greetd auto-login on tty2, keeping only bcon itself disabled (from
;;; khaalidrafi/sensible-config/system-config.scm).  'terminal-switch #t'
;;; makes greetd switch the active console to tty2 at boot; the login session
;;; is bash -l -> exec fish -> config.fish -> exec startx -> dwm.
;;;
;;; bcon session stays commented out:
;;; (define %bcon-session-script
;;;   (program-file "bcon-session"
;;;     #~(begin
;;;         (execl #$(file-append bcon "/bin/bcon") "bcon"))))
(define %tty2-greetd-service
  (service greetd-service-type
    (greetd-configuration
      (allow-empty-passwords? #f)
      (greeter-supplementary-groups '("video"))
      (terminals
        (list
          (greetd-terminal-configuration
            (terminal-vt "2")
            (terminal-switch #t)
            (extra-shepherd-requirement '(elogind))
            (initial-session-user "khalid")
            (initial-session-command (greetd-user-session))))))))

;;; One-shot first-boot install of Docker / docker-compose from Nix.
;;; Runs as 'khalid' so ~/.nix-profile belongs to him, and is a no-op once
;;; dockerd exists (the whole Nix store persists on the USB).
(define %nix-docker-bootstrap
  (program-file "nix-docker-bootstrap"
    #~(begin
        (unless (file-exists? "/home/khalid/.nix-profile/bin/dockerd")
          (apply execl #$(file-append nix "/bin/nix")
                 "nix" "--extra-experimental-features" "nix-command flakes"
                 "profile" "install"
                 "--profile" "/home/khalid/.nix-profile"
                 "nixpkgs#docker" "nixpkgs#docker-compose")))))

(define %nix-docker-bootstrap-service
  (simple-service 'nix-docker-bootstrap
                  shepherd-root-service-type
                  (list (shepherd-service
                          (provision '(nix-docker-bootstrap))
                          (requirement '(nix-daemon user-processes networking))
                          (one-shot? #t)
                          (auto-start? #t)
                          (documentation "Install Docker and docker-compose from Nix on first boot.")
                          (start #~(make-forkexec-constructor
                                     (list #$%nix-docker-bootstrap)
                                     #:user "khalid"
                                     #:group "users"
                                     #:environment-variables
                                     (list "HOME=/home/khalid"
                                           "USER=khalid"
                                           "LOGNAME=khalid"
                                           "PATH=/run/current-system/profile/bin:/home/khalid/.nix-profile/bin"
                                           "XDG_CONFIG_HOME=/home/khalid/.config"
                                           "NIX_CONFIG=experimental-features = nix-command flakes")))
                          (stop #~(make-kill-destructor))))))

;;; Docker daemon from the Nix profile, after the first-boot bootstrap.
(define %nix-docker-service
  (list
   (shepherd-service
    (provision '(nix-docker))
    (requirement '(nix-docker-bootstrap user-processes))
    (documentation "Docker daemon from Nix package")
    (start #~(make-forkexec-constructor
              (list "/home/khalid/.nix-profile/bin/dockerd")
              #:user "root"
              #:group "root"
              #:log-file "/var/log/dockerd.log"
              #:environment-variables
              (cons "PATH=/run/current-system/profile/bin:/home/khalid/.nix-profile/bin/"
                    (environ))))
    (stop #~(make-kill-destructor))
    (respawn? #t))))

;;; Clone the public ModelFisher + GoModel compose stack into
;;; /home/khalid/modelfisher on first boot (needs internet).  Nothing is baked
;;; into the image, so the image stays smaller and gets the latest main branch.
;;; This MUST be a Shepherd service running as khalid after 'user-homes' and
;;; 'guix-home-khalid', not a root activation snippet: activation-service-type
;;; runs before 'user-homes', so creating /home/khalid there leaves it
;;; root-owned (activate-user-home skips existing directories), which breaks
;;; Guix Home activation and xauth's lock file in $HOME.
(define %modelfisher-clone
  (program-file "modelfisher-clone"
    #~(begin
        (unless (file-exists? "/home/khalid/modelfisher/.git")
          (invoke #$(file-append git "/bin/git")
                  "clone" "--depth" "1"
                  "https://github.com/khaalidrafi/modelfisher.git"
                  "/home/khalid/modelfisher")))))

(define %modelfisher-clone-service
  (simple-service 'modelfisher-clone
                  shepherd-root-service-type
                  (list (shepherd-service
                          (provision '(modelfisher-clone))
                          (requirement '(user-homes guix-home-khalid networking))
                          (one-shot? #t)
                          (auto-start? #t)
                          (documentation "Clone ModelFisher on first boot.")
                          (start #~(make-forkexec-constructor
                                     (list #$%modelfisher-clone)
                                     #:user "khalid"
                                     #:group "users"
                                     #:environment-variables
                                     (list "HOME=/home/khalid"
                                           "USER=khalid"
                                           "LOGNAME=khalid"
                                           "PATH=/run/current-system/profile/bin"
                                           "SSL_CERT_DIR=/run/current-system/profile/etc/ssl/certs")))
                          (stop #~(make-kill-destructor))))))

(operating-system
  (kernel linux-lts)
  (kernel-arguments '("quiet"))
  (initrd microcode-initrd)

  ;; 'haqq' matches the tty1/tty2 auto-start branches in sensible-config's fish config.
  (host-name "haqq")
  (timezone "Asia/Dhaka")
  (locale "en_US.utf8")
  (keyboard-layout (keyboard-layout "us"))

  (bootloader (bootloader-configuration
                (bootloader grub-efi-bootloader)
                (targets '("/boot/efi"))
                (keyboard-layout keyboard-layout)))

  ;; The image builder replaces "/" and "/boot/efi" with the actual GPT
  ;; partitions; declaring them here enables the ESP mount in /etc/fstab.
  (file-systems
   (append (list (file-system
                   (device (file-system-label "Guix_image"))
                   (mount-point "/")
                   (type "ext4"))
                 (file-system
                   (device (file-system-label "GNU-ESP"))
                   (mount-point "/boot/efi")
                   (type "vfat")))
           %base-file-systems))

  (users (cons (user-account
                 (name "khalid")
                 (group "users")
                 (password (crypt "CHANGE-ME" "162$4$"))
                 (supplementary-groups '("wheel" "audio" "video" "docker")))
               %base-user-accounts))

  (groups (cons (user-group (name "docker") (system? #t))
                %base-groups))

  (sudoers-file
   (plain-file "sudoers"
               (string-append (plain-file-content %sudoers-specification)
                              "khalid ALL = NOPASSWD: ALL\n")))

  (packages
   (append (map specification->package
                '("nix" "podman" "podman-compose" "python"
                  "curl" "git" "xclip" "xf86-input-libinput"
                  "brightnessctl" "setxkbmap" "kbd"
                  "font-terminus" "font-jetbrains-mono" "font-nerd-symbols"
                  "gsettings-desktop-schemas"
                  "pipewire" "pulseaudio" "nss-certs"))
           ;; node-lts has package name "node", and glib is hidden in Guix's
           ;; package-name cache, so both must be referenced as package objects.
           ;; (list <package> "bin") selects the "bin" output (Guix manual,
           ;; "Invoking guix shell --ad-hoc" / "Packages with Multiple Outputs").
           (list node-lts
                 (list (@@ (gnu packages glib) glib) "bin"))
           %base-packages))

  (services
   (append
    (list
     (service guix-home-service-type `(("khalid" ,%lab-home)))
     (service startx-command-service-type)
     %tty2-greetd-service
     (service nix-service-type)
     %nix-docker-bootstrap-service
     (simple-service 'nix-docker shepherd-root-service-type %nix-docker-service)
     %modelfisher-clone-service
     %disable-vt-switch-service)
    (modify-services
         ;; greetd on tty2 provides 'term-tty2; %base-services' mingetty on
         ;; tty2 would provide it a second time.  Drop only that instance so
         ;; console-font-tty3..tty6 still get their term-tty3..tty6 providers.
         (remove (lambda (s)
                   (and (eq? (service-kind s) mingetty-service-type)
                        (string=? "tty2"
                                  (mingetty-configuration-tty
                                   (service-value s)))))
                 %desktop-services)
       (delete gdm-service-type)
       (delete avahi-service-type)

       ;; tty1: auto-login -> fish -> emacs -nw
       ;; tty2: owned by greetd (%tty2-greetd-service above), which switches
       ;;       to VT2 at boot and runs fish -> startx -> dwm
       (mingetty-service-type config =>
                              (if (string=? "tty1" (mingetty-configuration-tty config))
                                  (mingetty-configuration
                                   (inherit config)
                                   (auto-login "khalid")
                                   (clear-on-logout? #t)
                                   (shepherd-requirement
                                    (cons 'dbus-system
                                          (mingetty-configuration-shepherd-requirement
                                           config))))
                                  config))

       (console-font-service-type config =>
                                  (map (lambda (p)
                                         (if (string=? "tty1" (car p))
                                             %tty1-font
                                             p))
                                       config))

       (guix-service-type config =>
                          (guix-configuration
                            (inherit config)
                            (max-silent-time 1800)
                            (timeout 1800)
                            (substitute-urls
                             (append
                              (list "https://sensible-os.github.io/sensible-packages")
                              %default-substitute-urls))))))))
