;;; -*- lexical-binding: t; -*-
(load (expand-file-name "driver.el"))
(setq grammar-card-ret-accepts t)
(run-at-time 1.5 nil (lambda (s) (message nil) (demo-run s))
 (list
  (list nil "grammar-card-ret-accepts is t" "ret" 1800 0.5)
  (list "C-s p r o v RET" "C-s prov RET   cursor rests on an underline" "ret" 2800 1.6)
  (list "RET" "RET   accept; the next card opens" "ret" 2600)
  (list "RET" "RET   accept" "ret" 2600)
  (list "C-s e SPC t e RET" "C-s e te RET   cursor rests on another underline" "ret" 2800 1.6)
  (list "RET" "RET   accept the first suggestion" "ret" 2600)
  (list "C-e RET" "C-e RET   off the underlines, RET is a plain newline" "ret" 3000)))
