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
  `(dm-org-clock-tests--with-content dm-org-clock-tests--worklog
     ,@body))

(defmacro dm-org-clock-tests--with-content (content &rest body)
  "Run BODY with a temporary worklog containing CONTENT; bind `file' to its path."
  (declare (indent 1))
  `(let* ((dir (make-temp-file "worklog" t))
          (file (expand-file-name "WORKLOG.org" dir)))
     (unwind-protect
         (progn
           (with-temp-file file (insert ,content))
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

(ert-deftest dm-org-clock-in-select-prompts-note-when-clock-note-property-set ()
  (dm-org-clock-tests--with-content
      "* Activities
** Learning
*** Courses and reading
:PROPERTIES:
:CLOCK_NOTE: t
:END:
"
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "Learning / Courses and reading"))
              ((symbol-function 'read-string)
               (dm-org-clock-tests--answers "DDIA ch. 5")))
      (dm-org-clock-in-select))
    (should (org-clocking-p))
    (should-not (buffer-modified-p (get-file-buffer file)))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward
               ":LOGBOOK:\nCLOCK: \\[.*\\]\n- DDIA ch\\. 5\n:END:"
               nil t)))
    (org-clock-out nil t (time-add (current-time) 600))
    (with-current-buffer (get-file-buffer file)
      (goto-char (point-min))
      (re-search-forward "^\\*\\*\\* Courses and reading$")
      (should (= (org-clock-sum-current-item) 10))
      (should (re-search-forward
               ":LOGBOOK:\nCLOCK: \\[.*\\]--\\[.*\\] =>  0:10\n- DDIA ch\\. 5\n:END:"
               nil t)))))

(ert-deftest dm-org-clock-in-select-inherits-clock-note-and-respects-nil-override ()
  (dm-org-clock-tests--with-content
      "* Activities
** Learning
:PROPERTIES:
:CLOCK_NOTE: t
:END:
*** Courses and reading
*** Silent review
:PROPERTIES:
:CLOCK_NOTE: nil
:END:
"
    (let ((prompted nil))
      (cl-letf (((symbol-function 'completing-read)
                 (dm-org-clock-tests--answers "Learning / Courses and reading"))
                ((symbol-function 'read-string)
                 (lambda (&rest _) (setq prompted t) "Reading notes")))
        (dm-org-clock-in-select))
      (should prompted))
    (let ((prompted nil))
      (cl-letf (((symbol-function 'completing-read)
                 (dm-org-clock-tests--answers "Learning / Silent review"))
                ((symbol-function 'read-string)
                 (lambda (&rest _) (setq prompted t) "Should not happen")))
        (dm-org-clock-in-select))
      (should-not prompted))))

(ert-deftest dm-org-clock-in-select-skips-blank-note ()
  (dm-org-clock-tests--with-content
      "* Activities
** Learning
*** Courses and reading
:PROPERTIES:
:CLOCK_NOTE: t
:END:
"
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "Learning / Courses and reading"))
              ((symbol-function 'read-string)
               (dm-org-clock-tests--answers "   ")))
      (dm-org-clock-in-select))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward ":LOGBOOK:\nCLOCK: \\[.*\\]\n:END:" nil t)))))

(ert-deftest dm-org-clock-in-select-subheading-creates-new-activity-child ()
  (dm-org-clock-tests--with-content
      "* Activities
** Learning
*** Courses and reading
:PROPERTIES:
:CLOCK_SUBHEADING: t
:END:
:LOGBOOK:
CLOCK: [2026-12-10 Thu 12:06]--[2026-12-10 Thu 12:29] =>  0:23
:END:
** Support and reviews
"
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "Learning / Courses and reading" "DDIA")))
      (dm-org-clock-in-select))
    (should (org-clocking-p))
    (should (equal org-clock-current-task "DDIA"))
    (should-not (buffer-modified-p (get-file-buffer file)))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward
               ":END:\n\\*\\*\\*\\* DDIA\n:LOGBOOK:\nCLOCK: \\[.*\\]\n:END:\n\\*\\* Support and reviews$"
               nil t)))
    (with-current-buffer (get-file-buffer file)
      (should (member "Learning / Courses and reading / DDIA"
                      (mapcar #'car (dm-org-clock--candidates)))))))

(ert-deftest dm-org-clock-in-select-subheading-selects-existing-child-without-duplicating ()
  (dm-org-clock-tests--with-content
      "* Activities
** Learning
*** Courses and reading
:PROPERTIES:
:CLOCK_SUBHEADING: t
:END:
**** DDIA
**** DONE Old course
"
    (let (offered-children)
      (cl-letf (((symbol-function 'completing-read)
                 (let ((answers '("Learning / Courses and reading" "DDIA")))
                   (lambda (prompt table &rest _)
                     (when (string-prefix-p "Subheading" prompt)
                       (setq offered-children (all-completions "" table)))
                     (pop answers)))))
        (dm-org-clock-in-select))
      (should (equal offered-children '("DDIA")))
      (should (org-clocking-p))
      (should (equal org-clock-current-task "DDIA"))
      (with-temp-buffer
        (insert-file-contents file)
        (should (= (count-matches "^\\*\\*\\*\\* DDIA$" (point-min) (point-max)) 1))))))

(ert-deftest dm-org-clock-in-select-subheading-empty-clocks-parent ()
  (dm-org-clock-tests--with-content
      "* Activities
** Learning
*** Courses and reading
:PROPERTIES:
:CLOCK_SUBHEADING: t
:END:
**** DDIA
"
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "Learning / Courses and reading" "")))
      (dm-org-clock-in-select))
    (should (org-clocking-p))
    (should (equal org-clock-current-task "Courses and reading"))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward
               ":CLOCK_SUBHEADING: t\n:END:\n:LOGBOOK:\nCLOCK: \\[.*\\]\n:END:\n\\*\\*\\*\\* DDIA$"
               nil t)))))

(ert-deftest dm-org-clock-in-select-subheading-is-not-inherited ()
  (dm-org-clock-tests--with-content
      "* Activities
** Learning
*** Courses and reading
:PROPERTIES:
:CLOCK_SUBHEADING: t
:END:
**** DDIA
"
    (let ((prompts 0))
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (&rest _)
                   (setq prompts (1+ prompts))
                   "Learning / Courses and reading / DDIA")))
        (dm-org-clock-in-select))
      (should (= prompts 1))
      (should (org-clocking-p))
      (should (equal org-clock-current-task "DDIA")))))

(ert-deftest dm-org-clock-in-select-subheading-creates-ticket-todo-child ()
  (dm-org-clock-tests--with-content
      "#+TODO: TODO WIP IN_REVIEW APPROVED | DONE CANCELED
* Tickets
** WIP [[jira:API-1][API-1]]: Open ticket
:PROPERTIES:
:CLOCK_SUBHEADING: t
:END:
*** *Purpose*
*** TODO Write-up
*** DONE Spike
"
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "API-1: Open ticket" "Investigate cache")))
      (dm-org-clock-in-select))
    (should (org-clocking-p))
    (should (equal org-clock-current-task "Investigate cache"))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward
               "^\\*\\*\\* DONE Spike\n\\*\\*\\* TODO Investigate cache\n:LOGBOOK:\nCLOCK: \\["
               nil t)))
    (with-current-buffer (get-file-buffer file)
      (should (member "API-1 / Investigate cache"
                      (mapcar #'car (dm-org-clock--candidates)))))
    ;; Already-prefixed TODO title must not be doubled.
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "API-1: Open ticket" "TODO Already prefixed")))
      (dm-org-clock-in-select))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward "^\\*\\*\\* TODO Already prefixed$" nil t))
      (should-not (re-search-forward "TODO TODO" nil t)))))

(ert-deftest dm-org-clock-in-select-subheading-and-note-properties-compose ()
  (dm-org-clock-tests--with-content
      "* Activities
** Learning
*** Courses and reading
:PROPERTIES:
:CLOCK_SUBHEADING: t
:CLOCK_NOTE: t
:END:
**** Silent course
:PROPERTIES:
:CLOCK_NOTE: nil
:END:
"
    ;; New subheading inherits :CLOCK_NOTE: t from parent.
    (cl-letf (((symbol-function 'completing-read)
               (dm-org-clock-tests--answers "Learning / Courses and reading" "DDIA"))
              ((symbol-function 'read-string)
               (dm-org-clock-tests--answers "Chapter 5")))
      (dm-org-clock-in-select))
    (with-temp-buffer
      (insert-file-contents file)
      (should (re-search-forward
               "^\\*\\*\\*\\* DDIA\n:LOGBOOK:\nCLOCK: \\[.*\\]\n- Chapter 5\n:END:"
               nil t)))
    ;; Existing child with :CLOCK_NOTE: nil opts out of the note prompt.
    (let ((prompted nil))
      (cl-letf (((symbol-function 'completing-read)
                 (dm-org-clock-tests--answers "Learning / Courses and reading" "Silent course"))
                ((symbol-function 'read-string)
                 (lambda (&rest _) (setq prompted t) "Should not happen")))
        (dm-org-clock-in-select))
      (should-not prompted)
      (should (equal org-clock-current-task "Silent course")))))

(provide 'dm-org-clock-tests)
;;; dm-org-clock-tests.el ends here
