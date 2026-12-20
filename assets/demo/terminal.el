;;; terminal.el --- set up Emacs for the terminal GIF  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; make-terminal-gif.py loads this file in "emacs -nw".

;;; Code:

(add-to-list 'load-path (expand-file-name "../.."))
(load (expand-file-name "demo-backend.el") nil t)
(setq inhibit-startup-screen t
      make-backup-files nil
      auto-save-default nil
      create-lockfiles nil
      vc-handled-backends nil  ; keep the branch name off the mode line
      grammar-card-backend #'demo-backend
      grammar-card-auto-check nil)
(menu-bar-mode -1)
(load-theme 'modus-operandi t)
(find-file "notes.org")
(grammar-card-mode 1)
(message nil)

;;; terminal.el ends here
