;;; tailscale service --- runs tailscaled under Shepherd
;;;
;;; Guix has no upstream tailscale-service-type, so this defines a minimal
;;; one: it starts `tailscaled` (from (custompkgs tailscale)) as a Shepherd
;;; service and puts `tailscale`/`tailscaled` on PATH.  Authenticating the
;;; node (`tailscale up`) is still a manual, one-time step.

(define-module (dotfiles system services tailscale)
  #:use-module (custompkgs tailscale)
  #:use-module (gnu services)
  #:use-module (gnu services shepherd)
  #:use-module (gnu system shadow)
  #:use-module (guix gexp)
  #:use-module (guix records)
  #:export (tailscale-configuration
            tailscale-configuration?
            tailscale-service-type))

(define-record-type* <tailscale-configuration>
  tailscale-configuration make-tailscale-configuration
  tailscale-configuration?
  (tailscale     tailscale-configuration-tailscale
                 (default tailscale))
  (state-dir     tailscale-configuration-state-dir
                 (default "/var/lib/tailscale")))

(define (tailscale-shepherd-service config)
  (let ((tailscale (tailscale-configuration-tailscale config))
        (state-dir (tailscale-configuration-state-dir config)))
    (list (shepherd-service
           (documentation "Run the Tailscale mesh VPN daemon.")
           (provision '(tailscaled))
           (requirement '(networking))
           (start #~(make-forkexec-constructor
                     (list #$(file-append tailscale "/sbin/tailscaled")
                           "--state" (string-append #$state-dir "/tailscaled.state")
                           "--socket" "/var/run/tailscale/tailscaled.sock")
                     #:log-file "/var/log/tailscaled.log"))
           (stop #~(make-kill-destructor))))))

(define (tailscale-activation config)
  (let ((state-dir (tailscale-configuration-state-dir config)))
    #~(begin
        (use-modules (guix build utils))
        (mkdir-p #$state-dir)
        (mkdir-p "/var/run/tailscale"))))

(define tailscale-service-type
  (service-type
   (name 'tailscale)
   (extensions
    (list (service-extension shepherd-root-service-type
                              tailscale-shepherd-service)
          (service-extension activation-service-type
                              tailscale-activation)
          (service-extension profile-service-type
                              (lambda (config)
                                (list (tailscale-configuration-tailscale config))))))
   (default-value (tailscale-configuration))
   (description "Run the Tailscale mesh VPN daemon (@command{tailscaled})
and put @command{tailscale}/@command{tailscaled} on the system profile.
Run @command{sudo tailscale up} once to authenticate the node.")))
