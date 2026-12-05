;;; dm-org-cycle-time.el --- Ticket cycle-time table from Org LOGBOOKs  -*- lexical-binding: t; -*-

;;; Commentary:

;; Builds the cycle-time and ticket-effort tables in WORKLOG.org.  For every heading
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
;;
;; A `#+BEGIN: weekly-review :week 2026-W49' block lists the week's completed
;; tickets, review and post-approval wait in weekdays, rework (backward state
;; changes), and defects (tickets with a DEFECT_OF property).  It reads
;; WORKLOG.org by default.  Weekly-review and clocktable blocks for the
;; current ISO week update on save; earlier weeks keep their values.

;;; Code:

(require 'org)
(require 'org-clock)
(require 'org-duration)
(require 'cal-iso)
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
      (append '(("Ticket" "Started" "WIP" "REV"
                "WAIT" "Done" "Total")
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

;;; Weekly review

(defconst dm-org-cycle-time--transition-regexp
  (concat "^[ \t]*- State \"\\([A-Z_]+\\)\"[ \t]+from[ \t]*"
          "\\(?:\"\\([A-Z_]*\\)\"\\)?[ \t]*"
          "\\[\\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}[^]]*\\)\\]")
  "Regexp matching any state-change line in a LOGBOOK.
Group 1 is the new state, group 2 the old state, which is absent when the
heading had none, and group 3 the timestamp text.")

(defconst dm-org-cycle-time--state-ranks
  '(("TODO" . 0) ("WIP" . 1) ("IN_REVIEW" . 2) ("APPROVED" . 3) ("DONE" . 4))
  "Rank of each state on the way to DONE.
A change to a lower rank is rework.  Unranked states, such as BLOCKED and
CANCELED, never count as rework.")

(defvar dm-org-cycle-time-correction-minutes 5
  "Minutes within which a backward state change counts as a correction.
A heading moved back to its old state this soon after leaving it was set
by mistake, so neither change counts.")

(defconst dm-org-cycle-time--months
  '("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec")
  "Month abbreviations used in Jira dates.")

(defun dm-org-cycle-time--transitions (end)
  "Return the state changes in the LOGBOOK before END, oldest first.
Each is (TO FROM SECONDS DATE), where DATE is an ISO date."
  (let (transitions)
    (when (re-search-forward "^[ \t]*:LOGBOOK:[ \t]*$" end t)
      (when-let* ((log-end (save-excursion
                             (re-search-forward "^[ \t]*:END:[ \t]*$" end t))))
        (while (re-search-forward dm-org-cycle-time--transition-regexp log-end t)
          (let ((stamp (match-string 3)))
            (push (list (match-string 1) (match-string 2)
                        (float-time (org-time-string-to-time stamp))
                        (substring stamp 0 10))
                  transitions)))))
    ;; Org logs the newest change first, so pushing leaves the oldest first.
    ;; The stable sort fixes any line out of order and keeps same-minute pairs.
    (sort transitions (lambda (a b) (< (nth 2 a) (nth 2 b))))))

(defun dm-org-cycle-time--backward-p (transition)
  "Return non-nil when TRANSITION moves to a lower-ranked state."
  (let ((to (cdr (assoc (nth 0 transition) dm-org-cycle-time--state-ranks)))
        (from (cdr (assoc (nth 1 transition) dm-org-cycle-time--state-ranks))))
    (and to from (< to from))))

(defun dm-org-cycle-time--without-corrections (transitions)
  "Return TRANSITIONS, oldest first, without corrected mistakes.
A backward change made within `dm-org-cycle-time-correction-minutes' of the
change into its old state undoes that change, so both are dropped."
  (let (kept)
    (dolist (transition transitions)
      (let ((previous (car kept)))
        (if (and previous
                 (dm-org-cycle-time--backward-p transition)
                 (equal (nth 0 previous) (nth 1 transition))
                 (<= (- (nth 2 transition) (nth 2 previous))
                     (* 60 dm-org-cycle-time-correction-minutes)))
            (pop kept)
          (push transition kept))))
    (nreverse kept)))

(defun dm-org-cycle-time--first-date (state transitions)
  "Return the date of the first change to STATE in TRANSITIONS, or nil."
  (nth 3 (seq-find (lambda (transition) (equal (car transition) state))
                   transitions)))

(defun dm-org-cycle-time--last-date (state transitions)
  "Return the date of the latest change to STATE in TRANSITIONS, or nil."
  (dm-org-cycle-time--first-date state (reverse transitions)))

