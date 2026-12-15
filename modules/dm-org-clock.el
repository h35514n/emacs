;;; dm-org-clock.el --- Clock commands for the worklog  -*- lexical-binding: t; -*-

;;; Commentary:

;; Clock in on worklog items from any buffer, and keep clock edits saved.
;;
;; `dm-org-clock-in-select' offers two kinds of heading from WORKLOG.org (see
;; `dm-org-worklog-file'):
;;
;;   - Open tickets: level-2 headings under `* Tickets' that are not done.
;;   - Ticket work items: headings below an open ticket that have a TODO
;;     state that is not done, labelled by the ticket key and path, for
;;     example `API-1 / Write-up'.  Ticket body headings such as
;;     `*** Purpose' have no TODO state, so they are not offered.
;;   - Activities: every heading under `* Activities', labelled by its path,
;;     for example `Meetings / Standup'.
;;
;; Input that matches no candidate becomes a new heading under the Activities
;; category you choose, and the clock starts there.
;;
;; When the chosen heading has a `:CLOCK_SUBHEADING: t' property (not
;; inherited), `dm-org-clock-in-select' prompts with completion for a
;; subheading beneath it: choosing an existing direct child clocks into that
;; child, typing a new title adds it as the last child and clocks in there, and
;; empty input clocks into the parent directly.  New subheadings beneath
;; `* Tickets' get a TODO keyword so they stay selectable and switch to WIP on
;; clock-in.
;;
;; When the target heading has (or inherits) a `:CLOCK_NOTE: t' property,
;; `dm-org-clock-in-select' prompts in the minibuffer for an optional one-line
;; note and inserts it beneath the new `CLOCK:' line inside `:LOGBOOK:'.  Set
;; `:CLOCK_NOTE: nil' on a child heading to opt out.
;;
;; The commands here save the clocked file after they change it, as the
;; advised agenda clock commands in `dm-org' do, so a clock line does not sit
;; unsaved in a buffer.

;;; Code:

