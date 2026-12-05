;;; dm-org-capture-tests.el --- Tests for dm-org-capture  -*- lexical-binding: t; -*-

;;; Commentary:

;; Run with: bin/test dm-org-capture

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'subr-x)
(defvar org-capture-templates)
(defvar org-directory)
(defvar org-overriding-default-time)
(require 'dm-org-capture)
(require 'dm-org-cycle-time)

(defconst dm-org-capture-tests--standup
  "* 2026
** 2026-W45
*** 2026-11-12 Thursday
*Yesterday*:
- old
*Today*:
- [[jira:API-1][API-1]] WIP: thing
- [[jira:API-2][API-2]] review
*Blocked / Waiting*:
- nothing
*** 2026-11-13 Friday
")

(ert-deftest dm-org-capture-standup-copies-previous-today ()
  (should (equal (dm-org-capture--standup-previous-today
                  dm-org-capture-tests--standup "2026-11-13")
                 "- [[jira:API-1][API-1]] WIP: thing\n- [[jira:API-2][API-2]] review")))

(ert-deftest dm-org-capture-standup-skips-today-and-later ()
  (should-not (dm-org-capture--standup-previous-today
               dm-org-capture-tests--standup "2026-11-12")))

(ert-deftest dm-org-capture-standup-empty-today-yields-nil ()
  (should-not (dm-org-capture--standup-previous-today
               "*** 2026-11-12 Thursday\n*Today*:\n*Blocked / Waiting*:\n- x\n"
               "2026-11-13")))

(ert-deftest dm-org-capture-standup-carries-previous-blocked ()
  (let ((text "*** 2026-11-12 Thursday\n*Today*:\n- a\n*Blocked / Waiting*:\n- waiting on X\n"))
    (should (equal (dm-org-capture--standup-previous-blocked text "2026-11-13")
                   "- waiting on X"))
    (should-not (dm-org-capture--standup-previous-blocked
                 "*** 2026-11-12 Thursday\n*Today*:\n- a\n*Blocked / Waiting*:\n- \n"
                 "2026-11-13"))))

(ert-deftest dm-org-capture-standup-tomorrow-template ()
  (let* ((org-directory (make-temp-file "standup" t))
         (org-overriding-default-time (encode-time 0 0 12 16 11 2026)))
    (unwind-protect
        (progn
          (with-temp-file (expand-file-name "STANDUP.org" org-directory)
            (insert "*** 2026-11-13 Friday\n*Today*:\n- a\n- b\n"
                    "*Blocked / Waiting*:\n- waiting\n"))
          (with-temp-file (expand-file-name "WORKLOG.org" org-directory)
            (insert "* Activities\n** Meetings\n*** Standup\n:LOGBOOK:\n"
                    "CLOCK: [2026-11-13 Fri 09:00]--[2026-11-13 Fri 09:15]\n"
                    ":END:\n** Admin\n*** Access requests\n:LOGBOOK:\n"
                    "CLOCK: [2026-11-13 Fri 10:00]--[2026-11-13 Fri 10:15]\n"
                    ":END:\n"))
          (should (equal (dm-org-capture--standup)
                         (concat "*Friday*:\n- a\n- b\n- Standup\n"
                                 "- Access requests\n*Today*:\n- %?\n"
                                 "*Blocked / Waiting*:\n- waiting\n"))))
      (delete-directory org-directory t))))

(ert-deftest dm-org-capture-next-workday-skips-weekend ()
  (let ((fmt (lambda (d m)
               (format-time-string
                "%F" (dm-org-capture--next-workday
                      (encode-time 0 0 12 d m 2026))))))
    (should (equal (funcall fmt 26 11) "2026-11-27"))
    (should (equal (funcall fmt 27 11) "2026-11-30"))
    (should (equal (funcall fmt 28 11) "2026-11-30"))
    (should (equal (funcall fmt 29 11) "2026-11-30"))))

(ert-deftest dm-org-capture-standup-template-registered ()
  (should (assoc "u" org-capture-templates)))

(ert-deftest dm-org-capture-weekly-review-template-registered ()
  (should (assoc "r" org-capture-templates))
  (should (assoc "rw" org-capture-templates)))

(ert-deftest dm-org-capture-weekly-review-names-current-week ()
  (let* ((org-overriding-default-time (encode-time 0 0 12 4 12 2026))
         (template (dm-org-capture--weekly-review)))
    (should (string-match-p "^#\\+BEGIN: weekly-review :week 2026-W49$" template))
    (should (string-match-p
             "^#\\+BEGIN: clocktable :scope (\"WORKLOG.org\") :block 2026-W49 "
             template))))

(ert-deftest dm-org-capture-weekly-review-prefix-targets-previous-week ()
  (let (captured)
    (cl-letf (((symbol-function 'org-capture)
               (lambda (&rest _) (setq captured (dm-org-capture--review-time)))))
      (dm-org-capture-weekly-review '(4)))
    (should (equal (dm-org-capture--iso-week captured)
                   (dm-org-capture--iso-week
                    (time-subtract nil (* 7 24 60 60)))))))

(ert-deftest dm-org-capture-weekly-review-files-under-week ()
  (let* ((org-directory (make-temp-file "standup" t))
         (file (expand-file-name "STANDUP.org" org-directory))
         (worklog (expand-file-name "WORKLOG.org" org-directory))
         (org-overriding-default-time (encode-time 0 0 12 4 12 2026))
         (org-capture-templates org-capture-templates))
    (unwind-protect
        (progn
          (with-temp-file worklog
            (insert "#+TODO: TODO WIP IN_REVIEW APPROVED | DONE\n* Tickets\n"
                    "** DONE [[jira:API-1][API-1]]: Thing\n:LOGBOOK:\n"
                    "- State \"DONE\"       from \"WIP\"        [2026-12-02 Wed 10:00]\n"
                    "CLOCK: [2026-12-02 Wed 08:00]--[2026-12-02 Wed 09:30] =>  1:30\n"
                    ":END:\n"))
          (with-temp-file file
            (insert "* 2026\n** 2026-W49\n*** 2026-12-03 Thursday\n*Today*:\n- a\n"
                    "** 2026-W50\n*** 2026-12-07 Monday\n"))
          (org-capture nil "rw")
          (insert "quiet week")
          (org-capture-finalize)
          (with-temp-buffer
            (insert-file-contents file)
            (should (string-match-p
                     (concat "- a\n\\*\\*\\* Weekly review\n"
                             "#\\+BEGIN: weekly-review :week 2026-W49\n"
                             "- Completed: 1\n\\(?:- .*\n\\)*#\\+END:\n"
                             "#\\+BEGIN: clocktable .*:block 2026-W49.*\n"
                             "\\(?:.*\n\\)*?#\\+END:\n"
                             "- Notes: quiet week\n\\*\\* 2026-W50")
                     (buffer-string)))
            (should (string-match-p "| \\*Total time\\* +| \\*1:30\\* |"
                                    (buffer-string))))
          (should-error (org-capture nil "rw") :type 'user-error))
      (dolist (path (list file worklog))
        (when-let* ((buf (get-file-buffer path)))
          (with-current-buffer buf (set-buffer-modified-p nil))
          (kill-buffer buf)))
      (delete-directory org-directory t))))

(ert-deftest dm-org-capture-ticket-key-normalizes ()
  (should (equal (dm-org-capture--ticket-key " 61500 ") "API-61500"))
  (should (equal (dm-org-capture--ticket-key "api-7") "API-7"))
  (should-error (dm-org-capture--ticket-key "fix it") :type 'user-error))

(ert-deftest dm-org-capture-duration-validates ()
  (should (equal (dm-org-capture--duration "2h") "2:00"))
  (should (equal (dm-org-capture--duration "1:30") "1:30"))
  (should (equal (dm-org-capture--duration "2") "2:00"))
  (should (equal (dm-org-capture--duration "1.5") "1:30"))
  (should-not (dm-org-capture--duration " "))
  (should-error (dm-org-capture--duration "soon") :type 'user-error))

(ert-deftest dm-org-capture-ticket-files-under-tickets ()
  (let* ((org-directory (make-temp-file "worklog" t))
         (file (expand-file-name "WORKLOG.org" org-directory))
         (org-overriding-default-time (encode-time 0 0 12 4 12 2026))
         (org-capture-templates org-capture-templates)
         answers)
    (unwind-protect
        (cl-letf (((symbol-function 'read-string)
                   (lambda (&rest _) (pop answers)))
                  ((symbol-function 'completing-read)
                   (lambda (_prompt _table &rest args) (nth 4 args))))
          (with-temp-file file
            (insert "#+TODO: TODO WIP | DONE\n* Tickets\n"
                    "** DONE [[jira:API-1][API-1]]: Old\n* Activities\n"))
          (setq answers '("61500" "Fix 50%a of it" "2h" "" "api-1"))
          (org-capture nil "t")
          (insert "notes")
          (org-capture-finalize)
          (with-temp-buffer
            (insert-file-contents file)
            (should (string-search
                     (concat "** DONE [[jira:API-1][API-1]]: Old\n"
                             "** TODO [[jira:API-61500][API-61500]]: Fix 50%a of it\n"
                             ":PROPERTIES:\n:CREATED: 04/Dec/26\n:EFFORT: 2:00\n"
                             ":AI_MODE: agent\n:DEFECT_OF: API-1\n:END:\nnotes\n"
                             "* Activities")
                     (buffer-string))))
          (setq answers '("61500"))
          (should-error (org-capture nil "t") :type 'user-error))
      (when-let* ((buf (get-file-buffer file)))
        (with-current-buffer buf (set-buffer-modified-p nil))
        (kill-buffer buf))
      (delete-directory org-directory t))))

(defconst dm-org-capture-tests--worklog
  "#+TODO: TODO WIP | DONE
* Tickets
** WIP [[https://jira.example/browse/API-1][API-1]]: Thing
*** Write specs
:LOGBOOK:
CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 10:00] =>  1:00
:END:
** TODO [[jira:API-2][API-2]]: Earlier
:LOGBOOK:
CLOCK: [2026-12-01 Tue 09:00]--[2026-12-01 Tue 10:00] =>  1:00
:END:
* Activities
** Meetings
*** Standup
:LOGBOOK:
CLOCK: [2026-12-03 Thu 09:00]--[2026-12-03 Thu 09:15] =>  0:15
:END:
** Support and reviews
*** Review PR 9
:LOGBOOK:
CLOCK: [2026-12-03 Thu 11:00]--[2026-12-03 Thu 11:30] =>  0:30
:END:
** Other work
:LOGBOOK:
CLOCK: [2026-12-04 Fri 09:00]--[2026-12-04 Fri 10:00] =>  1:00
:END:
** Admin
*** Access requests
:LOGBOOK:
CLOCK: [2026-12-03 Thu 12:00]--[2026-12-03 Thu 12:15] =>  0:15
:END:
"
  "Worklog with clocks on tickets and activities.")

(defmacro dm-org-capture-tests--with-org-files (files &rest body)
  "Run BODY with `org-directory' in a temp dir holding FILES.
FILES is an alist of (NAME . CONTENTS)."
  (declare (indent 1))
  `(let ((org-directory (make-temp-file "org" t)))
     (unwind-protect
         (progn
           (dolist (file ,files)
             (with-temp-file (expand-file-name (car file) org-directory)
               (insert (cdr file))))
           ,@body)
       (delete-directory org-directory t))))

(ert-deftest dm-org-capture-standup-clocked-items ()
  (dm-org-capture-tests--with-org-files
      `(("WORKLOG.org" . ,dm-org-capture-tests--worklog))
    (should (equal (dm-org-capture--standup-clocked "2026-12-03" "2026-12-04")
                   '(("API-1" . "- [[jira:API-1][API-1]] Thing")
                     ("Standup" . "- Standup")
                     ("Review PR 9" . "- Review PR 9")
                     ("Access requests" . "- Access requests"))))
    (let ((dm-org-capture-standup-clock-exclude '("Meetings" "Admin")))
      (should (equal (dm-org-capture--standup-clocked "2026-12-03" "2026-12-04")
                     '(("API-1" . "- [[jira:API-1][API-1]] Thing")
                       ("Review PR 9" . "- Review PR 9")))))))

(ert-deftest dm-org-capture-standup-adds-clocked-items ()
  (dm-org-capture-tests--with-org-files
      `(("WORKLOG.org" . ,dm-org-capture-tests--worklog)
        ("STANDUP.org" . ,(concat "*** 2026-12-03 Thursday\n*Today*:\n"
                                  "- [[jira:API-1][API-1]] planned\n"
                                  "*Blocked / Waiting*:\n- \n")))
    (let ((org-overriding-default-time (encode-time 0 0 12 4 12 2026)))
      (should (equal (dm-org-capture--standup)
                     (concat "*Thursday*:\n- [[jira:API-1][API-1]] planned\n"
                             "- Standup\n- Review PR 9\n- Access requests\n"
                             "*Today*:\n- %?\n"
                             "*Blocked / Waiting*:\n- \n"))))))

(ert-deftest dm-org-capture-standup-clocked-without-previous-entry ()
  (should (equal (dm-org-capture--previous-workday "2026-11-30") "2026-11-27"))
  (dm-org-capture-tests--with-org-files
      `(("WORKLOG.org" . ,dm-org-capture-tests--worklog))
    (let ((org-overriding-default-time (encode-time 0 0 12 4 12 2026)))
      (should (string-prefix-p
               (concat "*Yesterday*:\n- [[jira:API-1][API-1]] Thing\n"
                       "- Standup\n- Review PR 9\n- Access requests\n")
               (dm-org-capture--standup))))))

(provide 'dm-org-capture-tests)
;;; dm-org-capture-tests.el ends here
