;;; dm-org-cycle-time.el --- Ticket cycle-time table from Org LOGBOOKs  -*- lexical-binding: t; -*-

;;; Commentary:

;; Builds the cycle-time and ticket-effort tables in TICKETS.org.  For every heading
;; whose title starts with a ticket ID (`API-123:'), the LOGBOOK state-change
;; lines give four milestones: the first WIP, the first IN_REVIEW, the
;; latest APPROVED and the latest DONE.  The cycle-time table shows weekdays
;; between milestones.  The effort table compares estimates with Org clocks.
;;
;; The ticket ID is read from the heading as displayed, so a heading whose
;; label is an Org link (`[[jira:API-1][API-1]]: Title') matches like a plain
;; one.
;;
;; Put `#+BEGIN: cycle-time' or `#+BEGIN: ticket-effort' and `#+END:' lines
;; where the tables belong.  They update on `C-c C-c' and on every save.

;;; Code:

(require 'org)
(require 'org-clock)
(require 'org-duration)
(require 'cl-lib)
(require 'seq)
(require 'subr-x)

(defconst dm-org-cycle-time--ticket-regexp "\\`\\(API-[0-9]+\\):"
  "Regexp matching a ticket ID at the start of a displayed heading.")

(defconst dm-org-cycle-time--state-regexp
  (concat "^[ \t]*- State \"\\(WIP\\|IN_REVIEW\\|APPROVED\\|DONE\\)\".*"
          "\\[\\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\)[^]]*\\]")
  "Regexp matching a milestone state-change line in a LOGBOOK.")

(defun dm-org-cycle-time--ticket ()
  "Return the ticket ID of the heading at point, or nil."
  (let ((title (org-link-display-format (org-get-heading t t t t))))
    (when (string-match dm-org-cycle-time--ticket-regexp title)
      (match-string 1 title))))

(defun dm-org-cycle-time--milestones (end)
  "Return (STARTED REVIEWED APPROVED DONE) ISO dates from the LOGBOOK before END."
  (let (started reviewed approved done)
    (when (re-search-forward "^[ \t]*:LOGBOOK:[ \t]*$" end t)
      (let ((log-end (save-excursion
                       (re-search-forward "^[ \t]*:END:[ \t]*$" end t))))
        (when log-end
          (while (re-search-forward dm-org-cycle-time--state-regexp log-end t)
            (let ((state (match-string 1))
                  (date (match-string 2)))
              (pcase state
                ("WIP" (when (or (null started) (string< date started))
                         (setq started date)))
                ("IN_REVIEW" (when (or (null reviewed) (string< date reviewed))
                               (setq reviewed date)))
                ("APPROVED" (when (or (null approved) (string< approved date))
                              (setq approved date)))
                ("DONE" (when (or (null done) (string< done date))
                          (setq done date)))))))))
    (list started reviewed approved done)))

(defun dm-org-cycle-time--weekdays (from to)
  "Return signed weekdays from FROM to TO (ISO dates), or \"-\" if either is nil.
Count includes FROM and excludes TO.  Reversed dates give a negative count."
  (if (not (and from to))
      "-"
    (let* ((start (org-time-string-to-absolute from))
           (end (org-time-string-to-absolute to))
           (day (min start end))
           (limit (max start end))
           (count 0))
      (while (< day limit)
        ;; Absolute dates modulo 7: Sunday=0, Saturday=6.
        (when (<= 1 (% day 7) 5)
          (setq count (1+ count)))
        (setq day (1+ day)))
      (* (if (> start end) -1 1) count))))

(defun dm-org-cycle-time--short-date (date)
  "Format ISO DATE as MM/DD, or \"-\" when DATE is nil."
  (if date (subst-char-in-string ?- ?/ (substring date 5)) "-"))

(defun dm-org-cycle-time--row (ticket started reviewed approved done)
  "Return a cycle-time row for TICKET from its milestone dates."
  (list ticket
        (dm-org-cycle-time--short-date started)
        (dm-org-cycle-time--weekdays started reviewed)
        (dm-org-cycle-time--weekdays reviewed approved)
        (dm-org-cycle-time--weekdays approved done)
        (dm-org-cycle-time--short-date done)
        (dm-org-cycle-time--weekdays started done)))

