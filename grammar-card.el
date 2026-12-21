;;; grammar-card.el --- Grammarly-style suggestion cards for prose -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Blaine Mooers

;; Author: Blaine Mooers <blaine-mooers@ou.edu>
;; Maintainer: Blaine Mooers <blaine-mooers@ou.edu>
;; Version: 0.5.2
;; Package-Requires: ((emacs "28.1") (transient "0.4"))
;; Keywords: wp, convenience
;; URL: https://github.com/MooersLab/grammar-card-el
;; SPDX-License-Identifier: GPL-3.0-or-later

;; This file is not part of GNU Emacs.

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; grammar-card underlines writing issues in a buffer and shows a
;; small card near the issue, much like the pop-up in the Grammarly
;; web editor.  The card shows a category label such as "Improve
;; wording", the old text struck through in red, the proposed
;; replacement in blue, and a short explanation.  You can accept the
;; suggestion, pick an alternative, jump to the next issue, dismiss
;; the issue, or ignore the rule for the rest of the session.
;;
;; The default backend is LanguageTool.  It works with the free
;; public server at https://api.languagetool.org, with a Premium
;; account, or with a LanguageTool server running on your own
;; computer.  You can also plug in your own backend function (for
;; example, one that asks a large language model for suggestions).
;;
;; The card is drawn in a child frame with the posframe package when
;; posframe is installed and Emacs runs in a graphical frame.  In a
;; terminal, or without posframe, the card is drawn as a block of
;; text under the current line.
;;
;; Quick start:
;;
;;   (require 'grammar-card)
;;   (add-hook 'org-mode-hook #'grammar-card-mode)
;;   (add-hook 'markdown-mode-hook #'grammar-card-mode)
;;
;; Then move point onto an underlined word and wait half a second,
;; or press C-c g n to jump to the next issue and open its card.
;; Press C-c g m for a menu of all commands.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'url)
(require 'url-http)
(require 'url-util)
(require 'seq)
(require 'transient)

;; posframe is optional.  These declarations tell the byte compiler
;; that the functions exist somewhere, so it does not warn about them.
(declare-function posframe-show "posframe")
(declare-function posframe-hide "posframe")
(declare-function posframe-workable-p "posframe")
(declare-function posframe-poshandler-point-bottom-left-corner "posframe" (info))

;; `url-http-end-of-headers' and `url-http-response-status' are
;; buffer-local variables set by url-http.  Declaring them here keeps
;; the byte compiler quiet.
(defvar url-http-end-of-headers)
(defvar url-http-response-status)

;; These are defined further down in this file.  The forward
;; declarations let earlier functions refer to them without warnings.
(defvar grammar-card-mode)
(defvar grammar-card-card-map)


;;;; User options

(defgroup grammar-card nil
  "Grammarly-style suggestion cards for prose."
  :group 'text
  :prefix "grammar-card-")

(defcustom grammar-card-server-url "https://api.languagetool.org"
  "Base URL of the LanguageTool server.
Use \"https://api.languagetool.org\" for the free public server,
\"https://api.languagetoolplus.com\" for a Premium account, or a
local address such as \"http://localhost:8081\" for a server
running on your own computer."
  :type 'string)

(defcustom grammar-card-language "en-US"
  "Language code sent to LanguageTool, such as \"en-US\" or \"auto\"."
  :type 'string)

(defcustom grammar-card-username nil
  "LanguageTool Premium user name (your account e-mail), or nil."
  :type '(choice (const :tag "None" nil) string))

(defcustom grammar-card-api-key nil
  "LanguageTool Premium API key, or nil.
To keep the key out of your init file, set this from auth-source
or an environment variable."
  :type '(choice (const :tag "None" nil) string))

(defcustom grammar-card-level "default"
  "LanguageTool checking level.
The value \"picky\" turns on extra style rules.  These rules give
more of the \"Improve wording\" suggestions that Grammarly shows."
  :type '(choice (const "default") (const "picky")))

(defcustom grammar-card-disabled-rules '("WHITESPACE_RULE")
  "LanguageTool rule IDs that should never be reported."
  :type '(repeat string))

(defcustom grammar-card-backend #'grammar-card-languagetool-backend
  "Function that finds issues in a string of text.
The function is called with two arguments, TEXT and CALLBACK.  It
must call CALLBACK exactly once with a list of issue plists.  Each
plist holds at least :beg and :end, which are zero-based character
offsets into TEXT.  The other keys are :message, :label, :kind,
:replacements, and :rule-id.  See `grammar-card--make-issue'."
  :type 'function)

(defcustom grammar-card-auto-check t
  "When non-nil, check edited paragraphs after Emacs is idle."
  :type 'boolean)

(defcustom grammar-card-check-delay 2.0
  "Seconds of idle time after an edit before the edit is checked."
  :type 'number)

(defcustom grammar-card-show-delay 0.5
  "Seconds of idle time on an issue before its card appears.
Set to nil to open cards only by command."
  :type '(choice (const :tag "Never automatically" nil) number))

(defcustom grammar-card-max-chars 20000
  "Largest number of characters sent to the backend in one request.
The free public LanguageTool server accepts about 20,000."
  :type 'integer)

(defcustom grammar-card-context-chars 24
  "Number of characters of context shown on each side in the card."
  :type 'integer)

(defcustom grammar-card-card-width 56
  "Width of the card in columns."
  :type 'integer)

(defcustom grammar-card-max-alternatives 5
  "Largest number of replacements listed in a card."
  :type 'integer)

(defcustom grammar-card-advance-after-accept t
  "When non-nil, open the next issue after you accept or dismiss one."
  :type 'boolean)

(defcustom grammar-card-ret-accepts nil
  "When non-nil, one key accepts the first suggestion of the card at point.
The key is RET unless you change `grammar-card-quick-accept-keys'.
This works while a card is showing for the issue under the cursor,
so you do not need to open the card actions first.  When no card is
showing, or the issue has no suggestion, the key does its usual job,
such as inserting a newline."
  :type 'boolean)

(defun grammar-card--set-and-refresh-keys (symbol value)
  "Set SYMBOL to VALUE and rebuild the keymap on the underlines."
  (set-default symbol value)
  (when (boundp 'grammar-card-issue-map)
    (grammar-card--fill-issue-map grammar-card-issue-map)))

(defcustom grammar-card-quick-accept-keys '("RET")
  "Keys that accept the card at point when `grammar-card-ret-accepts' is on.
Each entry is a key in the format of `kbd', such as \"RET\" or
\"TAB\".  Use \"TAB\" if RET is taken by another package, or
list both.  Set this with Customize or `setopt' so the change takes
effect at once; after a plain `setq', run
`grammar-card-refresh-keys'."
  :type '(repeat (choice (const "RET") (const "TAB") (string :tag "Other key")))
  :set #'grammar-card--set-and-refresh-keys)

(defcustom grammar-card-card-keys
  '((close . ("<escape>"))
    (next . ("M-n"))
    (previous . ("M-p"))
    (reject . ("M-r")))
  "Keys that act on the card showing for the issue under the cursor.
Each entry is (ACTION . KEYS).  ACTION is `close' (hide the card),
`next' or `previous' (move to another issue), or `reject' (dismiss
the suggestion for this buffer).  KEYS is a list of keys in the
format of `kbd'.  The keys work only while a card is showing for
the issue under the cursor.  Everywhere else they keep their usual
jobs.  These keys work whether or not `grammar-card-ret-accepts'
is on.  Set this with Customize or `setopt', or run
`grammar-card-refresh-keys' after a plain `setq'."
  :type '(alist :key-type (choice (const close) (const next)
                                  (const previous) (const reject))
                :value-type (repeat string))
  :set #'grammar-card--set-and-refresh-keys)

(defcustom grammar-card-use-posframe t
  "When non-nil, draw the card in a posframe child frame if possible."
  :type 'boolean)

(defcustom grammar-card-ignored-faces
  '(org-code org-verbatim org-block org-block-begin-line
    org-block-end-line org-meta-line org-latex-and-related
    org-link org-document-info-keyword org-property-value
    org-special-keyword org-drawer org-table org-date
    font-lock-comment-face font-lock-comment-delimiter-face
    font-lock-keyword-face font-lock-constant-face
    font-lock-string-face font-latex-math-face
    font-latex-sedate-face font-latex-verbatim-face
    markdown-code-face markdown-inline-code-face
    markdown-pre-face markdown-url-face)
  "Faces that mark text which should not be checked.
An issue whose first character has one of these faces is skipped.
This hides false alarms inside code blocks, math, links, and
LaTeX commands."
  :type '(repeat face))

(defcustom grammar-card-keymap-prefix (kbd "C-c g")
  "Prefix key for `grammar-card-command-map' in `grammar-card-mode'.
Set this before the mode is first turned on, or set it to nil and
bind `grammar-card-command-map' yourself."
  :type '(choice (const :tag "No prefix" nil) key-sequence))


;;;; Faces

(defface grammar-card-correctness-face
  '((((supports :underline (:style line)))
     :underline (:color "#e5484d" :style line))
    (t :underline t))
  "Underline for spelling, grammar, and punctuation issues.")

(defface grammar-card-clarity-face
  '((((supports :underline (:style line)))
     :underline (:color "#3e63dd" :style line))
    (t :underline t))
  "Underline for wording, style, and clarity issues.")

(defface grammar-card-active-face
  '((((background light)) :background "#dfe6fb")
    (t :background "#2a3558"))
  "Highlight for the issue whose card is open.")

(defface grammar-card-card-face
  '((((background light)) :background "#ffffff" :foreground "#1c2024")
    (t :background "#1f2228" :foreground "#e6e6e6"))
  "Background and text colors of the card.")

(defface grammar-card-label-face
  '((t :inherit shadow))
  "Face of the category label at the top of the card.")

(defface grammar-card-old-face
  '((((background light))
     :strike-through t :foreground "#ce2c31" :background "#ffe5e5")
    (t :strike-through t :foreground "#ff7b7b" :background "#4a1f22"))
  "Face of the old text that a suggestion removes.")

(defface grammar-card-new-face
  '((((background light))
     :weight bold :foreground "#2f4fd1" :background "#e4ebff")
    (t :weight bold :foreground "#9db1ff" :background "#25305a"))
  "Face of the new text that a suggestion inserts.")

(defface grammar-card-hint-face
  '((t :inherit shadow :height 0.9))
  "Face of the key hints at the bottom of the card.")


;;;; Buffer-local state

(defvar-local grammar-card--dismissed nil
  "Issues dismissed in this buffer.
Each entry is a cons cell (RULE-ID . TEXT).  A later check does not
report the same rule on the same text again.")

(defvar-local grammar-card--ignored-rules nil
  "Rule IDs ignored in this buffer for this session.")

(defvar-local grammar-card--current nil
  "Overlay of the issue whose card is open, or nil.")

(defvar-local grammar-card--closed nil
  "Issue overlay whose card was closed by hand, or nil.
Its card does not reopen by itself until the cursor leaves it.")

(defvar-local grammar-card--session nil
  "Non-nil while a card session with single-key commands is active.")

(defvar-local grammar-card--card-overlay nil
  "Overlay that draws the card in a terminal, or nil.")

(defvar-local grammar-card--dirty-beg nil
  "Marker at the start of text edited since the last check.")

(defvar-local grammar-card--dirty-end nil
  "Marker at the end of text edited since the last check.")

(defvar-local grammar-card--check-timer nil
  "Idle timer that will check the edited text.")

(defvar grammar-card--show-timer nil
  "Global idle timer that opens the card for the issue at point.")

(defconst grammar-card--card-key-commands
  '((close . grammar-card-close)
    (next . grammar-card-next)
    (previous . grammar-card-previous)
    (reject . grammar-card-dismiss))
  "Commands behind the actions in `grammar-card-card-keys'.")

;; `grammar-card-issue-map' sits on every underline.  Each key in it
;; is a "menu-item" with a filter, which Emacs calls each time the key
;; is pressed.  The filter returns the command only when it should run
;; (for a quick-accept key such as RET, only when
;; `grammar-card-ret-accepts' is on and a card is showing for the
;; issue at point).  Otherwise it returns nil, and Emacs falls back to
;; the usual command of the key in that buffer (for example
;; `org-return').

(defun grammar-card--showing-issue-at-point ()
  "Return the issue overlay at point if its card is showing, else nil."
  (let ((ov (grammar-card--issue-at (point))))
    (and ov (eq ov grammar-card--current) ov)))

(defun grammar-card--ret-filter (command)
  "Return COMMAND if RET should accept the suggestion at point, else nil."
  (let ((ov (grammar-card--showing-issue-at-point)))
    (when (and grammar-card-ret-accepts
               ov
               (grammar-card--issue-prop ov :replacements))
      command)))

(defun grammar-card--card-filter (command)
  "Return COMMAND if a card is showing for the issue at point, else nil."
  (when (grammar-card--showing-issue-at-point)
    command))

(defun grammar-card--bind-quick-accept-keys (map)
  "Bind each of `grammar-card-quick-accept-keys' in MAP."
  (let ((item '(menu-item "" grammar-card-accept
                          :filter grammar-card--ret-filter)))
    (dolist (key grammar-card-quick-accept-keys)
      (define-key map (kbd key) item)
      ;; In a graphical Emacs the Return and Tab keys send <return>
      ;; and <tab>.  Bind those too, so modes that bind them directly
      ;; do not win.
      (cond ((equal key "RET") (define-key map (kbd "<return>") item))
            ((equal key "TAB") (define-key map (kbd "<tab>") item))))))

(defun grammar-card--bind-card-keys (map)
  "Bind the close, next, previous, and reject keys in MAP.
The keys come from `grammar-card-card-keys'.  Entries with an
unknown action are skipped."
  (pcase-dolist (`(,action . ,keys) grammar-card-card-keys)
    (when-let* ((command (alist-get action grammar-card--card-key-commands)))
      (dolist (key keys)
        (define-key map (kbd key)
                    `(menu-item "" ,command
                                :filter grammar-card--card-filter))))))

(defun grammar-card--fill-issue-map (map)
  "Empty MAP, then bind the quick-accept keys and the card keys in it.
Return MAP."
  (setcdr map nil)
  (grammar-card--bind-quick-accept-keys map)
  ;; Customize can call this function while this file loads, before
  ;; `grammar-card-card-keys' exists.
  (when (boundp 'grammar-card-card-keys)
    (grammar-card--bind-card-keys map))
  map)

(defvar grammar-card-issue-map
  (grammar-card--fill-issue-map (make-sparse-keymap))
  "Keymap placed on each underlined issue.")

(defun grammar-card-refresh-keys ()
  "Rebuild the quick-accept keys and the card keys.
Run this after a `setq' of `grammar-card-quick-accept-keys' or
`grammar-card-card-keys'."
  (interactive)
  (grammar-card--fill-issue-map grammar-card-issue-map))


;;;; Converting LanguageTool offsets

;; LanguageTool is written in Java.  Java counts characters in UTF-16
;; units, so one emoji or other rare character counts as 2.  Emacs
;; counts every character as 1.  Without a conversion, every
;; underline after an emoji would be shifted by one character.

(defun grammar-card--utf16-units (char)
  "Return how many UTF-16 units CHAR takes: 2 for a rare character, else 1."
  (if (> char #xFFFF) 2 1))

(defun grammar-card--utf16-converter (text)
  "Return a function to turn a UTF-16 offset in TEXT into a char offset."
  (if (not (string-match-p "[\U00010000-\U0010FFFF]" text))
      ;; Fast path: no rare characters, so the two counts agree.
      #'identity
    ;; Slow path: build a lookup table from UTF-16 offset to char offset.
    (let* ((units (cl-loop for ch across text
                           sum (grammar-card--utf16-units ch)))
           (table (make-vector (1+ units) 0))
           (u 0))
      (dotimes (i (length text))
        (aset table u i)
        (when (> (aref text i) #xFFFF)
          ;; The second half of a surrogate pair maps to the next char.
          (aset table (1+ u) (1+ i)))
        (setq u (+ u (grammar-card--utf16-units (aref text i)))))
      (aset table units (length text))
      (lambda (offset) (aref table (min offset units))))))


;;;; Labels and kinds

(defun grammar-card--label (issue-type category-id)
  "Return a Grammarly-like label for ISSUE-TYPE and CATEGORY-ID.
Both arguments are strings from a LanguageTool match, or nil."
  (cond
   ((equal category-id "REDUNDANCY") "Remove wordiness")
   ((equal category-id "CASING") "Fix capitalization")
   ((equal issue-type "misspelling") "Correct spelling")
   ((equal issue-type "grammar") "Correct grammar")
   ((equal issue-type "typographical") "Fix punctuation")
   ((equal issue-type "duplication") "Remove repetition")
   ((equal issue-type "inconsistency") "Make consistent")
   ((member issue-type '("style" "register" "locale-violation"))
    "Improve wording")
   ((member category-id '("STYLE" "PLAIN_ENGLISH" "WORDINESS"))
    "Improve wording")
   ((equal category-id "PUNCTUATION") "Fix punctuation")
   (t "Review suggestion")))

(defun grammar-card--kind (issue-type)
  "Return the symbol `correctness' or `clarity' for ISSUE-TYPE.
The kind picks the underline color."
  (if (member issue-type '("misspelling" "grammar" "typographical"
                           "duplication" "inconsistency"))
      'correctness
    'clarity))

(cl-defun grammar-card--make-issue (&key beg end message label kind
                                         replacements rule-id)
  "Return an issue plist.
BEG and END are character offsets.  MESSAGE explains the issue.
LABEL is the heading of the card.  KIND is `correctness' or
`clarity'.  REPLACEMENTS is a list of strings.  RULE-ID names the
rule that found the issue."
  (list :beg beg :end end
        :message (or message "")
        :label (or label "Review suggestion")
        :kind (or kind 'clarity)
        :replacements replacements
        :rule-id (or rule-id "UNKNOWN")))


;;;; LanguageTool backend

(defun grammar-card--languagetool-params (text)
  "Return the form fields of a LanguageTool request for TEXT.
The value is a list of (NAME VALUE) lists for `url-build-query-string'."
  (delq nil
        (list (list "text" text)
              (list "language" grammar-card-language)
              (list "level" grammar-card-level)
              (when grammar-card-disabled-rules
                (list "disabledRules"
                      (string-join grammar-card-disabled-rules ",")))
              (when grammar-card-username
                (list "username" grammar-card-username))
              (when grammar-card-api-key
                (list "apiKey" grammar-card-api-key)))))

(defun grammar-card--match-to-issue (match convert)
  "Turn MATCH, one entry of a LanguageTool reply, into an issue plist.
CONVERT is a function made by `grammar-card--utf16-converter'."
  (let* ((offset (alist-get 'offset match))
         (rule (alist-get 'rule match))
         (issue-type (alist-get 'issueType rule))
         (category-id (alist-get 'id (alist-get 'category rule))))
    (grammar-card--make-issue
     :beg (funcall convert offset)
     :end (funcall convert (+ offset (alist-get 'length match)))
     :message (alist-get 'message match)
     :label (grammar-card--label issue-type category-id)
     :kind (grammar-card--kind issue-type)
     :replacements (mapcar (lambda (r) (alist-get 'value r))
                           (alist-get 'replacements match))
     :rule-id (alist-get 'id rule))))

(defun grammar-card--parse-languagetool (json text)
  "Turn the parsed LanguageTool reply JSON into issue plists.
JSON is an alist made by `json-parse-string'.  TEXT is the string
that was checked; it is needed to convert UTF-16 offsets."
  (let ((convert (grammar-card--utf16-converter text)))
    (mapcar (lambda (match) (grammar-card--match-to-issue match convert))
            (alist-get 'matches json))))

(defun grammar-card--read-json-reply ()
  "Parse the JSON body of the HTTP reply in the current buffer."
  (goto-char (or url-http-end-of-headers (point-min)))
  (let ((body (decode-coding-string
               (buffer-substring-no-properties (point) (point-max))
               'utf-8)))
    (json-parse-string body :object-type 'alist :array-type 'list
                       :null-object nil :false-object nil)))

(defun grammar-card--handle-reply (status text callback)
  "Pass the issues in the current reply buffer to CALLBACK.
STATUS is the plist that `url-retrieve' supplies, and TEXT is the
text that was checked.  Report problems in the echo area.  The
reply buffer is always killed."
  (let ((reply-buffer (current-buffer)))
    (unwind-protect
        (if-let* ((err (plist-get status :error)))
            (message "grammar-card: request failed: %S" err)
          (condition-case e
              (funcall callback
                       (grammar-card--parse-languagetool
                        (grammar-card--read-json-reply) text))
            (error (message "grammar-card: bad reply (HTTP %s): %S"
                            url-http-response-status e))))
      (kill-buffer reply-buffer))))

(defun grammar-card-languagetool-backend (text callback)
  "Send TEXT to LanguageTool and call CALLBACK with the issues found.
The request runs in the background, so Emacs stays responsive."
  (let ((url-request-method "POST")
        (url-request-extra-headers
         '(("Content-Type" . "application/x-www-form-urlencoded")
           ("Accept" . "application/json")))
        (url-request-data
         (encode-coding-string
          (url-build-query-string (grammar-card--languagetool-params text))
          'utf-8)))
    (url-retrieve
     (concat (string-remove-suffix "/" grammar-card-server-url) "/v2/check")
     (lambda (status) (grammar-card--handle-reply status text callback))
     nil t t)))


;;;; Checking text and drawing underlines

(defun grammar-card--overlays (&optional beg end)
  "Return issue overlays between BEG and END, sorted by position."
  (sort (cl-remove-if-not
         (lambda (ov) (overlay-get ov 'grammar-card-issue))
         (overlays-in (or beg (point-min)) (or end (point-max))))
        (lambda (a b) (< (overlay-start a) (overlay-start b)))))

(defun grammar-card--issue-prop (ov prop)
  "Return property PROP of the issue plist stored on overlay OV."
  (plist-get (overlay-get ov 'grammar-card-issue) prop))

(defun grammar-card--clear (&optional beg end)
  "Delete issue overlays between BEG and END (default: whole buffer)."
  (dolist (ov (grammar-card--overlays beg end))
    (when (eq ov grammar-card--current)
      (grammar-card-hide))
    (delete-overlay ov)))

(defun grammar-card--face-ignored-p (pos)
  "Return non-nil if the text at POS has a face in `grammar-card-ignored-faces'."
  (let ((face (get-text-property pos 'face)))
    (cl-some (lambda (f) (memq f grammar-card-ignored-faces))
             (if (listp face) face (list face)))))

(defun grammar-card--skip-p (issue beg end)
  "Return non-nil if ISSUE, placed at BEG to END, should not be shown."
  (let ((rule (plist-get issue :rule-id)))
    (or (>= beg end)
        (member rule grammar-card--ignored-rules)
        (member (cons rule (buffer-substring-no-properties beg end))
                grammar-card--dismissed)
        (grammar-card--face-ignored-p beg))))

(defun grammar-card--overlay-modified (ov after &rest _)
  "Delete overlay OV once the text under it has been edited.
AFTER is non-nil when Emacs calls this after the change."
  (when after
    (delete-overlay ov)))

(defun grammar-card--ensure-faces (issues base)
  "Make font-lock assign faces up to the end of the last of ISSUES.
Ignored faces cannot be detected before this is done.  BASE is the
buffer position of offset 0 in the checked text."
  (when (and (bound-and-true-p font-lock-mode) issues)
    (let ((last-end (apply #'max (mapcar (lambda (i) (plist-get i :end))
                                         issues))))
      (font-lock-ensure base (min (point-max) (+ base last-end))))))

(defun grammar-card--underline (issue beg end)
  "Underline ISSUE, which lies between BEG and END."
  (let ((ov (make-overlay beg end nil t nil)))
    (overlay-put ov 'grammar-card-issue issue)
    (overlay-put ov 'face (if (eq (plist-get issue :kind) 'correctness)
                              'grammar-card-correctness-face
                            'grammar-card-clarity-face))
    (overlay-put ov 'evaporate t)
    (overlay-put ov 'keymap grammar-card-issue-map)
    (overlay-put ov 'modification-hooks
                 (list #'grammar-card--overlay-modified))
    (overlay-put ov 'insert-in-front-hooks
                 (list #'grammar-card--overlay-modified))))

(defun grammar-card--place-issues (issues base)
  "Draw an underline for each of ISSUES that should be shown.
BASE is the buffer position of offset 0 in the checked text."
  (grammar-card--ensure-faces issues base)
  (dolist (issue issues)
    (let ((beg (+ base (plist-get issue :beg)))
          (end (+ base (plist-get issue :end))))
      (when (and (<= (point-min) beg) (<= end (point-max))
                 (not (grammar-card--skip-p issue beg end)))
        (grammar-card--underline issue beg end))))
  (force-mode-line-update))

(defun grammar-card--paragraph-bounds (beg end)
  "Return (START . STOP), with BEG and END pushed out to whole paragraphs."
  (save-excursion
    (cons (progn (goto-char beg) (backward-paragraph) (point))
          (progn (goto-char end) (forward-paragraph) (point)))))

(defun grammar-card--check-paragraphs (beg end)
  "Check the paragraphs around BEG to END.
At most `grammar-card-max-chars' characters are sent, counted from
the start of the first paragraph."
  (let* ((bounds (grammar-card--paragraph-bounds beg end))
         (start (car bounds)))
    (grammar-card-check-region
     start (min (cdr bounds) (+ start grammar-card-max-chars)))))

(defun grammar-card--receive-issues (issues beg end tick)
  "Replace the underlines between BEG and END with ISSUES.
TICK is the modification count of the buffer when the check began.
If the text has changed since then, the offsets may be wrong, so
mark the text for another check instead."
  (if (/= tick (buffer-chars-modified-tick))
      (grammar-card--mark-dirty beg end)
    (save-restriction
      (widen)
      (grammar-card--clear beg end)
      (grammar-card--place-issues issues beg))))

;;;###autoload
(defun grammar-card-check-region (beg end)
  "Check the text between BEG and END and underline the issues found."
  (interactive "r")
  (when (> (- end beg) grammar-card-max-chars)
    (user-error "Region has %d characters; the limit is %d"
                (- end beg) grammar-card-max-chars))
  (let ((buffer (current-buffer))
        (tick (buffer-chars-modified-tick))
        (text (buffer-substring-no-properties beg end)))
    (funcall grammar-card-backend text
             (lambda (issues)
               (when (buffer-live-p buffer)
                 (with-current-buffer buffer
                   (grammar-card--receive-issues issues beg end tick)))))))

;;;###autoload
(defun grammar-card-check-buffer ()
  "Check the whole buffer, or the visible part if the buffer is large."
  (interactive)
  (if (<= (buffer-size) grammar-card-max-chars)
      (grammar-card-check-region (point-min) (point-max))
    (message "grammar-card: buffer is large; checking the visible text")
    (grammar-card--check-paragraphs (window-start) (window-end))))


;;;; Checking after edits

(defun grammar-card--schedule-check ()
  "Check the edited text once Emacs is idle, replacing any earlier plan."
  (when (timerp grammar-card--check-timer)
    (cancel-timer grammar-card--check-timer))
  (setq grammar-card--check-timer
        (run-with-idle-timer grammar-card-check-delay nil
                             #'grammar-card--check-dirty
                             (current-buffer))))

(defun grammar-card--own-dirty-p ()
  "Return non-nil if the dirty markers point into the current buffer.
A clone made by `make-indirect-buffer', as `org-capture' does,
copies the markers of its base buffer, so the two buffers share
them.  Once the base buffer checks its text and detaches them,
they point nowhere, and the clone must not use them."
  (and (markerp grammar-card--dirty-beg)
       (markerp grammar-card--dirty-end)
       (eq (marker-buffer grammar-card--dirty-beg) (current-buffer))
       (eq (marker-buffer grammar-card--dirty-end) (current-buffer))))

(defun grammar-card--mark-dirty (beg end)
  "Remember that text from BEG to END needs a new check."
  (if (grammar-card--own-dirty-p)
      (progn
        (set-marker grammar-card--dirty-beg
                    (min beg grammar-card--dirty-beg))
        (set-marker grammar-card--dirty-end
                    (max end grammar-card--dirty-end)))
    (setq grammar-card--dirty-beg (copy-marker beg)
          grammar-card--dirty-end (copy-marker end t)))
  (when grammar-card-auto-check
    (grammar-card--schedule-check)))

(defun grammar-card--after-change (beg end _len)
  "Record the edit from BEG to END so it is checked later."
  (grammar-card--mark-dirty beg end))

(defun grammar-card--check-dirty (buffer)
  "Check the edited paragraphs of BUFFER."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when grammar-card-mode
        (let ((own (grammar-card--own-dirty-p))
              (beg (and grammar-card--dirty-beg
                        (marker-position grammar-card--dirty-beg)))
              (end (and grammar-card--dirty-end
                        (marker-position grammar-card--dirty-end))))
          (when own
            (set-marker grammar-card--dirty-beg nil)
            (set-marker grammar-card--dirty-end nil))
          (setq grammar-card--dirty-beg nil
                grammar-card--dirty-end nil)
          (when (and own beg end)
            (grammar-card--check-paragraphs beg end)))))))


;;;; Building the card

(defconst grammar-card--blank-line-regexp "\n[ \t]*\n"
  "Regexp that matches a blank line, the gap between two paragraphs.")

(defun grammar-card--same-paragraph (text before)
  "Return the part of TEXT that lies in the paragraph next to the issue.
When BEFORE is non-nil, TEXT comes before the issue, so keep what
follows its last blank line.  Otherwise keep what precedes its
first blank line."
  (if before
      (progn (while (string-match grammar-card--blank-line-regexp text)
               (setq text (substring text (match-end 0))))
             text)
    (if (string-match grammar-card--blank-line-regexp text)
        (substring text 0 (match-beginning 0))
      text)))

(defun grammar-card--flatten-whitespace (text)
  "Return TEXT with each run of spaces, tabs, and newlines made one space."
  (replace-regexp-in-string "[ \t\n]+" " " text))

(defun grammar-card--context (pos direction)
  "Return up to `grammar-card-context-chars' of text next to POS.
DIRECTION is `before' or `after'.  Newlines become spaces, and the
text is cut at a word boundary."
  (let* ((n grammar-card-context-chars)
         (before (eq direction 'before))
         (raw (grammar-card--same-paragraph
               (if before
                   (buffer-substring-no-properties (max (point-min) (- pos n)) pos)
                 (buffer-substring-no-properties pos (min (point-max) (+ pos n))))
               before))
         ;; The text was cut short if it still fills the whole window.
         ;; Only then drop the partial word at the far end and add "…".
         (truncated (= (length raw) n))
         (flat (grammar-card--flatten-whitespace raw)))
    (cond ((not truncated) flat)
          (before
           (concat "…" (if (string-match " " flat)
                           (substring flat (match-end 0))
                         flat)))
          (t
           (concat (if (string-match ".* " flat)
                       (substring flat 0 (1- (match-end 0)))
                     flat)
                   "…")))))

(defun grammar-card--fill (text width)
  "Wrap TEXT to WIDTH columns and return it."
  (with-temp-buffer
    (insert text)
    (let ((fill-column width))
      (fill-region (point-min) (point-max)))
    (buffer-string)))

(defun grammar-card--card-key (action)
  "Return the first key for ACTION in `grammar-card-card-keys', or nil.
The key is shown in a short form, such as ESC for <escape>."
  (when-let* ((key (car (alist-get action grammar-card-card-keys))))
    (if (equal key "<escape>") "ESC" key)))

(defun grammar-card--card-hints (reps active)
  "Return the line of key hints at the bottom of a card.
REPS is the list of replacements shown in the card.  ACTIVE non-nil
means a card session, where single keys work."
  (if active
      (concat "RET accept  "
              (if (cdr reps) "1-9 pick  " "")
              "n/p move  d reject  i ignore  q/ESC close")
    (string-join
     (delq nil
           (list
            (when (and grammar-card-ret-accepts reps)
              (concat (string-join grammar-card-quick-accept-keys "/")
                      " accept"))
            (when-let* ((k (grammar-card--card-key 'close)))
              (concat k " close"))
            (when-let* ((k (grammar-card--card-key 'next)))
              (concat k " next"))
            (when-let* ((k (grammar-card--card-key 'reject)))
              (concat k " reject"))
            (when grammar-card-keymap-prefix
              (concat (key-description grammar-card-keymap-prefix)
                      " m menu"))))
     "  ")))

(defun grammar-card--card-header (label)
  "Return the top line of a card, with LABEL at the left and × at the right."
  (concat (propertize label 'face 'grammar-card-label-face)
          (make-string (max 1 (- grammar-card-card-width (length label) 1)) ?\s)
          (propertize "×" 'face 'grammar-card-label-face)))

(defun grammar-card--card-diff (beg end new)
  "Return the old text from BEG to END struck out, followed by NEW.
Some context is shown on each side.  NEW is nil when there is no
suggestion."
  (let ((old (buffer-substring-no-properties beg end)))
    (concat (grammar-card--context beg 'before)
            (propertize (string-trim (grammar-card--flatten-whitespace old))
                        'face 'grammar-card-old-face)
            (when new
              (concat " " (propertize new 'face 'grammar-card-new-face)))
            (grammar-card--context end 'after))))

(defun grammar-card--card-alternatives (reps)
  "Return the numbered list of REPS, or nil if there are fewer than two."
  (when (cdr reps)
    (string-join
     (cl-loop for rep in reps
              for i from 1
              collect (format "%d %s" i
                              (propertize rep 'face 'grammar-card-new-face)))
     "   ")))

(defun grammar-card--card-string (ov &optional active)
  "Return the text of the card for issue overlay OV.
When ACTIVE is non-nil, show the single-key hints of a card session."
  (let* ((reps (seq-take (grammar-card--issue-prop ov :replacements)
                         grammar-card-max-alternatives))
         (diff (grammar-card--card-diff (overlay-start ov) (overlay-end ov)
                                        (car reps)))
         (alternatives (grammar-card--card-alternatives reps))
         (hints (grammar-card--card-hints reps active)))
    (concat (grammar-card--card-header (grammar-card--issue-prop ov :label))
            "\n\n"
            (grammar-card--fill diff grammar-card-card-width)
            (when alternatives (concat "\n" alternatives))
            "\n\n"
            (grammar-card--fill (grammar-card--issue-prop ov :message)
                                grammar-card-card-width)
            "\n\n"
            (propertize hints 'face 'grammar-card-hint-face))))


;;;; Showing and hiding the card

(defconst grammar-card--posframe-buffer " *grammar-card*"
  "Name of the buffer that holds the posframe card text.")

(defconst grammar-card--posframe-padding 12
  "Pixels of empty space between the card text and its border.")

(defconst grammar-card--posframe-border 1
  "Width in pixels of the line drawn around the posframe card.")

(defun grammar-card--posframe-p ()
  "Return non-nil if the card should be drawn with posframe."
  (and grammar-card-use-posframe
       (display-graphic-p)
       (require 'posframe nil t)
       (posframe-workable-p)))

(defun grammar-card--poshandler (info)
  "Place the card under the issue, inside the Emacs frame.
INFO is the plist that posframe passes.  posframe does not count the
card's borders when it keeps the card inside the frame, so this adds
them before asking posframe for the position."
  (let ((borders (* 2 (+ grammar-card--posframe-padding
                         grammar-card--posframe-border))))
    (posframe-poshandler-point-bottom-left-corner
     (plist-put (copy-sequence info) :posframe-width
                (+ borders (or (plist-get info :posframe-width) 0))))))

(defun grammar-card--show-posframe (text pos)
  "Draw the card TEXT in a posframe child frame under POS."
  (let ((background (face-background 'grammar-card-card-face nil t)))
    (posframe-show grammar-card--posframe-buffer
                   :string text
                   :position pos
                   :poshandler #'grammar-card--poshandler
                   :background-color background
                   :foreground-color (face-foreground 'grammar-card-card-face nil t)
                   :internal-border-width grammar-card--posframe-padding
                   :internal-border-color background
                   :border-width grammar-card--posframe-border
                   :border-color (face-foreground 'shadow nil t)
                   :left-fringe 4 :right-fringe 4)))

(defun grammar-card--pad-card-line (line)
  "Indent LINE and pad it, so the card has an even right edge.
Faces already in LINE, such as that of the old text, take
precedence over the card face."
  (let* ((indented (concat "  " line))
         (missing (- (+ 4 grammar-card-card-width) (string-width indented)))
         (padded (concat indented (make-string (max 0 missing) ?\s))))
    (add-face-text-property 0 (length padded) 'grammar-card-card-face
                            'append padded)
    padded))

(defun grammar-card--show-below-line (text pos)
  "Draw the card TEXT as a block of text below the line at POS.
This is the fallback for terminals and for Emacs without posframe."
  (let ((eol (save-excursion (goto-char pos) (line-end-position)))
        (box (mapconcat #'grammar-card--pad-card-line
                        (split-string text "\n") "\n")))
    (setq grammar-card--card-overlay (make-overlay eol eol))
    (overlay-put grammar-card--card-overlay 'after-string (concat "\n" box))
    (overlay-put grammar-card--card-overlay 'grammar-card-card t)))

(defun grammar-card--highlight (ov)
  "Highlight issue overlay OV and remember its usual face."
  (let ((face (overlay-get ov 'face)))
    (overlay-put ov 'grammar-card-saved-face face)
    (overlay-put ov 'face (list 'grammar-card-active-face face))))

(defun grammar-card--unhighlight (ov)
  "Give issue overlay OV its usual face again."
  (overlay-put ov 'face (overlay-get ov 'grammar-card-saved-face)))

(defun grammar-card--start-session ()
  "Start a card session unless one is already running.
While the session runs, the single keys in `grammar-card-card-map'
work.  The first key that is not in that map ends the session."
  (unless grammar-card--session
    (setq grammar-card--session t)
    (set-transient-map grammar-card-card-map #'grammar-card--session-keep-p
                       #'grammar-card--session-end)))

(defun grammar-card--show (ov &optional active)
  "Open the card for issue overlay OV.
ACTIVE non-nil means a card session with single-key commands."
  (grammar-card-hide)
  (setq grammar-card--current ov)
  (grammar-card--highlight ov)
  (let ((text (grammar-card--card-string ov active)))
    (if (grammar-card--posframe-p)
        (grammar-card--show-posframe text (overlay-start ov))
      (grammar-card--show-below-line text (overlay-end ov))))
  (when active
    (grammar-card--start-session)))

(defconst grammar-card--session-commands
  '(grammar-card-accept grammar-card--accept-digit grammar-card-next
    grammar-card-previous grammar-card-dismiss grammar-card-ignore-rule
    grammar-card-show-at-point
    ;; Opening the posframe child frame can send a frame-switch
    ;; event.  That event must not end the card session.
    handle-switch-frame ignore)
  "Commands that keep a card session open.")

(defun grammar-card--session-keep-p ()
  "Return non-nil if the next command should keep the card session open."
  (memq this-command grammar-card--session-commands))

(defun grammar-card--session-end ()
  "Close the card when a key outside the card map is pressed."
  (setq grammar-card--session nil)
  (unless (memq this-command '(grammar-card-next grammar-card-previous
                               grammar-card-show-at-point))
    (grammar-card-hide)))

(defun grammar-card-hide ()
  "Close the open card, if any."
  (interactive)
  (when (overlayp grammar-card--current)
    (when (overlay-buffer grammar-card--current)
      (grammar-card--unhighlight grammar-card--current))
    (setq grammar-card--current nil))
  (when (overlayp grammar-card--card-overlay)
    (delete-overlay grammar-card--card-overlay)
    (setq grammar-card--card-overlay nil))
  (when (and (featurep 'posframe) (get-buffer grammar-card--posframe-buffer))
    (posframe-hide grammar-card--posframe-buffer)))

(defun grammar-card-close ()
  "Close the card, and keep it closed while the cursor stays on the issue."
  (interactive)
  (setq grammar-card--closed (or grammar-card--current
                                 (grammar-card--issue-at (point))))
  (grammar-card-hide))

(defun grammar-card--issue-at (pos)
  "Return the issue overlay at POS, or nil."
  (car (grammar-card--overlays pos (1+ pos))))

(defun grammar-card--idle-show ()
  "Open a passive card when point rests on an issue."
  (when (and grammar-card-mode (not (minibufferp)))
    (let ((ov (grammar-card--issue-at (point))))
      ;; Forget a closed card once the cursor has left its issue.
      (unless (eq ov grammar-card--closed)
        (setq grammar-card--closed nil))
      (cond ((eq ov grammar-card--current))
            ((and ov (not (eq ov grammar-card--closed)))
             (grammar-card--show ov nil))
            ((null ov) (grammar-card-hide))))))

(defun grammar-card--post-command ()
  "Close the card once point is outside its issue."
  (when (and (overlayp grammar-card--current)
             (or (not (overlay-buffer grammar-card--current))
                 (< (point) (overlay-start grammar-card--current))
                 (> (point) (overlay-end grammar-card--current))))
    (grammar-card-hide)))


;;;; Commands that act on issues

(defun grammar-card--target ()
  "Return the issue overlay to act on: the open card, or the one at point."
  (or (and (overlayp grammar-card--current)
           (overlay-buffer grammar-card--current)
           grammar-card--current)
      (grammar-card--issue-at (point))
      (user-error "No writing issue at point")))

(defun grammar-card-show-at-point ()
  "Open the card for the issue at point, with single-key commands."
  (interactive)
  (let ((ov (grammar-card--target)))
    (goto-char (overlay-start ov))
    (grammar-card--show ov t)))

(defun grammar-card--adjacent-overlay (pos backward)
  "Return the first issue overlay after POS, or nil if there are none.
With BACKWARD non-nil, return the last one before POS.  The search
wraps around the end of the buffer."
  (let ((all (grammar-card--overlays)))
    (if backward
        (or (car (last (cl-remove-if-not
                        (lambda (ov) (< (overlay-end ov) pos)) all)))
            (car (last all)))
      (or (cl-find-if (lambda (ov) (> (overlay-start ov) pos)) all)
          (car all)))))

(defun grammar-card-next (&optional backward)
  "Move to the next issue and open its card.
With BACKWARD non-nil, move to the previous issue.  The search
wraps around the end of the buffer."
  (interactive)
  (let ((ov (grammar-card--adjacent-overlay (point) backward)))
    (if (not ov)
        (progn (grammar-card-hide) (message "grammar-card: no issues"))
      (goto-char (overlay-start ov))
      (grammar-card--show ov t))))

(defun grammar-card-previous ()
  "Move to the previous issue and open its card."
  (interactive)
  (grammar-card-next t))

(defun grammar-card--after-action (pos)
  "Close the card, then open the next issue after POS if wanted."
  (grammar-card-hide)
  (when (and grammar-card-advance-after-accept (grammar-card--overlays))
    (goto-char pos)
    (grammar-card-next)))

(defun grammar-card-accept (&optional n)
  "Replace the issue with suggestion number N (default 1)."
  (interactive "p")
  (let* ((ov (grammar-card--target))
         (reps (grammar-card--issue-prop ov :replacements))
         (new (nth (1- (or n 1)) reps))
         (beg (overlay-start ov))
         (end (overlay-end ov)))
    (unless new
      (user-error "This issue has no suggestion number %d" (or n 1)))
    (grammar-card-hide)
    (delete-overlay ov)
    (save-excursion
      (goto-char beg)
      (delete-region beg end)
      (insert new))
    (grammar-card--after-action (+ beg (length new)))))

(defun grammar-card--accept-digit ()
  "Accept the suggestion whose number is the key just pressed."
  (interactive)
  (grammar-card-accept (- last-command-event ?0)))

(defun grammar-card-dismiss ()
  "Hide this issue and do not report it again in this buffer."
  (interactive)
  (let* ((ov (grammar-card--target))
         (issue (overlay-get ov 'grammar-card-issue))
         (end (overlay-end ov)))
    (push (cons (plist-get issue :rule-id)
                (buffer-substring-no-properties (overlay-start ov) end))
          grammar-card--dismissed)
    (grammar-card-hide)
    (delete-overlay ov)
    (grammar-card--after-action end)))

(defun grammar-card-ignore-rule (&optional permanently)
  "Ignore the rule behind this issue in this buffer.
With a prefix argument PERMANENTLY, also add the rule to
`grammar-card-disabled-rules' and save it with Customize."
  (interactive "P")
  (let* ((ov (grammar-card--target))
         (rule (grammar-card--issue-prop ov :rule-id))
         (end (overlay-end ov)))
    (push rule grammar-card--ignored-rules)
    (grammar-card-hide)
    (dolist (o (grammar-card--overlays))
      (when (equal rule (grammar-card--issue-prop o :rule-id))
        (delete-overlay o)))
    (when permanently
      (customize-save-variable 'grammar-card-disabled-rules
                               (cons rule grammar-card-disabled-rules)))
    (message "grammar-card: ignoring rule %s%s" rule
             (if permanently " permanently" ""))
    (grammar-card--after-action end)))

(defun grammar-card-clear ()
  "Remove all underlines from this buffer."
  (interactive)
  (grammar-card--clear))


;;;; Transient menu

;; A transient menu is the pop-up list of keys that Magit made
;; famous.  It lets you see every command without memorizing keys.
;; Open it with C-c g m or M-x grammar-card-menu.

(defun grammar-card--menu-status ()
  "Return a one-line summary of the current settings for the menu."
  (format "Server: %s   Language: %s   Level: %s   Issues: %d"
          (propertize grammar-card-server-url 'face 'transient-value)
          (propertize grammar-card-language 'face 'transient-value)
          (propertize grammar-card-level 'face 'transient-value)
          (length (grammar-card--overlays))))

(defun grammar-card-toggle-picky ()
  "Switch `grammar-card-level' between \"default\" and \"picky\", then recheck."
  (interactive)
  (setq grammar-card-level (if (equal grammar-card-level "picky") "default" "picky"))
  (message "grammar-card: level is now %s" grammar-card-level)
  (grammar-card-check-buffer))

(defun grammar-card-toggle-auto-check ()
  "Turn checking after edits on or off."
  (interactive)
  (setq grammar-card-auto-check (not grammar-card-auto-check))
  (message "grammar-card: auto check %s" (if grammar-card-auto-check "on" "off")))

(defun grammar-card-toggle-ret-accepts ()
  "Turn `grammar-card-ret-accepts' on or off."
  (interactive)
  (setq grammar-card-ret-accepts (not grammar-card-ret-accepts))
  (message "grammar-card: quick accept with %s is %s"
           (string-join grammar-card-quick-accept-keys "/")
           (if grammar-card-ret-accepts "on" "off")))

(defun grammar-card-set-language (language)
  "Set `grammar-card-language' to LANGUAGE, then recheck the buffer."
  (interactive
   (list (completing-read "Language: "
                          '("auto" "en-US" "en-GB" "en-CA" "en-AU" "de-DE"
                            "fr" "es" "pt-BR" "nl" "it")
                          nil nil nil nil grammar-card-language)))
  (setq grammar-card-language language)
  (grammar-card-check-buffer))

;;;###autoload (autoload 'grammar-card-menu "grammar-card" nil t)
(transient-define-prefix grammar-card-menu ()
  "Show all grammar-card commands in a pop-up menu."
  [:description grammar-card--menu-status
   ["Move"
    ("n" "Next issue" grammar-card-next)
    ("p" "Previous issue" grammar-card-previous)
    ("a" "Card at point" grammar-card-show-at-point)]
   ["Act"
    ("RET" "Accept suggestion" grammar-card-accept)
    ("d" "Dismiss issue" grammar-card-dismiss)
    ("i" "Ignore rule" grammar-card-ignore-rule)]
   ["Check"
    ("c" "Check buffer" grammar-card-check-buffer)
    ("r" "Check region" grammar-card-check-region)
    ("x" "Clear underlines" grammar-card-clear)]
   ["Settings"
    ("l" "Language" grammar-card-set-language)
    ("P" "Toggle picky" grammar-card-toggle-picky :transient t)
    ("A" "Toggle auto check" grammar-card-toggle-auto-check :transient t)
    ("R" "Toggle quick accept" grammar-card-toggle-ret-accepts :transient t)
    ("M" "Mode on or off" grammar-card-mode)]])


;;;; Keymaps and the minor mode

(defvar grammar-card-card-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'grammar-card-accept)
    (define-key map (kbd "<return>") #'grammar-card-accept)
    (dotimes (i 9)
      (define-key map (number-to-string (1+ i)) #'grammar-card--accept-digit))
    (define-key map "n" #'grammar-card-next)
    (define-key map "p" #'grammar-card-previous)
    (define-key map "d" #'grammar-card-dismiss)
    (define-key map "i" #'grammar-card-ignore-rule)
    (define-key map "q" #'grammar-card-close)
    (define-key map (kbd "<escape>") #'grammar-card-close)
    map)
  "Single keys that work while a card session is open.
Any other key closes the card and then does its usual job.")

(defvar grammar-card-command-map
  (let ((map (make-sparse-keymap)))
    (define-key map "n" #'grammar-card-next)
    (define-key map "p" #'grammar-card-previous)
    (define-key map "a" #'grammar-card-show-at-point)
    (define-key map (kbd "RET") #'grammar-card-accept)
    (define-key map "d" #'grammar-card-dismiss)
    (define-key map "i" #'grammar-card-ignore-rule)
    (define-key map "c" #'grammar-card-check-buffer)
    (define-key map "r" #'grammar-card-check-region)
    (define-key map "x" #'grammar-card-clear)
    (define-key map "m" #'grammar-card-menu)
    map)
  "Commands of grammar-card, reached through `grammar-card-keymap-prefix'.")
(fset 'grammar-card-command-map grammar-card-command-map)

(defvar grammar-card-mode-map
  (let ((map (make-sparse-keymap)))
    (when grammar-card-keymap-prefix
      (define-key map grammar-card-keymap-prefix 'grammar-card-command-map))
    map)
  "Keymap of `grammar-card-mode'.")

(defun grammar-card--lighter ()
  "Return the mode-line text, with the number of open issues."
  (format " GC[%d]" (length (grammar-card--overlays))))

(defun grammar-card--enable ()
  "Set up the hooks and the timer of `grammar-card-mode', then check."
  (add-hook 'after-change-functions #'grammar-card--after-change nil t)
  (add-hook 'post-command-hook #'grammar-card--post-command nil t)
  (when (and grammar-card-show-delay (not grammar-card--show-timer))
    (setq grammar-card--show-timer
          (run-with-idle-timer grammar-card-show-delay t
                               #'grammar-card--idle-show)))
  (grammar-card-check-buffer))

(defun grammar-card--disable ()
  "Remove the hooks, the card, and the underlines of `grammar-card-mode'.
The timer that opens cards stays, because all buffers share it."
  (remove-hook 'after-change-functions #'grammar-card--after-change t)
  (remove-hook 'post-command-hook #'grammar-card--post-command t)
  (when (timerp grammar-card--check-timer)
    (cancel-timer grammar-card--check-timer))
  (grammar-card-hide)
  (grammar-card--clear))

;;;###autoload
(define-minor-mode grammar-card-mode
  "Underline writing issues and show Grammarly-style suggestion cards.

\\{grammar-card-mode-map}"
  :lighter (:eval (grammar-card--lighter))
  :keymap grammar-card-mode-map
  (if grammar-card-mode
      (grammar-card--enable)
    (grammar-card--disable)))

(provide 'grammar-card)
;;; grammar-card.el ends here
