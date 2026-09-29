;; Ioskeley Mono: an Iosevka build tuned to look and feel like Berkeley
;; Mono. Not packaged in Guix upstream, so it's defined here directly from
;; ahatem/IoskeleyMono's GitHub release zips.
;;
;; Mirrors upstream Guix's own font-iosevka: that package doesn't build
;; Iosevka from source either (Iosevka's build needs `npm install`, which
;; needs network access mid-build, which the Guix build sandbox forbids)
;; -- it just fetches the prebuilt release zip via url-fetch/zipbomb and
;; installs it with font-build-system. Same pattern here.

(define-module (custompkgs ioskeley-mono)
  #:use-module (guix packages)
  #:use-module (guix download)
  #:use-module (guix build-system font)
  #:use-module ((guix licenses) #:prefix license:))

(define %ioskeley-mono-version "2.1.0")

(define-public font-ioskeley-mono
  (package
    (name "font-ioskeley-mono")
    (version %ioskeley-mono-version)
    (source
     (origin
       (method url-fetch/zipbomb)
       (uri (string-append "https://github.com/ahatem/IoskeleyMono"
                            "/releases/download/v" version
                            "/IoskeleyMono.zip"))
       (sha256
        (base32 "0dkszhqhc6xr52i0phxwi4xx71m80ava5wrqjr6vgicyzi5lgi6k"))))
    (build-system font-build-system)
    (home-page "https://github.com/ahatem/IoskeleyMono")
    (synopsis "Iosevka build styled after Berkeley Mono")
    (description
     "Ioskeley Mono is an Iosevka configuration tuned to mimic the look
and feel of Berkeley Mono as closely as possible: two widths, ten
weights, and italic variants.  This is the editor build (ligatures on,
proportional punctuation).")
    (license (list license:silofl1.1    ;build artifacts (i.e., the fonts)
                   license:bsd-3))))    ;supporting code

(define-public font-ioskeley-mono-term
  (package
    (inherit font-ioskeley-mono)
    (name "font-ioskeley-mono-term")
    (version (package-version font-ioskeley-mono))
    (source
     (origin
       (method url-fetch/zipbomb)
       (uri (string-append "https://github.com/ahatem/IoskeleyMono"
                            "/releases/download/v" version
                            "/IoskeleyMono-Term.zip"))
       (sha256
        (base32 "0060bfck6hfh4lrq1xw0sj5sv36nj2l5dm7c8k91wzzvc1npcpx4"))))
    (synopsis "Ioskeley Mono, terminal build")
    (description
     "Ioskeley Mono is an Iosevka configuration tuned to mimic the look
and feel of Berkeley Mono as closely as possible.  This is the terminal
build (fixed-width punctuation, no ligatures collapsing cell width),
recommended for terminal emulators.")))
