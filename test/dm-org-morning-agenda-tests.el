;;; dm-org-morning-agenda-tests.el --- Tests for dm-org-morning-agenda  -*- lexical-binding: t; -*-

;;; Commentary:

;; Run with: bin/test dm-org-morning-agenda

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'subr-x)
(require 'dm-org-persist)
(require 'dm-org-morning-agenda)

(ert-deftest dm-org-morning-agenda-pid-write-and-owned-cleanup ()
  (let* ((dir (make-temp-file "morning-agenda-pid" t))
         (dm-org-morning-agenda-pid-file (expand-file-name "morning.pid" dir)))
    (unwind-protect
        (progn
          (dm-org-morning-agenda--write-pid)
          (should (file-exists-p dm-org-morning-agenda-pid-file))
          (should (equal (string-trim
                          (with-temp-buffer
                            (insert-file-contents dm-org-morning-agenda-pid-file)
                            (buffer-string)))
                         (number-to-string (emacs-pid))))
          (dm-org-morning-agenda--cleanup-pid-h)
          (should-not (file-exists-p dm-org-morning-agenda-pid-file)))
      (delete-directory dir t))))

(ert-deftest dm-org-morning-agenda-pid-cleanup-preserves-newer-owner ()
  (let* ((dir (make-temp-file "morning-agenda-pid" t))
         (dm-org-morning-agenda-pid-file (expand-file-name "morning.pid" dir))
         (other-pid (number-to-string (1+ (emacs-pid)))))
    (unwind-protect
        (progn
          (with-temp-file dm-org-morning-agenda-pid-file
            (insert other-pid "\n"))
          (dm-org-morning-agenda--cleanup-pid-h)
          (should (file-exists-p dm-org-morning-agenda-pid-file)))
      (delete-directory dir t))))

(ert-deftest dm-org-morning-agenda-retire-exits-when-clean ()
  (let ((saved nil)
        (flushed nil)
        (killed-code nil))
    (cl-letf (((symbol-function 'org-save-all-org-buffers)
               (lambda () (setq saved t)))
              ((symbol-function 'dm-org-persist-flush)
               (lambda () (setq flushed t)))
              ((symbol-function 'dm-org-morning-agenda--unsaved-file-buffers-p)
               (lambda () nil))
              ((symbol-function 'kill-emacs)
               (lambda (&optional arg) (setq killed-code arg))))
      (dm-org-morning-agenda--retire-on-signal)
      (should saved)
      (should flushed)
      (should (eql killed-code 0)))))

(ert-deftest dm-org-morning-agenda-retire-refuses-when-unsaved-files-exist ()
  (let* ((tmp (make-temp-file "unsaved-note"))
         (buf (find-file-noselect tmp))
         (killed nil))
    (unwind-protect
        (progn
          (with-current-buffer buf
            (insert "unsaved edit")
            (should (buffer-modified-p)))
          (cl-letf (((symbol-function 'org-save-all-org-buffers) #'ignore)
                    ((symbol-function 'dm-org-persist-flush) #'ignore)
                    ((symbol-function 'kill-emacs)
                     (lambda (&rest _) (setq killed t))))
            (dm-org-morning-agenda--retire-on-signal)
            (should-not killed)))
      (when (buffer-live-p buf)
        (with-current-buffer buf
          (set-buffer-modified-p nil))
        (kill-buffer buf))
      (delete-file tmp))))

(ert-deftest dm-org-morning-agenda-runs-reconcile-agenda-and-warning ()
  (let* ((dir (make-temp-file "morning-agenda-run" t))
         (dm-org-morning-agenda-pid-file (expand-file-name "morning.pid" dir))
         (window-setup-hook nil)
         (kill-emacs-hook nil)
         (reconciled-repo nil)
         (agenda-keys nil)
         (last-msg nil))
    (unwind-protect
        (cl-letf (((symbol-function 'dm-org-persist-repository)
                   (lambda () "/tmp/fake-knowledge/"))
                  ((symbol-function 'dm-org-persist--run-after-pull-hook)
                   (lambda (repo) (setq reconciled-repo repo)))
                  ((symbol-function 'org-agenda)
                   (lambda (_arg keys &rest _) (setq agenda-keys keys)))
                  ((symbol-function 'make-frame-visible) #'ignore)
                  ((symbol-function 'raise-frame) #'ignore)
                  ((symbol-function 'select-frame-set-input-focus) #'ignore)
                  ((symbol-function 'message)
                   (lambda (fmt &rest args)
                     (setq last-msg (apply #'format fmt args)))))
          (dm-org-morning-agenda-on-startup "offline mode")
          (should (= (length window-setup-hook) 1))
          (run-hooks 'window-setup-hook)
          (should (equal reconciled-repo "/tmp/fake-knowledge/"))
          (should (equal agenda-keys "a"))
          (should (eq (lookup-key special-event-map [sigusr1])
                      #'dm-org-morning-agenda--retire-on-signal))
          (should (string-match-p "offline mode" last-msg)))
      (delete-directory dir t))))

(provide 'dm-org-morning-agenda-tests)
;;; dm-org-morning-agenda-tests.el ends here
