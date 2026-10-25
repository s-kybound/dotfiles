;; Sarasa Gothic: Iosevka (latin) + Source Han Sans (CJK) merged into one
;; harmonized typeface. Not packaged in Guix upstream, so it's defined here
;; directly from be5invis/Sarasa-Gothic's GitHub release zip.
;;
;; Mirrors ioskeley-mono.scm's approach: fetch the prebuilt release zip via
;; url-fetch/zipbomb and install it with font-build-system, since these fonts
;; can't be built from source in the Guix build sandbox.

(define-module (custompkgs sarasa-gothic)
  #:use-module (guix packages)
  #:use-module (guix download)
  #:use-module (guix build-system font)
  #:use-module ((guix licenses) #:prefix license:))

(define-public font-sarasa-gothic
  (package
    (name "font-sarasa-gothic")
    (version "1.0.42")
    (source
     (origin
       (method url-fetch/zipbomb)
       (uri (string-append "https://github.com/be5invis/Sarasa-Gothic"
                            "/releases/download/v" version
                            "/SarasaGothic-TTF-" version ".zip"))
       (sha256
        (base32 "1pbs0jcbapbzd58fm3v2ff1cimn9dl8lpsc29gf8pgybgp2zxybd"))))
    (build-system font-build-system)
    (home-page "https://github.com/be5invis/Sarasa-Gothic")
    (synopsis "Pan-CJK font based on Iosevka and Source Han Sans")
    (description
     "Sarasa Gothic merges Iosevka (for Latin, Greek and Cyrillic) with
Source Han Sans (for Chinese, Japanese and Korean) into a single
harmonized font family, so Latin and CJK text share consistent metrics
and style.")
    (license (list license:silofl1.1    ;build artifacts (i.e., the fonts)
                   license:bsd-3))))    ;supporting code
