;;; dm-org-capture.el --- Daymacs Org capture setup  -*- lexical-binding: t; -*-

;;; Commentary:

;;; Org capture templates and associated helper functions

;;; Code:

(defvar org-overriding-default-time)
(defvar org-dblock-start-re)
(declare-function org-capture-get "org-capture" (prop &optional local))
(declare-function org-update-dblock "org" ())
(declare-function org-duration-to-minutes "org-duration" (duration &optional canonical))
(declare-function org-duration-from-minutes "org-duration" (minutes &optional fmt canonical))

(setq org-capture-templates
      '(("i" "Inbox"     entry (file+olp org-default-notes-file "Inbox")
         "* TODO %?\n%i%a"
         :prepend t
         :after-finalize dm-org-capture--save-target-buffer-h)

        ("y" "Yak Shave" entry (file+olp org-default-notes-file "Inbox")
         "* TODO %?\n%i%a"
         :prepend t
         :after-finalize dm-org-capture--save-target-buffer-h)

        ("j" "Journal"   entry (file+olp+datetree "journal.org.gpg")
         "* %U %?\n%i"
         :prepend t :tree-type month
         :after-finalize dm-org-capture--save-target-buffer-h)

        ("l" "Link"      entry (file+olp org-default-notes-file "Inbox")
         #'dm-org-capture--make-link-entry
         :prepend t :immediate-finish t
         :after-finalize dm-org-capture--save-target-buffer-h)

        ("d" "Draft" entry (file+headline "writing/drafts.org" "Drafts")
         (function dm-org-capture--hugo-draft)
         :prepend t :jump-to-captured t
         :after-finalize dm-org-hugo-capture--save-and-export-target-buffer-h)

        ("s" "Scratch" entry (file+headline "writing/scratch.org" "Scratch")
         (function dm-org-capture--hugo-scratch)
         :prepend t
         :after-finalize dm-org-hugo-capture--save-and-export-target-buffer-h)

        ("n" "Notebook" entry (file+headline "reference/technical/notebook.org" "Notes")
         (function dm-org-capture--hugo-draft)
         :prepend t :jump-to-captured t
         :after-finalize dm-org-hugo-capture--save-and-export-target-buffer-h)

        ("c" "Commonplace" entry (file+headline "reference/collections/commonplaces.org" "Commonplaces")
         (function dm-org-capture--hugo-commonplace)
         :prepend t
         :after-finalize dm-org-hugo-capture--save-and-export-target-buffer-h)

        ("m" "Marginalia" entry (file+headline "reference/collections/marginalia.org" "Marginalia")
         (function dm-org-capture--hugo-marginalia)
         :prepend t
         :after-finalize dm-org-hugo-capture--save-and-export-target-buffer-h)

        ("u" "Standup" plain (file+olp+datetree "STANDUP.org")
         (function dm-org-capture--standup)
         :tree-type week :unnarrowed t :jump-to-captured t
         :after-finalize dm-org-capture--save-target-buffer-h)

        ("r" "Review")

        ("rw" "Weekly" plain (function dm-org-capture--weekly-review-location)
         (function dm-org-capture--weekly-review)
         :unnarrowed t :jump-to-captured t
         :before-finalize dm-org-capture--update-captured-dblocks
         :after-finalize dm-org-capture--save-target-buffer-h)

        ("t" "Ticket" entry (file+headline "WORKLOG.org" "Tickets")
         (function dm-org-capture--ticket)
         :after-finalize dm-org-capture--save-target-buffer-h)))

(defun dm-org-capture--review-time ()
  "Return the time that a review capture is for."
  (or org-overriding-default-time (current-time)))

(defun dm-org-capture--iso-week (time)
  "Return the ISO week of TIME as a \"YYYY-Www\" string."
  (format-time-string "%G-W%V" time))

(defun dm-org-capture--goto-week-heading (time)
  "Move point to the ISO week heading for TIME in the current buffer.
Create the year and week headings when missing, without creating a day."
  (let ((year (format-time-string "%G" time))
        (week (dm-org-capture--iso-week time)))
    (goto-char (point-min))
    (unless (re-search-forward
             (format "^\\*\\* %s\\(?:[ \t]\\|$\\)" (regexp-quote week)) nil t)
      (goto-char (point-min))
      (if (re-search-forward (format "^\\* %s[ \t]*$" (regexp-quote year)) nil t)
          (progn (org-end-of-subtree t t)
                 (unless (bolp) (insert "\n")))
        (goto-char (point-max))
        (unless (bolp) (insert "\n"))
        (insert "* " year "\n"))
      (insert "** " week "\n")
      (forward-line -1))
    (org-back-to-heading t)))

