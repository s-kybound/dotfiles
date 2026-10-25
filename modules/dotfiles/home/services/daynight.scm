;;; Automatic light/dark switching at sunrise and sunset.
;;;
;;; A shepherd timer runs a small Guile script every ten minutes.  The script
;;; works out whether the sun is currently above the horizon, and if that
;;; disagrees with the last state it recorded, repaints the desktop.
;;;
;;; Why a poll rather than a timer armed for the exact moment: the poll is
;;; stateless and self-correcting.  It comes out right after a reboot, after a
;;; suspend across dusk, after the clock steps, and after a move to another
;;; latitude, none of which a precomputed "fire at 18:51" survives without
;;; extra bookkeeping.  Each run is a few milliseconds of arithmetic.

(define-module (dotfiles home services daynight)
  #:use-module (guix gexp)
  #:use-module (guix records)
  #:use-module (gnu packages gnome)              ; dconf
  #:use-module (gnu packages window-management)  ; niri
  #:use-module (gnu packages glib)               ; dbus, for dbus-send
  #:use-module (gnu packages linux)              ; procps, for pkill
  #:use-module (gnu services)
  #:use-module (gnu services shepherd)
  #:use-module (gnu home services)
  #:use-module (gnu home services shepherd)
  #:export (daynight-location
            daynight-location?
            daynight-location-latitude
            daynight-location-longitude
            %singapore
            daynight-script
            daynight-home-services))

(define-record-type* <daynight-location>
  daynight-location make-daynight-location daynight-location?
  (latitude  daynight-location-latitude)    ; degrees, north positive
  (longitude daynight-location-longitude))  ; degrees, east positive

;; Matches the Asia/Singapore timezone in system-config.scm.  Near the equator
;; sunrise and sunset barely move: roughly 06:47 and 18:51 all year round.
(define %singapore
  (daynight-location
   (latitude 1.35)
   (longitude 103.82)))

