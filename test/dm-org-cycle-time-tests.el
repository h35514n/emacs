;;; dm-org-cycle-time-tests.el --- Tests for dm-org-cycle-time  -*- lexical-binding: t; -*-

;;; Commentary:

;; Run from the repository root:
;;
;;   bin/test dm-org-cycle-time

;;; Code:

(require 'ert)
(require 'org)
(require 'dm-org-cycle-time)

(defun dm-org-cycle-time-tests--entry (heading)
  "Return Org text for HEADING with WIP 2026-11-02 and APPROVED 2026-11-09."
  (format "* APPROVED %s
:LOGBOOK:
- State \"APPROVED\"   from \"IN_REVIEW\" [2026-11-09 Mon 10:00]
- State \"IN_REVIEW\"  from \"WIP\"       [2026-11-05 Thu 10:00]
- State \"WIP\"        from \"TODO\"      [2026-11-02 Mon 09:00]
:END:
" heading))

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
  "Return the footer row of the table for Org TEXT, or nil if absent."
  (cadr (memq 'hline (cddr (dm-org-cycle-time-tests--table text)))))

(ert-deftest dm-org-cycle-time-plain-heading ()
  (should (equal (dm-org-cycle-time-tests--rows
                  (dm-org-cycle-time-tests--entry "API-1: Plain"))
                 '(("API-1" "11/02" 3 "11/05" 2 "11/09" "-" "-" 5)))))

(ert-deftest dm-org-cycle-time-link-headings ()
  (dolist (heading '("[[jira:API-2][API-2]]: Jira link"
                     "[[https://example.com/browse/API-2][API-2]]: URL link"))
    (should (equal (dm-org-cycle-time-tests--rows
                    (dm-org-cycle-time-tests--entry heading))
                   '(("API-2" "11/02" 3 "11/05" 2 "11/09" "-" "-" 5))))))

(ert-deftest dm-org-cycle-time-done-days ()
  (should (equal (dm-org-cycle-time-tests--rows
                  "* DONE API-5: Finished
:LOGBOOK:
- State \"DONE\"        from \"APPROVED\"  [2026-11-12 Thu 10:00]
- State \"APPROVED\"    from \"IN_REVIEW\" [2026-11-09 Mon 10:00]
:END:
")
                 '(("API-5" "-" "-" "-" "-" "11/09" 3 "11/12" "-")))))

(ert-deftest dm-org-cycle-time-total-with-skipped-states ()
  (should (equal (dm-org-cycle-time-tests--rows
                  "* DONE API-6: Skipped review states
:LOGBOOK:
- State \"DONE\"        from \"WIP\"       [2026-11-16 Mon 10:00]
- State \"WIP\"         from \"TODO\"      [2026-11-12 Thu 09:00]
:END:
")
                 '(("API-6" "11/12" "-" "-" "-" "-" "-" "11/16" 2)))))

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
                 '(("API-3" "11/02" "-" "-" "-" "-" "-" "-" "-")))))

(ert-deftest dm-org-cycle-time-average-footer ()
  (should (equal (dm-org-cycle-time-tests--footer
                  (concat
                   (dm-org-cycle-time-tests--entry "API-1: First")
                   "* DONE API-2: Second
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
                 '("Avg" "" "2.5" "" "1.5" "" "2.0" "" "5.0"))))

(ert-deftest dm-org-cycle-time-average-footer-all-missing ()
  (should (equal (dm-org-cycle-time-tests--footer
                  "* WIP API-3: Only started
:LOGBOOK:
- State \"WIP\"        from \"TODO\"      [2026-11-02 Mon 09:00]
:END:
")
                 '("Avg" "" "-" "" "-" "" "-" "" "-"))))

(ert-deftest dm-org-cycle-time-empty-table-has-no-footer ()
  (should-not (dm-org-cycle-time-tests--footer
               (dm-org-cycle-time-tests--entry "Not a ticket"))))

(ert-deftest dm-org-cycle-time-dblock-fills-table ()
  (with-temp-buffer
    (insert "#+TODO: TODO WIP IN_REVIEW | APPROVED DONE\n"
            (dm-org-cycle-time-tests--entry "[[jira:API-4][API-4]]: Linked")
            "#+BEGIN: cycle-time\n#+END:\n")
    (delay-mode-hooks (org-mode))
    (org-update-all-dblocks)
    (should (string-match-p "| API-4 +| 11/02 +| +3 | 11/05 +| +2 | 11/09 +| - +| - +| +5 |"
                            (buffer-string)))
    (should (string-match-p "| Avg +| +| +3\\.0 | +| +2\\.0 | +| - +| +| +5\\.0 |"
                            (buffer-string)))))

(provide 'dm-org-cycle-time-tests)
;;; dm-org-cycle-time-tests.el ends here
