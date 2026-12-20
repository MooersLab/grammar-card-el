;;; demo-backend.el --- canned suggestions for the demos  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Code:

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

;;; demo-backend.el ends here
