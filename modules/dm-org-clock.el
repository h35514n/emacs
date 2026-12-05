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

(defun dm-org-clock--create-activity (title category)
  "Add TITLE as the last child of the Activities heading CATEGORY.
Return the position of the new heading."
  (let ((pos (cdr (assoc category (dm-org-clock--categories)))))
    (unless pos
      (user-error "No Activities category named %s" category))
    (goto-char pos)
    (let ((stars (make-string (1+ (org-current-level)) ?*)))
      (org-end-of-subtree t t)
      (unless (bolp) (insert "\n"))
      (insert stars " " title "\n")
      (forward-line -1)
      (point))))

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
Activities category, chosen next, and the clock starts there."
  (interactive)
  (let* ((buffer (find-file-noselect (dm-org-worklog-file)))
         (candidates (with-current-buffer buffer (dm-org-clock--candidates)))
         (choice (string-trim
                  (completing-read "Clock in: "
                                   (dm-org-clock--completion-table candidates)
                                   nil nil nil 'dm-org-clock-in-history)))
         (pos (cdr (assoc choice candidates))))
    (when (string-empty-p choice)
      (user-error "No heading chosen"))
    (with-current-buffer buffer
      (org-with-wide-buffer
       (unless pos
         (let ((categories (dm-org-clock--categories)))
           (unless categories
             (user-error "No categories under * %s in %s"
                         dm-org-clock-activities-heading (buffer-name)))
           (setq pos (dm-org-clock--create-activity
                      choice
                      (completing-read (format "New activity \"%s\" under: " choice)
                                       (dm-org-clock--completion-table categories)
                                       nil t)))))
       (goto-char pos)
       (org-clock-in)))
    (dm-org-clock--save buffer)))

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