;; The light and dark halves of every config this script swaps.  One local-file
;; for the whole directory, so the three consumers below share a single store
;; item instead of importing the same files three times over.
(define %palettes
  (local-file "../../../../daynight" "daynight-palettes" #:recursive? #t))

(define (daynight-script location)
  "Return a program that repaints the desktop for the current time of day at
LOCATION.  Given \"light\", \"dark\" or \"auto\" it forces that mode;
\"status\" reports the sun's elevation and changes nothing."
  (program-file
   "daynight"
   (with-imported-modules '((guix build utils))
     #~(begin
         (use-modules (guix build utils)
                      (ice-9 format)
                      (ice-9 match)
                      (ice-9 textual-ports))

         ;;;
         ;;; Where the sun is.
         ;;;
         ;; NOAA's solar position algorithm.  We only ever ask "is the sun up
         ;; right now", so this computes the current elevation directly rather
         ;; than solving for the sunrise and sunset instants.  That sidesteps
         ;; the acos domain error the sunrise form hits during polar day and
         ;; night, and needs no timezone data: the input is a UTC instant.
         (define pi* 3.141592653589793)
         (define (deg->rad d) (* d (/ pi* 180)))
         (define (rad->deg r) (* r (/ 180 pi*)))
         (define (sin* d) (sin (deg->rad d)))
         (define (cos* d) (cos (deg->rad d)))
         (define (tan* d) (tan (deg->rad d)))

         (define (solar-elevation seconds latitude longitude)
           "Degrees of the sun above the horizon at the instant SECONDS (Unix
time), seen from LATITUDE/LONGITUDE, north and east positive."
           (let* ((jd  (+ 2440587.5 (/ seconds 86400.0)))
                  (t   (/ (- jd 2451545.0) 36525.0))
                  ;; geometric mean longitude and mean anomaly of the sun
                  (l0  (+ 280.46646 (* t (+ 36000.76983 (* t 0.0003032)))))
                  (m   (+ 357.52911 (* t (- 35999.05029 (* 0.0001537 t)))))
                  (e   (- 0.016708634 (* t (+ 0.000042037 (* 0.0000001267 t)))))
                  ;; equation of the centre, giving true then apparent longitude
                  (c   (+ (* (sin* m)
                             (- 1.914602 (* t (+ 0.004817 (* 0.000014 t)))))
                          (* (sin* (* 2 m)) (- 0.019993 (* 0.000101 t)))
                          (* (sin* (* 3 m)) 0.000289)))
                  (lam (- (+ l0 c)
                          0.00569
                          (* 0.00478 (sin* (- 125.04 (* 1934.136 t))))))
                  ;; obliquity of the ecliptic, corrected for nutation
                  (e0  (+ 23 (/ (+ 26 (/ (- 21.448
                                            (* t (+ 46.815
                                                    (* t (- 0.00059
                                                            (* t 0.001813))))))
                                         60))
                                60)))
                  (eps (+ e0 (* 0.00256 (cos* (- 125.04 (* 1934.136 t))))))
                  (dec (rad->deg (asin (* (sin* eps) (sin* lam)))))
                  ;; equation of time, in minutes
                  (y   (let ((h (tan* (/ eps 2)))) (* h h)))
                  (eot (* 4 (rad->deg
                             (+ (* y (sin* (* 2 l0)))
                                (* -2 e (sin* m))
                                (* 4 e y (sin* m) (cos* (* 2 l0)))
                                (* -0.5 y y (sin* (* 4 l0)))
                                (* -1.25 e e (sin* (* 2 m)))))))
                  ;; true solar time, then the hour angle it implies
                  (utc-minutes (/ (euclidean-remainder seconds 86400) 60.0))
                  (tst (euclidean-remainder (+ utc-minutes eot (* 4 longitude))
                                            1440))
                  (ha  (- (/ tst 4) 180))
                  (cosz (+ (* (sin* latitude) (sin* dec))
                           (* (cos* latitude) (cos* dec) (cos* ha)))))
             ;; clamp: rounding can push cosz a hair outside acos's domain
             (- 90 (rad->deg (acos (max -1.0 (min 1.0 cosz)))))))

         (define latitude #$(daynight-location-latitude location))
         (define longitude #$(daynight-location-longitude location))

         ;; -0.833 degrees is the conventional sunrise/sunset altitude: the
         ;; sun's upper limb touching a horizon lowered by refraction.  It is
         ;; why a day runs a few minutes longer than geometry alone makes it.
         (define (daytime? seconds)
           (> (solar-elevation seconds latitude longitude) -0.833))

         ;;;
         ;;; Repainting.
         ;;;
         (define palettes #$%palettes)
         (define home (getenv "HOME"))
         (define config-home
           (or (getenv "XDG_CONFIG_HOME") (string-append home "/.config")))
         (define state-file
           (string-append (or (getenv "XDG_STATE_HOME")
                              (string-append home "/.local/state"))
                          "/daynight"))

         (define (palette name) (string-append palettes "/" name))

         (define (install! source destination)
           "Copy SOURCE over DESTINATION atomically, so no reader ever sees a
half-written config."
           (let ((temp (string-append destination ".tmp")))
             (mkdir-p (dirname destination))
             (copy-file source temp)
             (chmod temp #o644)
             (rename-file temp destination)))

         (define (run program . args)
           "Run PROGRAM, reporting whether it succeeded.  A compositor that is
not running, or a terminal that has already exited, must not fail the switch."
           (zero? (status:exit-val (apply system* program args))))

         (define (apply-mode! mode)
           ;; settings.ini is the fallback path, read once at startup.  It
           ;; matters only when the portal is unreachable: libgdk-3 and GTK 4
           ;; both subscribe to the portal's SettingChanged signal and retheme
           ;; live off the dconf keys written at the end of this procedure.
           (install! (palette (string-append "gtk-" mode ".ini"))
                     (string-append config-home "/gtk-3.0/settings.ini"))
           (install! (palette (string-append "gtk-" mode ".ini"))
                     (string-append config-home "/gtk-4.0/settings.ini"))

           ;; foot keeps both palettes loaded -- they are declared statically
           ;; as [colors-dark] and [colors-light] in foot.ini -- and switches
           ;; between them on a signal: SIGUSR1 selects dark, SIGUSR2 light.
           ;; That retints terminals already open.  theme.ini only sets which
           ;; palette a terminal started later begins with.
           (install! (palette (string-append "foot-" mode ".ini"))
                     (string-append config-home "/foot/theme.ini"))
           (run #$(file-append procps "/bin/pkill")
                (if (string=? mode "dark") "-USR1" "-USR2")
                "-x" "foot")

           (install! (palette (string-append "niri-" mode ".kdl"))
                     (string-append config-home "/niri/colors.kdl"))
           (run #$(file-append niri "/bin/niri") "msg" "action"
                "load-config-file")

           ;; The portal answers org.freedesktop.appearance/color-scheme out of
           ;; these two keys, which is how Firefox, Electron and GTK 4 learn the
           ;; preference.  portals.conf is what makes the gtk backend load under
           ;; niri at all; without it, writing these is inert.
           (run #$(file-append dconf "/bin/dconf") "write"
                "/org/gnome/desktop/interface/color-scheme"
                (if (string=? mode "dark") "'prefer-dark'" "'prefer-light'"))
           (run #$(file-append dconf "/bin/dconf") "write"
                "/org/gnome/desktop/interface/gtk-theme"
                (if (string=? mode "dark") "'Adwaita-dark'" "'Adwaita'"))

           ;; xdg-desktop-portal discovers its backends (portal-gtk in our
           ;; case) at startup.  If it started before the gtk backend was
           ;; reachable, org.freedesktop.portal.Settings stays unimplemented
           ;; and the dconf writes above are invisible to apps.  Killing the
           ;; portal lets D-Bus auto-activate a fresh instance that picks up
           ;; portals.conf and the gtk backend.  We only do this when the
           ;; interface is actually missing, so normal sunrise/sunset switches
           ;; never disrupt open file-picker dialogs.
           (unless (zero?
                    (status:exit-val
                     (system* #$(file-append dbus "/bin/dbus-send")
                              "--session" "--print-reply"
                              "--dest=org.freedesktop.portal.Desktop"
                              "/org/freedesktop/portal/desktop"
                              "org.freedesktop.portal.Settings.Read"
                              "string:org.freedesktop.appearance"
                              "string:color-scheme")))
             (run #$(file-append procps "/bin/pkill")
                  "-x" "xdg-desktop-po")))

         (define (recorded-mode)
           (catch #t
             (lambda ()
               (string-trim-both
                (call-with-input-file state-file get-string-all)))
             (lambda _ #f)))

         (define (record-mode! mode)
           (mkdir-p (dirname state-file))
           (call-with-output-file state-file
             (lambda (port) (display mode port))))

         (define (switch! mode force?)
           (unless (and (not force?) (equal? mode (recorded-mode)))
             (apply-mode! mode)
             (record-mode! mode)
             (format #t "daynight: ~a mode~%" mode)))

         (define (auto-mode)
           (if (daytime? (current-time)) "light" "dark"))

         (match (cdr (command-line))
           (() (switch! (auto-mode) #f))
           (("auto") (switch! (auto-mode) #t))
           (("light") (switch! "light" #t))
           (("dark") (switch! "dark" #t))
           (("status")
            (let ((now (current-time)))
              (format #t "sun ~,2f deg, ~a~%  auto: ~a, applied: ~a~%"
                      (solar-elevation now latitude longitude)
                      (if (daytime? now) "up" "down")
                      (auto-mode)
                      (or (recorded-mode) "never run"))))
           (_
            (format (current-error-port)
                    "usage: daynight [auto|light|dark|status]~%")
            (exit 1)))))))

(define* (daynight-home-services #:key (location %singapore)
                                 (schedule "*/10 * * * *"))
  "Return home services keeping the desktop's light/dark mode in step with the
sun at LOCATION, re-checking on SCHEDULE, in Vixie cron syntax."
  (let ((script (daynight-script location)))
    (list
     ;; Run once at activation as well.  This seeds the generated files, which
     ;; matters because foot.ini and config.kdl `include` them: when they are
     ;; absent foot refuses to start and niri reports a config error.
     (simple-service 'daynight-activation
                     home-activation-service-type
                     #~(system* #$script))
     (simple-service 'daynight-timer
                     home-shepherd-service-type
                     (list (shepherd-timer
                            '(daynight)
                            schedule
                            #~(#$script)
                            #:documentation
                            "Switch light/dark at sunrise and sunset."))))))
