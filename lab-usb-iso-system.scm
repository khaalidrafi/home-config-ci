;; -*- mode: scheme; -*-
;; Ventoy-bootable, persistent Guix iso9660 image for the lab USB.
;;
;; Build with:
;;   guix system image -t iso9660 -L "$PWD/system/khalid-custom" \
;;     lab-usb-iso-system.scm
;;
;; Ventoy boots the ISO directly (BIOS + UEFI, hybrid GRUB).  Guix's iso9660
;; image forces volatile-root? #t, so this config adds a first-boot Shepherd
;; service that creates/uses an 8 GiB ext4 file named 'lab-usb-persist.dat' on
;; the Ventoy data partition and stacks persistent overlayfs mounts over
;; /gnu/store, /etc, /home, /var/guix, /var/lib, /var/cache, /var/log and /nix.
;; Student files, Guix generations, Nix/Docker state and config survive reboot.

(use-modules (gnu)
             (gnu services)
             (gnu services shepherd)
             (gnu packages bash)
             (gnu packages base)
             (gnu packages file-systems)
             (gnu packages linux)
             (guix gexp)
             (ice-9 match)
             (srfi srfi-1))

(define %lab-usb-os
  (load "lab-usb-system.scm"))

(define %lab-usb-persistence-script
  (mixed-text-file "lab-usb-iso-persistence.sh"
    "#!/bin/sh
set -eu
MOUNT=" (file-append util-linux "/bin/mount") "
UMOUNT=" (file-append util-linux "/bin/umount") "
MKFS=" (file-append e2fsprogs "/sbin/mkfs.ext4") "
TRUNCATE=" (file-append coreutils "/bin/truncate") "
MODPROBE=" (file-append kmod "/bin/modprobe") "
MKDIR=" (file-append coreutils "/bin/mkdir") "
CHOWN=" (file-append coreutils "/bin/chown") "
LN=" (file-append coreutils "/bin/ln") "
CAT=" (file-append coreutils "/bin/cat") "
BASENAME=" (file-append coreutils "/bin/basename") "

export LINUX_MODULE_DIRECTORY=/run/booted-system/kernel/lib/modules
SIZE=\"${LAB_USB_PERSIST_SIZE:-8G}\"

$MODPROBE loop || true
$MODPROBE overlay || true
$MODPROBE exfat || true
$MODPROBE vfat || true
$MODPROBE ntfs3 || true

MNT=/mnt/lab-ventoy
PERSIST=/mnt/lab-persist
$MKDIR -p \"$MNT\" \"$PERSIST\"

# Only look at removable disks (the Ventoy USB), and only accept the
# partition that actually holds the booted ISO or an existing persistence file.
found=
for disk in /sys/block/*; do
    d=$($BASENAME \"$disk\")
    [ -r \"$disk/removable\" ] || continue
    [ \"$($CAT \"$disk/removable\")\" = 1 ] || continue
    for part in /dev/$d[0-9]* /dev/$d*p[0-9]*; do
        [ -b \"$part\" ] || continue
        $MOUNT -t auto -o rw \"$part\" \"$MNT\" 2>/dev/null || continue
        if [ -d \"$MNT/ventoy\" ] || [ -f \"$MNT/lab-usb-persist.dat\" ]; then
            found=\"$part\"
            break 2
        fi
        $UMOUNT \"$MNT\" 2>/dev/null || true
    done
done

if [ -z \"$found\" ]; then
    echo \"lab-usb-persistence: no Ventoy partition found; running ephemeral\"
    exit 0
fi

DAT=\"$MNT/lab-usb-persist.dat\"
if [ ! -f \"$DAT\" ]; then
    echo \"lab-usb-persistence: creating $SIZE persistence file on $found\"
    $TRUNCATE -s \"$SIZE\" \"$DAT\"
    $MKFS -q -F -L GUIX_LAB_PERSIST \"$DAT\"
fi

$MOUNT -o loop,rw \"$DAT\" \"$PERSIST\"
$MKDIR -p \"$PERSIST/upper\" \"$PERSIST/work\"

for dir in gnu/store etc home var/guix var/lib var/cache var/log nix; do
    $MKDIR -p \"/$dir\" \"$PERSIST/upper/$dir\" \"$PERSIST/work/$dir\"
    $MOUNT -t overlay none \"/$dir\" \\
        -o \"lowerdir=/$dir,upperdir=$PERSIST/upper/$dir,workdir=$PERSIST/work/$dir\"
done

# Student account must be able to copy up /home/khalid into the upper layer.
$CHOWN khalid:users \"$PERSIST/upper/home\"

[ -e /etc/mtab ] || $LN -s /proc/self/mounts /etc/mtab
echo \"lab-usb-persistence: persistent overlays active\"
"))

(define %lab-usb-persistence-service
  (simple-service 'lab-usb-persistence
                  shepherd-root-service-type
                  (list (shepherd-service
                          (provision '(lab-usb-persistence))
                          (requirement '(file-systems))
                          (one-shot? #t)
                          (auto-start? #t)
                          (documentation
                           "Mount persistent overlay storage from the Ventoy USB partition.")
                          (start #~(make-forkexec-constructor
                                    (list #$(file-append bash "/bin/sh")
                                          #$%lab-usb-persistence-script)
                                    #:log-file "/var/log/lab-usb-persistence.log"))))))

;; Make 'user-processes' (and thus every daemon) wait for the overlays.
(define %lab-usb-persistence-requirement
  (simple-service 'lab-usb-persistence-requirement
                  user-processes-service-type
                  '(lab-usb-persistence)))

(operating-system
  (inherit %lab-usb-os)
  (services
   (append
    (list %lab-usb-persistence-service
          %lab-usb-persistence-requirement)
    (operating-system-user-services %lab-usb-os))))
