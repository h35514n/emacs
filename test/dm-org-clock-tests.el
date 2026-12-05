;;; dm-org-clock-tests.el --- Tests for dm-org-clock  -*- lexical-binding: t; -*-

;;; Commentary:

;; Run with: bin/test dm-org-clock

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'dm-org-clock)

(defconst dm-org-clock-tests--worklog
  "#+TODO: TODO WIP IN_REVIEW APPROVED | DONE CANCELED
* Tickets
** WIP [[jira:API-1][API-1]]: Open ticket
*** *Purpose*
*** TODO Write-up
*** DONE Spike
** DONE [[jira:API-2][API-2]]: Finished ticket
*** TODO Leftover
** [[jira:API-3][API-3]]: Ticket without a state
* Activities
** Meetings
*** Standup
** Support and reviews
* Cycle Time
")

(defmacro dm-org-clock-tests--with-worklog (&rest body)
  "Run BODY with a temporary worklog file; bind `file' to its path."
  (declare (indent 0))
  `(let* ((dir (make-temp-file "worklog" t))
          (file (expand-file-name "WORKLOG.org" dir)))
     (unwind-protect
         (progn
           (with-temp-file file (insert dm-org-clock-tests--worklog))
           (cl-letf (((symbol-function 'dm-org-worklog-file) (lambda () file)))
             ,@body))
       (when (org-clocking-p) (org-clock-out nil t))
       (when-let* ((buffer (get-file-buffer file)))
         (with-current-buffer buffer (set-buffer-modified-p nil))
         (kill-buffer buffer))
       (delete-directory dir t))))

(defun dm-org-clock-tests--answers (&rest answers)
  "Return a `completing-read' replacement that returns ANSWERS in order."
  (lambda (&rest _) (pop answers)))

(ert-deftest dm-org-clock-candidates-open-tickets-and-activities ()
  (with-temp-buffer
    (insert dm-org-clock-tests--worklog)
    (org-mode)
    (should (equal (mapcar #'car (dm-org-clock--candidates))
                   '("API-1: Open ticket"
                     "API-1 / Write-up"
                     "API-3: Ticket without a state"
                     "Meetings"
                     "Meetings / Standup"
                     "Support and reviews")))))

(ert-deftest dm-org-clock-in-select-clocks-chosen-ticket ()
  (dm-org-clock-tests--with-worklog
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "API-3: Ticket without a state")))
      (dm-org-clock-in-select))
    (should (org-clocking-p))
    (should (equal org-clock-current-task "[[jira:API-3][API-3]]: Ticket without a state"))
    (should-not (buffer-modified-p (get-file-buffer file)))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward
               "^\\*\\* \\[\\[jira:API-3\\]\\[API-3\\]\\]: Ticket without a state\n:LOGBOOK:\nCLOCK: \\["
               nil t)))))

(ert-deftest dm-org-clock-in-select-creates-unmatched-activity ()
  (dm-org-clock-tests--with-worklog
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "Pairing with Sam" "Support and reviews")))
      (dm-org-clock-in-select))
    (should (equal org-clock-current-task "Pairing with Sam"))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward
               "^\\*\\* Support and reviews\n\\*\\*\\* Pairing with Sam\n:LOGBOOK:\nCLOCK: .*\n:END:\n\\* Cycle Time$"
               nil t)))))

(ert-deftest dm-org-clock-toggle-clocks-out-and-resumes ()
  (dm-org-clock-tests--with-worklog
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "Meetings / Standup")))
      (dm-org-clock-in-select))
    (dm-org-clock-toggle)
    (should-not (org-clocking-p))
    (should-not (buffer-modified-p (get-file-buffer file)))
    (dm-org-clock-toggle)
    (should (org-clocking-p))
    (should (equal org-clock-current-task "Standup"))))

(ert-deftest dm-org-clock-clocktable-shows-link-descriptions ()
  (with-temp-buffer
    (insert "#+TODO: TODO WIP | DONE\n* Tickets\n"
            "** WIP [[https://jira.example/browse/API-9][API-9]]: "
            "A ticket title that is longer than forty characters\n"
            ":LOGBOOK:\n"
            "CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 10:00] =>  1:00\n"
            ":END:\n"
            "#+BEGIN: clocktable :scope file :maxlevel 2"
            " :formatter dm-org-clock-clocktable-write\n#+END:\n")
    (delay-mode-hooks (org-mode))
    (org-update-all-dblocks)
    (should (string-match-p "| \\\\_  API-9: A ticket title that is longer\\.\\.\\. "
                            (buffer-string)))
    (should-not (string-match-p "| \\\\_  \\[\\[" (buffer-string)))))

(provide 'dm-org-clock-tests)
;;; dm-org-clock-tests.el ends here
