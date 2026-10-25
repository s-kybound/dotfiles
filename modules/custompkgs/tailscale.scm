;;; tailscale --- Guix package for the Tailscale client/daemon
;;;
;;; Upstream ships tailscale/tailscaled as statically-linked Go binaries in a
;;; plain tarball.  Nothing to patch or link against Guix's glibc for; we
;;; just copy the two binaries into place.

(define-module (custompkgs tailscale)
  #:use-module (guix packages)
  #:use-module (guix download)
  #:use-module (guix gexp)
  #:use-module (guix build-system copy)
  #:use-module ((guix licenses) #:prefix license:)
  #:use-module (srfi srfi-1))

(define %tailscale-version "1.102.4")

;; (guix system . sha256) per upstream release architecture.
(define %tailscale-platforms
  `(("x86_64-linux"  "amd64"
     ,(base32 "1ffqy184ln5nass0yi4bjhcw0dnsn1b4r7zijnvbaq2y0kqqsx2h"))
    ("aarch64-linux" "arm64"
     ,(base32 "0gscdi7kd598kk77iq0lpajfvbcrwbznfc8hl2pbn550jajydlcx"))))

(define (tailscale-platform system)
  (or (assoc-ref %tailscale-platforms system)
      (error "tailscale: unsupported system" system)))

(define tailscale-source
  (let* ((system (or (%current-target-system) (%current-system)))
         (platform (tailscale-platform system))
         (arch (first platform))
         (hash (second platform)))
    (origin
      (method url-fetch)
      (uri (string-append
            "https://pkgs.tailscale.com/stable/tailscale_"
            %tailscale-version "_" arch ".tgz"))
      (sha256 hash))))

(define-public tailscale
  (package
    (name "tailscale")
    (version %tailscale-version)
    (source tailscale-source)
    (build-system copy-build-system)
    (supported-systems (map car %tailscale-platforms))
    (arguments
     (list
      #:strip-binaries? #f
      #:validate-runpath? #f
      #:install-plan
      #~'(("tailscale" "bin/tailscale")
          ("tailscaled" "sbin/tailscaled"))))
    (home-page "https://tailscale.com")
    (synopsis "Mesh VPN built on WireGuard")
    (description
     "Tailscale is a mesh VPN service based on WireGuard.  This package
repackages the official pre-built static Linux binaries to run unmodified
on Guix System.")
    (license license:bsd-3)))

tailscale
