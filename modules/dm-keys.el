;;; dm-keys.el --- Daymacs global keymaps  -*- lexical-binding: t; -*-

;;; Commentary:

;; Global and leader keybindings. This module intentionally stays declarative:
;; command implementations live in their domain modules, while this file owns
;; discoverability and the top-level command vocabulary.

;;; Code:

(use-package general
  :config
  ;; Define a SPC leader available in normal, visual, and motion states.
  (general-create-definer leader!
    :states '(normal visual motion)
    :keymaps 'override
    :prefix "SPC")

  (leader!
    ;; Top-level
    "SPC" '(consult-buffer          :which-key "consult")
    "RET" '(project-compile         :which-key "compile")
    "*"   '(dm-search-for-this-dwim :which-key "search this")

    ;; Agent (claude-code-ide / codex-ide, toggled at runtime via SPC a A)
    "a"   '(:ignore t                       :which-key "agent")
    "a a" '(dm-agent-open                   :which-key "show or dismiss")
    "a A" '(dm-toggle-agent                 :which-key "switch agent")
    "a t" '(dm-agent-toggle                 :which-key "toggle window")
    "a c" '(claude-code-ide-continue        :which-key "continue")
    "a r" '(claude-code-ide-resume          :which-key "resume")
    "a l" '(claude-code-ide-list-sessions   :which-key "list sessions")
    "a m" '(claude-code-ide-menu            :which-key "menu")

    ;; Buffers
    "b"   '(:ignore t                   :which-key "buffer")
    "b b" '(consult-buffer              :which-key "select")
    "b d" '(bury-buffer                 :which-key "bury")
    "b D" '(kill-current-buffer         :which-key "kill")
    "b f" '(apheleia-format-buffer      :which-key "format")
    "b i" '(ibuffer                     :which-key "ibuffer")
    "b n" '(evil-buffer-new             :which-key "new")

    ;; Directory
    "d"   '(:ignore t                  :which-key "directory")
    "d o" '(dm-directory-open          :which-key "open here")
    "d p" '(dm-directory-open-project  :which-key "open at project root")

    ;; Files
    "f"       '(:ignore t                           :which-key "file")
    "f d"     '(dm-delete-this-file                 :which-key "delete")
    "f f"     '(consult-fd                          :which-key "find file")
    "f h"     '(dm-find-in-home                     :which-key "find in ~")
    "f r"     '(consult-recent-file                 :which-key "recent files")
    "f o"     '(dm-file-open                        :which-key "open")
    "f p"     '(dm-open-config-new-tab              :which-key "emacs init")
    "f y"     '(:ignore t                           :which-key "yank")
    "f y RET" '(dm-copy-file-path-dwim              :which-key "dwim")
    "f y p"   '(dm-copy-file-project-path           :which-key "proj-root-relative")
    "f y y"   '(dm-copy-file-project-path-with-line :which-key "proj-relative+line")
    "f y a"   '(dm-copy-file-abspath                :which-key "absolute")
    "f y h"   '(dm-copy-file-path                   :which-key "abbreviated")

    ;; Search
    "s"   '(:ignore t                   :which-key "search")
    "s e" '(evil-iedit-state/iedit-mode :which-key "iedit")
    "s i" '(consult-imenu-multi         :which-key "imenu")
    "s p" '(consult-ripgrep             :which-key "ripgrep")
    "s s" '(consult-line                :which-key "line in buffer")

    ;; Jump (avy)
    "j"   '(:ignore t           :which-key "jump")
    "j j" '(avy-goto-char-2     :which-key "2-char")

    ;; Git
    "g"   '(:ignore t                   :which-key "git")
    "g g" '(magit-status                :which-key "magit status")
    "g b" '(magit-blame                 :which-key "magit blame")
    "g t" '(git-timemachine             :which-key "time machine")
    "g n" '(diff-hl-show-hunk-next      :which-key "next hunk")
    "g p" '(diff-hl-show-hunk-previous  :which-key "prev hunk")

    ;; Bookmarks
    "m"     '(:ignore t       :which-key "bookmarks")
    "m m"   '(bookmark-jump   :which-key "find")
    "m d"   '(bookmark-delete :which-key "delete")
    "m RET" '(bookmark-set    :which-key "set")

    ;; Clock
    "c"   '(:ignore t              :which-key "clock")
    "c c" '(dm-org-clock-toggle    :which-key "out, or resume last")
    "c i" '(dm-org-clock-in-select :which-key "in (choose)")
    "c I" '(dm-org-clock-in-here   :which-key "in here")
    "c o" '(dm-org-clock-out       :which-key "out")
    "c l" '(org-clock-in-last      :which-key "resume last")
    "c g" '(org-clock-goto         :which-key "go to clock")
    "c x" '(org-clock-cancel       :which-key "cancel")
    "c r" '(org-resolve-clocks     :which-key "resolve")
    "c d" '(org-clock-display      :which-key "display times")

    ;; Org
    "o"   '(:ignore t                        :which-key "org")
    "o a" '(org-agenda                       :which-key "agenda")
    "o c" '(org-capture                      :which-key "capture")
    "o u" '(dm-org-capture-standup           :which-key "standup (C-u: tomorrow)")
    "o t" '(dm-org-capture-ticket            :which-key "new ticket")
    "o w" '(dm-org-capture-weekly-review     :which-key "weekly review (C-u: last week)")
    "o f" '(consult-org-agenda               :which-key "find")
    "o p" '(dm-org-persist-pull              :which-key "pull")
    "o A" '(org-cycle-agenda-files           :which-key "cycle agenda files")
    "o d" '(dm-org-clear-planning-on-subtree :which-key "clear dates")
    "o m" '(dm-org-region-to-markdown        :which-key "region to markdown")

    ;; Toggle / Test
    "t"   '(:ignore t              :which-key "toggle/test")
    "t c" '(copilot-mode           :which-key "toggle copilot")
    "t m" '(dm-latex-auto-compile-mode :which-key "toggle make-on-save")
    "t w" '(dm-wrapping-toggle     :which-key "toggle wrapping")
    "t t" '(dm-repl-test-dwim      :which-key "test dwim")
    "t b" '(dm-repl-test-buffer    :which-key "test buffer")
    "t a" '(dm-repl-test-all       :which-key "test all")

    ;; Tabs
    "T"     '(:ignore t                  :which-key "tab")
    "T RET" '(tab-new                    :which-key "new")
    "T W"   '(tab-close                  :which-key "close")
    "T n"   '(tab-bar-switch-to-next-tab :which-key "next")
    "T p"   '(tab-bar-switch-to-prev-tab :which-key "prev")

    ;; Workspaces (tabspaces)
    "TAB"     '(:ignore t                                      :which-key "workspace")
    "TAB TAB" '(tabspaces-switch-or-create-workspace           :which-key "switch/create")
    "TAB n"   '(tabspaces-open-or-create-project-and-workspace :which-key "new project")
    "TAB d"   '(tabspaces-close-workspace                      :which-key "close")
    "TAB r"   '(tabspaces-rename-workspace                     :which-key "rename")
    "TAB b"   '(tabspaces-switch-to-buffer                     :which-key "workspace buffer")
    "TAB B"   '(tabspaces-move-buffer-to-tab                   :which-key "move buffer here")

    ;; Project (project.el, built-in)
    "p"   '(:ignore t                  :which-key "project")
    "p d" '(project-dired              :which-key "dired")
    "p p" '(project-switch-project     :which-key "switch project")
    "p f" '(project-find-file          :which-key "find file")
    "p b" '(project-switch-to-buffer   :which-key "project buffer")
    "p k" '(project-kill-buffers       :which-key "kill buffers")
    "p s" '(consult-ripgrep            :which-key "search")

    ;; Language / LSP (eglot, flymake)
    "l"   '(:ignore t                        :which-key "lsp / flymake")
    "l r" '(eglot-rename                     :which-key "eglot rename")
    "l a" '(eglot-code-actions               :which-key "eglot actions")
    "l k" '(dm-repl-check-dwim               :which-key "syntax check")
    "l e" '(consult-flymake                  :which-key "errors")
    "l d" '(flymake-show-project-diagnostics :which-key "project diagnostics")
    "l b" '(flymake-show-buffer-diagnostics  :which-key "buffer diagnostics")
    "l n" '(flymake-goto-next-error          :which-key "next error")
    "l p" '(flymake-goto-prev-error          :which-key "prev error")

    ;; REPL / tight loop
    "r"   '(:ignore t                  :which-key "repl")
    "r r" '(dm-repl-start-or-pop       :which-key "start/pop")
    "r e" '(dm-repl-eval-dwim          :which-key "eval dwim")
    "r l" '(dm-repl-eval-line          :which-key "eval line")
    "r b" '(dm-repl-eval-buffer        :which-key "eval buffer")
    "r c" '(dm-repl-eval-cell          :which-key "eval cell")
    "r n" '(dm-repl-next-cell          :which-key "next cell")
    "r p" '(dm-repl-previous-cell      :which-key "prev cell")

    ;; Windows
    "w"   '(:ignore t                   :which-key "window")
    "w v" '(evil-window-vsplit          :which-key "vertical split")
    "w s" '(evil-window-split           :which-key "horizontal split")
    "w d" '(dm-delete-window-dwim       :which-key "close")
    "w m" '(delete-other-windows        :which-key "maximize")
    "w r" '(dm-window-resize-hydra/body :which-key "resize hydra")
    "w h" '(windmove-left               :which-key "go left")
    "w l" '(windmove-right              :which-key "go right")
    "w j" '(windmove-down               :which-key "go down")
    "w k" '(windmove-up                 :which-key "go up")

    ;; quit
    "q"   '(:ignore t                    :which-key "quit")
    "q q" '(save-buffers-kill-terminal   :which-key "save and kill client")
    "q Q" '(save-buffers-kill-emacs      :which-key "save and kill Emacs")
    "q r" '(restart-emacs                :which-key "restart (with restore)"))

  (general-define-key
   ;; Global keybindings not under SPC. These are mostly for window and buffer
   ;; management, since those are the most common commands and benefit most from
   ;; being available everywhere without a prefix.
     "C-," #'embark-dwim
     "C-g" #'dm-quit-or-close-popup
     "C-h f" #'helpful-callable
     "C-h k" #'helpful-key
     "C-h v" #'helpful-variable
     "C-h x" #'helpful-command
     "M-h" #'windmove-left
     "M-k" #'windmove-up
     "M-j" #'windmove-down
     "M-l" #'windmove-right)

  (defun dm-bind-gui-keys (&optional frame)
    "Set up keybindings specific to GUI Emacs.
    Set up in frame hooks to correctly distinguish between non/daemonized and
    GUI Emacs. Should be kept minimal to militate against drift."
    (with-selected-frame (or frame (selected-frame))
      (when (display-graphic-p)
          (progn ; GUI-only config
            (general-define-key
             "s-<backspace>" #'dm-text-kill-line-bti
             "s-["   #'previous-buffer
             "s-]"   #'next-buffer
             "s-{"   #'tab-bar-switch-to-prev-tab
             "s-}"   #'tab-bar-switch-to-next-tab
             "s-p"   #'dm-find-in-home
             "s-P"   #'execute-extended-command
             "s-C-p" #'execute-extended-command-for-buffer
             "s-C-[" #'dm-org-agenda-cycle-prev
             "s-C-]" #'dm-org-agenda-cycle-next
             "s-f"   #'avy-goto-char-2
             "s-g"   #'magit-status
             "s-k"   #'bury-buffer
             "s-K"   #'kill-current-buffer
             "s-n"   #'evil-buffer-new
             "s-N"   #'make-frame
             "s-t"   #'tab-new
             "s-W"   #'tab-close
             "s-w"   #'dm-delete-window-dwim
             "s-'"   #'eat
             "s-\""  #'eat-project)))))
  ;; Run on new frames, and for the initial frame in non-daemonized Emacs
  (add-hook 'after-make-frame-functions #'dm-bind-gui-keys)
  (add-hook 'window-setup-hook #'dm-bind-gui-keys))

(use-package which-key
  ;; Displays available key completions after a short delay. Deferred because
  ;; nothing needs it before the first partial key sequence.
  :defer 0.5
  :config
  (which-key-mode 1)
  (setq which-key-idle-delay 0.15)
  (setq which-key-idle-secondary-delay 0.1)

  (defvar dm-which-key-replacement-rules
    '(
      ;; prefix names
      (("\\`C-x w\\'"     . nil) .  (nil . "window"))
      (("\\`C-x RET\\'"   . nil) .  (nil . "coding system"))
      (("\\`C-h 4\\'"     . nil) .  (nil . "help/info"))
      (("\\`C-x 4\\'"     . nil) .  (nil . "window/buffer"))
      (("\\`C-x 5\\'"     . nil) .  (nil . "frames"))
      (("\\`C-x 8\\'"     . nil) .  (nil . "special chars/emoji"))
      (("\\`C-x 8 e\\'"   . nil) .  (nil . "emoji"))
      (("\\`C-x a\\'"     . nil) .  (nil . "abbrev"))
      (("\\`C-x a i\\'"   . nil) .  (nil . "inverse"))
      (("\\`C-x n\\'"     . nil) .  (nil . "[deprecated]"))
      (("\\`C-x p\\'"     . nil) .  (nil . "project"))
      (("\\`C-x p C-x\\'" . nil) .  (nil . "save"))
      (("\\`C-x r\\'"     . nil) .  (nil . "registers"))
      (("\\`C-x X\\'"     . nil) .  (nil . "edebug"))
      (("\\`C-x C-a\\'"   . nil) .  (nil . "edebug"))
      (("\\`C-x t\\'"     . nil) .  (nil . "tab"))
      (("\\`C-x t ^\\'"   . nil) .  (nil . "detach"))
      (("\\`C-x x\\'"     . nil) .  (nil . "revert/rename"))
      (("\\`C-c @\\'"     . nil) .  (nil . "hideshow"))
      (("\\`g\\'"         . nil) .  (nil . "custom motions"))
      (("\\`g s\\'"       . nil) .  (nil . "sort"))
      (("\\`g s i\\'"     . nil) .  (nil . "inside"))
      (("\\`g y\\'"       . nil) .  (nil . "copy-as-format"))
      (("\\`g y i\\'"     . nil) .  (nil . "inside"))
      ;; name substitutions (roughly in descending order of width savings)
      ((nil . "\\`evil-collection-unimpaired-") . (nil . ""))
      ((nil . "\\`evil-collection-")            . (nil . ""))
      ((nil . "\\`dm-evil-text-sort-inner-")    . (nil . ""))
      ((nil . "\\`dm-evil-text-copy-inner-")    . (nil . ""))
      ((nil . "find-file-at-point")             . (nil . "ffap"))

      ((nil . "\\`evil-\\(.*\\)previous\\(.*\\)\\'")           . (nil . "\\1prev\\2"))
      ((nil . "\\`evil-\\(.*\\)-visual-line\\'")               . (nil . "\\1-vl"))
      ((nil . "\\`evil-\\(.*\\)find-file-at-point\\(.*\\)\\'") . (nil . "\\1ffap\\2"))
      ((nil . "\\`evil-\\(.*\\)forward\\(.*\\)\\'")            . (nil . "\\1fwd\\2"))
      ((nil . "\\`evil-\\(.*\\)backward\\(.*\\)\\'")           . (nil . "\\1bwd\\2"))
      ((nil . "\\`diff-hl-\\(.*\\)previous\\(.*\\)\\'")        . (nil . "\\1prev\\2"))

      ((nil . "\\`diff-hl-") . (nil . ""))
      ((nil . "\\`dm-evil-") . (nil . ""))
      ((nil . "\\`dm-")      . (nil . ""))
      ((nil . "\\`edebug-")  . (nil . ""))
      ((nil . "\\`evil-")    . (nil . ""))
      ((nil . "\\`flymake-") . (nil . ""))
      ((nil . "\\`project-") . (nil . ""))
      ((nil . "\\`tab-")     . (nil . ""))
      ((nil . "\\`tab-bar-") . (nil . ""))

      ((nil . "previous")           . (nil . "prev"))
      ((nil . "forward")            . (nil . "fwd"))
      ((nil . "backward")           . (nil . "bwd"))
      ((nil . "-")                  . (nil . " "))
      ))
  ;; append to the list: these must come after :which_key customizations
  ;; (only the first match applies)
  (dolist (rule dm-which-key-replacement-rules)
    (add-to-list 'which-key-replacement-alist rule t)))

(provide 'dm-keys)
;;; dm-keys.el ends here