(defun dm-org-capture--weekly-review-location ()
  "Visit STANDUP.org with point at the end of the current ISO week's tree.
Create the week heading if needed.  Signal a `user-error' when the week
already has a Weekly review heading."
  (set-buffer (org-capture-target-buffer
               (expand-file-name "STANDUP.org" org-directory)))
  (widen)
  (let ((time (dm-org-capture--review-time)))
    (dm-org-capture--goto-week-heading time)
    (when (save-excursion
            (let ((start (point)))
              (org-end-of-subtree t t)
              (goto-char start)
              (re-search-forward "^\\*\\*\\* Weekly review$"
                                 (save-excursion (org-end-of-subtree t t)) t)))
      (user-error "Weekly review for %s already exists"
                  (dm-org-capture--iso-week time)))
    (org-end-of-subtree t t)
    (unless (bolp) (insert "\n"))
    (org-capture-put :insert-here t)))

(defun dm-org-capture--weekly-review ()
  "Return `org-capture' template string for the week's review.
The review has a weekly-review block with the week's ticket measures and a
clock table for the worklog.  Both fill in when the capture is finalized."
  (let ((week (dm-org-capture--iso-week (dm-org-capture--review-time))))
    (concat "*** Weekly review\n"
            "#+BEGIN: weekly-review :week " week "\n"
            "#+END:\n"
            "#+BEGIN: clocktable :scope (\"WORKLOG.org\") :block " week
            " :maxlevel 3 :hidefiles t\n"
            "#+END:\n"
            "- Notes: %?\n")))

(defun dm-org-capture--update-captured-dblocks ()
  "Update the dynamic blocks in the entry being captured.
Intended for use as :before-finalize in `org-capture-templates'."
  (let ((beg (org-capture-get :begin-marker 'local))
        (end (org-capture-get :end-marker 'local)))
    (when (and beg end)
      (save-excursion
        (goto-char beg)
        (while (re-search-forward org-dblock-start-re end t)
          (goto-char (match-beginning 0))
          (org-update-dblock)
          (forward-line 1))))))

;;;###autoload
(defun dm-org-capture-weekly-review (&optional previous)
  "Capture a Weekly review heading for the current ISO week.
With prefix argument PREVIOUS, capture it for the previous week."
  (interactive "P")
  (let ((org-overriding-default-time
         (and previous (time-subtract (current-time) (* 7 24 60 60)))))
    (org-capture nil "rw")))

(defvar dm-org-capture-ticket-ai-modes '("agent" "chat" "none")
  "Values offered for a ticket's AI_MODE property.  The first is the default.")

(defun dm-org-capture--ticket-key (input)
  "Return the ticket key for INPUT, such as \"API-123\" for \"123\".
Signal a `user-error' when INPUT is not a ticket key."
  (let ((key (upcase (string-trim input))))
    (cond ((string-match-p "\\`[0-9]+\\'" key) (concat "API-" key))
          ((string-match-p "\\`[A-Z][A-Z0-9]*-[0-9]+\\'" key) key)
          (t (user-error "Not a ticket key: %s" input)))))