(defun dm-org-cycle-time--parse-date (value)
  "Return the ISO date in VALUE, or nil.
VALUE is a Jira date such as 17/Nov/26 or contains an Org date."
  (cond
   ((null value) nil)
   ((string-match "[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}" value)
    (match-string 0 value))
   ((string-match "\\`[ \t]*\\([0-9]\\{1,2\\}\\)/\\([A-Za-z]\\{3\\}\\)/\\([0-9]\\{2,4\\}\\)"
                  value)
    (let ((day (string-to-number (match-string 1 value)))
          (month (cl-position (capitalize (match-string 2 value))
                              dm-org-cycle-time--months :test #'equal))
          (year (string-to-number (match-string 3 value))))
      (when month
        (format "%04d-%02d-%02d" (if (< year 100) (+ 2000 year) year)
                (1+ month) day))))))

(defun dm-org-cycle-time--review-entry ()
  "Return weekly review data for the ticket at point as a plist."
  (let* ((end (save-excursion (outline-next-heading) (point)))
         (transitions (dm-org-cycle-time--without-corrections
                       (save-excursion (dm-org-cycle-time--transitions end)))))
    (list :ticket (dm-org-cycle-time--ticket)
          :state (org-get-todo-state)
          :transitions transitions
          :defect-of (org-entry-get (point) "DEFECT_OF")
          :created (or (dm-org-cycle-time--parse-date
                        (org-entry-get (point) "CREATED"))
                       (nth 3 (car transitions))))))

(defun dm-org-cycle-time--review-entries ()
  "Return weekly review data for all ticket headings in the current buffer."
  (let (entries)
    (save-excursion
      (save-restriction
        (widen)
        (org-map-entries
         (lambda ()
           (when (dm-org-cycle-time--ticket)
             (push (dm-org-cycle-time--review-entry) entries))))))
    (nreverse entries)))

(defun dm-org-cycle-time--week-range (week)
  "Return (MONDAY . NEXT-MONDAY) as absolute days for ISO WEEK.
WEEK is a string such as \"2026-W49\"."
  (unless (string-match "\\`\\([0-9]\\{4\\}\\)-W\\([0-9]\\{1,2\\}\\)\\'" week)
    (user-error "Not an ISO week: %s" week))
  (let ((start (calendar-iso-to-absolute
                (list (string-to-number (match-string 2 week))
                      1
                      (string-to-number (match-string 1 week))))))
    (cons start (+ start 7))))

(defun dm-org-cycle-time-weekly-review (week entries)
  "Return the weekly review measures for ISO WEEK from ticket ENTRIES.
The result is a plist:
  :completed       tickets now DONE whose latest DONE is in WEEK
  :in-review       (TICKET . WEEKDAYS) from first IN_REVIEW to latest
                   APPROVED, for tickets approved in WEEK and still approved
  :after-approval  (TICKET . WEEKDAYS) from latest APPROVED to DONE, for
                   completed tickets
  :rework          (TICKET FROM TO DATE) for backward changes in WEEK
  :defects         (TICKET . DEFECT-OF) for defects created in WEEK"
  (let* ((range (dm-org-cycle-time--week-range week))
         (in-week (lambda (date)
                    (and date
                         (let ((day (org-time-string-to-absolute date)))
                           (and (<= (car range) day) (< day (cdr range)))))))
         completed in-review after-approval rework defects)
    (dolist (entry entries)
      (let* ((ticket (plist-get entry :ticket))
             (state (plist-get entry :state))
             (transitions (plist-get entry :transitions))
             (reviewed (dm-org-cycle-time--first-date "IN_REVIEW" transitions))
             (approved (dm-org-cycle-time--last-date "APPROVED" transitions))
             (done (dm-org-cycle-time--last-date "DONE" transitions)))
        (when (and (equal state "DONE") (funcall in-week done))
          (push ticket completed)
          (when approved
            (push (cons ticket (dm-org-cycle-time--weekdays approved done))
                  after-approval)))
        (when (and reviewed
                   (member state '("APPROVED" "DONE"))
                   (funcall in-week approved))
          (push (cons ticket (dm-org-cycle-time--weekdays reviewed approved))
                in-review))
        (dolist (transition transitions)
          (when (and (dm-org-cycle-time--backward-p transition)
                     (funcall in-week (nth 3 transition)))
            (push (list ticket (nth 1 transition) (nth 0 transition)
                        (nth 3 transition))
                  rework)))
        (when (and (plist-get entry :defect-of)
                   (funcall in-week (plist-get entry :created)))
          (push (cons ticket (plist-get entry :defect-of)) defects))))
    (list :completed (nreverse completed)
          :in-review (nreverse in-review)
          :after-approval (nreverse after-approval)
          :rework (nreverse rework)
          :defects (nreverse defects))))

(defun dm-org-cycle-time--days-summary (pairs &optional details)
  "Describe (TICKET . WEEKDAYS) PAIRS by median and count.
With DETAILS, also list each ticket and its weekdays."
  (if (null pairs)
      "none"
    (concat (format "median %.1f weekdays, N=%d"
                    (float (dm-org-cycle-time--median (mapcar #'cdr pairs)))
                    (length pairs))
            (when details
              (format " (%s)"
                      (mapconcat (lambda (pair)
                                   (format "%s %d" (car pair) (cdr pair)))
                                 pairs ", "))))))

(defun dm-org-cycle-time--count-summary (items &optional details)
  "Describe ITEMS, a list of strings, by count.
With DETAILS, also list the items."
  (cond ((null items) "none")
        (details (format "%d (%s)" (length items) (string-join items ", ")))
        (t (number-to-string (length items)))))

(defun dm-org-cycle-time-weekly-review-lines (review &optional details)
  "Return the weekly REVIEW plist as Org list lines.
With DETAILS, each line also lists the tickets behind it."
  (list
   (concat "- Completed: "
           (dm-org-cycle-time--count-summary (plist-get review :completed)
                                             details))
   (concat "- In review: "
           (dm-org-cycle-time--days-summary (plist-get review :in-review)
                                            details))
   (concat "- After approval: "
           (dm-org-cycle-time--days-summary (plist-get review :after-approval)
                                            details))
   (concat "- Rework: "
           (dm-org-cycle-time--count-summary
            (mapcar (pcase-lambda (`(,ticket ,from ,to ,date))
                      (format "%s %s→%s %s" ticket from to
                              (dm-org-cycle-time--short-date date)))
                    (plist-get review :rework))
            details))
   (concat "- Defects: "
           (dm-org-cycle-time--count-summary
            (mapcar (pcase-lambda (`(,ticket . ,parent))
                      (format "%s of %s" ticket parent))
                    (plist-get review :defects))
            details))))

;;;###autoload
(defun org-dblock-write:weekly-review (params)
  "Write the measures for a `#+BEGIN: weekly-review' dynamic block.
PARAMS takes :week, an ISO week such as 2026-W49, and :file, the worklog
relative to the current file, which defaults to WORKLOG.org.  With
:details t, each line also lists the tickets behind it."
  (let* ((week (or (plist-get params :week)
                   (user-error "The weekly-review block needs :week")))
         (file (expand-file-name
                (format "%s" (or (plist-get params :file) "WORKLOG.org"))))
         (entries (with-current-buffer (find-file-noselect file)
                    (dm-org-cycle-time--review-entries))))
    (insert (string-join
             (dm-org-cycle-time-weekly-review-lines
              (dm-org-cycle-time-weekly-review (format "%s" week) entries)
              (plist-get params :details))
             "\n"))))

(defun dm-org-cycle-time--update-on-save ()
  "Update cycle-time and ticket-effort blocks in the current buffer."
  (when (save-excursion
          (save-restriction
            (widen)
            (goto-char (point-min))
            (re-search-forward
             "^[ \t]*#\\+BEGIN: \\(?:cycle-time\\|ticket-effort\\)\\b" nil t)))
    (org-update-all-dblocks)))

(defun dm-org-cycle-time--update-current-week-on-save ()
  "Update the weekly-review and clocktable blocks for the current ISO week.
Blocks for earlier weeks stay as they are; update one with \\[org-ctrl-c-ctrl-c]."
  (let ((regexp (format (concat "^[ \t]*#\\+BEGIN: \\(?:weekly-review\\|clocktable\\)\\b"
                                ".*:\\(?:week\\|block\\) %s\\(?:[ \t]\\|$\\)")
                        (regexp-quote (format-time-string
                                       "%G-W%V" (org-current-effective-time))))))
    (save-excursion
      (save-restriction
        (widen)
        (goto-char (point-min))
        (while (re-search-forward regexp nil t)
          (goto-char (match-beginning 0))
          (org-update-dblock)
          (forward-line 1))))))

(add-hook 'org-mode-hook
          (lambda ()
            (add-hook 'before-save-hook
                      #'dm-org-cycle-time--update-on-save nil t)
            (add-hook 'before-save-hook
                      #'dm-org-cycle-time--update-current-week-on-save nil t)))

(provide 'dm-org-cycle-time)
;;; dm-org-cycle-time.el ends here
