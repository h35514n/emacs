;;; dm-org-agenda-time.el --- Highlight elapsed agenda times  -*- lexical-binding: t; -*-

;;; Commentary:

;; Color the scheduled time in today's agenda prefix.  Read the properties
;; Org put on the line so a timer can update the display without rebuilding
;; the agenda or visiting any source files.

;;; Code:

(require 'dm-org-agenda-capacity)

(declare-function org-today "org" ())

(defgroup dm-org-agenda-time nil
  "Elapsed scheduled times in the Org agenda."
  :group 'org-agenda)

(defface dm-org-agenda-time-started
  '((t :inherit warning))
  "Face for a scheduled interval that is still in progress."
  :group 'dm-org-agenda-time)

(defface dm-org-agenda-time-ended
  '((t :inherit error))
  "Face for an elapsed interval or a start time with no known duration."
  :group 'dm-org-agenda-time)

(defvar-local dm-org-agenda-time--timer nil
  "Minute timer for this agenda buffer.")

(defun dm-org-agenda-time--minutes-now ()
  "Return the local time in minutes since midnight."
  (let ((now (decode-time)))
    (+ (* 60 (decoded-time-hour now)) (decoded-time-minute now))))

(defun dm-org-agenda-time--face (now start duration effort)
  "Choose a face for START at NOW, both in minutes since midnight.
Prefer an explicit range's DURATION over EFFORT, both in minutes.
Org reports a negative duration when the range crosses midnight."
  (when (>= now start)
    (let ((span (cond ((and duration (< duration 0)) (+ 1440 duration))
                      (duration duration)
                      ((and effort (> effort 0)) effort))))
      (if (and span (< now (+ start span)))
          'dm-org-agenda-time-started
        'dm-org-agenda-time-ended))))

(defun dm-org-agenda-time--line-face (today now)
  "Return the time face for the current line on absolute day TODAY at NOW."
  (when-let* (((equal (get-text-property (point) 'day) today))
              ((equal (get-text-property (point) 'type) "scheduled"))
              (hhmm (get-text-property (point) 'time-of-day))
              ;; Date-only schedules can get HHMM from the headline.
              ;; Only an explicit scheduled time gives a string here.
              (stamp (get-text-property (point) 'dotime))
              ((stringp stamp))
              ((not (dm-org-agenda-capacity--done-p))))
    ;; Ignore any end time added by `org-agenda-default-appointment-duration'.
    (let ((duration (and (string-match-p "-[0-9]+:" stamp)
                         (get-text-property (point) 'duration))))
      (dm-org-agenda-time--face
       now (dm-org-agenda-capacity--hhmm-to-minutes hhmm)
       duration (get-text-property (point) 'effort-minutes)))))

(defun dm-org-agenda-time--highlight (face)
  "Apply FACE only to the time field in the current agenda prefix."
  (when-let* ((time (get-text-property (point) 'time))
              (heading (text-property-any (point) (line-end-position)
                                          'org-heading t)))
    ;; Search back from the heading so an identical effort stays intact.
    (save-excursion
      (goto-char heading)
      (when (save-match-data (search-backward time (line-beginning-position) t))
        (let ((overlay (make-overlay (point) (+ (point) (length time)))))
          (overlay-put overlay 'dm-org-agenda-time t)
          (overlay-put overlay 'evaporate t)
          (overlay-put overlay 'face face))))))

(defun dm-org-agenda-time--refresh ()
  "Refresh only the time overlays, including after a single-line edit."
  (save-excursion
    (save-restriction
      (widen)
      (remove-overlays (point-min) (point-max) 'dm-org-agenda-time t)
      (let ((today (org-today))
            (now (dm-org-agenda-time--minutes-now)))
        (goto-char (point-min))
        (while (not (eobp))
          (when-let* ((face (dm-org-agenda-time--line-face today now)))
            (dm-org-agenda-time--highlight face))
          (forward-line 1))))))

(defun dm-org-agenda-time--tick (buffer)
  "Update BUFFER while its agenda is visible."
  (when (and (buffer-live-p buffer) (get-buffer-window buffer 'visible))
    (with-current-buffer buffer
      (dm-org-agenda-time--refresh))))

(defun dm-org-agenda-time--stop ()
  "Release this agenda's timer and overlays."
  (when dm-org-agenda-time--timer
    (cancel-timer dm-org-agenda-time--timer)
    (setq dm-org-agenda-time--timer nil))
  (save-restriction
    (widen)
    (remove-overlays (point-min) (point-max) 'dm-org-agenda-time t)))

(defun dm-org-agenda-time-finalize-h ()
  "Highlight scheduled times and start one timer per dated agenda."
  (when (and (derived-mode-p 'org-agenda-mode)
             (text-property-not-all (point-min) (point-max) 'day nil))
    (dm-org-agenda-time--refresh)
    (unless dm-org-agenda-time--timer
      (add-hook 'kill-buffer-hook #'dm-org-agenda-time--stop nil t)
      (add-hook 'change-major-mode-hook #'dm-org-agenda-time--stop nil t)
      ;; A start time of t aligns the timer with the next whole minute.
      (setq dm-org-agenda-time--timer
            (run-at-time t 60 #'dm-org-agenda-time--tick (current-buffer))))))

(with-eval-after-load 'org-agenda
  (add-hook 'org-agenda-finalize-hook #'dm-org-agenda-time-finalize-h))

(provide 'dm-org-agenda-time)
;;; dm-org-agenda-time.el ends here
