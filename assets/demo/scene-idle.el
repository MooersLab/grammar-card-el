;;; -*- lexical-binding: t; -*-
(load (expand-file-name "driver.el"))
(defun demo-goto (s) (lambda () (goto-char (point-min)) (search-forward s) (goto-char (match-beginning 0))))
(run-at-time 1.5 nil (lambda (s) (message nil) (demo-run s))
 (list
  (list nil "" "idle" 1500 0.5)
  (list "M-> C-r t e h SPC r e a d RET" "M-> C-r teh read RET   cursor rests on an underline" "idle" 2600 1.6)
  (list "C-r a SPC e r r RET" "C-r a err RET   the card follows the cursor" "idle" 2600 1.6)
  (list "C-c g a" "C-c g a   act on this card" "idle" 2000)
  (list "d" "d   dismiss, then the next card opens" "idle" 2400)
  (list "i" "i   ignore this rule" "idle" 2400)
  (list "C-n C-n" "C-n C-n   move away and the card closes" "idle" 2600)))
