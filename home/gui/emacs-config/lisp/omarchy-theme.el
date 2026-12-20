;;; omarchy-theme.el --- Follow the active Omarchy desktop palette -*- lexical-binding: t; -*-

(require 'themes)

(defvar omarchy-theme-palette-file
  (expand-file-name "omarchy-palette.el" user-emacs-directory)
  "Generated palette file defining the `omarchy' theme.")

(defun omarchy-theme-load-file ()
  "Load the generated Omarchy palette file, if it exists."
  (when (file-exists-p omarchy-theme-palette-file)
    (load omarchy-theme-palette-file nil t)
    t))

(defun omarchy-theme-reload ()
  "Reload the generated palette and apply the `omarchy' theme."
  (interactive)
  (when (omarchy-theme-load-file)
    (themes-load 'omarchy t)))

;; Register the theme before `after-init-hook' restores current-theme.
(omarchy-theme-load-file)

(provide 'omarchy-theme)
;;; omarchy-theme.el ends here