(require 'org)
(require 'org-clock)
(require 'seq)
(require 'subr-x)

(declare-function dm-org-worklog-file "dm-org")
(declare-function org-agenda-clock-in "org-agenda")

(defvar dm-org-clock-tickets-heading "Tickets"
  "Title of the top-level worklog heading that holds tickets.")

(defvar dm-org-clock-activities-heading "Activities"
  "Title of the top-level worklog heading that holds non-ticket work.")

(defvar dm-org-clock-in-history nil
  "Minibuffer history for `dm-org-clock-in-select'.")

(defvar dm-org-clock-note-property "CLOCK_NOTE"
  "Org property name that enables a clock-in note prompt when set to \"t\".
Checked with property inheritance enabled; set to \"nil\" on a child to opt out.")

(defvar dm-org-clock-subheading-property "CLOCK_SUBHEADING"
  "Org property name that prompts for a subheading when set to \"t\".
Checked without inheritance so child headings clock in directly.")

(defvar dm-org-clock-note-history nil
  "Minibuffer history for clock-in notes.")

(defun dm-org-clock--top-heading (title)
  "Return the position of the top-level heading TITLE, or nil."
  (org-with-wide-buffer
   (goto-char (point-min))
   (let ((case-fold-search nil)
         found)
     (while (and (not found)
                 (re-search-forward "^\\* " nil t))
       (when (equal (org-get-heading t t t t) title)
         (setq found (line-beginning-position))))
     found)))

(defun dm-org-clock--map-subtree (title fn)
  "Call FN at each heading below the top-level heading TITLE.
Return the non-nil results in buffer order."
  (when-let* ((start (dm-org-clock--top-heading title)))
    (org-with-wide-buffer
     (goto-char start)
     (let ((end (save-excursion (org-end-of-subtree t t)))
           results)
       (while (and (outline-next-heading) (< (point) end))
         (when-let* ((result (funcall fn)))
           (push result results)))
       (nreverse results)))))

(defun dm-org-clock--heading-text ()
  "Return the heading at point as displayed, without links or keywords."
  (org-link-display-format (org-get-heading t t t t)))

(defun dm-org-clock--ticket-key (label)
  "Return the ticket key that starts LABEL, or LABEL if it has none."
  (if (string-match "\\`[A-Z][A-Z0-9]*-[0-9]+" label)
      (match-string 0 label)
    label))

(defun dm-org-clock--ticket-candidates ()
  "Return open tickets and their open TODO headings as (LABEL . POS)."
  (let (ticket)
    (dm-org-clock--map-subtree
     dm-org-clock-tickets-heading
     (lambda ()
       (cond
        ((= (org-current-level) 2)
         (setq ticket (unless (org-entry-is-done-p)
                        (dm-org-clock--heading-text)))
         (when ticket (cons ticket (point))))
        ((and ticket (org-get-todo-state) (not (org-entry-is-done-p)))
         (cons (string-join (cons (dm-org-clock--ticket-key ticket)
                                  (nthcdr 2 (org-get-outline-path t)))
                            " / ")
               (point))))))))

(defun dm-org-clock--candidates ()
  "Return the clock-in candidates of the current buffer as (LABEL . POS).
Open tickets and their open TODO headings come first, then activities."
  (append
   (dm-org-clock--ticket-candidates)
   (dm-org-clock--map-subtree
    dm-org-clock-activities-heading
    (lambda ()
      (unless (org-entry-is-done-p)
        (cons (string-join (cdr (org-get-outline-path t)) " / ")
              (point)))))))

(defun dm-org-clock--categories ()
  "Return the Activities categories of the current buffer as (TITLE . POS)."
  (dm-org-clock--map-subtree
   dm-org-clock-activities-heading
   (lambda ()
     (when (= (org-current-level) 2)
       (cons (dm-org-clock--heading-text) (point))))))

(defun dm-org-clock--under-tickets-p ()
  "Return non-nil when the heading at point is inside `* Tickets'."
  (equal (car (org-get-outline-path t)) dm-org-clock-tickets-heading))

(defun dm-org-clock--note-p ()
  "Return non-nil when the heading at point requests a clock-in note.
Checks `dm-org-clock-note-property' with property inheritance enabled."
  (equal (org-entry-get nil dm-org-clock-note-property t) "t"))

(defun dm-org-clock--subheading-p ()
  "Return non-nil when the heading at point requests a subheading prompt.
Checks `dm-org-clock-subheading-property' without inheritance."
  (equal (org-entry-get nil dm-org-clock-subheading-property) "t"))

(defun dm-org-clock--direct-children ()
  "Return non-DONE direct children of the heading at point as (TITLE . POS).
Under `* Tickets', only children with a TODO keyword are included."
  (save-excursion
    (let ((child-level (1+ (org-current-level)))
          (in-tickets (dm-org-clock--under-tickets-p))
          (end (save-excursion (org-end-of-subtree t t)))
          results)
      (while (and (outline-next-heading) (< (point) end))
        (when (and (= (org-current-level) child-level)
                   (not (org-entry-is-done-p))
                   (or (not in-tickets) (org-get-todo-state)))
          (push (cons (dm-org-clock--heading-text) (point)) results)))
      (nreverse results))))

(defun dm-org-clock--insert-note (note)
  "Insert NOTE as a list item beneath the running `CLOCK:' line."
  (when (and (org-clocking-p)
             (not (string-empty-p note)))
    (with-current-buffer (marker-buffer org-clock-marker)
      (org-with-wide-buffer
       (goto-char org-clock-marker)
       (let ((indent (buffer-substring-no-properties
                      (line-beginning-position)
                      (save-excursion (back-to-indentation) (point)))))
         (end-of-line)
         (insert "\n" indent "- " note))))))

(defun dm-org-clock--create-subheading (parent-pos title &optional todo-keyword)
  "Add TITLE as the last child of the heading at PARENT-POS.
When TODO-KEYWORD is non-nil and TITLE does not already start with a
TODO keyword from `org-todo-keywords-1', prepend TODO-KEYWORD to TITLE.
Return the position of the new heading."
  (goto-char parent-pos)
  (let* ((stars (make-string (1+ (org-current-level)) ?*))
         (first-word (car (split-string title)))
         (prefix (if (and todo-keyword
                          (not (member first-word org-todo-keywords-1)))
                     (concat todo-keyword " ")
                   "")))
    (org-end-of-subtree t t)
    (unless (bolp) (insert "\n"))
    (insert stars " " prefix title "\n")
    (forward-line -1)
    (point)))

(defun dm-org-clock--create-activity (title category)
  "Add TITLE as the last child of the Activities heading CATEGORY.
Return the position of the new heading."
  (let ((pos (cdr (assoc category (dm-org-clock--categories)))))
    (unless pos
      (user-error "No Activities category named %s" category))
    (dm-org-clock--create-subheading pos title)))

(defun dm-org-clock--completion-table (candidates)
  "Return a completion table for CANDIDATES that keeps their order."
  (lambda (string predicate action)
    (if (eq action 'metadata)
        '(metadata (display-sort-function . identity)
                   (cycle-sort-function . identity))
      (complete-with-action action candidates string predicate))))

(defun dm-org-clock--save (buffer)
  "Save BUFFER if it is live and modified."
  (when (and (buffer-live-p buffer) (buffer-modified-p buffer))
    (with-current-buffer buffer
      (save-buffer))))

;;;###autoload
(defun dm-org-clock-in-select ()
  "Clock in on a worklog ticket or activity chosen by completion.
Input that matches no candidate becomes a new heading under an
Activities category, chosen next, and the clock starts there.

When the chosen heading has a `:CLOCK_SUBHEADING: t' property (not
inherited), prompt with completion for a subheading beneath it:
choosing an existing direct child clocks into that child, entering
a new title creates it as the last child and clocks in there, and
empty input clocks into the parent directly.  New subheadings
created beneath `* Tickets' get a TODO keyword so they remain
selectable and transition to WIP on clock-in.

When the target heading has (or inherits) a `:CLOCK_NOTE: t'
property, prompt in the minibuffer for an optional one-line note
and insert it beneath the new `CLOCK:' line."
  (interactive)
  (let* ((buffer (find-file-noselect (dm-org-worklog-file)))
         (candidates (with-current-buffer buffer (dm-org-clock--candidates)))
         (choice (string-trim
                  (completing-read "Clock in: "
                                   (dm-org-clock--completion-table candidates)
                                   nil nil nil 'dm-org-clock-in-history)))
         (pos (cdr (assoc choice candidates)))
         subheading-title
         category
         note-check-pos)
    (when (string-empty-p choice)
      (user-error "No heading chosen"))
    (cond
     (pos
      (when (with-current-buffer buffer
              (org-with-wide-buffer
               (goto-char pos)
               (dm-org-clock--subheading-p)))
        (let* ((children (with-current-buffer buffer
                           (org-with-wide-buffer
                            (goto-char pos)
                            (dm-org-clock--direct-children))))
               (subchoice
                (string-trim
                 (completing-read
                  (format "Subheading under \"%s\" (RET for parent): " choice)
                  (dm-org-clock--completion-table children)
                  nil nil)))
               (child-pos (cdr (assoc subchoice children))))
          (cond
           ((string-empty-p subchoice) nil)
           (child-pos (setq pos child-pos))
           (t (setq subheading-title subchoice)))))
      (setq note-check-pos pos))
     (t
      (let ((categories (with-current-buffer buffer (dm-org-clock--categories))))
        (unless categories
          (user-error "No categories under * %s in %s"
                      dm-org-clock-activities-heading (buffer-name buffer)))
        (setq category
              (completing-read (format "New activity \"%s\" under: " choice)
                               (dm-org-clock--completion-table categories)
                               nil t))
        (setq note-check-pos (cdr (assoc category categories))))))
    (let* ((need-note (and note-check-pos
                           (with-current-buffer buffer
                             (org-with-wide-buffer
                              (goto-char note-check-pos)
                              (dm-org-clock--note-p)))))
           (note (when need-note
                   (string-trim
                    (read-string "Note (RET to skip): "
                                 nil 'dm-org-clock-note-history)))))
      (with-current-buffer buffer
        (org-with-wide-buffer
         (cond
          (subheading-title
           (goto-char pos)
           (let ((todo (when (dm-org-clock--under-tickets-p) "TODO")))
             (setq pos (dm-org-clock--create-subheading pos subheading-title todo))))
          ((not pos)
           (setq pos (dm-org-clock--create-activity choice category))))
         (goto-char pos)
         (org-clock-in)
         (when (and note (not (string-empty-p note)))
           (dm-org-clock--insert-note note))))
      (dm-org-clock--save buffer))))

;;;###autoload
(defun dm-org-clock-in-here ()
  "Clock in on the agenda item or Org heading at point."
  (interactive)
  (cond
   ((derived-mode-p 'org-agenda-mode)
    (call-interactively #'org-agenda-clock-in))
   ((derived-mode-p 'org-mode)
    (call-interactively #'org-clock-in)
    (dm-org-clock--save (current-buffer)))
   (t (user-error "Not in an Org buffer or the agenda"))))

;;;###autoload
(defun dm-org-clock-out ()
  "Clock out of the running clock and save its file."
  (interactive)
  (unless (org-clocking-p)
    (user-error "No running clock"))
  (let ((buffer (marker-buffer org-clock-marker)))
    (org-clock-out)
    (dm-org-clock--save buffer)))

;;;###autoload
(defun dm-org-clock-toggle ()
  "Clock out if a clock is running, else resume the last clocked task.
With no live clock history, choose a task with `dm-org-clock-in-select'."
  (interactive)
  (cond
   ((org-clocking-p) (dm-org-clock-out))
   ((and org-clock-history (marker-buffer (car org-clock-history)))
    (org-clock-in-last)
    (dm-org-clock--save (marker-buffer org-clock-marker)))
   (t (dm-org-clock-in-select))))

;;;###autoload
(defun dm-org-clock-clocktable-write (ipos tables params)
  "Write a clock table as `org-clocktable-write-default' does, without link markup.
Unless PARAMS sets :link, replace each link in a headline with its
description.  Org then clips the text that you see, not the link target.
IPOS and TABLES are as for `org-clocktable-write-default'."
  (org-clocktable-write-default
   ipos
   (if (plist-get params :link)
       tables
     (mapcar (pcase-lambda (`(,file ,time ,entries))
               (list file time
                     (mapcar (pcase-lambda (`(,level ,headline . ,rest))
                               `(,level ,(org-link-display-format headline)
                                        ,@rest))
                             entries)))
             tables))
   params))

(provide 'dm-org-clock)
;;; dm-org-clock.el ends here