(defun dm-org-capture--duration (input)
  "Return INPUT as an H:MM duration, or nil when INPUT is blank.
Signal a `user-error' when INPUT is not an Org duration."
  (let ((value (string-trim input)))
    (unless (string-empty-p value)
      (require 'org-duration)
      (let ((minutes (ignore-errors (org-duration-to-minutes value))))
        (unless minutes
          (user-error "Not a duration: %s" input))
        (org-duration-from-minutes minutes 'h:mm)))))

(defun dm-org-capture--read-duration (prompt)
  "Read a duration with PROMPT until it is valid or blank."
  (let (result done)
    (while (not done)
      (condition-case err
          (setq result (dm-org-capture--duration (read-string prompt))
                done t)
        (user-error (message "%s" (error-message-string err)) (sit-for 1))))
    result))

(defun dm-org-capture--ticket-exists-p (key)
  "Return non-nil when the worklog already has a heading for ticket KEY."
  (let ((file (expand-file-name "WORKLOG.org" org-directory)))
    (and (file-readable-p file)
         (with-temp-buffer
           (insert-file-contents file)
           (re-search-forward
            (concat "^\\*+ .*\\[" (regexp-quote key) "\\]\\]:") nil t)))))

(defun dm-org-capture--ticket-entry (key title properties)
  "Return a worklog ticket heading for KEY and TITLE with PROPERTIES.
PROPERTIES is an alist of (NAME . VALUE); entries with a nil VALUE are
left out."
  (concat (format "** TODO [[jira:%s][%s]]: %s\n:PROPERTIES:\n" key key
                  ;; Escape text that `org-capture-fill-template' would expand.
                  (replace-regexp-in-string
                   "%\\([][(:<^\\aAcfFikKlLntTuUx]\\)" "\\\\%\\1" title))
          (mapconcat (pcase-lambda (`(,name . ,value))
                       (if value (format ":%s: %s\n" name value) ""))
                     properties "")
          ":END:\n%?"))

(defun dm-org-capture--ticket ()
  "Return `org-capture' template string for a new worklog ticket.
Prompt for the key, title, estimates, AI mode, and the ticket it fixes."
  (let ((key (dm-org-capture--ticket-key (read-string "Ticket (API-): "))))
    (when (dm-org-capture--ticket-exists-p key)
      (user-error "Worklog already has %s" key))
    (let* ((title (read-string (format "%s title: " key)))
           (effort (dm-org-capture--read-duration "Effort (H:MM, blank to skip): "))
           (no-ai (dm-org-capture--read-duration
                   "No-AI effort (H:MM, blank to skip): "))
           (mode (completing-read
                  "AI mode: " dm-org-capture-ticket-ai-modes nil t nil nil
                  (car dm-org-capture-ticket-ai-modes)))
           (defect (string-trim (read-string "Defect of (blank if none): "))))
      (dm-org-capture--ticket-entry
       key title
       `(("CREATED" . ,(let ((system-time-locale "C"))
                         (format-time-string "%d/%b/%y"
                                             org-overriding-default-time)))
         ("EFFORT" . ,effort)
         ("NO_AI_EFFORT" . ,no-ai)
         ("AI_MODE" . ,mode)
         ("DEFECT_OF" . ,(unless (string-empty-p defect)
                           (dm-org-capture--ticket-key defect))))))))

;;;###autoload
(defun dm-org-capture-ticket ()
  "Capture a new ticket at the end of the worklog's Tickets."
  (interactive)
  (org-capture nil "t"))

(defun dm-org-capture--standup-section (text date)
  "Return the body of the day entry for DATE in TEXT, or nil.
DATE is a string like \"2026-11-13\"."
  (when (string-match
         (concat "^\\*\\*\\* " (regexp-quote date) "\\b.*\n"
                 "\\(\\(?:^[^*\n].*\n?\\|^\\*[^*\n].*\n?\\|^\n\\)*\\)")
         text)
    (match-string 1 text)))

(defun dm-org-capture--standup-previous-date (text today)
  "Return the latest \"YYYY-MM-DD\" day entry before TODAY in TEXT, or nil."
  (let ((best nil) (pos 0))
    (while (string-match "^\\*\\*\\* \\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\)\\b"
                         text pos)
      (let ((d (match-string 1 text)))
        (setq pos (match-end 0))
        (when (and (string< d today) (or (null best) (string< best d)))
          (setq best d))))
    best))

(defun dm-org-capture--standup-day-name (date)
  "Return the weekday name for DATE, a \"YYYY-MM-DD\" string."
  (pcase-let ((`(,y ,m ,d) (mapcar #'string-to-number (split-string date "-"))))
    (format-time-string "%A" (encode-time 0 0 12 d m y))))

(defun dm-org-capture--standup-previous-items (text today label)
  "Return the LABEL items from the latest day before TODAY in TEXT.
TEXT is the contents of STANDUP.org and TODAY is a \"YYYY-MM-DD\" string.
LABEL is the section name, such as \"Today\".  Return nil when no earlier
day has any items."
  (when-let* ((best (dm-org-capture--standup-previous-date text today))
              (body (dm-org-capture--standup-section text best))
              ((string-match
                (concat "^\\*" (regexp-quote label) "\\*:[ \t]*\n"
                        "\\(\\(?:\\(?:[ \t]*[-+0-9].*\\|[ \t]+.*\\)\n?\\)*\\)")
                body))
              (items (string-trim-right (match-string 1 body)))
              ((not (string-match-p "\\`[ \t]*-?[ \t]*\\'" items))))
    items))

(defun dm-org-capture--standup-previous-today (text today)
  "Return the `*Today*:' items from the latest day before TODAY in TEXT."
  (dm-org-capture--standup-previous-items text today "Today"))

(defun dm-org-capture--standup-previous-blocked (text today)
  "Return the `*Blocked / Waiting*:' items from the latest day before TODAY."
  (dm-org-capture--standup-previous-items text today "Blocked / Waiting"))

(defun dm-org-capture--standup ()
  "Return `org-capture' template string for today's standup entry.
Prefill a section named for the previous entry's weekday from the previous entry's *Today* items and carry
over its *Blocked / Waiting* items."
  (let* ((file (expand-file-name "STANDUP.org" org-directory))
         (text (if (file-readable-p file)
                   (with-temp-buffer (insert-file-contents file) (buffer-string))
                 ""))
         (today (format-time-string "%Y-%m-%d" org-overriding-default-time)))
    (when-let* ((section (dm-org-capture--standup-section text today))
                ((string-match-p "^\\*[^*\n]+\\*:" section)))
      (user-error "Standup entry for %s already exists" today))
    (concat "*"
            (if-let* ((prev (dm-org-capture--standup-previous-date text today)))
                (dm-org-capture--standup-day-name prev)
              "Yesterday")
            "*:\n"
            (or (dm-org-capture--standup-previous-today text today) "- ")
            "\n*Today*:\n- %?\n*Blocked / Waiting*:\n"
            (or (dm-org-capture--standup-previous-blocked text today) "- ")
            "\n")))

(defun dm-org-capture--next-workday (time)
  "Return TIME advanced to the next weekday, skipping Saturday and Sunday."
  (let* ((dow (string-to-number (format-time-string "%u" time)))
         (days (pcase dow (5 3) (6 2) (_ 1))))
    (time-add time (* days 24 60 60))))

;;;###autoload
(defun dm-org-capture-standup (&optional tomorrow)
  "Capture a standup entry for today, or for the next workday with prefix TOMORROW.
Friday and the weekend roll over to Monday.
Tomorrow's entry carries forward today's *Today* and *Blocked / Waiting*
items."
  (interactive "P")
  (let ((org-overriding-default-time
         (and tomorrow (dm-org-capture--next-workday (current-time)))))
    (org-capture nil "u")))

(defun dm-org-capture--hugo-commonplace ()
  "Return `org-capture' template string for new Hugo commonplace post.
    See `org-capture-templates' for more information."
  (save-match-data
    (let ((title (read-from-minibuffer "Title: "))
          (desc (read-from-minibuffer "Description: "))
          (author (read-from-minibuffer "Author: "))
          (source (read-from-minibuffer "Source Title: "))
          (cite (read-from-minibuffer "Citation Date: "))
          (url (read-from-minibuffer "Source URL: "))
          (timestamp (dm-org-capture--timestamp))
          (type (car (cdr  (read-multiple-choice
                            "Source Type: "
                            '((?b "book" "Book / Magazine / Film / Album")
                              (?a "article" "Blog post / Article / Essay")
                              (?p "poem" "Poem")
                              (?t "tweet" "Tweet")))))))
      (mapconcat #'identity
                 `(
                   ,(concat "* " title)
                   ":PROPERTIES:"
                   ,(concat ":EXPORT_FILE_NAME: " (org-hugo-slug title))
                   ,(concat ":EXPORT_AUTHOR: " author)
                   ,(concat ":EXPORT_DATE: " timestamp)
                   ,(concat ":EXPORT_HUGO_CUSTOM_FRONT_MATTER: "
                            ":source " source
                            " :cite " cite
                            " :type " type
                            " :sourceurl " url)
                   ,(concat ":EXPORT_DESCRIPTION: " desc)
                   ":END:"
                   "%?\n")
                 "\n"))))

(defun dm-org-capture--hugo-draft ()
  "Return `org-capture' template string for a Hugo blog post.
See `org-capture-templates' for more information."
  (save-match-data
    (let* ((date (format-time-string "%Y-%m-%d" (current-time)))
           (timestamp (dm-org-capture--timestamp))
           (title (read-from-minibuffer "Title: " ""))
           (slug (concat date "-" (org-hugo-slug title)))
           (summary (and with-summary (read-from-minibuffer "Summary: " ""))))
      (mapconcat #'identity
                 (delq nil
                       `(,(concat "* " title)
                         ":PROPERTIES:"
                         ,(concat ":EXPORT_DATE: " timestamp)
                         ,(concat ":EXPORT_FILE_NAME: " slug)
                         ,(concat ":EXPORT_HUGO_SLUG: " slug)
                         ,(when summary
                            (concat ":EXPORT_HUGO_CUSTOM_FRONT_MATTER: :toc true :summary "
                                    summary))
                         ":END:"
                         "%?\n"))
                 "\n"))))

