;;; dm-org-agenda-time-tests.el --- Scheduled time tests  -*- lexical-binding: t; -*-

;;; Commentary:

;; Run with bin/test dm-org-agenda-time.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'org-agenda)
(require 'org-clock)
(require 'dm-org-agenda-time)

(ert-deftest dm-org-agenda-time/interval-boundaries ()
  (should-not (dm-org-agenda-time--face 539 540 nil 30))
  (should (eq 'dm-org-agenda-time-started (dm-org-agenda-time--face 540 540 nil 30)))
  (should (eq 'dm-org-agenda-time-started (dm-org-agenda-time--face 569 540 nil 30)))
  (should (eq 'dm-org-agenda-time-ended (dm-org-agenda-time--face 570 540 nil 30)))
  (should (eq 'dm-org-agenda-time-started (dm-org-agenda-time--face 570 540 60 30)))
  (should (eq 'dm-org-agenda-time-ended (dm-org-agenda-time--face 600 540 60 90)))
  ;; 23:30-00:30 gives a signed difference of -1380 minutes.
  (should (eq 'dm-org-agenda-time-started (dm-org-agenda-time--face 1439 1410 -1380 5))))

(ert-deftest dm-org-agenda-time/unknown-duration ()
  (dolist (effort '(nil 0))
    (should-not (dm-org-agenda-time--face 539 540 nil effort))
    (should (eq 'dm-org-agenda-time-ended (dm-org-agenda-time--face 540 540 nil effort)))
    (should (eq 'dm-org-agenda-time-ended (dm-org-agenda-time--face 541 540 nil effort)))))

(defconst dm-org-agenda-time-tests--tasks "\
#+TODO: TODO WIP | DONE
* TODO Estimated
SCHEDULED: <2026-08-31 Mon 09:00>
:PROPERTIES:
:Effort: 0:30
:END:
* WIP Explicit
SCHEDULED: <2026-08-31 Mon 10:00-11:00>
:PROPERTIES:
:Effort: 0:15
:END:
* TODO Unknown
SCHEDULED: <2026-08-31 Mon 10:45>
* TODO Later
SCHEDULED: <2026-08-31 Mon 11:00>
* TODO Yesterday
SCHEDULED: <2026-08-30 Sun 08:00>
* TODO Tomorrow
SCHEDULED: <2026-09-01 Tue 08:00>
* TODO Date only
SCHEDULED: <2026-08-31 Mon>
* TODO Headline at 08:00
SCHEDULED: <2026-08-31 Mon>
* TODO Due
DEADLINE: <2026-08-31 Mon 08:00>
* DONE Finished
CLOSED: [2026-08-31 Mon 08:15] SCHEDULED: <2026-08-31 Mon 08:00>
* Appointment
<2026-08-31 Mon 08:00>
")

(defmacro dm-org-agenda-time-tests--with-agenda (grid &rest body)
  "Run BODY in a three-day agenda at 10:45 on Monday with GRID enabled or nil."
  (declare (indent 1) (debug t))
  `(let* ((file (make-temp-file "agenda-time" nil ".org"
                                dm-org-agenda-time-tests--tasks))
          (org-agenda-files (list file))
          (org-agenda-buffer-name "*dm-org-agenda-time-test*")
          (org-agenda-window-setup 'current-window)
          (org-agenda-prefix-format '((agenda . "[%4e] %5t ")))
          (org-agenda-time-leading-zero t)
          (org-agenda-use-time-grid ,grid)
          (org-agenda-time-grid '((today require-timed) nil "" ""))
          (org-agenda-show-current-time-in-grid t)
          (org-agenda-current-time-string "← now ─────────────────────")
          (org-agenda-start-with-log-mode t)
          (org-agenda-skip-scheduled-if-done nil)
          (org-log-done nil)
          (org-use-fast-todo-selection nil))
     (unwind-protect
         (cl-letf (((symbol-function 'org-today)
                    (lambda () (calendar-absolute-from-gregorian '(8 31 2026))))
                   ((symbol-function 'dm-org-agenda-time--minutes-now)
                    (lambda () 645)))
           (save-window-excursion
             (org-agenda-list nil "2026-08-30" 3)
             (with-current-buffer org-agenda-buffer-name ,@body)))
       (when-let* ((agenda (get-buffer org-agenda-buffer-name)))
         (kill-buffer agenda))
       (when-let* ((source (get-file-buffer file)))
         (with-current-buffer source (set-buffer-modified-p nil))
         (kill-buffer source))
       (delete-file file))))

(defun dm-org-agenda-time-tests--highlights ()
  "Return the text and face of each time overlay in buffer order."
  (let ((result nil))
    (dolist (ov (sort (overlays-in (point-min) (point-max))
                      (lambda (a b) (< (overlay-start a) (overlay-start b)))))
      (when (overlay-get ov 'dm-org-agenda-time)
        (push (list (buffer-substring-no-properties (overlay-start ov) (overlay-end ov))
                    (overlay-get ov 'face))
              result)))
    (nreverse result)))

(ert-deftest dm-org-agenda-time/only-todays-scheduled-times ()
  (dolist (grid '(t nil))
    (dm-org-agenda-time-tests--with-agenda grid
      (should (= (if grid 1 0) (how-many "← now" (point-min) (point-max))))
      (should (equal (dm-org-agenda-time-tests--highlights)
                     '(("09:00" dm-org-agenda-time-ended)
                       ("10:00-11:00" dm-org-agenda-time-started)
                       ("10:45" dm-org-agenda-time-ended)))))))

(ert-deftest dm-org-agenda-time/complete-from-agenda ()
  (dm-org-agenda-time-tests--with-agenda nil
    (goto-char (point-min))
    (search-forward "WIP Explicit")
    (org-agenda-todo)
    (should (equal (dm-org-agenda-time-tests--highlights)
                   '(("09:00" dm-org-agenda-time-ended)
                     ("10:45" dm-org-agenda-time-ended))))))

(ert-deftest dm-org-agenda-time/ignore-default-appointment-duration ()
  (let ((org-agenda-default-appointment-duration 120))
    (dm-org-agenda-time-tests--with-agenda nil
      (should (equal (dm-org-agenda-time-tests--highlights)
                     '(("09:00-11:00" dm-org-agenda-time-ended)
                       ("10:00-11:00" dm-org-agenda-time-started)
                       ("10:45-12:45" dm-org-agenda-time-ended)))))))

(ert-deftest dm-org-agenda-time/preserve-clock-indicator ()
  (dm-org-agenda-time-tests--with-agenda t
    (goto-char (point-min))
    (search-forward "WIP Explicit")
    (let ((org-clock-current-task "Explicit")
          (org-clock-hd-marker (org-get-at-bol 'org-hd-marker)))
      (org-agenda-mark-clocking-task)
      (search-backward "10:00")
      (let ((clock (cl-find-if (lambda (ov) (eq (overlay-get ov 'type)
                                                'org-agenda-clocking))
                               (overlays-at (point)))))
        (should clock)
        (dm-org-agenda-time--refresh)
        (should (memq clock (overlays-at (point))))
        (should (member '("10:00-11:00" dm-org-agenda-time-started)
                        (dm-org-agenda-time-tests--highlights)))))))

(ert-deftest dm-org-agenda-time/refresh-and-cleanup ()
  (let (timer)
    (dm-org-agenda-time-tests--with-agenda t
      (let ((text (buffer-string))
            (highlights (dm-org-agenda-time-tests--highlights)))
        (setq timer dm-org-agenda-time--timer)
        (should (memq timer timer-list))
        (dm-org-agenda-time-finalize-h)
        (should (eq timer dm-org-agenda-time--timer))
        (should (equal highlights (dm-org-agenda-time-tests--highlights)))
        (cl-letf (((symbol-function 'dm-org-agenda-time--minutes-now)
                   (lambda () 660)))
          (let ((agenda (current-buffer)))
            (save-window-excursion
              (switch-to-buffer "*scratch*")
              (dm-org-agenda-time--tick agenda)))
          (should (equal highlights (dm-org-agenda-time-tests--highlights)))
          (dm-org-agenda-time--tick (current-buffer)))
        (should (equal (dm-org-agenda-time-tests--highlights)
                       '(("09:00" dm-org-agenda-time-ended)
                         ("10:00-11:00" dm-org-agenda-time-ended)
                         ("10:45" dm-org-agenda-time-ended)
                         ("11:00" dm-org-agenda-time-ended))))
        (should (equal-including-properties text (buffer-string)))
        (should-not (buffer-modified-p (get-file-buffer file)))))
    (should-not (memq timer timer-list))))

(provide 'dm-org-agenda-time-tests)
;;; dm-org-agenda-time-tests.el ends here
