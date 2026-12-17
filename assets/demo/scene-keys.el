;;; -*- lexical-binding: t; -*-
(load (expand-file-name "driver.el"))
(setq grammar-card-ret-accepts t grammar-card-quick-accept-keys '("TAB"))
(grammar-card-refresh-keys)
(run-at-time 1.5 nil (lambda (s) (message nil) (demo-run s))
 (list
  (list "C-s p r o v RET" "C-s prov RET   cursor rests on an underline" "keys" 2800 1.6)
  (list "M-n" "M-n   next issue" "keys" 2600)
  (list "M-r" "M-r   reject this suggestion" "keys" 2600)
  (list "<escape>" "ESC   close the card" "keys" 2600)))
