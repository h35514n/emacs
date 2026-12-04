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
  "Return the average row of the table for Org TEXT, or nil if absent."
  (cadr (memq 'hline (cddr (dm-org-cycle-time-tests--table text)))))

(defun dm-org-cycle-time-tests--sum (text)
  "Return the sum row of the table for Org TEXT, or nil if absent."
  (caddr (memq 'hline (cddr (dm-org-cycle-time-tests--table text)))))

(ert-deftest dm-org-cycle-time-plain-heading ()
  (should (equal (dm-org-cycle-time-tests--rows
                  (dm-org-cycle-time-tests--entry "API-1: Plain"))
                 '(("API-1" "11/02" 3 2 "-" "-" 5 "-")))))

(ert-deftest dm-org-cycle-time-estimate-from-effort ()
  (let ((table (dm-org-cycle-time-tests--table
                (dm-org-cycle-time-tests--entry "API-1: Estimated" "2:15"))))
    (should (equal (car table)
                   '("Ticket" "Started" "WIP" "PR" "To done" "Done"
                     "Total" "Estimate")))
    (should (equal (nth 7 (car (cddr table))) "2:15"))
    (should (equal (nth 7 (car (last table))) "2:15"))))

(ert-deftest dm-org-cycle-time-link-headings ()
  (dolist (heading '("[[jira:API-2][API-2]]: Jira link"
                     "[[https://example.com/browse/API-2][API-2]]: URL link"))
    (should (equal (dm-org-cycle-time-tests--rows
                    (dm-org-cycle-time-tests--entry heading))
                   '(("API-2" "11/02" 3 2 "-" "-" 5 "-"))))))

(ert-deftest dm-org-cycle-time-done-days ()
  (should (equal (dm-org-cycle-time-tests--rows
                  "* DONE API-5: Finished
:LOGBOOK:
- State \"DONE\"        from \"APPROVED\"  [2026-11-12 Thu 10:00]
- State \"APPROVED\"    from \"IN_REVIEW\" [2026-11-09 Mon 10:00]
:END:
")
                 '(("API-5" "-" "-" "-" 3 "11/12" "-" "-")))))

(ert-deftest dm-org-cycle-time-total-with-skipped-states ()
  (should (equal (dm-org-cycle-time-tests--rows
                  "* DONE API-6: Skipped review states
:LOGBOOK:
- State \"DONE\"        from \"WIP\"       [2026-11-16 Mon 10:00]
- State \"WIP\"         from \"TODO\"      [2026-11-12 Thu 09:00]
:END:
")
                 '(("API-6" "11/12" "-" "-" "-" "11/16" 2 "-")))))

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
                 '(("API-3" "11/02" "-" "-" "-" "-" "-" "-")))))

(ert-deftest dm-org-cycle-time-average-footer ()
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
                 '("Avg" "" "2.5" "1.5" "2.0" "" "5.0" "1:30"))))

(ert-deftest dm-org-cycle-time-sum-footer-treats-missing-as-zero ()
  (should (equal (dm-org-cycle-time-tests--sum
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
                 '("Sum" "" 6 4 3 "" 10 "3:00"))))

(ert-deftest dm-org-cycle-time-average-footer-all-missing ()
  (should (equal (dm-org-cycle-time-tests--footer
                  "* WIP API-3: Only started
:LOGBOOK:
- State \"WIP\"        from \"TODO\"      [2026-11-02 Mon 09:00]
:END:
")
                 '("Avg" "" "-" "-" "-" "" "-" "-")))
  (should (equal (dm-org-cycle-time-tests--sum
                  (dm-org-cycle-time-tests--entry "API-3: No estimate"))
                 '("Sum" "" 3 2 0 "" 5 "0:00"))))

(ert-deftest dm-org-cycle-time-empty-table-has-no-footer ()
  (should-not (dm-org-cycle-time-tests--footer
               (dm-org-cycle-time-tests--entry "Not a ticket")))
  (should-not (dm-org-cycle-time-tests--sum
               (dm-org-cycle-time-tests--entry "Not a ticket"))))

(ert-deftest dm-org-cycle-time-dblock-fills-table ()
  (with-temp-buffer
    (insert "#+TODO: TODO WIP IN_REVIEW | APPROVED DONE\n"
            (dm-org-cycle-time-tests--entry "[[jira:API-4][API-4]]: Linked" "2:15")
            "#+BEGIN: cycle-time\n#+END:\n")
    (delay-mode-hooks (org-mode))
    (org-update-all-dblocks)
    (should (string-match-p "| Ticket +| Started +| WIP +| +PR +| To done +| Done +| Total +| Estimate +|"
                            (buffer-string)))
    (should (string-match-p "| API-4 +| 11/02 +| +3 | +2 | - +| - +| +5 | +2:15 |"
                            (buffer-string)))
    (should (string-match-p "| Avg +| +| +3\\.0 | +2\\.0 | - +| +| +5\\.0 | +2:15 |"
                            (buffer-string)))
    (should (string-match-p "| Sum +| +| +3 | +2 | 0 +| +| +5 | +2:15 |"
                            (buffer-string)))))

(provide 'dm-org-cycle-time-tests)
;;; dm-org-cycle-time-tests.el ends here
