;;; grammar-card-test.el --- ERT tests for grammar-card -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Blaine Mooers
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; Run with:  make test
;;
;; These tests never touch the network.  A fake backend returns
;; canned issues right away, so the tests are fast and repeatable.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'grammar-card)

;;;; Helpers

(defconst grammar-card-test--text
  "Essentially, he was providing me with a review of what he has created."
  "Sample sentence from the Grammarly screenshot.")

(defconst grammar-card-test--json
  "{\"matches\": [
     {\"message\": \"Consider a shorter phrase.\",
      \"shortMessage\": \"Wordy\",
      \"offset\": 20, \"length\": 29,
      \"replacements\": [{\"value\": \"reviewing\"}, {\"value\": \"giving me a review of\"}],
      \"rule\": {\"id\": \"PROVIDE_WITH_REVIEW\", \"issueType\": \"style\",
                 \"category\": {\"id\": \"STYLE\", \"name\": \"Style\"}}},
     {\"message\": \"Possible spelling mistake.\",
      \"offset\": 58, \"length\": 3,
      \"replacements\": [{\"value\": \"has\"}],
      \"rule\": {\"id\": \"MORFOLOGIK_RULE_EN_US\", \"issueType\": \"misspelling\",
                 \"category\": {\"id\": \"TYPOS\", \"name\": \"Possible Typo\"}}}]}"
  "A LanguageTool reply in the shape of the real /v2/check answer.")

(defun grammar-card-test--parsed ()
  "Return the issues parsed from `grammar-card-test--json'."
  (grammar-card--parse-languagetool
   (json-parse-string grammar-card-test--json :object-type 'alist
                      :array-type 'list :null-object nil :false-object nil)
   grammar-card-test--text))

(defmacro grammar-card-test--with-buffer (text issues &rest body)
  "Run BODY in a temp buffer holding TEXT with ISSUES underlined.
The backend is replaced by a fake that returns ISSUES at once."
  (declare (indent 2))
  `(with-temp-buffer
     (insert ,text)
     (goto-char (point-min))
     (let ((grammar-card-backend (lambda (_text cb) (funcall cb ,issues)))
           (grammar-card-use-posframe nil)
           (grammar-card-show-delay nil)
           (grammar-card-auto-check nil)
           (grammar-card-advance-after-accept nil))
       (grammar-card-check-buffer)
       ,@body)))

(defun grammar-card-test--issue (beg end rule &rest reps)
  "Make an issue from BEG to END for RULE with replacements REPS."
  (grammar-card--make-issue :beg beg :end end :rule-id rule
                            :label "Improve wording" :kind 'clarity
                            :message "Test message." :replacements reps))

;;;; Offsets

(ert-deftest grammar-card-test-utf16-plain ()
  "Plain text needs no conversion."
  (let ((f (grammar-card--utf16-converter "hello world")))
    (should (= (funcall f 0) 0))
    (should (= (funcall f 6) 6))))

(ert-deftest grammar-card-test-utf16-emoji ()
  "An emoji counts as 2 units in Java and 1 character in Emacs."
  (let* ((text "I \U0001F600 teh cat")
         (f (grammar-card--utf16-converter text)))
    ;; In Java, "teh" starts at unit 5 (I, space, 2 emoji units, space).
    (should (= (funcall f 5) 4))
    (should (equal (substring text (funcall f 5) (funcall f 8)) "teh"))))

;;;; Parsing and labels

(ert-deftest grammar-card-test-parse ()
  "A LanguageTool reply becomes issue plists."
  (let* ((issues (grammar-card-test--parsed))
         (first (car issues))
         (second (cadr issues)))
    (should (= (length issues) 2))
    (should (equal (substring grammar-card-test--text
                              (plist-get first :beg) (plist-get first :end))
                   "providing me with a review of"))
    (should (equal (plist-get first :label) "Improve wording"))
    (should (eq (plist-get first :kind) 'clarity))
    (should (equal (plist-get first :replacements)
                   '("reviewing" "giving me a review of")))
    (should (equal (plist-get second :label) "Correct spelling"))
    (should (eq (plist-get second :kind) 'correctness))))

(ert-deftest grammar-card-test-labels ()
  "Issue types map to Grammarly-like labels."
  (should (equal (grammar-card--label "grammar" "GRAMMAR") "Correct grammar"))
  (should (equal (grammar-card--label "typographical" "PUNCTUATION") "Fix punctuation"))
  (should (equal (grammar-card--label "style" "REDUNDANCY") "Remove wordiness"))
  (should (equal (grammar-card--label nil nil) "Review suggestion")))

(ert-deftest grammar-card-test-request-params ()
  "The request carries the text, language, and optional credentials."
  (let ((grammar-card-language "en-GB")
        (grammar-card-username "me@example.org")
        (grammar-card-api-key "secret")
        (grammar-card-disabled-rules '("A" "B")))
    (let ((params (grammar-card--languagetool-params "Hi.")))
      (should (member '("text" "Hi.") params))
      (should (member '("language" "en-GB") params))
      (should (member '("disabledRules" "A,B") params))
      (should (member '("apiKey" "secret") params))))
  (let ((grammar-card-username nil) (grammar-card-api-key nil))
    (should-not (assoc "apiKey" (grammar-card--languagetool-params "Hi.")))))

;;;; Underlines

(ert-deftest grammar-card-test-place-overlays ()
  "Each issue gets an underline overlay with the right face."
  (grammar-card-test--with-buffer grammar-card-test--text (grammar-card-test--parsed)
    (let ((ovs (grammar-card--overlays)))
      (should (= (length ovs) 2))
      (should (eq (overlay-get (car ovs) 'face) 'grammar-card-clarity-face))
      (should (eq (overlay-get (cadr ovs) 'face) 'grammar-card-correctness-face)))))

(ert-deftest grammar-card-test-region-offset ()
  "Issues from a region check are shifted by the region start."
  (with-temp-buffer
    (insert "First line.\nteh cat")
    (let ((grammar-card-backend
           (lambda (_text cb) (funcall cb (list (grammar-card-test--issue 0 3 "T" "the"))))))
      (grammar-card-check-region 13 (point-max))
      (let ((ov (car (grammar-card--overlays))))
        (should (equal (buffer-substring (overlay-start ov) (overlay-end ov)) "teh"))))))

(ert-deftest grammar-card-test-stale-reply-ignored ()
  "A reply that arrives after the text changed is not drawn."
  (with-temp-buffer
    (insert "teh cat")
    (let* ((saved nil)
           (grammar-card-auto-check nil)
           (grammar-card-backend (lambda (_text cb) (setq saved cb))))
      (grammar-card-check-buffer)
      (goto-char (point-min))
      (insert "X")
      (funcall saved (list (grammar-card-test--issue 0 3 "T" "the")))
      (should-not (grammar-card--overlays)))))

(ert-deftest grammar-card-test-ignored-face ()
  "Issues inside code (an ignored face) are skipped."
  (with-temp-buffer
    (insert (propertize "teh" 'face 'org-code) " teh")
    (let ((grammar-card-backend
           (lambda (_text cb)
             (funcall cb (list (grammar-card-test--issue 0 3 "T" "the")
                               (grammar-card-test--issue 4 7 "T" "the"))))))
      (grammar-card-check-buffer)
      (should (= (length (grammar-card--overlays)) 1))
      (should (= (overlay-start (car (grammar-card--overlays))) 5)))))

(ert-deftest grammar-card-test-edit-removes-underline ()
  "Typing inside an underlined word removes its underline."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (goto-char 2)
    (insert "x")
    (should-not (grammar-card--overlays))))

;;;; The card

(ert-deftest grammar-card-test-card-string ()
  "The card shows the label, struck-out old text, and the new text."
  (grammar-card-test--with-buffer grammar-card-test--text (grammar-card-test--parsed)
    (let* ((card (grammar-card--card-string (car (grammar-card--overlays)) t))
           (old-pos (string-match "providing me with a review of" card))
           (new-pos (string-match "reviewing" card)))
      (should (string-prefix-p "Improve wording" card))
      (should old-pos)
      (should (eq (get-text-property old-pos 'face card) 'grammar-card-old-face))
      (should new-pos)
      (should (eq (get-text-property new-pos 'face card) 'grammar-card-new-face))
      (should (string-match-p "he was" card))
      (should (string-match-p "RET accept" card)))))

(ert-deftest grammar-card-test-context-stays-in-paragraph ()
  "Card context does not reach into the previous paragraph."
  (with-temp-buffer
    (insert "Last line of one paragraph.\n\nHe showed me a error.")
    (let ((pos (save-excursion (search-backward "a error") (point))))
      (should (equal (grammar-card--context pos 'before) "He showed me ")))))

(ert-deftest grammar-card-test-show-and-hide-terminal ()
  "Without posframe, the card is drawn as an overlay and can be hidden."
  (grammar-card-test--with-buffer grammar-card-test--text (grammar-card-test--parsed)
    (let ((ov (car (grammar-card--overlays))))
      (grammar-card--show ov nil)
      (should (overlayp grammar-card--card-overlay))
      (should (string-match-p "reviewing"
                              (overlay-get grammar-card--card-overlay 'after-string)))
      (grammar-card-hide)
      (should-not grammar-card--card-overlay)
      (should-not grammar-card--current)
      (should (eq (overlay-get ov 'face) 'grammar-card-clarity-face)))))

;;;; Commands

(ert-deftest grammar-card-test-accept ()
  "Accepting replaces the old text with the first suggestion."
  (grammar-card-test--with-buffer grammar-card-test--text (grammar-card-test--parsed)
    (goto-char 25)
    (grammar-card-accept)
    (should (equal (buffer-string)
                   "Essentially, he was reviewing what he has created."))
    (should (= (length (grammar-card--overlays)) 1))))

(ert-deftest grammar-card-test-accept-alternative ()
  "Accepting with a number uses that alternative."
  (grammar-card-test--with-buffer grammar-card-test--text (grammar-card-test--parsed)
    (goto-char 25)
    (grammar-card-accept 2)
    (should (string-match-p "giving me a review of what" (buffer-string)))))

(ert-deftest grammar-card-test-accept-bad-number ()
  "Asking for a missing alternative is a user error."
  (grammar-card-test--with-buffer "teh" (list (grammar-card-test--issue 0 3 "T" "the"))
    (goto-char 1)
    (should-error (grammar-card-accept 4) :type 'user-error)))

(ert-deftest grammar-card-test-next-previous-wrap ()
  "Next and previous move between issues and wrap around."
  (grammar-card-test--with-buffer "aa bb cc"
      (list (grammar-card-test--issue 0 2 "A" "x")
            (grammar-card-test--issue 6 8 "C" "z"))
    (cl-letf (((symbol-function 'set-transient-map) #'ignore))
      (goto-char (point-min))
      (grammar-card-next)
      (should (= (point) 7))
      (grammar-card-next)
      (should (= (point) 1))
      (grammar-card-previous)
      (should (= (point) 7)))))

(ert-deftest grammar-card-test-dismiss ()
  "A dismissed issue disappears and stays away after a new check."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (goto-char 1)
    (grammar-card-dismiss)
    (should-not (grammar-card--overlays))
    (grammar-card-check-buffer)
    (should-not (grammar-card--overlays))))

(ert-deftest grammar-card-test-ignore-rule ()
  "Ignoring a rule removes every issue from that rule."
  (grammar-card-test--with-buffer "teh cat teh dog"
      (list (grammar-card-test--issue 0 3 "T" "the")
            (grammar-card-test--issue 4 7 "U" "cap")
            (grammar-card-test--issue 8 11 "T" "the"))
    (goto-char 1)
    (grammar-card-ignore-rule)
    (should (= (length (grammar-card--overlays)) 1))
    (should (equal grammar-card--ignored-rules '("T")))))

(ert-deftest grammar-card-test-mode-toggle ()
  "Turning the mode off removes all underlines."
  (with-temp-buffer
    (insert "teh cat")
    (let ((grammar-card-backend
           (lambda (_text cb) (funcall cb (list (grammar-card-test--issue 0 3 "T" "the")))))
          (grammar-card-show-delay nil))
      (grammar-card-mode 1)
      (should (= (length (grammar-card--overlays)) 1))
      (grammar-card-mode -1)
      (should-not (grammar-card--overlays)))))

(ert-deftest grammar-card-test-menu ()
  "The transient menu is defined and its status line names the server."
  (should (commandp 'grammar-card-menu))
  (with-temp-buffer
    (should (string-match-p "Server:" (grammar-card--menu-status)))))

(ert-deftest grammar-card-test-toggle-picky ()
  "The picky toggle flips the level and rechecks."
  (with-temp-buffer
    (let ((grammar-card-level "default")
          (grammar-card-backend (lambda (_text cb) (funcall cb nil))))
      (grammar-card-toggle-picky)
      (should (equal grammar-card-level "picky"))
      (grammar-card-toggle-picky)
      (should (equal grammar-card-level "default")))))

(ert-deftest grammar-card-test-ret-accepts-on ()
  "With the option on, RET on a showing card accepts the suggestion."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (let ((grammar-card-ret-accepts t))
      (goto-char 2)
      (grammar-card--show (grammar-card--issue-at (point)) nil)
      (should (eq (key-binding (kbd "RET")) 'grammar-card-accept))
      (call-interactively (key-binding (kbd "RET")))
      (should (equal (buffer-string) "the cat")))))

(ert-deftest grammar-card-test-ret-accepts-off ()
  "With the option off, RET keeps its usual binding."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (let ((grammar-card-ret-accepts nil))
      (goto-char 2)
      (grammar-card--show (grammar-card--issue-at (point)) nil)
      (should-not (eq (key-binding (kbd "RET")) 'grammar-card-accept)))))

(ert-deftest grammar-card-test-ret-needs-visible-card ()
  "With the option on but no card showing, RET keeps its usual binding."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (let ((grammar-card-ret-accepts t))
      (goto-char 2)
      (should-not (eq (key-binding (kbd "RET")) 'grammar-card-accept))
      (goto-char 6)
      (should-not (eq (key-binding (kbd "RET")) 'grammar-card-accept)))))

(ert-deftest grammar-card-test-ret-hint ()
  "The passive card shows RET accept when the option is on."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (let ((ov (car (grammar-card--overlays))))
      (let ((grammar-card-ret-accepts t))
        (should (string-match-p "RET accept" (grammar-card--card-string ov nil))))
      (let ((grammar-card-ret-accepts nil))
        (should-not (string-match-p "RET accept" (grammar-card--card-string ov nil)))))))

(ert-deftest grammar-card-test-quick-accept-tab ()
  "TAB can be the quick-accept key instead of RET."
  (unwind-protect
      (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
        (let ((grammar-card-ret-accepts t))
          (customize-set-variable 'grammar-card-quick-accept-keys '("TAB"))
          (goto-char 1)
          (grammar-card--show (grammar-card--issue-at (point)) nil)
          (should (eq (key-binding (kbd "TAB")) 'grammar-card-accept))
          (should (eq (key-binding (kbd "<tab>")) 'grammar-card-accept))
          (should-not (eq (key-binding (kbd "RET")) 'grammar-card-accept))
          (should (string-match-p "TAB accept"
                                  (grammar-card--card-string (grammar-card--issue-at (point)) nil)))
          (call-interactively (key-binding (kbd "TAB")))
          (should (equal (buffer-string) "the cat"))))
    (customize-set-variable 'grammar-card-quick-accept-keys '("RET"))))

(ert-deftest grammar-card-test-quick-accept-at-word-start ()
  "RET accepts when the cursor sits on the first letter of the issue."
  (grammar-card-test--with-buffer "x teh cat" (list (grammar-card-test--issue 2 5 "T" "the"))
    (let ((grammar-card-ret-accepts t))
      (goto-char 3)
      (grammar-card--show (grammar-card--issue-at (point)) nil)
      (should (eq (key-binding (kbd "RET")) 'grammar-card-accept)))))

(ert-deftest grammar-card-test-card-keys-bound-when-showing ()
  "ESC, M-n, and M-r act on a showing card and are free elsewhere."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (goto-char 2)
    (should-not (eq (key-binding (kbd "M-r")) 'grammar-card-dismiss))
    (grammar-card--show (grammar-card--issue-at (point)) nil)
    (should (eq (key-binding (kbd "<escape>")) 'grammar-card-close))
    (should (eq (key-binding (kbd "M-n")) 'grammar-card-next))
    (should (eq (key-binding (kbd "M-p")) 'grammar-card-previous))
    (should (eq (key-binding (kbd "M-r")) 'grammar-card-dismiss))))

(ert-deftest grammar-card-test-card-key-reject ()
  "M-r on a showing card removes the issue."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (goto-char 2)
    (grammar-card--show (grammar-card--issue-at (point)) nil)
    (call-interactively (key-binding (kbd "M-r")))
    (should-not (grammar-card--overlays))
    (should (equal (buffer-string) "teh cat"))))

(ert-deftest grammar-card-test-card-key-close ()
  "ESC on a showing card closes it and keeps the underline."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (goto-char 2)
    (grammar-card--show (grammar-card--issue-at (point)) nil)
    (call-interactively (key-binding (kbd "<escape>")))
    (should-not grammar-card--current)
    (should (= (length (grammar-card--overlays)) 1))
    ;; The idle timer must not reopen it while the cursor stays put.
    (let ((grammar-card-mode t))
      (grammar-card--idle-show))
    (should-not grammar-card--current)))

(ert-deftest grammar-card-test-footer-lists-card-keys ()
  "The passive card footer names close, next, and reject keys."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (let ((card (grammar-card--card-string (car (grammar-card--overlays)) nil)))
      (should (string-match-p "ESC close" card))
      (should (string-match-p "M-n next" card))
      (should (string-match-p "M-r reject" card)))))

(ert-deftest grammar-card-test-old-text-flattened ()
  "Newlines inside the old text are shown as one space in the card."
  (grammar-card-test--with-buffer "a followup\n\n* b" (list (grammar-card-test--issue 2 13 "T" "follow-up"))
    (let ((card (grammar-card--card-string (car (grammar-card--overlays)) nil)))
      (should (string-match-p "followup \\*" card)))))

;;;; Replies from the server

(defun grammar-card-test--fake-reply (status body)
  "Run the LanguageTool backend on a canned reply with STATUS and BODY.
Return a list of the issue lists given to the callback, the request
URL, and the messages shown."
  (let (results url messages)
    (cl-letf (((symbol-function 'url-retrieve)
               (lambda (request-url callback &rest _)
                 (setq url request-url)
                 (with-current-buffer (generate-new-buffer " *fake-reply*")
                   (set-buffer-multibyte nil)
                   (insert "HTTP/1.1 200 OK\n\n")
                   (setq-local url-http-end-of-headers (point))
                   (setq-local url-http-response-status 200)
                   (insert (encode-coding-string body 'utf-8))
                   (funcall callback status))))
              ((symbol-function 'message)
               (lambda (format-string &rest args)
                 (push (apply #'format format-string args) messages))))
      (grammar-card-languagetool-backend
       grammar-card-test--text (lambda (issues) (push issues results))))
    (list results url messages)))

(ert-deftest grammar-card-test-backend-good-reply ()
  "A good reply reaches the callback once, and its buffer is killed."
  (let ((grammar-card-server-url "http://localhost:8081/"))
    (pcase-let ((`(,results ,url ,messages)
                 (grammar-card-test--fake-reply nil grammar-card-test--json)))
      (should (equal results (list (grammar-card-test--parsed))))
      (should (equal url "http://localhost:8081/v2/check"))
      (should-not messages)
      (should-not (get-buffer " *fake-reply*")))))

