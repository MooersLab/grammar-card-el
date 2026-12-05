;;; live-check.el --- Send one real request to LanguageTool -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; Run with:  make live
;; This checks that your server settings work.  It needs a network
;; connection, or a local LanguageTool server if you set
;; `grammar-card-server-url' to a localhost address.

;;; Code:

(require 'grammar-card)

(let ((done nil)
      (text "Essentially, he was providing me with a review of what he has created. He showed me a error."))
  (grammar-card-languagetool-backend
   text
   (lambda (issues)
     (dolist (i issues)
       (princ (format "%-20s %-35S -> %S\n"
                      (plist-get i :label)
                      (substring text (plist-get i :beg) (plist-get i :end))
                      (seq-take (plist-get i :replacements) 3))))
     (setq done t)))
  (with-timeout (30 (princ "No reply within 30 seconds.\n") (kill-emacs 1))
    (while (not done) (accept-process-output nil 0.1))))

;;; live-check.el ends here
