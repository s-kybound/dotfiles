(add-to-load-path (string-append (dirname (current-filename)) "/modules"))

(define-module (guix-home-config)
  #:use-module (guix gexp)
  #:use-module (gnu packages)
  #:use-module (gnu packages base)
  #:use-module (gnu packages emacs)
  #:use-module (gnu packages fonts)
  #:use-module (gnu packages machine-learning)
  #:use-module (gnu home)
  #:use-module (gnu home services)
  #:use-module (gnu home services desktop)
  #:use-module (gnu home services fontutils)
  #:use-module (gnu home services shells)
  #:use-module (gnu home services shepherd)
  #:use-module (gnu home services sound)
  #:use-module (gnu home services ssh)
  #:use-module (gnu home services xdg)
  #:use-module (gnu services)
  #:use-module (gnu system shadow)
  #:use-module (nongnu packages nvidia)
  #:use-module (nongnu packages game-client)
  #:use-module (dotfiles home services pi-extensions)
  #:use-module (dotfiles home services daynight)
  #:use-module (custompkgs prusaslicer)
  #:use-module (custompkgs flatpak)
  #:use-module (custompkgs emacs)
  #:use-module (custompkgs claude-code)
  #:use-module (custompkgs pi)
  #:use-module (custompkgs ioskeley-mono)
  #:use-module (custompkgs sarasa-gothic))

(define (llama-server-home-shepherd-service name port model-path extra-args)
  (shepherd-service
    (documentation (string-append "llama.cpp server for " name))
    (provision (list (string->symbol (string-append "llama-" name))))
    (auto-start? #t)
    (respawn? #t)
    (start
      #~(make-forkexec-constructor
	  (list #$(file-append llama-cpp "/bin/llama-server")
		"-m" #$model-path
		"--host" "127.0.0.1"
		"--port" #$(number->string port)
		#$@extra-args)
	  #:log-file #$(string-append (getenv "HOME") "/.local/state/llama-" name ".log")))
    (stop #~(make-kill-destructor))))

(define (regional-cjk-font lang family preferred)
  "Return a fontconfig rule prepending PREFERRED to FAMILY for text tagged
LANG.  The generic-family aliases below list Sarasa Gothic J first, so without
this, Chinese would render with Japanese glyph variants: 直, 骨 and 魚 are all
drawn differently in the J and SC/TC regional cuts of the same font."
  `(match (@ (target "pattern"))
     (test (@ (name "lang") (compare "contains")) (string ,lang))
     (test (@ (name "family")) (string ,family))
     (edit (@ (name "family") (mode "prepend") (binding "strong"))
           (string ,preferred))))

(define %emacs-daemon-shepherd-service
  (shepherd-service
    (documentation "Emacs daemon")
    (provision '(emacs-daemon))
    (auto-start? #t)
    (respawn? #t)
    (start
      #~(make-forkexec-constructor
	  (list #$(file-append emacs "/bin/emacs") "--fg-daemon")
	  #:log-file #$(string-append (getenv "HOME") "/.local/state/emacs-daemon.log")))
    (stop #~(make-kill-destructor))))

(define (disk-mount disk)
  (let ((mount (string-append "/" (symbol->string disk))))
    (unless (file-exists? mount)
      (error "disk-links: mount point does not exist" mount))
    mount))

(define %disk-links
  '(("calibre-library"   . slowdisk)
    ("Documents"         . slowdisk)
    ("Downloads"         . slowdisk)
    ("Pictures"          . slowdisk)
    ("games"             . fastdisk)
    ("projects"          . fastdisk)
    ("guix-sandbox-home" . fastdisk)))

(define (disk-links-activation-gexp links)
  #~(for-each
      (lambda (pair)
        (let* ((name (car pair))
               (mount (cdr pair))
               (target (string-append mount "/" (getenv "USER") "/" name))
               (link (string-append (getenv "HOME") "/" name)))
          (system* #$(file-append coreutils "/bin/mkdir") "-p" target)
          (unless (file-exists? link)
            (system* #$(file-append coreutils "/bin/ln") "-s" target link))))
      '#$(map (lambda (pair) (cons (car pair) (disk-mount (cdr pair))))
              links)))

(define %pi-extensions
  (list
    (pi-extension (type 'git)
                  (source "github.com/ayghri/i-have-adhd")
                  (ref "6f1f982d0a47c65899af3c5a7450b7098bc65325")
                  (hash "15iigxii7s7aj80lcy6hm1xv9q96z6wsvys9jsqyav857lrknd4a"))
    (pi-extension (type 'git)
                  (source "github.com/v2nic/pi-caveman")
                  (ref "2480692ffabddc3d1efec8eb822e664ff7e0e5ef")
                  (hash "03964sxm5ll3f6p4s2ba4rxj78qkp8q260lc82y7b7wbksz9pli7"))
    (pi-extension (type 'npm) (source "pi-hermes-memory") (version "^0.9.9"))
    (pi-extension (type 'npm) (source "pi-observational-memory") (version "^3.0.4"))
    (pi-extension (type 'npm) (source "teach-me") (version "^2.0.0"))
    (pi-extension (type 'npm) (source "tdd-enforcer") (version "^0.3.10"))))

(define %pi-subagents-extension
  (pi-code-extension
    (name "subagent")
    (source "github.com/nicobailon/pi-subagents")
    (ref "f6d2135ec2ca4010b83b7d5ee46774176d49d1e6")
    (hash "0y1fb4zsxbaxagl5rqbxqbm8gvi1xjgvlbwjly268siasr1rxxds")
    (node-modules-hash "1pj94hwr29z0dz9idb5kg6gcas19smxj7xrrlxd455ah2nszfbwz")))

(define %pi-skills
  (list
    (pi-skill (type 'git)
              (source "github.com/mattpocock/skills")
              (ref "3cca18b368ae95cdbdebbff572ccafa662551015")
              (hash "13fzf6bb6qa8n274jjcqy2jvyaa9fcjlaj1xbkfag7n7p3gn4pkl"))))

(define home-config
  (home-environment
    (packages 
      (append
        ;; steam-nvidia, not steam: the plain variant's FHS container ships
        ;; only mesa, whose Vulkan ICDs are intel/radeon/nouveau/lavapipe.
        ;; nouveau is blacklisted in system-config.scm, so games fell back
        ;; to lavapipe and rendered on the CPU.  This variant swaps nvda in.
        (list claude-code pi-coding-agent steam-nvidia)
        (specifications->packages
          (list "zoom"
          	"calibre"
		"openssl"
		"cowsay"
		"neofetch"
                "glib-networking"
		;; i am a designer
		"openscad"
                "unzip"
                ;; japanese input: fcitx5 plus the anthy conversion engine and
                ;; the toolkit modules Qt/XWayland clients need (GTK talks
                ;; text-input-v3 to niri directly)
                "fcitx5" "fcitx5-anthy" "fcitx5-gtk" "fcitx5-gtk4"
                "fcitx5-qt" "fcitx5-configtool"
                ;; chinese: pinyin/shuangpin/wubi engines.  libime is a
                ;; separate entry on purpose: it is only a build input of
                ;; fcitx5-chinese-addons, so without it in the profile the
                ;; pinyin engine starts but finds no sc.dict/zh_CN.lm and
                ;; offers no candidates at all.
                "fcitx5-chinese-addons" "libime"))
        (specifications->packages
          (list ;; beauty and the beast
                #;"guile" ;; already here
	        "sbcl"
	        ;; zoom zoom
	        "rust" "rust:cargo" "rust:tools" "rust:rust-src" "rust-analyzer"
		;; for the big wide web
                "node"
		;; the ol reliable
		"python"
		;; same ^^
                "gcc-toolchain" "make" "pkg-config"
		;; big brain
		"lean4"))
        (list prusa-slicer-flatpak)
        (list emacs-evil-tutor)
        (list font-ioskeley-mono font-ioskeley-mono-term font-sarasa-gothic
              font-iosevka-aile)
        flatpak-packages
        (map (compose replace-mesa specification->package)
          (list "pavucontrol"
	        "xdg-utils"
	        "alsa-utils"
                "foot"
                "zed"
	        "firefox"
	        "telegram-desktop"
	        "font-iosevka"
	        "font-google-noto-emoji"))))
    (services
      (append
        (list
          (service home-zsh-service-type
                   (home-zsh-configuration
                     (zshrc
                       (list (local-file "shell/completion.zsh")
                             (local-file "shell/prompt.zsh")))))
	  (service home-ssh-agent-service-type)
	  (service home-openssh-service-type
		   (home-openssh-configuration
		     (add-keys-to-agent "yes")
		     (hosts
		       (list
			 (openssh-host
			   (name "mocha")
			   (host-name "192.168.88.175")
			   (user "skybound")
			   (identity-file "~/.ssh/id_ed25519"))))))
	  (service home-dbus-service-type)
	  (service home-pipewire-service-type
		   (home-pipewire-configuration
		     (enable-pulseaudio? #t)))
          (simple-service 'font-prefs
	           home-fontconfig-service-type
                      (list
                        '(alias
                           (family "monospace")
                           (prefer (family "Ioskeley Mono")
                                   (family "Sarasa Gothic J")
                                   (family "Sarasa Gothic SC")
                                   (family "Sarasa Gothic TC")
                                   (family "Sarasa Gothic K")
                                   (family "Noto Color Emoji")))
                        '(alias
                           (family "sans-serif")
                           (prefer (family "Iosevka Aile")
                                   (family "Sarasa Gothic J")
                                   (family "Sarasa Gothic SC")
                                   (family "Sarasa Gothic TC")
                                   (family "Sarasa Gothic K")))
                        (regional-cjk-font "zh-cn" "sans-serif" "Sarasa Gothic SC")
                        (regional-cjk-font "zh-cn" "monospace" "Sarasa Gothic SC")
                        (regional-cjk-font "zh-tw" "sans-serif" "Sarasa Gothic TC")
                        (regional-cjk-font "zh-tw" "monospace" "Sarasa Gothic TC")))

	  (simple-service 'foot-config
			  home-xdg-configuration-files-service-type
			  (list (list "foot/foot.ini"
				      (local-file "foot/foot.ini"))))


	  (simple-service 'wireplumber-dp-audio
			  home-xdg-configuration-files-service-type
			  (list (list "wireplumber/wireplumber.conf.d/51-nvidia-dp-audio.conf"
				      (local-file "wireplumber/wireplumber.conf.d/51-nvidia-dp-audio.conf"))))

	  (simple-service 'niri-config
			  home-xdg-configuration-files-service-type
			  (list (list "niri/config.kdl"
				      (local-file "niri/config.kdl"))))

	  (simple-service 'fcitx5-config
			  home-xdg-configuration-files-service-type
			  (list (list "fcitx5/config"
				      (local-file "fcitx5/config"))
				(list "fcitx5/profile"
				      (local-file "fcitx5/profile"))))

	  ;; dark mode.  two separate mechanisms, both needed:
	  ;; settings.ini is what gtk itself reads (gtk3 apps follow nothing
	  ;; else), and portals.conf is what makes the gtk portal backend
	  ;; load at all under niri, so that libadwaita/firefox/electron can
	  ;; read color-scheme over d-bus.  the portal answers from gsettings
	  ;; org.gnome.desktop.interface color-scheme, which lives in dconf:
	  ;;   dconf write /org/gnome/desktop/interface/color-scheme "'prefer-dark'"
	  ;; The gtk portal backend ships UseIn=gnome, so xdg-desktop-portal
	  ;; skips it under XDG_CURRENT_DESKTOP=niri and leaves
	  ;; org.freedesktop.portal.Settings unimplemented -- no app can then
	  ;; read a color-scheme preference, and everything renders light.
	  ;; Naming gtk as preferred overrides UseIn.  This file is static;
	  ;; the light/dark files themselves are written by `daynight` below,
	  ;; since a store symlink cannot be rewritten at sunset.
	  (simple-service 'portal-backend
			  home-xdg-configuration-files-service-type
			  (list (list "xdg-desktop-portal/portals.conf"
				      (local-file "xdg-desktop-portal/portals.conf"))))

          ;; dummy proxy resolver stops libproxy crashing PrusaSlicer's WebKit network process
          (simple-service 'webkit-login-env
                          home-environment-variables-service-type
                          '(("GIO_EXTRA_MODULES" .
                             "$HOME/.guix-home/profile/lib/gio/modules:/run/current-system/profile/lib/gio/modules")
                            ("GIO_USE_PROXY_RESOLVER" . "dummy")
                            ;; Flatpak exports each app's .desktop file and
                            ;; icons here; without it in the search path,
                            ;; app launchers can't find PrusaSlicer at all.
                            ("XDG_DATA_DIRS" .
                             "$HOME/.local/share/flatpak/exports/share:$XDG_DATA_DIRS")
                            ;; steam (nonguix) runs in an FHS container whose $HOME
                            ;; is this "sandbox home" dir; pointing it at the
                            ;; fastdisk-backed symlink puts Steam + all installed
                            ;; games on /fastdisk instead of the root disk
                            ("GUIX_SANDBOX_HOME" . "$HOME/guix-sandbox-home")
                            ;; /fastdisk isn't mounted in the container, so
                            ;; ~/games dangles there; bind the real dir in
                            ("GUIX_SANDBOX_EXTRA_SHARES" .
                             "/fastdisk/skybound/games=$HOME/games")))

          (service home-xdg-mime-applications-service-type
                   (home-xdg-mime-applications-configuration
                     (default
                       '((x-scheme-handler/http        . firefox.desktop)
                         (x-scheme-handler/https       . firefox.desktop)
                         (text/html                    . firefox.desktop)
                         (x-scheme-handler/prusaslicer . prusaslicer-url.desktop)))
                     (desktop-entries
                       (list
                         (xdg-desktop-entry
                           (file "prusaslicer-url")
                           (name "PrusaSlicer URL Handler")
                           (type 'application)
                           (config
                             '((exec . "prusa-slicer %u")
                               (icon . "PrusaSlicer")
                               (terminal . #f))))))))

          (service home-files-service-type
		   `((".guile" ,%default-dotguile)
		     (".Xdefaults" ,%default-xdefaults)
		     (".pi/agent/models.json" ,(local-file "pi/agent/models.json"))
		     ;; one-shot boot target picker; needs the grub.cfg snippet
		     ;; from system-config.scm to have any effect
		     (".local/bin/reboot-into"
		      ,(local-file "tools/reboot-into" #:recursive? #t))
		     ;; gcc-toolchain only provides `gcc'; some build tools (e.g.
		     ;; opam/autotools) invoke `cc' by name.
		     (".local/bin/cc"
		      ,(computed-file
			"cc"
			#~(begin
			    (call-with-output-file #$output
			      (lambda (port)
				(display "#!/bin/sh\nexec gcc \"$@\"\n" port)))
			    (chmod #$output #o755))))))

          (simple-service 'local-bin-path
                          home-environment-variables-service-type
                          '(("PATH" . "$HOME/.local/bin:$PATH")))

          (service home-xdg-configuration-files-service-type
		   `(("gdb/gdbinit" ,%default-gdbinit)
		     ("nano/nanorc" ,%default-nanorc)))

          (service home-xdg-data-files-service-type
                   flatpak-dbus-service-files)

          (simple-service 'disk-symlinks
                          home-activation-service-type
                          (disk-links-activation-gexp %disk-links))

          (simple-service 'flatpak-prusaslicer
                          home-activation-service-type
                          flatpak-prusaslicer-activation-gexp)

          (simple-service 'llama-servers
                          home-shepherd-service-type
                          (list
                           (llama-server-home-shepherd-service
                            "qwen3.6-35b-a3b" 48772
                            "/fastdisk/models/Qwen3.6-35B-A3B-UD-Q4_K_M.gguf"
                            '("-ncmoe" "40" "-ngl" "999" "-c" "262144"
                              "-fa" "on" "-b" "2048" "-ub" "2048"
                              "-t" "8" "-tb" "16" "-np" "1"
                              ;; After this many idle seconds llama-server frees
                              ;; the model and KV cache (VRAM drops to just the
                              ;; CUDA context, a few MiB) and reloads it on the
                              ;; next HTTP request, so the server can stay
                              ;; always-on without starving games of VRAM.  The
                              ;; cost is latency on the first request after a
                              ;; nap: the 22G gguf has to be read back in.
                              "--sleep-idle-seconds" "300"))))

          #;(simple-service 'emacs-daemon
            home-shepherd-service-type
            (list %emacs-daemon-shepherd-service))

          (simple-service 'flatpak-portals
                          home-shepherd-service-type
                          flatpak-portal-shepherd-services)

          (pi-code-extension->home-service %pi-subagents-extension))

        ;; Follows the sun: light by day, dark by night.  Owns the generated
        ;; gtk settings.ini, foot/colors.ini and niri/colors.kdl, which
        ;; foot.ini and config.kdl pull in with `include`.
        (daynight-home-services)

        (pi-extensions->home-services
         %pi-extensions
         #:skills %pi-skills
         #:default-provider "local-qwen"
         #:default-model "qwen3.6-35b-a3b"
         #:last-changelog-version "0.85.1"
         #:npm-hash "08w6k2fbx2rkwh7i44sh32z00gnc50lfz2db4hfs8fxsaag3px8n"
         #:subagents-json
         "{
    \"defaultModel\": \"local-qwen/qwen3.6-35b-a3b\",
    \"defaultThinking\": \"off\"
  }")

        %base-home-services))))

home-config
