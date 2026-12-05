(load (expand-file-name "driver.el"))
(run-at-time 1.5 nil (lambda (s) (message nil) (demo-run s))
 (list
  (list nil "" "menu" 1200 0.5)
  (list "C-c g m" "C-c g m   open the menu" "menu" 3000 1.2)
  (list "P" "P   toggle picky checking" "menu" 2600 1.2)
  (list "n" "n   next issue" "menu" 3000 1.2)))
