;;; dm-org-cycle-time-tests.el --- Tests for dm-org-cycle-time  -*- lexical-binding: t; -*-

;;; Commentary:

;; Run from the repository root:
;;
;;   bin/test dm-org-cycle-time

;;; Code:

(require 'ert)
(require 'org)
(require 'dm-org-cycle-time)

(defun dm-org-cycle-time-tests--entry (heading &optional effort)
  "Return Org text for HEADING with milestones and optional EFFORT."
  (let ((properties (if effort
                        (format ":PROPERTIES:\n:EFFORT: %s\n:END:\n" effort)
                      "")))
    (format "* APPROVED %s
%s:LOGBOOK:
- State \"APPROVED\"   from \"IN_REVIEW\" [2026-11-09 Mon 10:00]
- State \"IN_REVIEW\"  from \"WIP\"       [2026-11-05 Thu 10:00]
- State \"WIP\"        from \"TODO\"      [2026-11-02 Mon 09:00]
:END:
" heading properties)))

(defun dm-org-cycle-time-tests--table (text)
  "Return the full cycle-time table for Org TEXT."
  (with-temp-buffer
    (insert "#+TODO: TODO WIP IN_REVIEW | APPROVED DONE\n" text)
    (delay-mode-hooks (org-mode))
    (dm-org-cycle-time-table)))

(defun dm-org-cycle-time-tests--rows (text)
  "Return data rows of the table for Org TEXT (excluding header and footer)."
  (let ((body (cddr (dm-org-cycle-time-tests--table text)))
        rows)
    (while (and body (not (eq (car body) 'hline)))
      (push (pop body) rows))
    (nreverse rows)))

(defun dm-org-cycle-time-tests--footer (text)
  "Return the median row of the table for Org TEXT, or nil if absent."
  (cadr (memq 'hline (cddr (dm-org-cycle-time-tests--table text)))))

(defun dm-org-cycle-time-tests--count (text)
  "Return the sample-count row of the table for Org TEXT, or nil."
  (caddr (memq 'hline (cddr (dm-org-cycle-time-tests--table text)))))

(defun dm-org-cycle-time-tests--effort-rows (text)
  "Return effort rows for Org TEXT."
  (with-temp-buffer
    (insert "#+TODO: TODO WIP IN_REVIEW | APPROVED DONE\n" text)
    (delay-mode-hooks (org-mode))
    (cddr (dm-org-cycle-time-effort-table))))

(ert-deftest dm-org-cycle-time-plain-heading ()
  (should (equal (dm-org-cycle-time-tests--rows
                  (dm-org-cycle-time-tests--entry "API-1: Plain"))
                 '(("API-1" "11/02" 3 2 "-" "-" "-")))))

(ert-deftest dm-org-cycle-time-estimate-in-effort-table ()
  (let ((table (with-temp-buffer
                 (insert "#+TODO: TODO WIP IN_REVIEW | APPROVED DONE\n"
                         (dm-org-cycle-time-tests--entry
                          "API-1: Estimated" "2:15"))
                 (delay-mode-hooks (org-mode))
                 (dm-org-cycle-time-effort-table))))
    (should (equal (car table)
                   '("Ticket" "Plan" "No AI" "Clocked" "Plan error"
                     "No-AI gap" "AI mode")))
    (should (equal (car (cddr table))
                   '("API-1" "2:15" "-" "-" "-" "-" "-")))))

(ert-deftest dm-org-cycle-time-link-headings ()
  (dolist (heading '("[[jira:API-2][API-2]]: Jira link"
                     "[[https://example.com/browse/API-2][API-2]]: URL link"))
    (should (equal (dm-org-cycle-time-tests--rows
                    (dm-org-cycle-time-tests--entry heading))
                   '(("API-2" "11/02" 3 2 "-" "-" "-"))))))

(ert-deftest dm-org-cycle-time-done-days ()
  (should (equal (dm-org-cycle-time-tests--rows
                  "* DONE API-5: Finished
:LOGBOOK:
- State \"DONE\"        from \"APPROVED\"  [2026-11-12 Thu 10:00]
- State \"APPROVED\"    from \"IN_REVIEW\" [2026-11-09 Mon 10:00]
:END:
")
                 '(("API-5" "-" "-" "-" 3 "11/12" "-")))))

(ert-deftest dm-org-cycle-time-total-with-skipped-states ()
  (should (equal (dm-org-cycle-time-tests--rows
                  "* DONE API-6: Skipped review states
:LOGBOOK:
- State \"DONE\"        from \"WIP\"       [2026-11-16 Mon 10:00]
- State \"WIP\"         from \"TODO\"      [2026-11-12 Thu 09:00]
:END:
")
                 '(("API-6" "11/12" "-" "-" "-" "11/16" 2)))))

(ert-deftest dm-org-cycle-time-skips-untracked-headings ()
  (should-not (dm-org-cycle-time-tests--rows
               (dm-org-cycle-time-tests--entry "Not a ticket"))))

(ert-deftest dm-org-cycle-time-missing-milestones ()
  (should (equal (dm-org-cycle-time-tests--rows
                  "* WIP API-3: Only started
:LOGBOOK:
- State \"WIP\"        from \"TODO\"      [2026-11-02 Mon 09:00]
:END:
")
                 '(("API-3" "11/02" "-" "-" "-" "-" "-")))))

(ert-deftest dm-org-cycle-time-median-footer ()
  (should (equal (dm-org-cycle-time-tests--footer
                  (concat
                   (dm-org-cycle-time-tests--entry "API-1: First" "2:00")
                   "* DONE API-2: Second
:PROPERTIES:
:EFFORT: 1:00
:END:
:LOGBOOK:
- State \"DONE\"       from \"APPROVED\"  [2026-11-12 Thu 10:00]
- State \"APPROVED\"   from \"IN_REVIEW\" [2026-11-10 Tue 10:00]
- State \"IN_REVIEW\"  from \"WIP\"       [2026-11-09 Mon 10:00]
- State \"WIP\"        from \"TODO\"      [2026-11-05 Thu 09:00]
:END:
"
                   "* WIP API-3: Only started
:LOGBOOK:
- State \"WIP\"        from \"TODO\"      [2026-11-02 Mon 09:00]
:END:
"))
                 '("Median" "" "2.5" "1.5" "2.0" "" "5.0"))))

(ert-deftest dm-org-cycle-time-count-footer-excludes-missing ()
  (should (equal (dm-org-cycle-time-tests--count
                  (concat (dm-org-cycle-time-tests--entry "API-1: First" "2:00")
                          "* DONE API-2: Second
:PROPERTIES:
:EFFORT: 1:00
:END:
:LOGBOOK:
- State \"DONE\"     from \"APPROVED\" [2026-11-12 Thu 10:00]
- State \"APPROVED\" from \"IN_REVIEW\" [2026-11-09 Mon 10:00]
:END:
"
                          (dm-org-cycle-time-tests--entry "API-3: Third")))
                 '("N" "" 2 2 1 "" 0))))

(ert-deftest dm-org-cycle-time-median-footer-all-missing ()
  (should (equal (dm-org-cycle-time-tests--footer
                  "* WIP API-3: Only started
:LOGBOOK:
- State \"WIP\"        from \"TODO\"      [2026-11-02 Mon 09:00]
:END:
")
                 '("Median" "" "-" "-" "-" "" "-")))
  (should (equal (dm-org-cycle-time-tests--count
                  (dm-org-cycle-time-tests--entry "API-3: No estimate"))
                 '("N" "" 1 1 0 "" 0))))

(ert-deftest dm-org-cycle-time-empty-table-has-no-footer ()
  (should-not (dm-org-cycle-time-tests--footer
               (dm-org-cycle-time-tests--entry "Not a ticket")))
  (should-not (dm-org-cycle-time-tests--count
               (dm-org-cycle-time-tests--entry "Not a ticket"))))

(ert-deftest dm-org-cycle-time-dblock-fills-table ()
  (with-temp-buffer
    (insert "#+TODO: TODO WIP IN_REVIEW | APPROVED DONE\n"
            (dm-org-cycle-time-tests--entry "[[jira:API-4][API-4]]: Linked" "2:15")
            "#+BEGIN: cycle-time\n#+END:\n")
    (delay-mode-hooks (org-mode))
    (org-update-all-dblocks)
    (should (string-match-p "| Ticket +| Started +| WIP +| REV +| WAIT +| Done +| Total +|"
                            (buffer-string)))
    (should (string-match-p "| API-4 +| 11/02 +| +3 | +2 | - +| - +| - +|"
                            (buffer-string)))
    (should (string-match-p "| Median +| +| +3\\.0 | +2\\.0 | - +| +| - +|"
                            (buffer-string)))
    (should (string-match-p "| N +| +| +1 | +1 | 0 +| +| 0 +|"
                            (buffer-string)))))

(ert-deftest dm-org-cycle-time-effort-sums-ticket-and-child-clocks ()
  (should
   (equal (dm-org-cycle-time-tests--effort-rows
           "* DONE API-10: Clocked work
:PROPERTIES:
:EFFORT: 2:00
:NO_AI_EFFORT: 4:00
:AI_MODE: chat
:END:
:LOGBOOK:
CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 10:00] =>  1:00
- State \"DONE\" from \"WIP\" [2026-12-03 Thu 11:00]
:END:
** Review fixes
:LOGBOOK:
CLOCK: [2026-12-03 Thu 10:15]--[2026-12-03 Thu 10:45] =>  0:30
:END:
")
          '(("API-10" "2:00" "4:00" "1:30" "-0:30" "2:30" "chat")))))

(ert-deftest dm-org-cycle-time-effort-excludes-incomplete-records ()
  (should
   (equal (dm-org-cycle-time-tests--effort-rows
           "* WIP API-11: Still active
:PROPERTIES:
:EFFORT: 2:00
:NO_AI_EFFORT: 4:00
:AI_MODE: agent
:END:
:LOGBOOK:
CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 10:00] =>  1:00
:END:
* DONE API-12: Historical
:PROPERTIES:
:EFFORT: 3:00
:NO_AI_EFFORT: 6:00
:AI_MODE: none
:END:
* DONE API-13: Clock left open
:PROPERTIES:
:EFFORT: 2:00
:NO_AI_EFFORT: 4:00
:AI_MODE: none
:END:
:LOGBOOK:
CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 10:00] =>  1:00
CLOCK: [2026-12-03 Thu 10:00]
:END:
")
          '(("API-11" "2:00" "4:00" "1:00" "-" "-" "agent")
            ("API-12" "3:00" "6:00" "-" "-" "-" "none")
            ("API-13" "2:00" "4:00" "1:00" "-" "-" "none")))))

(ert-deftest dm-org-cycle-time-reopened-ticket-is-not-complete ()
  (let ((text "* WIP API-14: Reopened
:PROPERTIES:
:EFFORT: 1:00
:NO_AI_EFFORT: 2:00
:AI_MODE: agent
:END:
:LOGBOOK:
CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 10:00] =>  1:00
- State \"WIP\" from \"DONE\" [2026-12-04 Fri 09:00]
- State \"DONE\" from \"WIP\" [2026-12-03 Thu 10:00]
- State \"WIP\" from \"TODO\" [2026-12-03 Thu 09:00]
:END:
"))
    (should (equal (dm-org-cycle-time-tests--effort-rows text)
                   '(("API-14" "1:00" "2:00" "1:00" "-" "-" "agent"))))
    (should (equal (dm-org-cycle-time-tests--rows text)
                   '(("API-14" "12/03" "-" "-" "-" "-" "-"))))))

(ert-deftest dm-org-cycle-time-effort-mode-summary-uses-median ()
  (with-temp-buffer
    (insert "#+TODO: TODO WIP IN_REVIEW | APPROVED DONE\n"
            "* DONE API-20: First chat ticket
:PROPERTIES:
:EFFORT: 1:00
:NO_AI_EFFORT: 3:00
:AI_MODE: chat
:END:
:LOGBOOK:
CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 10:00] =>  1:00
:END:
* DONE API-21: Second chat ticket
:PROPERTIES:
:EFFORT: 2:00
:NO_AI_EFFORT: 5:00
:AI_MODE: chat
:END:
:LOGBOOK:
CLOCK: [2026-12-03 Thu 10:00]--[2026-12-03 Thu 12:00] =>  2:00
:END:
* DONE API-22: Agent ticket
:PROPERTIES:
:EFFORT: 1:00
:NO_AI_EFFORT: 2:00
:AI_MODE: agent
:END:
:LOGBOOK:
CLOCK: [2026-12-03 Thu 12:00]--[2026-12-03 Thu 13:00] =>  1:00
:END:
#+BEGIN: ticket-effort
#+END:
")
    (delay-mode-hooks (org-mode))
    (should (equal (dm-org-cycle-time--mode-table
                    (dm-org-cycle-time--effort-entries))
                   '(("AI mode" "Tickets" "Median no-AI gap") hline
                     ("chat" 2 "2:30") ("agent" 1 "1:00"))))
    (org-update-all-dblocks)
    (should (string-match-p "| AI mode +| Tickets +| Median no-AI gap +|"
                            (buffer-string)))
    (should (string-match-p "| chat +| +2 | +2:30 |"
                            (buffer-string)))))

(ert-deftest dm-org-cycle-time-weekly-clocktable-keeps-week-and-work ()
  (let ((work-file (make-temp-file "cycle-time-work-" nil ".org"))
        (personal-file (make-temp-file "cycle-time-personal-" nil ".org")))
    (unwind-protect
        (progn
          (with-temp-file work-file
            (insert "* Work :work:
** Meetings
:LOGBOOK:
CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 10:00] =>  1:00
:END:
** Next week
:LOGBOOK:
CLOCK: [2026-12-07 Mon 09:00]--[2026-12-07 Mon 11:00] =>  2:00
:END:
"))
          (with-temp-file personal-file
            (insert "* Personal
** Errand
:LOGBOOK:
CLOCK: [2026-12-03 Thu 10:00]--[2026-12-03 Thu 11:00] =>  1:00
:END:
"))
          (with-temp-buffer
            (insert "#+BEGIN: clocktable :scope agenda :block 2026-W49 :match \"work\" :maxlevel 2
#+END:
")
            (delay-mode-hooks (org-mode))
            (let ((org-agenda-files (list work-file personal-file)))
              (org-update-all-dblocks))
            (goto-char (point-min))
            (re-search-forward "^#\\+BEGIN: clocktable")
            (let ((start (point)))
              (re-search-forward "^#\\+END:")
              (let ((table (buffer-substring-no-properties start (point))))
                (should (string-match-p "Meetings" table))
                (should (string-match-p "1:00" table))
                (should-not (string-match-p "Next week" table))
                (should-not (string-match-p "Errand" table))))))
      (delete-file work-file)
      (delete-file personal-file))))

(defconst dm-org-cycle-time-tests--review-fixture
  "#+TODO: TODO WIP BLOCKED IN_REVIEW APPROVED | DONE CANCELED
* Tickets
** DONE API-1: Completed this week
:PROPERTIES:
:CREATED:  23/Nov/26
:END:
:LOGBOOK:
- State \"DONE\"       from \"APPROVED\"   [2026-12-03 Thu 10:49]
- State \"APPROVED\"   from \"IN_REVIEW\"  [2026-12-01 Tue 11:28]
- State \"IN_REVIEW\"  from \"APPROVED\"   [2026-11-30 Mon 08:47]
- State \"APPROVED\"   from \"IN_REVIEW\"  [2026-11-30 Mon 08:46]
- State \"IN_REVIEW\"  from \"WIP\"        [2026-11-27 Fri 14:03]
- State \"WIP\"        from              [2026-11-27 Fri 12:59]
:END:
** WIP API-2: Sent back from review
:PROPERTIES:
:CREATED:  01/Dec/26
:DEFECT_OF: API-1
:END:
:LOGBOOK:
- State \"WIP\"        from \"IN_REVIEW\"  [2026-12-02 Wed 15:00]
- State \"IN_REVIEW\"  from \"WIP\"        [2026-12-01 Tue 10:00]
- State \"WIP\"        from \"TODO\"       [2026-12-01 Tue 09:00]
:END:
** DONE API-3: Completed last week
:LOGBOOK:
- State \"DONE\"       from \"APPROVED\"   [2026-11-26 Thu 10:00]
- State \"APPROVED\"   from \"IN_REVIEW\"  [2026-11-25 Wed 10:00]
- State \"IN_REVIEW\"  from \"WIP\"        [2026-11-24 Tue 10:00]
:END:
"
  "Worklog with tickets that test each weekly review measure.")

(defun dm-org-cycle-time-tests--review (week)
  "Return the weekly review for WEEK from the review fixture."
  (with-temp-buffer
    (insert dm-org-cycle-time-tests--review-fixture)
    (delay-mode-hooks (org-mode))
    (dm-org-cycle-time-weekly-review week (dm-org-cycle-time--review-entries))))

(ert-deftest dm-org-cycle-time-weekly-review-measures ()
  (let ((review (dm-org-cycle-time-tests--review "2026-W49")))
    (should (equal (plist-get review :completed) '("API-1")))
    (should (equal (plist-get review :in-review) '(("API-1" . 2))))
    (should (equal (plist-get review :after-approval) '(("API-1" . 2))))
    (should (equal (plist-get review :rework)
                   '(("API-2" "IN_REVIEW" "WIP" "2026-12-02"))))
    (should (equal (plist-get review :defects) '(("API-2" . "API-1"))))))

(ert-deftest dm-org-cycle-time-weekly-review-keeps-to-its-week ()
  (let ((review (dm-org-cycle-time-tests--review "2026-W48")))
    (should (equal (plist-get review :completed) '("API-3")))
    (should-not (plist-get review :rework))
    (should-not (plist-get review :defects))))

(ert-deftest dm-org-cycle-time-weekly-review-correction-window ()
  (let ((dm-org-cycle-time-correction-minutes 0))
    (should (equal (car (plist-get (dm-org-cycle-time-tests--review "2026-W49")
                                   :rework))
                   '("API-1" "APPROVED" "IN_REVIEW" "2026-11-30")))))

(ert-deftest dm-org-cycle-time-weekly-review-dblock-reads-file ()
  (let* ((dir (make-temp-file "weekly-review-" t))
         (default-directory (file-name-as-directory dir)))
    (unwind-protect
        (progn
          (with-temp-file (expand-file-name "WORKLOG.org" dir)
            (insert dm-org-cycle-time-tests--review-fixture))
          (with-temp-buffer
            (insert "#+BEGIN: weekly-review :week 2026-W49\n#+END:\n"
                    "#+BEGIN: weekly-review :week 2026-W49 :details t\n#+END:\n")
            (delay-mode-hooks (org-mode))
            (org-update-all-dblocks)
            (should (string-match-p "^- Completed: 1$" (buffer-string)))
            (should (string-match-p "^- In review: median [0-9.]+ weekdays, N=1$"
                                    (buffer-string)))
            (should (string-match-p "^- Rework: 1$" (buffer-string)))
            (should (string-match-p "^- Completed: 1 (API-1)$" (buffer-string)))
            (should (string-match-p "^- Rework: 1 (API-2 IN_REVIEW→WIP 12/02)$"
                                    (buffer-string)))
            (should (string-match-p "^- Defects: 1 (API-2 of API-1)$"
                                    (buffer-string)))))
      (when-let* ((buffer (get-file-buffer (expand-file-name "WORKLOG.org" dir))))
        (kill-buffer buffer))
      (delete-directory dir t))))

(ert-deftest dm-org-cycle-time-save-updates-only-current-week ()
  (with-temp-buffer
    (insert "#+BEGIN: weekly-review :week 2026-W48\nold\n#+END:\n"
            "#+BEGIN: weekly-review :week 2026-W49\nold\n#+END:\n")
    (delay-mode-hooks (org-mode))
    (let ((org-overriding-default-time (encode-time 0 0 12 2 12 2026))
          (updated nil))
      (cl-letf (((symbol-function 'org-dblock-write:weekly-review)
                 (lambda (params)
                   (push (plist-get params :week) updated)
                   (insert "new"))))
        (dm-org-cycle-time--update-current-week-on-save))
      (should (equal updated '(2026-W49)))
      (should (string-match-p "W48\nold\n" (buffer-string)))
      (should (string-match-p "W49\nnew\n" (buffer-string))))))

(provide 'dm-org-cycle-time-tests)
;;; dm-org-cycle-time-tests.el ends here
