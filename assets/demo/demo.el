;;; demo.el --- drive grammar-card to make screenshots  -*- lexical-binding: t; -*-
(add-to-list 'load-path (expand-file-name "../.."))
(package-initialize)  ; finds posframe installed from MELPA
(setq inhibit-startup-screen t
      ring-bell-function #'ignore
      make-backup-files nil
      auto-save-default nil)
(menu-bar-mode -1) (tool-bar-mode -1) (scroll-bar-mode -1)
(load-theme 'modus-operandi t)
(set-face-attribute 'default nil :family "DejaVu Sans Mono" :height 150)
(setq default-frame-alist '((left . 0) (top . 0) (width . 92) (height . 22)
                            (internal-border-width . 16)))
(modify-frame-parameters nil '((left . 0) (top . 0) (width . 92) (height . 22)
                               (internal-border-width . 16)))
(require 'posframe)
(require 'grammar-card)

(load (expand-file-name "demo-backend.el"))

(setq grammar-card-backend #'demo-backend
      grammar-card-show-delay 0.4
      grammar-card-auto-check nil)

(defvar demo-out (or (getenv "DEMO_OUT") "frames"))
(defvar demo-n 0)
(defvar demo-key "")

(defun demo-header ()
  (if (string-empty-p demo-key) ""
    (concat (propertize " Key: " 'face 'shadow)
            (propertize demo-key 'face '(:weight bold :foreground "#2f4fd1")))))

(defun demo-snap (name &optional ms)
  "Save the screen as NNN-NAME-MS.png."
  (redisplay t)
  (sit-for 0.25)
  (redisplay t)
  (call-process "import" nil nil nil "-window" "root"
                (format "%s/%03d-%s-%d.png" demo-out (cl-incf demo-n) name (or ms 1200))))

(find-file "notes.org")
(setq-local header-line-format '(:eval (demo-header)))
(org-mode)
(setq-local header-line-format '(:eval (demo-header)))
(grammar-card-mode 1)
(goto-char (point-min))
(set-mouse-pixel-position (selected-frame) 1220 20)

;; Under Xvfb the first frame sometimes opens at half width.  Set the
;; size again once Emacs has settled, before the scene starts.
(run-at-time 1.0 nil (lambda ()
                       (set-frame-size (selected-frame) 92 22)
                       (set-frame-position (selected-frame) 0 0)))
