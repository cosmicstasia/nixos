;;; desktop-theme.el --- Follow the active desktop palette -*- lexical-binding: t; -*-

(require 'themes)

(defvar desktop-theme-palette-file
  (expand-file-name "desktop-palette.el" user-emacs-directory)
  "Generated palette file defining the `desktop' theme.")

(defun desktop-theme-load-file ()
  "Load the generated desktop palette file, if it exists."
  (when (file-exists-p desktop-theme-palette-file)
    (load desktop-theme-palette-file nil t)
    t))

(defun desktop-theme-reload ()
  "Reload the generated palette and apply the `desktop' theme."
  (interactive)
  (when (desktop-theme-load-file)
    (themes-load 'desktop t)))

;; Register the theme before `after-init-hook' restores current-theme.
(desktop-theme-load-file)

(provide 'desktop-theme)
;;; desktop-theme.el ends here
