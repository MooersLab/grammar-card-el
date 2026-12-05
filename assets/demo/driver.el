;;; driver.el --- run a scripted scene  -*- lexical-binding: t; -*-
(require 'cl-lib)
(defvar demo-steps nil
  "List of steps.  Each is (KEYS LABEL SNAP-NAME DURATION-MS WAIT-S).
KEYS is a key string for `kbd', a function, or nil.")

(defun demo-run (steps)
  (if (null steps)
      (run-at-time 0.5 nil #'kill-emacs 0)
    (cl-destructuring-bind (keys label snap ms &optional (wait 0.9)) (car steps)
      (setq demo-key (or label ""))
      (cond ((stringp keys)
             (setq unread-command-events (append unread-command-events
                                                 (listify-key-sequence (kbd keys)))))
            ((functionp keys) (funcall keys)))
      (run-at-time wait nil
                   (lambda ()
                     (when snap (demo-snap snap ms))
                     (demo-run (cdr steps)))))))
