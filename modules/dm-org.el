;;; dm-org.el --- Daymacs Org setup  -*- lexical-binding: t; -*-

;;; Commentary:

;; Org setup is kept together because its first-load cost is meaningful and the
;; Evil integration depends on Org's own load lifecycle.

;;; Code:

(defun dm-org-file (name)
  "Return the absolute path to the file in `org-directory' named NAME.org."
  (expand-file-name (format "%s.org" name) org-directory))

(defun dm-org-worklog-file ()
  "Return the absolute path to WORKLOG.org, which holds all clocked work."
  (dm-org-file "WORKLOG"))

(defun dm-org-clock-in-switch-state (state)
  "Return \"WIP\" when clocking in on a heading in STATE \"TODO\", else nil.
Other states, such as IN_REVIEW or APPROVED, are left alone."
  (when (equal state "TODO") "WIP"))

;; Set these paths before Org loads. ORG_HOME is exported by env/setup.sh.
(setq org-directory (or (getenv "ORG_HOME") (expand-file-name "~/Org"))
      org-agenda-files (expand-file-name ".agenda-files.el" org-directory)
      org-default-notes-file (dm-org-file "inbox"))

(use-package org
  ;; Use the ELPA version rather than the built-in one for up-to-date features.
  :straight t
  :hook ((org-mode . dm-disable-line-numbers-h))
  :custom
  ;; Skip the default `org-modules' cascade (ol-doi ol-w3m ol-bbdb ol-bibtex
  ;; ol-docview ol-gnus ol-info ol-irc ol-mhe ol-rmail ol-eww). Loading them
  ;; via `org-load-modules-maybe' on first org-mode activation accounted for
  ;; roughly half of the open cost. Add specific modules back here as needed.
  (org-modules nil)
  ;; Visual preferences.
  (org-startup-indented t)
  (org-hide-leading-stars t)
  (org-ellipsis " ▾")
  ;; Capture and logging.
  (org-log-done 'time)
  (org-log-into-drawer t)
  ;; package-specific settings
  (org-latex-packages-alist '(("" "tikz") ("" "amssymb") ("" "amssymb")))
  (ob-mermaid-cli-path "mmdc")

  (org-adapt-indentation t)
  (org-archive-location "archive/%s_archive::")
  ;; The default, `from-org', leaves the archive file unsaved when the archive
  ;; was started from the agenda -- which is where most of them start here.  An
  ;; archive file that exists only in a buffer is one Git cannot stage and a
  ;; crash can lose, and on the first archive out of a file it does not exist
  ;; on disk at all.  See `dm-org-agenda-persist-archive-a'.
  (org-archive-subtree-save-file-p t)
  (org-blank-before-new-entry '((heading . nil) (plain-list-item . nil)))
  (org-catch-invisible-edits 'show-and-error)
  (org-confirm-babel-evaluate nil)
  (org-cycle-separator-lines 2)
  (org-edit-src-content-indentation 0)
  (org-fontify-quote-and-verse-blocks t)
  (org-fontify-whole-heading-line t)
  (org-hide-emphasis-markers t)
  (org-image-actual-width 500)
  (org-list-use-circular-motion t)
  (org-log-done 'time)
  (org-log-into-drawer t)
  (org-clock-in-switch-to-state #'dm-org-clock-in-switch-state)
  (org-clock-out-when-done t)
  ;; Save the running clock and clock history on exit and restore them on the
  ;; next start, so a restart does not lose or orphan a clock.
  (org-clock-persist t)
  (org-clock-in-resume t)
  (org-clock-history-length 20)
  ;; After 15 idle minutes, ask whether to keep, subtract, or cancel the time.
  (org-clock-idle-time 15)
  (org-clock-out-remove-zero-time-clocks t)
  (org-clock-report-include-clocking-task t)
  ;; Show link descriptions, not link markup, in clock table headlines.
  (org-clock-clocktable-formatter #'dm-org-clock-clocktable-write)
  (org-outline-path-complete-in-steps nil)
  (org-pretty-entities nil)
  (org-priority-highest ?A)
  (org-priority-default ?D)
  (org-priority-lowest  ?F)
  (org-priority-start-cycle-with-default nil)
  (org-refile-allow-creating-parent-nodes 'confirm)
  (org-refile-use-outline-path 'file)
  (org-src-ask-before-returning-to-edit-buffer nil)
  (org-src-tab-acts-natively t)
  (org-src-window-setup 'current-window)
  (org-startup-folded 'overview)
  (org-startup-indented t)
  (org-startup-with-inline-images t)
  (org-tags-column 0)
  :config
  (org-clock-persistence-insinuate)
  (org-babel-do-load-languages
   'org-babel-load-languages
   '((python . t))))

(use-package evil-org
  ;; Evil keybindings for org: heading navigation, table editing, agenda.
  ;; :demand t overrides :hook-implied deferral so the with-eval-after-load
  ;; 'org-agenda callback is registered before the user first opens the agenda.
  :after (evil org)
  :demand t
  :hook (org-mode . evil-org-mode)
  :config
  (defun evil-org-org-insert-subheading-respect-content-below ()
    "Insert a subheading after the current subtree and enter Insert state."
    (interactive)
    ;; Stay on the current heading even when its subtree is folded.
    (end-of-line)
    (let ((org-insert-heading-respect-content t))
      (call-interactively #'org-insert-subheading))
    (evil-insert nil))
  (defun dm-org-insert-heading-below ()
    "Insert a same-level heading after the current subtree and enter Insert state."
    (interactive)
    ;; Evil-Org's normal-state C-RET wrapper uses `end-of-visible-line',
    ;; which moves into a folded child and picks the wrong heading level.
    (call-interactively #'org-insert-heading-respect-content)
    (evil-insert nil))
  (defun dm-org-insert-todo-heading-below ()
    "Insert a same-level TODO heading after the subtree and enter Insert state."
    (interactive)
    (call-interactively #'org-insert-todo-heading-respect-content)
    (evil-insert nil))
  (defun dm-org-empty-heading-at-title-start-p ()
    "Return non-nil when point is just after an empty heading's stars."
    (and (org-at-heading-p)
         (eolp)
         (looking-back "^\\*+ " (line-beginning-position))))
  (defun dm-org-insert-tab ()
    "Demote an empty heading at its title start, otherwise use the usual TAB."
    (interactive)
    (if (dm-org-empty-heading-at-title-start-p)
        (org-demote)
      (call-interactively #'dm-tab-dwim)))
  (defun dm-org-insert-backtab ()
    "Promote an empty heading at its title start, otherwise use Org's S-TAB."
    (interactive)
    (if (dm-org-empty-heading-at-title-start-p)
        (when (> (org-current-level) 1)
          (org-promote))
      (call-interactively #'org-shifttab)))
  (evil-define-key 'normal 'evil-org-mode
    (kbd "H") #'org-shiftleft
    (kbd "L") #'org-shiftright)
  (evil-define-key 'insert 'evil-org-mode
    (kbd "<tab>") #'dm-org-insert-tab
    (kbd "TAB") #'dm-org-insert-tab
    (kbd "<backtab>") #'dm-org-insert-backtab
    (kbd "S-TAB") #'dm-org-insert-backtab)
  (evil-define-key '(normal insert) 'evil-org-mode
    (kbd "<C-return>") #'dm-org-insert-heading-below
    (kbd "C-RET") #'dm-org-insert-heading-below
    (kbd "<C-S-return>") #'dm-org-insert-todo-heading-below
    (kbd "C-S-RET") #'dm-org-insert-todo-heading-below
    (kbd "<M-return>") #'evil-org-org-insert-subheading-respect-content-below
    (kbd "M-RET") #'evil-org-org-insert-subheading-respect-content-below)
  ;; Agenda bindings only matter once `org-agenda' loads, which happens on
  ;; first `M-x org-agenda'. Don't pull in evil-org-agenda before then.
  (with-eval-after-load 'org-agenda
    (require 'evil-org-agenda)
    (evil-org-agenda-set-keys)))

;;; ————————————————————————————
;;; Org agenda
;;; ————————————————————————————

(defun dm-org-agenda-save-all-files--h (&rest _)
  (org-save-all-org-buffers))

(defun dm-org-agenda-set-effort (effort)
  "Set EFFORT on the agenda entry at point."
  (let ((marker (or (org-get-at-bol 'org-hd-marker)
                    (org-agenda-error))))
    (org-with-point-at marker
      (org-back-to-heading t)
      (org-set-effort nil effort))))

(defun dm-org-agenda-read-effort ()
  "Read an effort value once for a bulk agenda operation."
  (let ((effort (read-string "Effort: ")))
    ;; Validate it before changing any entries.
    (org-duration-to-minutes effort)
    (list effort)))

;;;###autoload
(defun dm-org-agenda-save-all-files (&rest _)
  "Save all Org buffers.
Usable interactively or as :after advice on agenda-mutating commands."
  (interactive)
  (org-save-all-org-buffers))

(defun dm-org-column-display-value (column-title value)
  "Customize how Org column-view values are displayed.

Hide the default priority value in the \"Pri\" column.
Display only the time portion of scheduled timestamps in the
\"Sched\" column.
Append the current heading's local tags to the value shown in
the \"Task\" column.

COLUMN-TITLE is the display title of the current column, and
VALUE is the value Org would otherwise display."
  (cond
   ;; Hide the default priority.
   ((string= column-title "Pri")
    (if (string= value (char-to-string org-priority-default))
        ""
      value))
   ;; For scheduled timestamps, display only the time.
   ((and (string= column-title "Sched")
         value)
    (if (string-match "\\b\\([0-9]\\{1,2\\}:[0-9]\\{2\\}\\)\\b" value)
        (match-string 1 value)
      ""))
   ;; Append local tags to the task headline.
   ((and (string= column-title "Task")
         value)
    (let ((tags (org-get-tags nil t)))
      (if tags
          (concat value
                  " "
                  (propertize
                   (concat ":" (string-join tags ":") ":")
                   'face 'org-tag))
        value)))
   ;; Don't modify other columns.
   (t value)))

(use-package org-agenda
  ;; Part of Org (installed via the `org' form above), so don't let straight
  ;; manage it. The agenda settings below wait until Evil and Org have loaded.
  :straight nil
  :after (evil org)
  :custom
  (org-agenda-block-separator ?⎯)
  (org-agenda-entry-types '(:deadline :scheduled :timestamp :sexp))
  (org-agenda-format-date (lambda (date) (concat "\n" (org-agenda-format-date-aligned date))))
  (org-agenda-restore-windows-after-quit t)
  (org-agenda-remove-tags 'prefix)
  (org-agenda-skip-deadline-if-done t)
  (org-agenda-skip-deadline-prewarning-if-scheduled t)
  (org-agenda-skip-scheduled-if-done t)
  (org-agenda-skip-scheduled-repeats-after-deadline t)
  (org-agenda-span 9)
  (org-agenda-start-day "-1d")
  (org-agenda-start-on-weekday nil)
  (org-agenda-start-with-log-mode t)
  (org-agenda-use-time-grid t)
  (org-agenda-time-grid '((today require-timed) nil "" ""))
  (org-agenda-show-current-time-in-grid t)
  (org-agenda-current-time-string "← now ─────────────────────")
  (org-agenda-time-leading-zero t)
  (org-agenda-view-columns-initially nil)
  (org-agenda-window-setup 'only-window)
  (org-sort-agenda-notime-is-late t)
  (org-columns-default-format "%TODO(State) %3PRIORITY(Pri) %SCHEDULED(Sched) %6Effort(Effort){:} %50ITEM(Task)")
  (org-columns-modify-value-for-display-function #'dm-org-column-display-value)
  (org-deadline-warning-days 7)
  (org-agenda-tags-column 1)
  (org-agenda-prefix-format '((agenda . "[%4e] %5t ")
                              (todo   . "  %-12:c")
                              (tags   . "  %-12:c")
                              (search . "  %-12:c")))
  :config
  (set-face-attribute 'org-agenda-current-time nil :inherit 'shadow)

  ;; add bulk effort commands to org-agenda-bulk functions
  (add-to-list 'org-agenda-bulk-custom-functions
               '(?e dm-org-agenda-set-effort dm-org-agenda-read-effort))

  ;; Custom command: completed tasks in the past week.
  (add-to-list
   'org-agenda-custom-commands
   '("W" "Completed tasks in past week"
     ((agenda ""
              ((org-agenda-span 7)
               (org-agenda-start-day "-7d")
               (org-agenda-log-mode-items '(closed clock state))
               (org-agenda-skip-function
                '(org-agenda-skip-entry-if 'notregexp "CLOSED:")))))))

  ;; Persist edits made from the agenda by saving after any mutating command.
  (dolist (cmd '(org-agenda-clock-in
                 org-agenda-clock-out
                 org-agenda-deadline
                 org-agenda-do-date-earlier
                 org-agenda-do-date-later
                 org-agenda-priority
                 org-agenda-schedule
                 org-agenda-set-effort
                 org-agenda-set-property
                 org-agenda-set-tags
                 org-agenda-todo))
    (advice-add cmd :after #'dm-org-agenda-save-all-files--h)))

;;; ————————————————————————————
;;; Org agenda cycling
;;; ————————————————————————————

(defvar dm-org-agenda-cycle--current-file nil
  "Truename of the last agenda file visited by `dm-org-agenda-cycle-files'.")

(defun dm-org-agenda-cycle--file-truenames ()
  "Return a cons of (ORIGINALS . TRUENAMES) for `org-agenda-files' (existing only)."
  (require 'org)
  (let* ((orig (or (org-agenda-files t)
                   (user-error "No agenda files")))
         (tns  (mapcar #'file-truename orig)))
    (cons orig tns)))

;;;###autoload
(defun dm-org-agenda-cycle-files (&optional arg)
  "Cycle through `org-agenda-files'. Positive ARG moves forward, negative moves backward.

If called from outside an agenda file, jump to `org-default-notes-file' if
present in the list (case-insensitive basename match), otherwise the first
agenda file. Do not advance past that file on this initial jump. From within an
agenda file, cycle as usual by one step in the chosen direction."
  (interactive "p")
  (pcase-let* ((`(,orig . ,tns) (dm-org-agenda-cycle--file-truenames))
               (len (length tns))
               (step (if (and arg (< arg 0)) -1 1))
               (cur  (and buffer-file-name (file-truename buffer-file-name)))
               (in-agenda? (and cur (member cur tns)))
               ;; Find index of a basename exactly equal to that of
               ;; `org-default-notes-file' or "inbox.org" (case-insensitive)
               (todo-file (file-name-nondirectory (or org-default-notes-file "inbox.org")))
               (todo-idx (cl-position todo-file orig :test
                                      (lambda (needle f)
                                        (string= needle (downcase (file-name-nondirectory f))))))
               (start-idx
                (cond
                 (in-agenda?
                  (cl-position cur tns :test #'string=))
                 ((integerp todo-idx)
                  todo-idx)
                 (t 0)))  ;; first file
               ;; If we're outside an agenda file, don't offset; otherwise do the ±1 step
               (next-idx (if in-agenda?
                             (mod (+ start-idx step) len)
                           start-idx))
               (target    (nth next-idx orig))
               (target-tn (nth next-idx tns)))
    (find-file target)
    (setq dm-org-agenda-cycle--current-file target-tn)
    (when (buffer-base-buffer)
      (pop-to-buffer-same-window (buffer-base-buffer)))))

;;;###autoload
(defun dm-org-agenda-cycle-next ()
  "Cycle forward through `org-agenda-files'."
  (interactive)
  (dm-org-agenda-cycle-files +1))

;;;###autoload
(defun dm-org-agenda-cycle-prev ()
  "Cycle backward through `org-agenda-files'."
  (interactive)
  (dm-org-agenda-cycle-files -1))

;;;###autoload
(defun dm-org-schedule-subtree-items-on-successive-days (start-date target-level)
  "Set scheduled dates for all headings of the TARGET-LEVEL in subtree, starting from START-DATE."
  (interactive
   (list
    (read-string "Start date (YYYY-MM-DD): " (format-time-string "%Y-%m-%d"))
    (read-string "Target heading level (1-?): " "4")))
  (let ((current-date start-date))
    (org-map-entries
     (lambda ()
       (message (format "target-level %s" target-level))
       (when (= (org-current-level) (string-to-number target-level))
         (org-schedule nil current-date)
         (setq current-date
               (format-time-string "%Y-%m-%d"
                 (time-add (date-to-time current-date)
                           (days-to-time 1))))))
     nil 'tree)))

;;;###autoload
(defun dm-org-set-effort-in-bulk (effort)
  "Set EFFORT on every Org heading in the active region."
  (interactive (list (read-string "Effort: ")))
  (org-duration-to-minutes effort) ; validate
  (unless (use-region-p)
    (user-error "Select a region containing the headings first"))
  (org-map-entries
   (lambda ()
     (org-set-property "EFFORT" effort))
   nil
   'region))

;;;###autoload
(defun dm-org-set-effort-on-subtree (effort)
  "Bulk set EFFORT property on all subheadings of the current tree."
  (interactive "sEffort: ")
  (org-map-entries
   (lambda () (org-set-property "EFFORT" effort))
   nil
   'tree))

;;;###autoload
(defun dm-org-sum-effort-from-subtree ()
  "Sum the Effort estimates of all child headings one level below the current heading,
and store the total Effort in the current heading's property drawer.

Effort values are assumed to be in standard Org time format, e.g., \"0:30\" or \"2:15\"."
  (interactive)
  (require 'org-duration)
  (save-excursion
    (org-back-to-heading t)
    (let* ((current-level (org-current-level))
           (sum 0))
      ;; Iterate through all subheadings of current heading
      (org-map-entries
       (lambda ()
         (when (= (org-current-level) (1+ current-level))
           (let ((effort (org-entry-get (point) "Effort")))
             (when effort
               (setq sum (+ sum (org-duration-to-minutes effort)))))))
       nil 'tree)
      ;; Write summed effort back to current heading as Org time string
      (org-entry-put (point) "Effort" (org-duration-from-minutes sum))
      (message "Set Effort to %s" (org-duration-from-minutes sum)))))

(defun dm-org--planning-value-without-time (value)
  "Return planning VALUE (SCHEDULED/DEADLINE's raw text) with any HH:MM stripped.
Keeps the date, weekday, and any repeater/warning cookie unchanged."
  (replace-regexp-in-string
   "\\([0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\} [A-Za-z]+\\) [0-9]\\{1,2\\}:[0-9]\\{2\\}\\(-[0-9]\\{1,2\\}:[0-9]\\{2\\}\\)?"
   "\\1"
   value))

;;;###autoload
(defun dm-org-clear-planning-on-subtree (scope precision)
  "Clear planning timestamps on every heading in the current tree.

SCOPE is `both', `scheduled', or `deadline': which planning keyword(s)
to touch.  PRECISION is `entire', removing the timestamp outright, or
`time', stripping only its time-of-day and leaving the date in place."
  (interactive
   (list (intern (completing-read "Clear: "
                                   '("both" "scheduled" "deadline")
                                   nil t nil nil "both"))
         (if (string= (completing-read "Remove: "
                                        '("entire timestamp" "time-of-day only")
                                        nil t nil nil "entire timestamp")
                      "time-of-day only")
             'time
           'entire)))
  (let ((keywords (cond ((eq scope 'both) '("SCHEDULED" "DEADLINE"))
                         ((eq scope 'scheduled) '("SCHEDULED"))
                         (t '("DEADLINE")))))
    (org-map-entries
     (lambda ()
       (dolist (keyword keywords)
         (let ((value (org-entry-get (point) keyword)))
           (when value
             (if (eq precision 'entire)
                 (if (string= keyword "SCHEDULED")
                     (org-schedule '(4))
                   (org-deadline '(4)))
               (let ((stripped (dm-org--planning-value-without-time value)))
                 (unless (string= stripped value)
                   (if (string= keyword "SCHEDULED")
                       (org-schedule nil stripped)
                     (org-deadline nil stripped)))))))))
     nil 'tree)))

(provide 'dm-org)
;;; dm-org.el ends here