(defun dm-org-cycle-time--median (values)
  "Return the median of numeric VALUES, or nil when VALUES is empty."
  (when values
    (let* ((sorted (sort (copy-sequence values) #'<))
           (count (length sorted))
           (middle (/ count 2)))
      (if (cl-oddp count)
          (nth middle sorted)
        (/ (+ (nth (1- middle) sorted) (nth middle sorted)) 2.0)))))

(defun dm-org-cycle-time--column-values (rows col)
  "Return numeric values in column COL of ROWS."
  (delq nil (mapcar (lambda (row)
                      (let ((value (nth col row)))
                        (and (numberp value) value)))
                    rows)))

(defun dm-org-cycle-time--median-cell (rows col)
  "Return formatted median of column COL in ROWS, or \"-\"."
  (if-let* ((median (dm-org-cycle-time--median
                     (dm-org-cycle-time--column-values rows col))))
      (format "%.1f" (float median))
    "-"))

(defun dm-org-cycle-time--median-row (rows)
  "Return a footer row with medians for ROWS."
  (list "Median"
        ""
        (dm-org-cycle-time--median-cell rows 2)
        (dm-org-cycle-time--median-cell rows 3)
        (dm-org-cycle-time--median-cell rows 4)
        ""
        (dm-org-cycle-time--median-cell rows 6)))

(defun dm-org-cycle-time--count-row (rows)
  "Return a footer row with sample counts for ROWS."
  (list "N"
        ""
        (length (dm-org-cycle-time--column-values rows 2))
        (length (dm-org-cycle-time--column-values rows 3))
        (length (dm-org-cycle-time--column-values rows 4))
        ""
        (length (dm-org-cycle-time--column-values rows 6))))

(defun dm-org-cycle-time-table ()
  "Return the cycle-time table for the current Org buffer."
  (let (rows)
    (save-excursion
      (save-restriction
        (widen)
        (org-map-entries
         (lambda ()
           (when-let* ((ticket (dm-org-cycle-time--ticket)))
             (let ((end (save-excursion (outline-next-heading) (point))))
               (pcase-let ((`(,started ,reviewed ,approved ,logged-done)
                            (save-excursion
                              (dm-org-cycle-time--milestones end))))
                 (when (or started reviewed approved logged-done)
                   (push (dm-org-cycle-time--row
                          ticket started reviewed approved
                          (and (equal (org-get-todo-state) "DONE") logged-done))
                         rows)))))))))
    (let ((data (nreverse rows)))
      (append '(("Ticket" "Started" "To review (d)" "Review (d)"
                "After approval (d)" "Done" "Total (d)")
                hline)
              data
              (when data
                (list 'hline
                      (dm-org-cycle-time--median-row data)
                      (dm-org-cycle-time--count-row data)))))))

(defun dm-org-cycle-time--duration-minutes (value)
  "Return minutes in Org duration VALUE, or nil when VALUE is invalid."
  (when value
    (condition-case nil
        (org-duration-to-minutes value)
      (error nil))))

(defun dm-org-cycle-time--clock-data ()
  "Return (MINUTES . CLOSED-P) for clocks in the current subtree.
MINUTES is nil when no closed clock exists.  CLOSED-P is nil if a clock is open."
  (save-excursion
    (save-restriction
      (org-narrow-to-subtree)
      (goto-char (point-min))
      (let (has-closed has-open)
        (while (re-search-forward "^[ \t]*CLOCK:.*$" nil t)
          (let ((line (match-string 0)))
            (if (string-match-p "\\]--\\[" line)
                (setq has-closed t)
              (setq has-open t))))
        (goto-char (point-min))
        (cons (and has-closed (org-clock-sum-current-item))
              (not has-open))))))

(defun dm-org-cycle-time--effort-entry ()
  "Return effort data for the ticket at point."
  (let* ((ticket (dm-org-cycle-time--ticket))
         (plan (org-entry-get (point) "EFFORT"))
         (no-ai (org-entry-get (point) "NO_AI_EFFORT"))
         (mode (org-entry-get (point) "AI_MODE"))
         (clock (dm-org-cycle-time--clock-data))
         (actual (car clock))
         (complete (and (equal (org-get-todo-state) "DONE")
                        (cdr clock)
                        actual
                        (dm-org-cycle-time--duration-minutes plan)
                        (dm-org-cycle-time--duration-minutes no-ai)
                        (member mode '("none" "chat" "agent")))))
    (list ticket plan no-ai actual mode complete)))

(defun dm-org-cycle-time--effort-entries ()
  "Return effort data for all ticket headings in the current buffer."
  (let (entries)
    (save-excursion
      (save-restriction
        (widen)
        (org-map-entries
         (lambda ()
           (when (dm-org-cycle-time--ticket)
             (push (dm-org-cycle-time--effort-entry) entries))))))
    (nreverse entries)))

(defun dm-org-cycle-time--effort-row (entry)
  "Return a display row for effort ENTRY."
  (pcase-let ((`(,ticket ,plan ,no-ai ,actual ,mode ,complete) entry))
    (list ticket
          (or plan "-")
          (or no-ai "-")
          (if actual (org-duration-from-minutes actual) "-")
          (if complete
              (org-duration-from-minutes
               (- actual (dm-org-cycle-time--duration-minutes plan)))
            "-")
          (if complete
              (org-duration-from-minutes
               (- (dm-org-cycle-time--duration-minutes no-ai) actual))
            "-")
          (or mode "-"))))

(defun dm-org-cycle-time-effort-table (&optional entries)
  "Return the ticket effort table for ENTRIES or the current Org buffer."
  (let ((data (or entries (dm-org-cycle-time--effort-entries))))
    (append '(("Ticket" "Plan" "No AI" "Clocked" "Plan error"
              "No-AI gap" "AI mode")
              hline)
            (mapcar #'dm-org-cycle-time--effort-row data))))

(defun dm-org-cycle-time--mode-table (entries)
  "Return a mode summary table for complete ENTRIES, or nil."
  (let (rows)
    (dolist (mode '("none" "chat" "agent"))
      (let* ((matching (seq-filter
                        (lambda (entry)
                          (and (nth 5 entry) (equal (nth 4 entry) mode)))
                        entries))
             (gaps (mapcar (lambda (entry)
                             (- (dm-org-cycle-time--duration-minutes (nth 2 entry))
                                (nth 3 entry)))
                           matching)))
        (when gaps
          (push (list mode (length gaps)
                      (org-duration-from-minutes
                       (round (dm-org-cycle-time--median gaps))))
                rows))))
    (when rows
      (append '(("AI mode" "Tickets" "Median no-AI gap") hline)
              (nreverse rows)))))

;;;###autoload
(defun org-dblock-write:cycle-time (_params)
  "Write the cycle-time table for a `#+BEGIN: cycle-time' dynamic block."
  (require 'org-table)
  (insert (orgtbl-to-orgtbl (dm-org-cycle-time-table) nil))
  (org-table-align))

;;;###autoload
(defun org-dblock-write:ticket-effort (_params)
  "Write the ticket effort table for a `#+BEGIN: ticket-effort' block."
  (require 'org-table)
  (let* ((entries (dm-org-cycle-time--effort-entries))
         (modes (dm-org-cycle-time--mode-table entries)))
    (insert (orgtbl-to-orgtbl (dm-org-cycle-time-effort-table entries) nil))
    (org-table-align)
    (when modes
      (insert "\n")
      (insert (orgtbl-to-orgtbl modes nil))
      (org-table-align))))

(defun dm-org-cycle-time--update-on-save ()
  "Update cycle-time and ticket-effort blocks in the current buffer."
  (when (save-excursion
          (save-restriction
            (widen)
            (goto-char (point-min))
            (re-search-forward
             "^[ \t]*#\\+BEGIN: \\(?:cycle-time\\|ticket-effort\\)\\b" nil t)))
    (org-update-all-dblocks)))

(add-hook 'org-mode-hook
          (lambda ()
            (add-hook 'before-save-hook
                      #'dm-org-cycle-time--update-on-save nil t)))

(provide 'dm-org-cycle-time)
;;; dm-org-cycle-time.el ends here
