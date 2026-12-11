;; homelab-config.scm — mocha's operating system configuration + deploy manifest.
;; Deployed with: guix deploy homelab-config.scm

(add-to-load-path (string-append (dirname (current-filename)) "/modules"))

(use-modules (gnu)
             (guix gexp)
             (gnu machine)
             (gnu machine ssh)
             (gnu packages terminals)
             (gnu packages shells)
             (gnu services base)
             (gnu services configuration)
             (custompkgs tailscale)
             (custompkgs claude-code)
             (dotfiles system services tailscale))
(use-service-modules cups dbus desktop networking ssh xorg)

;; Makes elogind treat skybound as "lingering" (like `loginctl enable-linger`),
;; so their user shepherd stays up across boots without an interactive login.
(define %linger-user "skybound")

(define system-zshrc
  (computed-file "zshrc"
    #~(call-with-output-file #$output
        (lambda (port)
          (display
           #$(serialize-text-config
              'zshrc
              (list (local-file "shell/completion.zsh")
                    (local-file "shell/prompt.zsh")))
           port)))))

(define linger-activation-service
  (simple-service 'enable-linger-for-skybound
                   activation-service-type
                   #~(begin
                       (mkdir-p "/var/lib/elogind/linger")
                       (call-with-output-file
                           (string-append "/var/lib/elogind/linger/" #$%linger-user)
                         (const #t)))))

(define mocha-os
  (operating-system
    (locale "en_SG.utf8")
    (timezone "Asia/Singapore")
    (keyboard-layout (keyboard-layout "us"))
    (host-name "mocha")

    ;; The console is on a physically rotated panel; carried over from the
    ;; installer-generated /etc/config.scm.
    (kernel-arguments (cons* "fbcon=rotate:1" %default-kernel-arguments))

    (users (cons* (user-account
                    (name "skybound")
                    (comment "Kyriel Abad")
                    (group "users")
                    (home-directory "/home/skybound")
                    (shell (file-append zsh "/bin/zsh"))
                    (supplementary-groups '("wheel" "netdev" "audio" "video")))
                  %base-user-accounts))

    (packages (append (map specification->package
                            (list "password-store"
                                  "age"))
                       (cons* claude-code foot zsh %base-packages)))

    (services
     (modify-services
      (append (list
                    linger-activation-service
                    (service dbus-root-service-type)
                    (service elogind-service-type)
                    (simple-service 'system-zshrc
                                     etc-service-type
                                     (list (list "zshrc" system-zshrc)))
                    (service openssh-service-type)
                    (service dhcpcd-service-type)
                    (service ntp-service-type)
                    (service tailscale-service-type))

              %base-services)
      (guix-service-type
       config =>
       (guix-configuration
        (inherit config)
        (authorized-keys
         (cons (local-file "/etc/guix/signing-key.pub")
               (guix-configuration-authorized-keys config)))))))
    (sudoers-file (plain-file "sudoers"
                    (string-append (plain-file-content %sudoers-specification)
                                   (format #f "skybound ALL = NOPASSWD: ALL~%"))))
    (bootloader (bootloader-configuration
                  (bootloader grub-efi-bootloader)
                  (targets (list "/boot/efi"))
                  (keyboard-layout keyboard-layout)))
    (swap-devices (list (swap-space
                          (target (uuid
                                   "9aa3c9d1-8722-4d98-b41b-bc312ebf2a10")))))

    (file-systems (cons* (file-system
                           (mount-point "/boot/efi")
                           (device (uuid "1402-B431"
                                         'fat32))
                           (type "vfat"))
                         (file-system
                           (mount-point "/")
                           (device (uuid
                                    "f3a300a6-adde-49bc-beed-6ddf8d60ebb9"
                                    'ext4))
                           (type "ext4"))
                         %base-file-systems))))

(list (machine
        (operating-system mocha-os)
        (environment managed-host-environment-type)
        (configuration (machine-ssh-configuration
                         (host-name "192.168.88.175")
                         (system "x86_64-linux")
                         (user "skybound")
                         (identity "/home/skybound/.ssh/id_ed25519")
                         (host-key "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBZvtzFtkXtM277O2XPnf1Jt69yb0VloOL1ZGjwA66yE")
                         (port 22)))))