(defun dm-org-capture--hugo-scratch ()
  "Return `org-capture' template string for a Hugo blog post.
See `org-capture-templates' for more information."
  (save-match-data
    (let* ((date (format-time-string "%Y-%m-%d" (current-time)))
           (timestamp (dm-org-capture--timestamp))
           (title (concat "Scratch work " (format-time-string "%m/%d" (current-time))))
           (slug (concat date "-scratch"))
           (summary (and with-summary (read-from-minibuffer "Summary: " ""))))
      (mapconcat #'identity
                 (delq nil
                       `(,(concat "* " title)
                         ":PROPERTIES:"
                         ,(concat ":EXPORT_DATE: " timestamp)
                         ,(concat ":EXPORT_FILE_NAME: " slug)
                         ,(concat ":EXPORT_HUGO_SLUG: " slug)
                         ,(when summary
                            (concat ":EXPORT_HUGO_CUSTOM_FRONT_MATTER: :toc false :summary "
                                    summary))
                         ":END:"
                         "%?\n"))
                 "\n"))))

(defun dm-org-capture--hugo-marginalia ()
  "Return `org-capture' template string for new Hugo marginalia post.
    See `org-capture-templates' for more information."
  (save-match-data
    (let ((timestamp (dm-org-capture--timestamp))
          (date (format-time-string "%Y-%m-%d" (current-time)))
          (title (read-from-minibuffer "Description: " "")))
      (mapconcat #'identity
                 `(
                   ,(concat "* " title)
                   ":PROPERTIES:"
                   ,(concat ":EXPORT_FILE_NAME: " date "-" (org-hugo-slug title))
                   ,(concat ":EXPORT_DATE: " timestamp)
                   ":END:"
                   "%?\n")
                 "\n"))))

