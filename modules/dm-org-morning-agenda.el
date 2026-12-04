;;; dm-org-morning-agenda.el --- Open morning Org agenda view  -*- lexical-binding: t; -*-

;;; Commentary:

;; Helpers invoked by `bin/morning-agenda' when launching a standalone morning
;; Emacs process:
;;   1. Record `emacs-pid' in `morning-agenda.pid' (and remove it on exit if
;;      still owned by this process).
;;   2. Handle `SIGUSR1' via `special-event-map' so the next morning's run can
;;      ask a leftover instance to flush Org saves/commits and exit cleanly,
;;      while refusing to exit if unsaved file buffers remain.
;;   3. Run post-pull Org reconciliation hooks, open `(org-agenda nil "a")'
;;      full-frame, focus the frame, and surface any pull warning.

;;; Code:

(require 'seq)
(require 'subr-x)

(declare-function dm-org-persist--run-after-pull-hook "dm-org-persist" (repo))
(declare-function dm-org-persist-flush "dm-org-persist" ())
(declare-function dm-org-persist-repository "dm-org-persist" ())
(declare-function org-agenda "org-agenda" (&optional arg keys restriction))
(declare-function org-save-all-org-buffers "org" ())
(defvar dm-org-git-auto-push)

(defcustom dm-org-morning-agenda-pid-file nil
  "File recording the PID of the active morning-agenda Emacs process.
When nil, defaults to `morning-agenda.pid' under `XDG_RUNTIME_DIR' (or
`~/.dotfiles/sockets')."
  :type '(choice (const :tag "Default under XDG_RUNTIME_DIR" nil)
                 file)
  :group 'org)

(defun dm-org-morning-agenda--pid-file ()
  "Return the resolved path for the morning-agenda PID file."
  (expand-file-name
   (or dm-org-morning-agenda-pid-file
       (expand-file-name "morning-agenda.pid"
                         (or (getenv "XDG_RUNTIME_DIR") "~/.dotfiles/sockets")))))

(defun dm-org-morning-agenda--write-pid ()
  "Record `emacs-pid' in the morning-agenda PID file."
  (let* ((pid-file (dm-org-morning-agenda--pid-file))
         (dir (file-name-directory pid-file)))
    (make-directory dir t)
    (with-temp-file pid-file
      (insert (format "%d\n" (emacs-pid))))))

(defun dm-org-morning-agenda--cleanup-pid-h ()
  "Remove the morning-agenda PID file if it still names this process."
  (let ((pid-file (dm-org-morning-agenda--pid-file)))
    (when (file-exists-p pid-file)
      (let ((recorded (condition-case nil
                          (with-temp-buffer
                            (insert-file-contents pid-file)
                            (string-trim (buffer-string)))
                        (file-error nil))))
        (when (equal recorded (number-to-string (emacs-pid)))
          (ignore-errors (delete-file pid-file)))))))

(defun dm-org-morning-agenda--unsaved-file-buffers-p ()
  "Return non-nil if any file-visiting buffer still has unsaved changes."
  (seq-some (lambda (buf)
              (and (buffer-live-p buf)
                   (buffer-file-name buf)
                   (buffer-modified-p buf)))
            (buffer-list)))

(defun dm-org-morning-agenda--retire-on-signal ()
  "Flush Org state and exit cleanly on `SIGUSR1' unless unsaved files exist."
  (interactive)
  (when (fboundp 'org-save-all-org-buffers)
    (ignore-errors (org-save-all-org-buffers)))
  (when (fboundp 'dm-org-persist-flush)
    (let ((dm-org-git-auto-push nil))
      (ignore-errors (dm-org-persist-flush))))
  (if (dm-org-morning-agenda--unsaved-file-buffers-p)
      (message "Keeping previous morning Emacs open: unsaved file buffers exist")
    (kill-emacs 0)))

;;;###autoload
(defun dm-org-morning-agenda (&optional pull-warning)
  "Register PID, reconcile Org files, open the agenda, and focus the frame.
If PULL-WARNING is non-nil, display it in the echo area after rendering."
  (interactive)
  (dm-org-morning-agenda--write-pid)
  (add-hook 'kill-emacs-hook #'dm-org-morning-agenda--cleanup-pid-h)
  (define-key special-event-map [sigusr1] #'dm-org-morning-agenda--retire-on-signal)
  (when (require 'dm-org-persist nil t)
    (when-let* ((repo (dm-org-persist-repository)))
      (dm-org-persist--run-after-pull-hook repo)))
  (org-agenda nil "a")
  (delete-other-windows)
  (let ((frame (selected-frame)))
    (make-frame-visible frame)
    (raise-frame frame)
    (select-frame-set-input-focus frame))
  (when (and (stringp pull-warning) (not (string-empty-p pull-warning)))
    (message "⚠ Morning Knowledge pull: %s" pull-warning)))

;;;###autoload
(defun dm-org-morning-agenda-on-startup (&optional pull-warning)
  "Schedule `dm-org-morning-agenda' after startup and `tabspaces-mode' finish."
  (add-hook 'window-setup-hook
            (lambda ()
              (dm-org-morning-agenda pull-warning))
            t))

(provide 'dm-org-morning-agenda)
;;; dm-org-morning-agenda.el ends here