(ert-deftest grammar-card-test-backend-bad-replies ()
  "A failed request or a garbled reply gives a message, not an error."
  (pcase-let ((`(,results ,_ ,messages)
               (grammar-card-test--fake-reply '(:error (error http 500)) "")))
    (should-not results)
    (should (string-match-p "request failed" (car messages))))
  (pcase-let ((`(,results ,_ ,messages)
               (grammar-card-test--fake-reply nil "<html>busy</html>")))
    (should-not results)
    (should (string-match-p "bad reply (HTTP 200)" (car messages))))
  (should-not (get-buffer " *fake-reply*")))

;;;; Checking after edits

(ert-deftest grammar-card-test-dirty-region-grows ()
  "Two edits are merged into one region that covers both."
  (with-temp-buffer
    (insert "one two three four")
    (let ((grammar-card-auto-check nil))
      (grammar-card--mark-dirty 5 8)
      (grammar-card--mark-dirty 2 3)
      (should (= grammar-card--dirty-beg 2))
      (should (= grammar-card--dirty-end 8))
      (should-not grammar-card--check-timer))))

(ert-deftest grammar-card-test-check-dirty-paragraph ()
  "Only the edited paragraph is checked, and the dirty region is reset."
  (with-temp-buffer
    (insert "First one.\n\nSecond one.\n\nThird one.\n")
    (let* ((checked nil)
           (grammar-card-mode t)
           (grammar-card-auto-check nil)
           (grammar-card-backend (lambda (text _cb) (push text checked))))
      (grammar-card--mark-dirty 15 16)
      (grammar-card--check-dirty (current-buffer))
      (should (equal (mapcar #'string-trim checked) '("Second one.")))
      (should-not grammar-card--dirty-beg))))

;; Regression: org-capture clones the target buffer with
;; `make-indirect-buffer', which copied the dirty markers by
;; reference.  After the base buffer was checked, the clone's idle
;; timer read nil positions and signaled
;; (wrong-type-argument integer-or-marker-p nil).
(ert-deftest grammar-card-test-check-dirty-in-indirect-clone ()
  "A clone that shares detached dirty markers skips the check quietly."
  (let ((base (generate-new-buffer " *gc-base*"))
        (clone nil)
        (checked nil))
    (unwind-protect
        (with-current-buffer base
          (insert "First one.\n\nSecond one.\n")
          (let ((grammar-card-mode t)
                (grammar-card-auto-check nil)
                (grammar-card-backend (lambda (text _cb) (push text checked))))
            (grammar-card--mark-dirty 15 16)
            (setq clone (make-indirect-buffer base " *gc-clone*" 'clone))
            (grammar-card--check-dirty base)
            (setq checked nil)
            (with-current-buffer clone
              (setq-local grammar-card-mode t)
              (grammar-card--check-dirty clone)
              (should-not checked)
              (should-not grammar-card--dirty-beg)
              ;; A new edit in the clone gets markers of its own.
              (grammar-card--mark-dirty 15 16)
              (should (eq (marker-buffer grammar-card--dirty-beg) clone))
              (grammar-card--check-dirty clone)
              (should (equal (mapcar #'string-trim checked)
                             '("Second one."))))))
      (when (buffer-live-p clone) (kill-buffer clone))
      (kill-buffer base))))

(ert-deftest grammar-card-test-schedule-check-replaces-timer ()
  "A new edit cancels the planned check and plans another."
  (with-temp-buffer
    (unwind-protect
        (progn
          (grammar-card--schedule-check)
          (let ((first grammar-card--check-timer))
            (grammar-card--schedule-check)
            (should-not (memq first timer-idle-list))
            (should (memq grammar-card--check-timer timer-idle-list))))
      (cancel-timer grammar-card--check-timer))))

(ert-deftest grammar-card-test-region-too-large ()
  "A region over the limit is refused before anything is sent."
  (with-temp-buffer
    (insert "teh cat")
    (let ((grammar-card-max-chars 3)
          (grammar-card-backend (lambda (&rest _) (ert-fail "Text was sent"))))
      (should-error (grammar-card-check-region 1 8) :type 'user-error))))

;;;; Parts of the card

(ert-deftest grammar-card-test-card-header-width ()
  "The × sits in the last column, or one space after a long label."
  (let ((grammar-card-card-width 30))
    (should (= (length (grammar-card--card-header "Improve wording")) 30))
    (should (string-suffix-p "x ×" (grammar-card--card-header (make-string 40 ?x))))))

(ert-deftest grammar-card-test-card-alternatives ()
  "Alternatives are numbered, and listed only if there are two or more."
  (should-not (grammar-card--card-alternatives nil))
  (should-not (grammar-card--card-alternatives '("the")))
  (should (equal (substring-no-properties
                  (grammar-card--card-alternatives '("the" "tea")))
                 "1 the   2 tea")))

(ert-deftest grammar-card-test-terminal-card-is-even ()
  "Every line of the terminal card is padded to the same width."
  (dolist (line '("" "short" "wide 漢字 text"))
    (should (= (string-width (grammar-card--pad-card-line line))
               (+ 4 grammar-card-card-width)))))

(ert-deftest grammar-card-test-posframe-card ()
  "In a graphical frame the card goes to posframe, under the issue."
  (grammar-card-test--with-buffer "x teh cat" (list (grammar-card-test--issue 2 5 "T" "the"))
    (let (shown)
      (cl-letf (((symbol-function 'grammar-card--posframe-p) #'always)
                ((symbol-function 'posframe-show)
                 (lambda (_buffer &rest args) (setq shown args))))
        (grammar-card--show (car (grammar-card--overlays)) nil))
      (should (= (plist-get shown :position) 3))
      (should (string-match-p "the" (plist-get shown :string)))
      (should-not grammar-card--card-overlay))))

;;;; Sessions, idle cards, and settings

(ert-deftest grammar-card-test-terminal-card-keeps-faces ()
  "The terminal card keeps the old and new faces over the card face."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (grammar-card--show (car (grammar-card--overlays)) nil)
    (let* ((card (overlay-get grammar-card--card-overlay 'after-string))
           (faces-at (lambda (text)
                       (ensure-list (get-text-property (string-match text card)
                                                       'face card)))))
      (should (equal (funcall faces-at "teh")
                     '(grammar-card-old-face grammar-card-card-face)))
      (should (equal (funcall faces-at "the")
                     '(grammar-card-new-face grammar-card-card-face)))
      (should (equal (funcall faces-at "Test message")
                     '(grammar-card-card-face))))))

(ert-deftest grammar-card-test-session-q-stays-closed ()
  "After q in a card session, the idle timer does not reopen the card."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (let ((grammar-card-mode t)
          (command (lookup-key grammar-card-card-map "q")))
      (cl-letf (((symbol-function 'set-transient-map) #'ignore))
        (goto-char 1)
        (grammar-card-show-at-point))
      ;; Emacs ends the session before it runs the command.
      (let ((this-command command))
        (grammar-card--session-end)
        (call-interactively command))
      (grammar-card--idle-show)
      (should-not grammar-card--current)
      ;; Leaving the issue and coming back opens the card again.
      (goto-char 7)
      (grammar-card--idle-show)
      (goto-char 1)
      (grammar-card--idle-show)
      (should grammar-card--current))))

(ert-deftest grammar-card-test-session-starts-once ()
  "Moving between cards keeps one session; only active cards start it."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (let ((starts 0)
          (ov (car (grammar-card--overlays))))
      (cl-letf (((symbol-function 'set-transient-map)
                 (lambda (&rest _) (cl-incf starts))))
        (grammar-card--show ov nil)
        (should (= starts 0))
        (grammar-card--show ov t)
        (grammar-card--show ov t)
        (should (= starts 1))))))

(ert-deftest grammar-card-test-idle-show ()
  "Resting on an issue opens its card; leaving it closes the card."
  (grammar-card-test--with-buffer "teh cat" (list (grammar-card-test--issue 0 3 "T" "the"))
    (let ((grammar-card-mode t))
      (goto-char 2)
      (grammar-card--idle-show)
      (should (eq grammar-card--current (grammar-card--issue-at 2)))
      (goto-char 7)
      (grammar-card--post-command)
      (should-not grammar-card--current))))

(ert-deftest grammar-card-test-no-issues ()
  "Moving to the next issue in a clean buffer is harmless."
  (with-temp-buffer
    (insert "Clean text.")
    (grammar-card-next)
    (should (= (point) (point-max)))
    (should-not grammar-card--current)))

(ert-deftest grammar-card-test-advance-after-accept ()
  "With the option on, accepting opens the card of the next issue."
  (grammar-card-test--with-buffer "teh cat teh"
      (list (grammar-card-test--issue 0 3 "T" "the")
            (grammar-card-test--issue 8 11 "T" "the"))
    (let ((grammar-card-advance-after-accept t))
      (cl-letf (((symbol-function 'set-transient-map) #'ignore))
        (goto-char 1)
        (grammar-card-accept)
        (should (equal (buffer-string) "the cat teh"))
        (should (= (point) 9))
        (should grammar-card--current)))))

(ert-deftest grammar-card-test-unknown-card-key-action ()
  "An unknown action in `grammar-card-card-keys' is skipped."
  (let* ((grammar-card-card-keys '((close "C-g") (bogus "M-z")))
         (map (grammar-card--fill-issue-map (make-sparse-keymap))))
    ;; `lookup-key' would run the filters, so look at the raw entries.
    ;; M-z would be stored under ESC (character 27).
    (should (assq ?\C-g map))
    (should-not (assq 27 map))))

(provide 'grammar-card-test)
;;; grammar-card-test.el ends here
