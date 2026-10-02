;; -*- lexical-binding: t; -*-

(setq package-enable-at-startup nil)
(setq evil-want-keybinding nil)

(require 'evil)
(require 'evil-collection)
(require 'magit)
(require 'slime)
(require 'paredit)
(require 'treemacs)
(require 'evil-tutor)

(setq treemacs-width 30)
(define-key evil-normal-state-map (kbd "C-\\") 'treemacs)

;; for nifty line numbers
(global-display-line-numbers-mode 1)
(setq display-line-numbers-type 'relative)
(setq display-line-numbers-widen t)

(global-hl-line-mode 1)
(setq hl-line-sticky-flag nil)

(slime-setup '(slime-fancy slime-quicklisp slime-asdf))
(setq inferior-lisp-program "sbcl")

(dolist (hook '(emacs-lisp-mode-hook
                lisp-mode-hook
                lisp-interaction-mode-hook
                slime-repl-mode-hook
                scheme-mode-hook))
  (add-hook hook #'paredit-mode))

(evil-mode 1)
(evil-collection-init)
(evil-set-initial-state 'slime-repl-mode 'emacs)