(defun dm-org-capture--timestamp ()
  "Return a timestamp in ISO 8601 format."
  (concat
   (format-time-string "%Y-%m-%dT%T")
   ((lambda (x) (concat (substring x 0 3) ":" (substring x 3 5)))
    (format-time-string "%z"))))

(defun dm-org-capture--get-clipboard-url ()
  "Return a URL from the system clipboard if it looks like one, else prompt the user."
  (let* ((clip (string-trim (shell-command-to-string "pbpaste")))
         (url (if (string-match-p "^https?://" clip)
                  clip
                (read-string "URL: "))))
    url))

(defun dm-org-capture--make-link-entry ()
  "Return an Org capture entry string for a clipboard or prompted URL."
  (let ((url (dm-org-capture--get-clipboard-url))
        (title (read-string "Link title: ")))
    (format "** [[%s][%s]]\n%s"
            url title (format-time-string "[%Y-%m-%d %a]"))))

(defun dm-org-capture--save-target-buffer-h ()
  "Save the target buffer after an Org capture is finalized.
  Intended for use as :after-finalize in org-capture-templates, or
  as a global hook via `org-capture-after-finalize-hook'."
  (when (and (buffer-file-name)
             (derived-mode-p 'org-mode))
    (save-buffer)))

(provide 'dm-org-capture)
;;; dm-org-capture.el ends here
