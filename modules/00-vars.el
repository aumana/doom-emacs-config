;;; modules/00-vars.el -*- lexical-binding: t; -*-

;; --- PATH ABSTRACTION -------------------------------------------------------
(defvar zz/dropbox-root
  (expand-file-name "~/Dropbox/")
  "The root of the Dropbox folder.")

(defvar zz/obsidian-vault-path
  (concat zz/dropbox-root "Personal/obsidian/")
  "Path to the Obsidian vault.")

(setq org-directory (concat zz/dropbox-root "org/"))

;; Binary discovery (avoids hardcoded Mac paths)
(setq ob-mermaid-cli-path (executable-find "mmdc"))

