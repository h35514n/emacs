;;; early-init.el --- -*- lexical-binding: t; -*-

;; Maximize GC threshold during startup to reduce collections while loading
;; packages. Reset to a reasonable value in emacs-startup-hook (see init.el).
(setq gc-cons-threshold most-positive-fixnum
      gc-cons-percentage 0.6)

;; Keep the intended pixel dimensions when fonts and fringes change at startup.
(setq frame-resize-pixelwise t
      frame-inhibit-implied-resize t)

;; Suppress UI chrome before the first frame is created. Doing this here
;; (rather than in init.el) avoids a brief flash of the full toolbar UI.
;; New frames fill the workarea vertically and occupy its centered 60% width.
(setq default-frame-alist
      '((tool-bar-lines . 0)
        (menu-bar-lines . 0)
        (fullscreen . fullheight)
        (width . 0.6)
        (left . 0.5)
        ;; Set the font before sizing new frames to avoid implicit resizing.
        (font . "Source Code Pro Ligaturized-17")
        (vertical-scroll-bars . nil)
        (horizontal-scroll-bars . nil)
        (ns-transparent-titlebar . t)
        (ns-appearance . dark)
        (background-color . "#282828")
        (foreground-color . "#ebdbb2")))

;; Suppress the "Welcome to GNU Emacs" splash screen and "For information about
;; GNU Emacs..." minibuffer message.
;; `inhibit-startup-echo-area-message' is unreliable; redefining the function
;; that displays it is the dependable approach.
(setq inhibit-startup-screen t)
(defun display-startup-echo-area-message () nil)

;; Seed the initial frame with theme colors before the full theme loads.
;; Seed the startup mode-line too, so it doesn't flash the default palette
;; before the full theme and modeline packages load.
(set-face-attribute 'default   nil :background "#282828" :foreground "#ebdbb2")
(set-face-attribute 'fringe    nil :background "#282828" :foreground "#ebdbb2")
(set-face-attribute 'mode-line nil :background "#3c3836" :foreground "#ebdbb2" :box nil)
(set-face-attribute 'mode-line-inactive nil :background "#3c3836" :foreground "#a89984" :box nil)
(when (facep 'mode-line-active)
  (set-face-attribute 'mode-line-active nil :background "#3c3836" :foreground "#ebdbb2" :box nil))

;; Prevent package.el from activating packages — straight.el owns that.
(setq package-enable-at-startup nil)

;; Set constants for XDG-compliant canonical file paths
(defconst dm-cache-home              "~/.dotfiles/cache/emacs")
(defconst dm-config-home             "~/.dotfiles/config/emacs")
(defconst dm-data-home               "~/.dotfiles/share/emacs")
(defconst dm-state-home              "~/.dotfiles/state/emacs")

(defconst dm-dir-eln-cache           "~/.dotfiles/cache/emacs/eln-cache/")
(defconst dm-dir-url-cache           "~/.dotfiles/cache/emacs/url/")

(defconst dm-dir-elpa                "~/.dotfiles/share/emacs/elpa/")
(defconst dm-dir-eshell              "~/.dotfiles/share/emacs/eshell/")
(defconst dm-dir-tree-sitter-libs    "~/.dotfiles/share/emacs/tree-sitter/lib/")
(defconst dm-dir-tree-sitter-repos   "~/.dotfiles/share/emacs/tree-sitter/repos/")

(defconst dm-dir-auto-save           "~/.dotfiles/state/emacs/auto-save/")
(defconst dm-dir-backups             "~/.dotfiles/state/emacs/backups/")
(defconst dm-dir-desktop             "~/.dotfiles/state/emacs/desktop/")
(defconst dm-file-abbrev-defs        "~/.dotfiles/state/emacs/abbrev_defs")
(defconst dm-file-auto-save-prefix   "~/.dotfiles/state/emacs/auto-save/saves-")
(defconst dm-file-bookmarks          "~/.dotfiles/state/emacs/bookmarks")
(defconst dm-file-customizations     "~/.dotfiles/state/emacs/custom.el")
(defconst dm-file-org-clock-save     "~/.dotfiles/state/emacs/org-clock-save.el")
(defconst dm-file-project-list       "~/.dotfiles/state/emacs/project-list")
(defconst dm-file-recentf            "~/.dotfiles/state/emacs/recentf")
(defconst dm-file-savehist           "~/.dotfiles/state/emacs/savehist")
(defconst dm-file-saveplace          "~/.dotfiles/state/emacs/saveplaces")
(defconst dm-file-scratch            "~/.dotfiles/state/emacs/scratch")
(defconst dm-file-tabspaces          "~/.dotfiles/state/emacs/tabsession.el")
(defconst dm-file-tramp              "~/.dotfiles/state/emacs/tramp")
(defconst dm-file-transient-history  "~/.dotfiles/state/emacs/transient/history.el")
(defconst dm-file-transient-levels   "~/.dotfiles/state/emacs/transient/levels.el")
(defconst dm-file-transient-values   "~/.dotfiles/state/emacs/transient/values.el")

;; Save compiled lisp to xdg state dir
(when (and (fboundp 'startup-redirect-eln-cache)
           (boundp 'native-comp-eln-load-path))
  (startup-redirect-eln-cache dm-dir-eln-cache))

(defconst dm-modules-dir (expand-file-name "modules/" dm-config-home))
(add-to-list 'load-path dm-modules-dir)
(when (boundp 'trusted-content)
  (add-to-list 'trusted-content (file-name-as-directory (abbreviate-file-name dm-config-home))))
