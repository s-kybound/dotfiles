(use-modules (gnu)
	     (guix gexp)
	     (gnu bootloader)
	     (gnu bootloader grub)
	     (gnu packages admin)
	     (gnu packages glib)
	     (gnu packages shells)
	     (gnu packages window-management)
	     (nongnu packages nvidia)
	     (nongnu services nvidia)
	     (nonguix transformations)
	     (nongnu packages linux)
	     (nongnu system linux-initrd))

(use-service-modules desktop sound xorg base)

;;; One-shot boot target support.
;;;
;;; Guix's generated grub.cfg hard-codes "set default=0", so the only way to
;;; reach the chainloaded NixOS entry is to press a key at the menu.  Appending
;;; the snippet below teaches it GRUB's standard `next_entry' protocol: the
;;; `reboot-into' script (see home-config.scm) stores an entry title in
;;; /boot/grub/grubenv, GRUB boots it once and immediately clears it, so the
;;; default (Guix) is back on the next boot.  The snippet goes *after* the
;;; generated config because `default' and `timeout' are only read once the
;;; whole file has been sourced, so this overrides "set default=0".
(define %grub-next-entry-snippet "
# Appended from system-config.scm: one-shot boot target ('reboot-into').
if [ -s ${prefix}/grubenv ]; then
  load_env
fi
if [ \"${next_entry}\" ]; then
  set default=\"${next_entry}\"
  set next_entry=
  save_env next_entry
  set timeout=1
fi
")

(define (grub-configuration-file/next-entry config . args)
  (let ((base (apply (bootloader-configuration-file-generator
                       grub-efi-bootloader)
                     config args)))
    (computed-file "grub.cfg"
                   #~(begin
                       (copy-file #$base #$output)
                       (chmod #$output #o644)
                       (let ((port (open-file #$output "a")))
                         (display #$%grub-next-entry-snippet port)
                         (close-port port)))
                   #:options '(#:local-build? #t #:substitutable? #f))))

(define grub-efi-bootloader/next-entry
  (bootloader
    (inherit grub-efi-bootloader)
    (configuration-file-generator grub-configuration-file/next-entry)))

(define user-accounts
  (list (user-account
	  (name "skybound")
          (comment "Kyriel Abad")
          (group "users")
          (home-directory "/home/skybound")
          (shell (file-append zsh "/bin/zsh"))
          (supplementary-groups '("wheel" "netdev" "audio" "video")))))

((nonguix-transformation-nvidia #:driver nvda)
 (operating-system
   (kernel linux)
   (initrd microcode-initrd)
   (firmware (cons* iwlwifi-firmware 
   		    linux-firmware
		    %base-firmware))
   (kernel-arguments
     (cons* "modprobe.blacklist=nouveau,amdgpu"
	    "nvidia_drm.modeset=1"
            "nvidia.NVreg_PreserveVideoMemoryAllocations=1"
	    %default-kernel-arguments))
   (kernel-loadable-modules (list nvidia-module #;nvidia-driver))

   (locale "en_SG.utf8")
   (timezone "Asia/Singapore")
   (keyboard-layout (keyboard-layout "us"))
   (host-name "flatwhite")

   ;; The list of user accounts ('root' is implicit).
   (users (append user-accounts
                  %base-user-accounts))

   ;; Packages installed system-wide.  Users can also install packages
   ;; under their own account: use 'guix search KEYWORD' to search
   ;; for packages and 'guix install PACKAGE' to install a package.
   (packages
     (append (map specification->package
		  (list ;; ai stuffs
		        "llama-cpp"
			"vulkan-loader"
			;; desktop stuffs
		        "niri"
		        "xwayland-satellite"
		        "xorg-server-xwayland"
 	                "noctalia-git"
			;; terminal stuffs
 	                "foot"
                        "ranger"
                        "btop"
                        "tmux"
			;; bluetooth stuffs
			"bluez"
			"bluez-alsa"
			;; networking stuffs
                        "openssh"
			"git"
			;; dev stuffs
                        "vim"
                        ;; file stuffs
                        "dolphin"
			;; boot stuffs (grub-editenv, for `reboot-into')
			"grub-efi"
			;; secrets
			"password-store"
			"age"))
     %base-packages))

   ;; Below is the list of system services.  To search for available
   ;; services, run 'guix system search KEYWORD' in a terminal.
   (services
     (cons* (simple-service 'user-disk-directories
                             activation-service-type
                             #~(begin
                                 (use-modules (guix build utils))
				 ;; make {slow,fast}disk writable by any user (sticky bit like /tmp)
                                 (for-each
                                   (lambda (root)
                                     (chmod root #o1777))
                                   '("/slowdisk" "/fastdisk"))
				 ;; create a user-folder in both {slow,fast}disk for each user
                                 (for-each
                                   (lambda (username)
                                     (let* ((pw (getpwnam username))
                                            (uid (passwd:uid pw))
                                            (gid (passwd:gid pw)))
                                       (for-each
                                         (lambda (root)
                                           (let ((dir (string-append root "/" username)))
                                             (mkdir-p dir)
                                             (chown dir uid gid)
                                             (chmod dir #o700)))
                                         '("/slowdisk" "/fastdisk"))))
                                   '#$(map user-account-name user-accounts))
				 ;; create a folder for AI models in fastdisk and have symlink
				 ;; for each user to those models
                                 (mkdir-p "/fastdisk/models")
                                 (chmod "/fastdisk/models" #o1777)
                                 (for-each
                                   (lambda (username)
                                     (let* ((pw (getpwnam username))
                                            (home (passwd:dir pw))
                                            (link (string-append home "/models")))
                                       (unless (file-exists? link)
                                         (symlink "/fastdisk/models" link))))
                                   '#$(map user-account-name user-accounts))))
	    (service nvidia-service-type)
	    (service bluetooth-service-type
		     (bluetooth-configuration
		       (auto-enable? #t)))
	    ;; makes libnvidia-ml.so findable system-wide
	    (simple-service 'nvidia-ld-library-path
			    session-environment-service-type
			    '(("LD_LIBRARY_PATH" . "/run/current-system/profile/lib")))
	    (service pam-limits-service-type
		     (list (pam-limits-entry "@audio" 'both 'rtprio 99)
			   (pam-limits-entry "@audio" 'both 'memlock 'unlimited)))
	    (service greetd-service-type
		     (greetd-configuration
		       (greeter-supplementary-groups (list "video" "input"))
		       (terminals
			 (cons
			   (greetd-terminal-configuration
			     (terminal-vt "1")
			     (terminal-switch #t)
			     (default-session-command
			       #~(string-append
				   #$(file-append tuigreet "/bin/tuigreet")
				   " --time --remember --remember-session --asterisks"
				   " --sessions "
				   #$(file-append niri "/share/wayland-sessions"))))
			   (map (lambda (vt)
				  (greetd-terminal-configuration (terminal-vt vt)))
				'("2" "3" "4" "5" "6"))))))
   	    (modify-services %desktop-services
			     (delete gdm-service-type)
			     (delete mingetty-service-type)
			     (delete pulseaudio-service-type))))

   (bootloader (bootloader-configuration
                 (bootloader grub-efi-bootloader/next-entry)
                 (targets '("/boot/efi"))
		 (menu-entries 
		   (list (menu-entry
			   (label "NixOS")
			   (chain-loader "/EFI/NixOS-boot/grubx64.efi")))) 
			   (keyboard-layout keyboard-layout)))

   ;; The list of file systems that get "mounted".  The unique
   ;; file system identifiers there ("UUIDs") can be obtained
   ;; by running 'blkid' in a terminal.
   (file-systems (cons* (file-system
                          (mount-point "/slowdisk")
                          (device (uuid
                                   "5296c0e9-e5cd-4679-9c06-e6b976f61fe2"
                                   'ext4))
                          (type "ext4"))
                        (file-system
                          (mount-point "/fastdisk")
                          (device (uuid
                                   "d73e4110-48d2-4f5a-aff9-c0dabb29452d"
                                   'ext4))
                          (type "ext4"))
                        (file-system
                          (mount-point "/")
                          (device (uuid
                                   "eecfbb00-763a-4078-9619-9d60fa071508"
                                   'ext4))
                          (type "ext4"))
                        (file-system
                          (mount-point "/boot/efi")
                          (device (uuid "CB77-1709"
                                        'fat32))
                          (type "vfat")) %base-file-systems))))
