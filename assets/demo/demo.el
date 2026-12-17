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

;; Demo backend.  It returns canned suggestions in the same shape the
;; LanguageTool backend returns, so the pictures do not need a network.
(defconst demo-rules
  '(("providing me with a review of" "style" "STYLE" "PROVIDE_REVIEW"
     "This phrase is wordy. A single verb is clearer."
     ("reviewing" "giving me a review of"))
    ("a error" "grammar" "GRAMMAR" "EN_A_VS_AN"
     "Use \"an\" instead of \"a\" if the following word starts with a vowel sound."
     ("an error"))
    ("teh" "misspelling" "TYPOS" "MORFOLOGIK_RULE_EN_US"
     "Possible spelling mistake found."
     ("the" "tech" "ten" "tea"))
    ("in order to" "style" "REDUNDANCY" "IN_ORDER_TO"
     "\"In order to\" can often be shortened to \"to\"."
     ("to"))
    ("very unique" "style" "STYLE" "VERY_UNIQUE"
     "\"Unique\" is an absolute. Drop the intensifier."
     ("unique"))))

(defun demo-backend (text callback)
  (let (issues)
    (dolist (r demo-rules)
      (let ((start 0))
        (while (string-match (regexp-quote (nth 0 r)) text start)
          (push (grammar-card--make-issue
                 :beg (match-beginning 0) :end (match-end 0)
                 :label (grammar-card--label (nth 1 r) (nth 2 r))
                 :kind (grammar-card--kind (nth 1 r))
                 :rule-id (nth 3 r) :message (nth 4 r)
                 :replacements (nth 5 r))
                issues)
          (setq start (match-end 0)))))
    (funcall callback (sort issues (lambda (a b) (< (plist-get a :beg) (plist-get b :beg)))))))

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
