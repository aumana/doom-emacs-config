;;; $DOOMDIR/config.el -*- lexical-binding: t; -*-

;; Place your private configuration here! Remember, you do not need to run 'doom
;; sync' after modifying this file!

;; My user information.
(setq user-full-name "Andres Umana"
      user-mail-address "aumana@gmail.com")

;; Ensure local bins are in exec-path
(add-to-list 'exec-path (expand-file-name "~/.local/bin"))
(add-to-list 'exec-path (expand-file-name "~/go/bin"))

;; Load variable abstractions for multi-platform support
(load! "modules/00-vars")

;; configuration for agent-shell https://github.com/xenodium/agent-shell
;; Claude Code via Claude subscription (no API key); start with M-x agent-shell-anthropic-start-claude-code
(after! agent-shell
  (require 'acp)
  (require 'agent-shell-pi)
  (setq agent-shell-anthropic-authentication
        (agent-shell-anthropic-make-authentication :login t))
  (setq agent-shell-google-authentication
        (agent-shell-google-make-authentication :login t))
  (setq agent-shell-openai-authentication
        (agent-shell-openai-make-authentication :login t))
  (setq agent-shell-qwen-authentication
        (agent-shell-qwen-make-authentication :login t))

  (defvar zz/agent-shell-pi-default-model-id
    "openrouter/~deepseek/deepseek-flash-latest"
    "Default model ID for Pi inside `agent-shell'.")

  ;; Lazily inject OPENROUTER_API_KEY from ~/.authinfo.gpg when starting Pi.
  (defun zz/agent-shell-pi-ensure-openrouter-env (&rest _)
    "Populate `agent-shell-pi-environment' with `OPENROUTER_API_KEY' from auth-source."
    (unless (seq-some (lambda (entry) (string-prefix-p "OPENROUTER_API_KEY=" entry))
                      agent-shell-pi-environment)
      (when-let* ((key (auth-source-pick-first-password :host "openrouter.ai")))
        (setq agent-shell-pi-environment
              (append (agent-shell-make-environment-variables
                       "OPENROUTER_API_KEY" key)
                      agent-shell-pi-environment)))))

  ;; pi-acp implements ACP session/set_config_option instead of session/set_model.
  (defun zz/agent-shell-pi-request-decorator (request)
    "Translate `session/set_model' to `session/set_config_option' for `pi-acp'."
    (if (equal (map-elt request :method) "session/set_model")
        (let ((params (map-elt request :params)))
          `((:method . "session/set_config_option")
            (:params . ((sessionId . ,(map-elt params 'sessionId))
                        (configId . "model")
                        (value . ,(map-elt params 'modelId))))))
      request))

  (defun zz/agent-shell-pi-alist-set (alist key val)
    "Return ALIST with KEY set to VAL."
    (let ((cell (assq key alist)))
      (if cell
          (progn (setcdr cell val) alist)
        (cons (cons key val) alist))))

  (defun zz/agent-shell-pi-wrap-client (orig-fn &rest args)
    "Attach Pi request translation decorator to client from ORIG-FN."
    (let* ((client (apply orig-fn args))
           (existing (cdr (assq :outgoing-request-decorator client)))
           (decorator (if existing
                          (lambda (req)
                            (funcall existing (zz/agent-shell-pi-request-decorator req)))
                        #'zz/agent-shell-pi-request-decorator)))
      (zz/agent-shell-pi-alist-set client :outgoing-request-decorator decorator)))

  (defun zz/agent-shell-pi-apply-default-model (config)
    "Set :default-model-id on Pi CONFIG when `zz/agent-shell-pi-default-model-id' is set."
    (zz/agent-shell-pi-alist-set
     config :default-model-id (lambda () zz/agent-shell-pi-default-model-id)))

  ;; `pi-acp' sends its startup banner (skills/extensions listing) as a
  ;; `session/update' agent message right after `session/new'.  Agent-shell
  ;; appends it after the initial prompt, so the buffer ends in read-only
  ;; output with no input area and every keystroke fails.  Append a fresh
  ;; prompt once initialization settles.
  (defun zz/agent-shell-pi-ensure-input-area (&optional buffer)
    "Append a Pi prompt to BUFFER when output consumed its input area."
    (let ((buffer (or buffer (current-buffer))))
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (when (and (derived-mode-p 'agent-shell-mode)
                     (eq (map-nested-elt (agent-shell--state) '(:agent-config :identifier)) 'pi)
                     (not (shell-maker-busy))
                     comint-last-prompt
                     (< (cdr comint-last-prompt) (point-max))
                     (text-property-not-all (cdr comint-last-prompt) (point-max) 'read-only nil))
            (let ((inhibit-read-only t))
              (shell-maker-finish-output :config shell-maker--config :success t)
              (goto-char (point-max))))))))

  (defun zz/agent-shell-pi-watch-initialization (orig-fn &rest args)
    "Schedule a Pi input-area check after ORIG-FN emits an init event."
    (let ((buffer (current-buffer))
          (event (plist-get args :event)))
      (prog1 (apply orig-fn args)
        (when (memq event '(init-finished prompt-ready))
          (dolist (delay '(0.5 3))
            (run-with-timer delay nil #'zz/agent-shell-pi-ensure-input-area buffer))))))

  (advice-add 'agent-shell-pi-make-client :before #'zz/agent-shell-pi-ensure-openrouter-env)
  (advice-add 'agent-shell-pi-make-client :around #'zz/agent-shell-pi-wrap-client)
  (advice-add 'agent-shell-pi-make-agent-config :filter-return #'zz/agent-shell-pi-apply-default-model)
  (advice-add 'agent-shell--emit-event :around #'zz/agent-shell-pi-watch-initialization)
  (when-let* ((pi-config (seq-find (lambda (cfg) (eq (cdr (assq :identifier cfg)) 'pi))
                                   agent-shell-agent-configs)))
    (zz/agent-shell-pi-apply-default-model pi-config)))

;;; --- AGENT-SHELL KEYBINDINGS -----------------------------------------------
;; agent-shell ships buffer-local keys (C-c C-v etc.) and its own transient menu,
;; but no leader bindings, so its commands were only reachable via `SPC :'.
(after! agent-shell
  (map! :leader
        (:prefix ("A" . "agent-shell")
         :desc "Start / dwim" "a" #'agent-shell
         :desc "Toggle shell" "b" #'agent-shell-toggle
         :desc "New shell" "N" #'agent-shell-new-shell
         :desc "New temp shell" "t" #'agent-shell-new-temp-shell
         :desc "Fork session" "f" #'agent-shell-fork
         :desc "Resume session" "r" #'agent-shell-resume-session
         :desc "Set model" "v" #'agent-shell-set-session-model
         :desc "Set mode" "M" #'agent-shell-set-session-mode
         :desc "Cycle modes" "m" #'agent-shell-cycle-session-mode
         :desc "Interrupt" "k" #'agent-shell-interrupt
         :desc "Send dwim" "d" #'agent-shell-send-dwim
         :desc "Send file" "F" #'agent-shell-send-file
         :desc "Compose prompt" "w" #'agent-shell-prompt-compose
         :desc "Insert file" "@" #'agent-shell-insert-file
         :desc "Insert shell output" "!" #'agent-shell-insert-shell-command-output
         :desc "Copy session id" "y" #'agent-shell-copy-session-id
         :desc "Pi (OpenRouter)" "p" #'agent-shell-pi-start-agent
         :desc "Claude Code" "c" #'agent-shell-anthropic-start-claude-code
         :desc "ACP logs" "l" #'agent-shell-view-acp-logs
         :desc "Command menu" "?" #'agent-shell-help-menu)))

;;; --- TTY SAFETY GUARDS -----------------------------------------------------
(defvar zz/is-tty (not (display-graphic-p)))

(when zz/is-tty
  ;; Avoid rendering issues and slowdowns
  (menu-bar-mode -1)
  (tool-bar-mode -1)
  (scroll-bar-mode -1)

  ;; Modeline: avoid icon fonts in terminal
  (with-eval-after-load 'doom-modeline
    (setq doom-modeline-icon nil
          doom-modeline-mu4e nil
          doom-modeline-buffer-encoding nil))

  ;; All-the-icons: don’t try to use icon fonts in TTY (harmless if not loaded)
  (setq all-the-icons-scale-factor 1.0)
  (with-eval-after-load 'all-the-icons
    (setq all-the-icons-default-adjust 0))

  ;; Disable childframe-based popups in TTY (if any package tries to use them)
  (setq posframe-mouse-banish nil)
  (when (featurep 'posframe)
    (setq posframe-arghandler #'ignore)))


;;--- macOS ENV IMPORT ------------------------------------------------------
;; (when (eq system-type 'darwin)
;;   ;; Install the package via Doom: add (exec +childframe?) to :tools, or:
;;   (use-package! exec-path-from-shell
;;     :init
;;     (setq exec-path-from-shell-variables '("PATH" "MANPATH" "LANG" "LC_ALL" "GOPATH" "PYENV_ROOT" "GPG_TTY"))
;;     :config
;;     ;; Initialize for both GUI and TTY so shell PATH is correct everywhere
;;     (exec-path-from-shell-initialize)))

;;; --- PER-FRAME SAFETY (daemon/clients) ------------------------------------
(add-hook 'after-make-frame-functions
          (defun zz/per-frame-tty-safety (frame)
            (with-selected-frame frame
              (unless (display-graphic-p frame)
                (setq doom-modeline-icon nil)))))  ;; add more TTY-only tweaks here if needed

;; macOS modifier keys: Command = Meta (matches Linux Alt = Meta),
;; Option = none (passthrough for special characters / accents).
;; Covers both NS (Emacs.app) and emacs-mac (Yamamoto) builds.
(when (featurep :system 'macos)
  (setq mac-command-modifier      'meta
        mac-option-modifier       'meta
        mac-right-option-modifier 'none
        mac-pass-control-to-system nil)
  ;; NS-specific variables (Emacs.app)
  (when (boundp 'ns-alternate-modifier)       (setq ns-alternate-modifier 'meta))
  (when (boundp 'ns-right-alternate-modifier) (setq ns-right-alternate-modifier 'none)))

;; When at the beginning of the line, make Ctrl-K remove the whole line, instead of just emptying it.
(setq kill-whole-line t)

;; For some reason Doom disables auto-save and backup files by default. Let’s reenable them.
(setq auto-save-default t
      make-backup-files t)

;; Disable exit confirmation.
(setq confirm-kill-emacs nil)

;; Doom configures auth-sources by default to include the Keychain on macOS, but it puts it at the beginning of the list. This causes creation of auth items to fail because the macOS Keychain sources do not support creation yet. I reverse it to leave ~/.authinfo.gpg at the beginning.
(after! auth-source
  (setq auth-sources (nreverse auth-sources)))

;; Faster which-key popup (default 1s is slow for power users)
(after! which-key
  (setq which-key-idle-delay 0.4))

;; More recent files remembered
(after! recentf
  (setq recentf-max-saved-items 200))

;; Auto-discover projects under Dropbox
(after! projectile
  (setq projectile-project-search-path
        (list (concat zz/dropbox-root "DUE/4.dev/")
              (concat zz/dropbox-root "EarthDaily/projects/"))))

;; Doom exposes five (optional) variables for controlling fonts in Doom:
;;
;; - `doom-font' -- the primary font to use
;; - `doom-variable-pitch-font' -- a non-monospace font (where applicable)
;; - `doom-big-font' -- used for `doom-big-font-mode'; use this for
;;   presentations or streaming.
;; - `doom-symbol-font' -- for symbols
;; - `doom-serif-font' -- for the `fixed-pitch-serif' face
;;
;; See 'C-h v doom-font' for documentation and more examples of what they
;; accept. For example:
;;
;;(setq doom-font (font-spec :family "Fira Code" :size 12 :weight 'semi-light)
;;      doom-variable-pitch-font (font-spec :family "Fira Sans" :size 13))
;;
;; If you or Emacs can't find your font, use 'M-x describe-font' to look them
;; up, `M-x eval-region' to execute elisp code, and 'M-x doom/reload-font' to
;; refresh your font settings. If Emacs still can't find your font, it likely
;; wasn't installed correctly. Font issues are rarely Doom issues!

;; Fonts with fallback chains for cross-machine safety
(when (display-graphic-p)
  (setq doom-font (font-spec :family (cl-find-if #'x-list-fonts
                                                  '("JetBrainsMono Nerd Font Mono"
                                                    "JetBrains Mono"
                                                    "Fira Code"
                                                    "Consolas"
                                                    "Courier New"))
                              :size 13)
        doom-variable-pitch-font (font-spec :family (cl-find-if #'x-list-fonts
                                                                 '("Alegreya Sans"
                                                                   "Source Sans Pro"
                                                                   "Cantarell"
                                                                   "Sans Serif"))
                                             :size 15)
        doom-big-font (font-spec :family "Alegreya Sans" :size 20))
  ;; (after! doom-themes
  ;;   (setq doom-themes-enable-bold t
  ;;         doom doom-themes-enable-italic t))
  (custom-set-faces!
    '(font-lock-comment-face :slant italic)
    '(font-lock-keyword-face :slant italic)))

;; There are two ways to load a theme. Both assume the theme is installed and
;; available. You can either set `doom-theme' or manually load a theme with the
;; `load-theme' function. This is the default:
(setq doom-theme 'doom-one-light) ;; This theme is ok

;; This determines the style of line numbers in effect. If set to `nil', line
;; numbers are disabled. For relative line numbers, set this to `relative'.
(setq display-line-numbers-type t)

;; smoother scrolling
(setq scroll-step 1
      scroll-margin 1)

;;modeline
(after! doom-modeline
  (setq doom-modeline-major-mode-icon t))

;; Cat and rainbow to show where are you in the file.
;; (use-package! nyan-mode
;;   :after doom-modeline
;;   :config
;;   (nyan-mode))

;; create a menu for toggling truncate lines
(map! :leader
      :desc "Toggle truncate lines"
      "t t" #'toggle-truncate-lines)

;; Setting a menu for Bookmarks and Buffers
(map! :leader
      :desc "List bookmarks"
      "b L" #'list-bookmarks
      :leader
      :desc "Save current bookmarks to bookmark file"
      "b w" #'bookmark-save)

;; set a menu for commenting code
(map! :leader
      :desc "Toggle Comment or un Comment Region"
      "i c" #'comment-or-uncomment-region )

;; tabs, indentation, lines, file-mgmt, and whitespace

(setq-default indent-tabs-mode nil)
(setq-default tab-width 4)
(setq indent-line-function 'insert-tab)
(setq c-basic-offset 4)

;; whitespace and 80 chars
(setq whitespace-line-column 80
      whitespace-style
      '(face lines-tail trailing))
(setq-default fill-column 120)
;; turn on whitespace mode
(global-whitespace-mode +1)
;; but not in org
(setq whitespace-global-modes '(not org-mode))
;; turn on whitespace cleanup
(add-hook! 'before-save-hook 'whitespace-cleanup)

(after! highlight-indent-guides
  (highlight-indent-guides-auto-set-faces))

;; configuration, format, grammar, and tree-sitter settings

;; special newline madness
(setq require-final-newline t)

;; treesit-auto
(use-package! treesit-auto
  :hook (doom-first-file . global-treesit-auto-mode)
  :init
  (setq!
   treesit-auto-install t
   treesit-auto-langs '(javascript typescript markdown bash)
   treesit-language-source-alist
   '((javascript "https://github.com/tree-sitter/tree-sitter-javascript")
     (typescript "https://github.com/tree-sitter/tree-sitter-typescript" "master" "typescript/src")
     (markdown "https://github.com/ikatyang/tree-sitter-markdown")
     (bash "https://github.com/tree-sitter/tree-sitter-bash")
     )))

;; keyboard mapping escape inside the letters for devil mode
(use-package! key-chord
  :after evil
  :config
  (key-chord-mode 1)
  (setq key-chord-two-keys-delay 0.3)  ; adjust if you like
  (key-chord-define evil-insert-state-map "jj" #'evil-normal-state)
  (key-chord-define evil-insert-state-map "jk" #'evil-normal-state))

;; pdf-tools

(setq pdf-view-use-scaling t)

;; pdf-tools-install
(use-package! pdf-tools
  :init
  (pdf-tools-install))

;; Auto-revert PDF buffers when file changes on disk
(add-hook 'pdf-view-mode-hook #'auto-revert-mode)
(setq auto-revert-verbose nil)

;; Auto-compile LaTeX/org on save when PDF is open
(defun my-tex-compile-on-save ()
  "Auto-compile TeX/LaTeX on save if a PDF buffer exists for this file."
  (when (and (derived-mode-p 'latex-mode 'LaTeX-mode)
             (get-buffer (concat (file-name-base (buffer-file-name)) ".pdf")))
    (TeX-command-run-all nil)))


(add-hook 'LaTeX-mode-hook
          (lambda () (add-hook 'after-save-hook #'my-tex-compile-on-save nil t)))

;; Auto-compile on idle (for Claude edits without save)
(defvar my-tex-live-preview-timer nil
  "Timer for live LaTeX preview.")
(defvar my-tex-live-preview-buffer nil
  "Buffer being watched for live preview.")
(defvar my-tex-last-tick nil
  "Last buffer modification tick.")

(defun my-tex-live-compile ()
  "Compile if buffer modified since last check."
  (when (and my-tex-live-preview-buffer
             (buffer-live-p my-tex-live-preview-buffer)
             (get-buffer (concat (file-name-base (buffer-file-name my-tex-live-preview-buffer)) ".pdf")))
    (with-current-buffer my-tex-live-preview-buffer
      (let ((current-tick (buffer-chars-modified-tick)))
        (when (not (equal current-tick my-tex-last-tick))
          (setq my-tex-last-tick current-tick)
          (save-buffer)
          (TeX-command-run-all nil))))))

(defun my-tex-live-preview-mode ()
  "Toggle live PDF preview that recompiles on idle (useful with Claude)."
  (interactive)
  (if my-tex-live-preview-timer
      (progn
        (cancel-timer my-tex-live-preview-timer)
        (setq my-tex-live-preview-timer nil
              my-tex-live-preview-buffer nil
              my-tex-last-tick nil)
        (message "Live preview OFF"))
    (setq my-tex-live-preview-buffer (current-buffer)
          my-tex-last-tick (buffer-chars-modified-tick)
          my-tex-live-preview-timer (run-with-idle-timer 2 t #'my-tex-live-compile))
    (message "Live preview ON (recompiles 2s after changes)")))

;; Live preview keybinding
(map! :after latex
      :map LaTeX-mode-map
      "C-c C-l" #'my-tex-live-preview-mode)

;; markdown tooling

(require 'auth-source)
(after! grip
  (let ((credential (auth-source-user-and-password "api.github.com")))
    (setq grip-github-user (car credential)
          grip-github-password (cadr credential))))

(use-package! markdown-mode
  :mode ("\\.md\\'" . gfm-mode)
  :commands (markdown-mode gfm-mode)
  :config
  (setq markdown-command "pandoc -t html5"))

;; Make region (selection) more visible, especially over code faces.
;; (custom-set-faces!
;;   '(region :background "#3A4A5A"))

(use-package! simple-httpd
  :defer t
  :config
  (setq httpd-port 7070)
  (setq httpd-host (system-name)))

(use-package! impatient-mode
  :commands impatient-mode)

(defun my-markdown-filter (buffer)
  (princ
   (with-temp-buffer
     (let ((tmp (buffer-name)))
       (set-buffer buffer)
       (set-buffer (markdown tmp))
       (format "<!DOCTYPE html><html><title>Markdown preview</title><link rel=\"stylesheet\" href = \"https://cdnjs.cloudflare.com/ajax/libs/github-markdown-css/3.0.1/github-markdown.min.css\"/>
<body><article class=\"markdown-body\" style=\"box-sizing: border-box;min-width: 200px;max-width: 980px;margin: 0 auto;padding: 45px;\">%s</article></body></html>" (buffer-string))))
   (current-buffer)))

(defun gh-markdown-preview ()
  "Preview markdown."
  (interactive)
  (unless (process-status "httpd")
    (httpd-start))
  (impatient-mode)
  (imp-set-user-filter 'my-markdown-filter)
  (imp-visit-buffer))

;; server start
(use-package! server
  :config
  (unless (server-running-p) (server-start)))


;; working with snippets
(after! yasnippet
  (push (expand-file-name "snippets/" doom-user-dir) yas-snippet-dirs))

;; (after! evil
;;   (define-key evil-normal-state-map (kbd "B") #'evil-beginning-of-line)
;;   (define-key evil-normal-state-map (kbd "E") #'evil-end-of-line))

;;
;; Projectile
;;
;; (projectile-add-known-project “~/Dropbox/org”)
;; (projectile-add-known-project “~/Dropbox/projects/well-integrity-platform/file-uploader”)
;;
;; End Projectile configuration
;;

;; ;;
;; ;; General Org Configuration
;; ;;
(after! org
  (setq org-agenda-custom-commands
        '(("c" "Simple agenda view"
           ((agenda "")
            (alltodo ""
                     ((org-agenda-overriding-header "Unscheduled")
                      (org-agenda-skip-function
                       '(org-agenda-skip-entry-if
                         (quote scheduled))))))))))
;; org-directory is set in modules/00-vars.el

;; Step 1: Configure faces for Org headlines and lists
;; My first step was to make org-mode much more readable by using different fonts for headings, hiding some of the markup, and improving list bullets. I took these settings originally from Howard Abrams' excellent Org as a Word Processor article, although I have tweaked them a bit.

;; Then, we set up a font-lock substitution for list markers (I always use “-” for lists, but you can change this if you want) by replacing them with a centered-dot character:
(font-lock-add-keywords 'org-mode
                        '(("^ *\\([-]\\) "
                           (0 (prog1 () (compose-region (match-beginning 1) (match-end 1) "•"))))))

;; Variable-pitch and fixed-pitch face setup (GUI only)
(when (display-graphic-p)
  (let ((mono-family (cl-find-if #'x-list-fonts
                                  '("JetBrainsMono Nerd Font Mono"
                                    "JetBrains Mono"
                                    "Fira Code"
                                    "Consolas"
                                    "Courier New")))
        (sans-family (cl-find-if #'x-list-fonts
                                  '("Alegreya Sans"
                                    "Source Sans Pro"
                                    "Cantarell"
                                    "Sans Serif"))))
    (custom-theme-set-faces
     'user
     `(variable-pitch ((t (:family ,sans-family :height 1.15 :weight thin))))
     `(fixed-pitch ((t (:family ,mono-family :height 1.0))))))

  ;; Mixed fonts in Org: variable-pitch for prose, fixed-pitch for code blocks
  (use-package! mixed-pitch
    :hook (org-mode . mixed-pitch-mode))

  (after! org
    ;; General Org look & feel
    (setq org-startup-indented t
          org-pretty-entities t
          org-hide-emphasis-markers t
          org-ellipsis " ▾")
    (defun org-toggle-emphasis ()
      "Toggle hiding/showing of org emphasis markes"
      (interactive)
      (if org-hide-emphasis-markers
          (set-variable 'org-hide-emphasis-markers nil)
        (set-variable 'org-hide-emphasis-markers t)))

    ;; Headings hierarchy
    (custom-set-faces!
      '(org-level-1 :height 1.4 :weight bold)
      '(org-level-2 :height 1.25 :weight semi-bold)
      '(org-level-3 :height 1.15 :weight semi-bold)
      '(org-level-4 :height 1.1)
      '(org-document-title :height 1.6 :weight bold)))

  ;; Now Org buffers are centered with a readable text width, similar to a writing app.
  (use-package! visual-fill-column
    :hook (org-mode . andres/org-visual-setup)
    :config
    (defun andres/org-visual-setup ()
      ;; soft wrapping
      (visual-line-mode 1)

      ;; centered text with margins
      (setq visual-fill-column-width 150
            visual-fill-column-center-text t)
      (visual-fill-column-mode 1)

      ;; a bit of extra line spacing
      (setq-local line-spacing 0.15)))

  ;; Make structure, links, and tables look clean
  ;; Even nicer bullets & tables with org-modern (optional but very nice)
  ;; This is a modern replacement/companion for Org’s default faces. Good for headings, checkboxes, table borders, etc.
  (use-package! org-modern
    :hook ((org-mode . org-modern-mode)
           (org-agenda-finalize . org-modern-agenda))
    :config
    (setq
     ;; Heading bullets per level
     org-modern-star '("◉" "○" "◆" "◇" "•")
     ;; Finely drawn table lines
     org-modern-table-vertical 1
     org-modern-table-horizontal 0.2
     ;; Nicer checkboxes
     org-modern-checkbox
     '((?X . "☑") (?- . "❍") (?  . "☐"))

     ;; Horizontal rule
     org-modern-horizontal-rule "────────────────")

    ;; To avoid fighting with Doom’s +pretty, you can disable org-superstar if needed:
    (after! org-superstar
      (org-superstar-mode -1)))




  ;; (add-hook! 'org-mode-hook #'solaire-mode)
  (setq mixed-pitch-variable-pitch-cursor nil)

  ;; visual-line-mode is enabled via andres/org-visual-setup (visual-fill-column hook)

  ;; Step 4: Configure faces for specific Org elements
  ;; After all the changes above, you will have nice, proportional fonts in your Org buffers. However, there are some things for which you still want monospace fonts! Things like source blocks, examples, tags and some other markup elements still look better in a fixed-spacing font, in my opinion. Fortunately, org-mode has an extremely granular face selection, so you can easily customize them to have different elements shown in the correct font, color, and size.
  ;; Tip: you can use C-u C-x = (which runs the command what-cursor-position with a prefix argument) to show information about the character under the cursor, including the face which is being used for it. If you find a markup element which is not correctly configured, you can use this to know which face you have to customize.
  ;; You can configure specific faces any way you want, but if you simply want them to be rendered in monospace font, you can set them to inherit from the fixed-pitch face we configured before. You can also inherit from multiple faces to combine their attributes.
  ;; Here are the faces I have configured so far (there are probably many more to do, but I don’t use org-mode to its full capacity yet). I’m showing here the LISP expressions, but you can just as well configure them using customize-face.
  (custom-theme-set-faces
   'user
   '(org-block ((t (:inherit fixed-pitch))))
   '(org-code ((t (:inherit (shadow fixed-pitch)))))
   '(org-document-info ((t (:foreground "dark orange"))))
   '(org-document-info-keyword ((t (:inherit (shadow fixed-pitch)))))
   '(org-indent ((t (:inherit (org-hide fixed-pitch)))))
   '(org-link ((t (:foreground "royal blue" :underline t))))
   '(org-meta-line ((t (:inherit (font-lock-comment-face fixed-pitch)))))
   '(org-property-value ((t (:inherit fixed-pitch))) t)
   '(org-special-keyword ((t (:inherit (font-lock-comment-face fixed-pitch)))))
   '(org-table ((t (:inherit fixed-pitch :foreground "#83a598"))))
   '(org-tag ((t (:inherit (shadow fixed-pitch) :weight bold :height 0.8))))
   '(org-verbatim ((t (:inherit (shadow fixed-pitch)))))))
;; Update (2019/10/24): updated the settings above based on my latest config. Update (2019/02/24): thanks to Ben for figuring out the fix to the vertical spacing issue noted below. The trick is to set the org-indent face (see above) to inherit from fixed-pitch as well.

;; Org behavior settings
(after! org
  (setq org-insert-heading-respect-content nil
        org-log-done t
        org-log-into-drawer t
        org-special-ctrl-a/e t
        org-special-ctrl-k t
        org-use-speed-commands
        (lambda ()
          (and (looking-at org-outline-regexp)
               (looking-back "^\**"))))

  ;; Org keybindings
  (map! :map org-mode-map
        :n "g b" (cmd! (org-emphasize ?*))
        :n "g i" (cmd! (org-emphasize ?/))
        :n "g u" (cmd! (org-emphasize ?_)))

  ;; Mermaid babel support (ob-mermaid-cli-path set via modules/00-vars.el)
  (use-package! ob-mermaid))

(add-hook! org-mode (electric-indent-local-mode -1))


;; I really dislike completion of words as I type prose (in code it’s OK), so I disable it in Org:

(defun zz/adjust-org-company-backends ()
  (remove-hook 'after-change-major-mode-hook '+company-init-backends-h)
  (setq-local company-backends nil))
(add-hook! org-mode (zz/adjust-org-company-backends))

;; visual-line-mode: handled by andres/org-visual-setup
;; variable-pitch: handled by mixed-pitch-mode (keeps code blocks fixed-pitch)

;; Use org-appear to reveal emphasis markers when moving the cursor over them.
(use-package! org-appear
  :hook (org-mode . org-appear-mode)
  :config
  (setq org-appear-autoemphasis t
        org-appear-autolinks t
        org-appear-autosubmarkers t))

;; Org agenda, refile, and table settings
(after! org
  ;; Table usability
  (setq org-table-auto-blank-field t
        org-table-automatic-realign t
        org-table-use-standard-references t)

  ;; Agenda files
  (setq org-agenda-files
        (list (concat zz/dropbox-root "org/aue")
              (concat zz/dropbox-root "org/eda")
              (concat zz/dropbox-root "org/agm")))

  ;; Refile
  (setq org-refile-targets '((nil :maxlevel . 9)
                              (org-agenda-files :maxlevel . 9))
        org-refile-use-outline-path t
        org-outline-path-complete-in-steps nil
        org-refile-allow-creating-parent-nodes 'confirm))

;; I define some global keybindings to open my frequently-used org files (original tip from Learn how to take notes more efficiently in Org Mode).
;; First, I define a helper function to define keybindings that open files. Note that this requires lexical binding to be enabled, so that the lambda creates a closure, otherwise the keybindings don’t work.
(defun zz/add-file-keybinding (key file &optional desc)
  (let ((key key)
        (file file)
        (desc desc))
    (map! :desc (or desc file)
          key
          (lambda () (interactive) (find-file file)))))

;;Now I define keybindings to access my commonly-used org files.
(zz/add-file-keybinding "C-c z w" "~/Work/work.org.gpg" "work.org")
(zz/add-file-keybinding "C-c z i" (concat org-directory "ideas.org") "ideas.org")
(zz/add-file-keybinding "C-c z p" (concat org-directory "projects.org") "projects.org")
(zz/add-file-keybinding "C-c z d" (concat org-directory "diary.org") "diary.org")

;; I’m still trying out org-roam, although I have not figured out very well how it works for my setup.
;; (setq org-roam-directory "~/Dropbox/Personal/org-roam/")
;; (setq +org-roam-open-buffer-on-find-file t)

;; Configure attachments to be stored together with their Org document.
(setq org-attach-id-dir "attachments/")

;; Capturing images
;; Using org-download to make it easier to insert images into my org notes. I don’t like the configuration provided by Doom as part of the (org +dragndrop) module, so I install the package by hand and configure it to my liking. I also define a new keybinding to paste an image from the clipboard, asking for the filename first.
(defun zz/org-download-paste-clipboard (&optional use-default-filename)
  (interactive "P")
  (require 'org-download)
  (let ((file
         (if (not use-default-filename)
             (read-string (format "Filename [%s]: "
                                  org-download-screenshot-basename)
                          nil nil org-download-screenshot-basename)
           nil)))
    (org-download-clipboard file)))

(after! org
  (setq org-download-method 'directory
        org-download-image-dir "images"
        org-download-heading-lvl nil
        org-download-timestamp "%Y%m%d-%H%M%S_"
        org-image-actual-width 300)
  (map! :map org-mode-map
        "C-c l a y" #'zz/org-download-paste-clipboard
        "C-M-y" #'zz/org-download-paste-clipboard))

;; Capturing links
;; Capturing and creating internal Org links
;; I normally use counsel-org-link for linking between headings in an Org document. It shows me a searchable list of all the headings in the current document, and allows selecting one, automatically creating a link to it. Since it doesn’t have a keybinding by default, I give it one.
;; Helper functions for human-readable CUSTOM_ID links in Org headings.
(defun zz/make-id-for-title (title)
  "Return an ID based on TITLE."
  (let* ((new-id (replace-regexp-in-string "[^[:alnum:]]" "-" (downcase title))))
    new-id))

(defun zz/org-custom-id-create ()
  "Create and store CUSTOM_ID for current heading."
  (let* ((title (or (nth 4 (org-heading-components)) ""))
         (new-id (zz/make-id-for-title title)))
    (org-entry-put nil "CUSTOM_ID" new-id)
    (org-id-add-location new-id (buffer-file-name (buffer-base-buffer)))
    new-id))

(defun zz/org-custom-id-get-create (&optional where force)
  "Get or create CUSTOM_ID for heading at WHERE.

If FORCE is t, always recreate the property."
  (org-with-point-at where
    (let ((old-id (org-entry-get nil "CUSTOM_ID")))
      ;; If CUSTOM_ID exists and FORCE is false, return it
      (if (and (not force) old-id (stringp old-id))
          old-id
        ;; otherwise, create it
        (zz/org-custom-id-create)))))


;; Capturing links to external applications
;; org-mac-link implements the ability to grab links from different Mac apps and insert them in the file. Bind C-c g to call org-mac-grab-link to choose an application and insert a link.

(when IS-MAC
  (use-package! org-mac-link
    :after org
    :config
    (setq org-mac-grab-Acrobat-app-p nil) ; Disable grabbing from Adobe Acrobat
    (setq org-mac-grab-devonthink-app-p nil) ; Disable grabbinb from DevonThink
    (map! :map org-mode-map
          "C-c g"  #'org-mac-grab-link)))

;; Tasks and agenda
;; Customize the agenda display to indent todo items by level to show nesting, and enable showing holidays in the Org agenda display.
(after! org-agenda
  (setq org-agenda-prefix-format
        '((agenda . " %i %-12:c%?-12t% s")
          ;; Indent todo items by level to show nesting
          (todo . " %i %-12:c%l")
          (tags . " %i %-12:c")
          (search . " %i %-12:c")))
  (setq org-agenda-include-diary t))

;; ;;Install and load some custom local holiday lists I’m interested in.
(use-package! holidays
  :after org-agenda
  :config
  (require 'spanish-holidays)
  (require 'swiss-holidays)
  (setq swiss-holidays-zh-city-holidays
        '((holiday-float 4 1 3 "Sechseläuten")
          (holiday-float 9 1 3 "Knabenschiessen")))
  (setq calendar-holidays
        (append '((holiday-fixed 1 1 "New Year's Day")
                  (holiday-fixed 2 14 "Valentine's Day")
                  (holiday-fixed 4 1 "April Fools' Day")
                  (holiday-fixed 10 31 "Halloween")
                  (holiday-easter-etc)
                  (holiday-fixed 12 25 "Christmas")
                  (solar-equinoxes-solstices))
                swiss-holidays
                swiss-holidays-labour-day
                swiss-holidays-catholic
                swiss-holidays-zh-city-holidays
                spanish-holidays)))

;; org-super-agenda provides great grouping and customization features to make agenda mode easier to use.
(use-package! org-super-agenda
  :after org-agenda
  :config
  (setq org-super-agenda-groups '((:auto-dir-name t)))
  (org-super-agenda-mode))

;; I configure org-archive to archive completed TODOs by default to the archive.org file in the same directory as the source file, under the “date tree” corresponding to the task’s CLOSED date - this allows me to easily separate work from non-work stuff. Note that this can be overridden for specific files by specifying the desired value of org-archive-location in the #+archive: property at the top of the file.
(use-package! org-archive
  :after org
  :config
  (setq org-archive-location "archive.org::datetree/"))

;; I have started using org-clock to track time I spend on tasks. Often I restart Emacs for different reasons in the middle of a session, so I want to persist all the running clocks and their history.
(after! org-clock
  (setq org-clock-persist t)
  (org-clock-persistence-insinuate))

;; GTD
;; I am trying out Trevoke’s org-gtd. I haven’t figured out my perfect workflow for tracking GTD with Org yet, but this looks like a very promising approach.

(use-package! org-gtd
  :after org
  :config
  ;; where org-gtd will put its files. This value is also the default one.
  (setq org-gtd-directory org-directory)
  ;; package: https://github.com/Malabarba/org-agenda-property
  ;; this is so you can see who an item was delegated to in the agenda
  (setq org-agenda-property-list '("DELEGATED_TO"))
  ;; I think this makes the agenda easier to read
  (setq org-agenda-property-position 'next-line)
  ;; package: https://www.nongnu.org/org-edna-el/
  ;; org-edna is used to make sure that when a project task gets DONE,
  ;; the next TODO is automatically changed to NEXT.
  (setq org-edna-use-inheritance t)
  (org-edna-load)
  :bind
  (("C-c d c" . org-gtd-capture) ;; add item to inbox
   ("C-c d a" . org-agenda-list) ;; see what's on your plate today
   ("C-c d p" . org-gtd-process-inbox) ;; process entire inbox
   ("C-c d n" . org-gtd-show-all-next) ;; see all NEXT items
   ;; see projects that don't have a NEXT item
   ("C-c d s" . org-gtd-show-stuck-projects)
   ;; the keybinding to hit when you're done editing an item in the
   ;; processing phase
   ("C-c d f" . org-gtd-clarify-finalize)))

;; Capture templates
;; We define the corresponding Org-GTD capture templates.
(after! (org-gtd org-capture)
  (add-to-list 'org-capture-templates
               '("i" "GTD item"
                 entry
                 (file (lambda () (org-gtd--path org-gtd-inbox-file-basename)))
                 "* %?\n%U\n\n  %i"
                 :kill-buffer t))
  (add-to-list 'org-capture-templates
               '("l" "GTD item with link to where you are in emacs now"
                 entry
                 (file (lambda () (org-gtd--path org-gtd-inbox-file-basename)))
                 "* %?\n%U\n\n  %i\n  %a"
                 :kill-buffer t))
  (when IS-MAC
    (add-to-list 'org-capture-templates
                 '("m" "GTD item with link to current Outlook mail message"
                   entry
                   (file (lambda () (org-gtd--path org-gtd-inbox-file-basename)))
                   "* %?\n%U\n\n  %i\n  %(org-mac-outlook-message-get-links)"
                   :kill-buffer t))))

;; I set up an advice before org-capture to make sure org-gtd and org-capture are loaded, which triggers the setup of the templates above.
(defadvice! +zz/load-org-gtd-before-capture (&optional goto keys)
  :before #'org-capture
  (require 'org-capture)
  (require 'org-gtd))

;; Publishing to LeanPub
;; I use LeanPub for self-publishing my books. Fortunately, it is possible to export from org-mode to both LeanPub-flavored Markdown and Markua, so I can use Org for writing the text and simply export it in the correct format and structure needed by Leanpub.
;; When I decided to use org-mode to write my books, I looked around for existing modules and code. Here are some of the resources I found:
;; Description of ox-leanpub.el (GitHub repo) by Juan Reyero;
;; Publishing a book using org-mode by Lakshmi Narasimhan;
;; Publishing a Book with Leanpub and Org Mode by Jon Snader (from where I found the links to the above).
;; Building upon these, I developed a new ox-leanpub package which you can find in MELPA (source at https://github.com/zzamboni/ox-leanpub), and which I load and configure below.
;; The ox-leanpub module sets up Markua export automatically. I add the code for setting up the Markdown exporter too (I don’t use it, but just to keep an eye on any breakage):
;; (use-package! ox-leanpub
;;   :after org
;;   :config
;;   (require 'ox-leanpub-markdown)
;;   (org-leanpub-book-setup-menu-markdown))
;; I highly recommend using Markua rather than Markdown, as it is the format that Leanpub is guaranteed to support in the future, and where most of the new features are being developed.
;; With this setup, I can write my book in org-mode (I usually keep a single book.org file at the top of my repository), and then call the corresponding “Book” export commands. The manuscript directory, as well as the corresponding Book.txt and other necessary files are created and populated automatically.
;; If you are interested in learning more about publishing to Leanpub with Org-mode, check out my book Publishing with Emacs, Org-mode and Leanpub.

;; Blogging with Hugo
;; ox-hugo is an awesome way to blog from org-mode. It makes it possible for posts in org-mode format to be kept separate, and it generates the Markdown files for Hugo. Hugo supports org files, but using ox-hugo has multiple advantages:

;; Parsing is done by org-mode natively, not by an external library. Although goorgeous (used by Hugo) is very good, it still lacks in many areas, which leads to text being interpreted differently as by org-mode.
;; Hugo is left to parse a native Markdown file, which means that many of its features such as shortcodes, TOC generation, etc., can still be used on the generated file.
;; Doom Emacs includes and configures ox-hugo as part of its (:lang org +hugo) module, so all that’s left is to configure some parameters to my liking.

;; I set org-hugo-use-code-for-kbd so that I can apply a custom style to keyboard bindings in my blog.

(after! ox-hugo
  (setq org-hugo-use-code-for-kbd t))

;; Code for org-mode macros
;; Here I define functions which get used in some of my org-mode macros

;; The first is a support function which gets used in some of the following, to return a string (or an optional custom string) only if it is a non-zero, non-whitespace string, and nil otherwise.

(defun zz/org-if-str (str &optional desc)
  (when (org-string-nw-p str)
    (or (org-string-nw-p desc) str)))
;; This function receives three arguments, and returns the org-mode code for a link to the Hammerspoon API documentation for the link module, optionally to a specific function. If desc is passed, it is used as the display text, otherwise section.function is used.

(defun zz/org-macro-hsapi-code (module &optional func desc)
  (org-link-make-string
   (concat "https://www.hammerspoon.org/docs/"
           (concat module (zz/org-if-str func (concat "#" func))))
   (or (org-string-nw-p desc)
       (format "=%s="
               (concat module
                       (zz/org-if-str func (concat "." func)))))))

;;Split STR at spaces and wrap each element with the ~ char, separated by +. Zero-width spaces are inserted around the plus signs so that they get formatted correctly. Envisioned use is for formatting keybinding descriptions. There are two versions of this function: “outer” wraps each element in ~, the “inner” wraps the whole sequence in them.

(defun zz/org-macro-keys-code-outer (str)
  (mapconcat (lambda (s)
               (concat "~" s "~"))
             (split-string str)
             (concat (string ?\u200B) "+" (string ?\u200B))))
(defun zz/org-macro-keys-code-inner (str)
  (concat "~" (mapconcat (lambda (s)
                           (concat s))
                         (split-string str)
                         (concat (string ?\u200B) "-" (string ?\u200B)))
          "~"))
(defun zz/org-macro-keys-code (str)
  (zz/org-macro-keys-code-inner str))

;; ;; Links to a specific section/function of the Lua manual.

;; (defun zz/org-macro-luadoc-code (func &optional section desc)
;;   (org-link-make-string
;;    (concat "https://www.lua.org/manual/5.3/manual.html#"
;;            (zz/org-if-str func section))
;;    (zz/org-if-str func desc)))
;; (defun zz/org-macro-luafun-code (func &optional desc)
;;   (org-link-make-string
;;    (concat "https://www.lua.org/manual/5.3/manual.html#"
;;            (concat "pdf-" func))
;;    (zz/org-if-str (concat "=" func "()=") desc)))

;; Reformatting an Org buffer
;; I picked up this little gem in the org mailing list. A function that reformats the current buffer by regenerating the text from its internal parsed representation. Quite amazing.

;; (defun zz/org-reformat-buffer ()
;;   (interactive)
;;   (when (y-or-n-p "Really format current buffer? ")
;;     (let ((document (org-element-interpret-data (org-element-parse-buffer))))
;;       (erase-buffer)
;;       (insert document)
;;       (goto-char (point-min)))))

;; Avoiding non-Org mode files
;; org-pandoc-import is a mode that automates conversions to/from Org mode as much as possible.

(use-package! org-pandoc-import
  :after org)
(after! org
  (require 'eww)

  (setq org-export-backends '(ascii html icalendar latex md odt)
        org-latex-pdf-process
        '("latexmk -pdf -interaction=nonstopmode -output-directory=%o %f"))

  (use-package! ox-pandoc
    :after org
    :config
    (add-to-list 'org-export-backends 'pandoc)
    (setq org-pandoc-options '((standalone . t))
          org-pandoc-options-for-docx '((toc . t))
          org-pandoc-options-for-epub '((toc . t))))

  (defun andres/org-export-html-preview ()
    (interactive)
    (let* ((tmpfile (make-temp-file "org-preview" nil ".html"))
           (org-export-show-temporary-export-buffer nil))
      (org-export-to-file 'html tmpfile)
      (eww-open-file tmpfile)))

  (defun andres/org-export-pdf-preview ()
    (interactive)
    (let ((pdf-file (org-latex-export-to-pdf)))
      (when pdf-file
        (find-file pdf-file))))

  (defun andres/org-export-md-preview ()
    (interactive)
    (let ((buf (org-export-to-buffer 'md "*Org Markdown Preview*")))
      (with-current-buffer buf
        (markdown-mode)
        (goto-char (point-min)))))

  (map! :map org-mode-map
        :localleader
        (:prefix ("e" . "export / preview")
                 "d" #'org-export-dispatch
                 "h" #'andres/org-export-html-preview
                 "p" #'andres/org-export-pdf-preview
                 "m" #'andres/org-export-md-preview
                 "x" (cmd! (org-pandoc-export-to-docx))
                 "o" (cmd! (org-pandoc-export-to-odt))
                 "e" (cmd! (org-pandoc-export-to-epub)))))


;; Reveal.js presentations
;; I use org-re-reveal to make presentations. The functions below help me improve my workflow by automatically exporting the slides whenever I save the file, refreshing the presentation in my browser, and moving it to the slide where the cursor was when I saved the file. This helps keeping a “live” rendering of the presentation next to my Emacs window.

;; The first function is a modified version of the org-num--number-region function of the org-num package, but modified to only return the numbering of the innermost headline in which the cursor is currently placed.

(defun zz/org-current-headline-number ()
  "Get the numbering of the innermost headline which contains the
cursor. Returns nil if the cursor is above the first level-1
headline, or at the very end of the file. Does not count
headlines tagged with :noexport:"
  (require 'org-num)
  (let ((org-num--numbering nil)
        (original-point (point)))
    (save-mark-and-excursion
      (let ((new nil))
        (org-map-entries
         (lambda ()
           (when (org-at-heading-p)
             (let* ((level (nth 1 (org-heading-components)))
                    (numbering (org-num--current-numbering level nil)))
               (let* ((current-subtree (save-excursion (org-element-at-point)))
                      (point-in-subtree
                       (<= (org-element-property :begin current-subtree)
                           original-point
                           (1- (org-element-property :end current-subtree)))))
                 ;; Get numbering to current headline if the cursor is in it.
                 (when point-in-subtree (push numbering
                                              new))))))
         "-noexport")
        ;; New contains all the trees that contain the cursor (i.e. the
        ;; innermost and all its parents), so we only return the innermost one.
        ;; We reverse its order to make it more readable.
        (reverse (car new))))))

;; The zz/refresh-reveal-prez function makes use of the above to perform the presentation export, refresh and update. You can use it by adding an after-save hook like this (add at the end of the file):
;; * Local variables :ARCHIVE:noexport:
;; # Local variables:
;; # eval: (add-hook! after-save :append :local (zz/refresh-reveal-prez))
;; # end:
;; macOS + Brave: export reveal.js, reload browser at current slide.
;; Activate via local variable: (add-hook! after-save :append :local (zz/refresh-reveal-prez))
(when IS-MAC
  (defun zz/refresh-reveal-prez ()
    (org-re-reveal-export-to-html)
    (let* ((slide-list (zz/org-current-headline-number))
           (slide-str (string-join (mapcar #'number-to-string slide-list) "-"))
           (file (concat (file-name-directory (buffer-file-name))
                         (org-export-output-file-name ".html" nil)))
           (uri (concat "file://" file "#/slide-" slide-str))
           (title (cadar (org-collect-keywords '("TITLE"))))
           (cmd (concat
  "osascript -e \"tell application \\\"Brave\\\" to repeat with W in windows
  set i to 0
  repeat with T in (tabs in W)
  set i to i + 1
  if title of T is \\\"" title "\\\" then
    reload T
    delay 0.1
    set URL of T to \\\"" uri "\\\"
    set (active tab index of W) to i
  end if
  end repeat
  end repeat\"")))
      (sleep-for 0.2)
      (call-process-shell-command cmd))))

;; Other exporters
;; ox-jira to export in Jira markup format.
(use-package! ox-jira
  :after org)

;; org-jira for full Jira integration - manage issues from Org mode.
;; (make-directory "~/.org-jira" 'ignore-if-exists)
;; (setq jiralib-url "https://jira.swisscom.com/")

;; org-special-block-extras to enable additional special block types and their corresponding exports (disabled for now).
(use-package! org-special-block-extras
  :after org
  :hook (org-mode . org-special-block-extras-mode))

;; Other Org stuff
;; Testing org-ol-tree.
;; (use-package! org-ol-tree
;;   :after org)

;; Programming Org
;; Trying out org-ml for easier access to Org objects.
(use-package! org-ml
  :after org)

;; I’m also testing org-ql for structured queries on Org documents.
(use-package! org-ql
  :after org)

;; This function returns a list of all the headings in the given file which have the given tags.
(defun zz/headings-with-tags (file tags)
  (string-join
   (org-ql-select file
     `(tags-local ,@tags)
     :action '(let ((title (org-get-heading 'no-tags 'no-todo)))
                (concat "- "
                        (org-link-make-string
                         (format "file:%s::*%s" file title)
                         title))))
   "\n"))

;; This function returns a list of all the headings in the given file which match the tags of the current heading.
(defun zz/headings-with-current-tags (file)
  (let ((tags (s-split ":" (cl-sixth (org-heading-components)) t)))
    (zz/headings-with-tags file tags)))

;; Coding

;; Tangle-on-save has revolutionized my literate programming workflow. It automatically runs org-babel-tangle upon saving any org-mode buffer, which means the resulting files will be automatically kept up to date. For a while I did this by manually adding org-babel-tangle to the after-save hook in Org mode, but now I use the org-auto-tangle package, which does this asynchronously and selectively for each Org file where it is desired.
(use-package! org-auto-tangle
  :defer t
  :hook (org-mode . org-auto-tangle-mode)
  :config
  (setq org-auto-tangle-default t))

;; Configure org babel languages
(after! org
  (org-babel-do-load-languages
   'org-babel-load-languages
   '((emacs-lisp . t)
     (mermaid . t)
     (python . t)
     (markdown . t))))

;; Some useful settings for LISP coding - smartparens-strict-mode to enforce parenthesis to match. I map M-( to enclose the next expression as in paredit using a custom function. Prefix argument can be used to indicate how many expressions to enclose instead of just 1. E.g. C-u 3 M-( will enclose the next 3 sexps.
(defun zz/sp-enclose-next-sexp (num)
  (interactive "p")
  (insert-parentheses (or num 1)))

(after! smartparens
  (add-hook! (clojure-mode
              emacs-lisp-mode
              lisp-mode
              cider-repl-mode
              racket-mode
              racket-repl-mode) :append #'smartparens-strict-mode)
  (add-hook! smartparens-mode :append #'sp-use-paredit-bindings)
  (map! :map (smartparens-mode-map smartparens-strict-mode-map)
        "M-(" #'zz/sp-enclose-next-sexp))


;; Adding keybindings for some useful functions:
;; find-function-at-point gets bound to C-c l g p (grouped together with other “go to” functions bound by Doom) and to C-c C-f (analog to the existing C-c f) for faster access.

(after! prog-mode
  (map! :map prog-mode-map "C-h C-f" #'find-function-at-point)
  (map! :map prog-mode-map
        :localleader
        :desc "Find function at point"
        "g p" #'find-function-at-point))


;; Some other languages I use.

;; CFEngine policy files. The cfengine3-mode package is included with Emacs, but I also install org-babel support.
(use-package! cfengine
  :defer t
  :commands cfengine3-mode
  :mode ("\\.cf\\'" . cfengine3-mode))

;; Graphviz for graph generation.
(use-package! graphviz-dot-mode)

;; Common LISP: uncomment the common-lisp module in init.el first, then enable:
;; (setf slynk:*use-dedicated-output-stream* nil)

;; Other tools
;; Miscellaneous packages

;; Dockerfile mode:
(add-to-list 'auto-mode-alist '("Dockerfile\\'" . dockerfile-mode))
(put 'dockerfile-image-name 'safe-local-variable #'stringp)

;; This prevents the docker command from producing ANSI sequences during the image build process, which results in a more readable output in the compilation buffer. From https://emacs.stackexchange.com/a/55340/11843:
(defun plain-pipe-for-process () (setq-local process-connection-type nil))
(add-hook 'compilation-mode-hook 'plain-pipe-for-process)

;; Use Emacs Everywhere!
(use-package! emacs-everywhere
  :config
  (setq emacs-everywhere-major-mode-function #'org-mode))

;; Trying out Magit’s multi-repository abilities. This stays in sync with the git repo list used by my chain:summary-status Elvish shell function by reading the file every time magit-list-repositories is called, using defadvice!. I also customize the display to add the Status column.
(after! magit
  (setq zz/repolist
        "~/.elvish/package-data/elvish-themes/chain-summary-repos.json")
  (defadvice! +zz/load-magit-repositories ()
    :before #'magit-list-repositories
    (when (file-exists-p zz/repolist)
      (setq magit-repository-directories
            (seq-map (lambda (e) (cons e 0)) (json-read-file zz/repolist)))))
  (setq magit-repolist-columns
        '(("Name" 25 magit-repolist-column-ident nil)
          ("Status" 7 magit-repolist-column-flag nil)
          ("B<U" 3 magit-repolist-column-unpulled-from-upstream
           ((:right-align t)
            (:help-echo "Upstream changes not in branch")))
          ("B>U" 3 magit-repolist-column-unpushed-to-upstream
           ((:right-align t)
            (:help-echo "Local changes not in upstream")))
          ("Path" 99 magit-repolist-column-path nil))))


;; I prefer to use the GPG graphical PIN entry utility. This is achieved by setting epg-pinentry-mode (epa-pinentry-mode before Emacs 27) to nil instead of the default 'loopback.
(after! epa
  (setq epg-pinentry-mode nil)
  (setq epa-file-encrypt-to '("aumana@gmail.com")))

;; I find iedit absolutely indispensable when coding. In short: when you hit Ctrl-;, all occurrences of the symbol under the cursor (or the current selection) are highlighted, and any changes you make on one of them will be automatically applied to all others. It’s great for renaming variables in code, but it needs to be used with care, as it has no idea of semantics, it’s a plain string replacement, so it can inadvertently modify unintended parts of the code.
(use-package! iedit
  :defer
  :config
  (set-face-background 'iedit-occurrence "Magenta")
  :bind
  ("C-;" . iedit-mode))

;; A useful macro (sometimes) for timing the execution of things. From StackOverflow.
(defmacro zz/measure-time (&rest body)
  "Measure the time it takes to evaluate BODY."
  `(let ((time (current-time)))
     ,@body
     (float-time (time-since time))))

;; I’m still not fully convinced of running a terminal inside Emacs, but vterm is much nicer than any of the previous terminal emulators, so I’m giving it a try. I configure it so that it runs my favorite shell. Vterm runs ZSH flawlessly!
(setq vterm-shell (or (executable-find "zsh") (executable-find "bash") "/bin/sh"))

;; Vterm adjustments
(setq vterm-environment '("TERM=xterm-256color"))
(set-language-environment "UTF-8")
(set-default-coding-systems 'utf-8)

;; Set vterm face to use the primary Nerd Font if in a GUI
(when (display-graphic-p)
  (custom-set-faces!
    '(vterm :family "JetBrainsMono Nerd Font Mono")))

;; open vterm in dired location
(after! vterm
  (setq vterm-buffer-name-string "vterm %s")

  ;; Ensure C-a and other leaders are sent to the terminal (fixes tmux leader issues)
  ;; We map C-a and other common tmux prefix combinations to pass through.
  (map! :map vterm-mode-map
        "C-a" #'vterm--self-insert
        "C-e" #'vterm--self-insert
        "C-n" #'vterm--self-insert
        "C-p" #'vterm--self-insert
        "C-d" #'vterm--self-insert
        "C-w" #'vterm--self-insert
        "C-l" #'vterm--self-insert
        "C-x" #'vterm--self-insert)


  ;; Modify the default vterm opening behavior
  (defadvice! +vterm-use-current-directory-a (fn &rest args)
    "Make vterm open in the directory of the current buffer."
    :around #'vterm
    (let ((default-directory (or (and (buffer-file-name)
                                      (file-name-directory (buffer-file-name)))
                                 (and (eq major-mode 'dired-mode)
                                      (dired-current-directory))
                                 default-directory)))
      (apply fn args)))

  ;; Also modify Doom's specific vterm functions
  (defadvice! +vterm-use-current-directory-b (fn &rest args)
    "Make Doom's vterm commands open in the directory of the current buffer."
    :around #'+vterm/here
    (let ((default-directory (or (and (buffer-file-name)
                                      (file-name-directory (buffer-file-name)))
                                 (and (eq major-mode 'dired-mode)
                                      (dired-current-directory))
                                 default-directory)))
      (apply fn args))))

(defun open-vterm-in-current-context ()
  "Open vterm in the context of the current buffer/window."
  (interactive)
  (when-let ((buf (current-buffer)))
    (with-current-buffer buf
      (call-interactively #'+vterm/here))))

(defun my-open-vterm-at-point ()
  "Open vterm in the directory of the currently selected window's buffer.
This function is designed to be called via `emacsclient -e`."
  (interactive)
  (let* ((selected-window (selected-window))
         ;; Ensure selected-window is not nil before trying to get its buffer
         (buffer-in-window (and selected-window (window-buffer selected-window)))
         dir)

    (when buffer-in-window
      (setq dir
            ;; Temporarily switch to the target buffer to evaluate its context
            (with-current-buffer buffer-in-window
              (cond ((buffer-file-name buffer-in-window)
                     (file-name-directory (buffer-file-name buffer-in-window)))
                    ((and (eq major-mode 'dired-mode)
                          (dired-current-directory))
                     (dired-current-directory))
                    (t default-directory)))))

    ;; Fallback to the server's default-directory if no specific directory was found
    (unless dir (setq dir default-directory))

    (message "Opening vterm in directory: %s" dir) ; For debugging, check *Messages* buffer

    ;; Now, crucially, set 'default-directory' for the vterm call itself
    (let ((default-directory dir))
      ;; Call the plain 'vterm' function, which should respect 'default-directory'.
      (vterm))))

;; multi-vterm
(use-package! multi-vterm
  :after vterm)

(use-package! unfill
  :defer t
  :bind
  ("M-q" . unfill-toggle))

(when IS-MAC
  (defun kdm/html2org-clipboard ()
    "Convert clipboard contents from HTML to Org and then paste (yank)."
    (interactive)
    (kill-new (shell-command-to-string "osascript -e 'the clipboard as \"HTML\"' | perl -ne 'print chr foreach unpack(\"C*\",pack(\"H*\",substr($_,11,-3)))' | pandoc -f html -t json | pandoc -f json -t org --wrap=none"))
    (yank)
    (setcar org-emphasis-regexp-components " \t('\" {")
    (setcar (nthcdr 1 org-emphasis-regexp-components) "- \t.,: !?;'\")}\\"))

  (map! :localleader
        (:prefix ("H" . "HTML")
         :desc "Paste HTML to Org" "p" #'kdm/html2org-clipboard)))

;; Insert timestamp on the note heading automatically https://xiangji.me/2015/07/13/a-few-of-my-org-mode-customizations/
(defun insert-inactive-timestamp ()
  (interactive)
  (org-insert-time-stamp nil t t nil nil nil))
(add-hook 'org-insert-heading-hook 'insert-inactive-timestamp)



;; ;;
;; ;;
;; ;;End of Org Config
;; ;;
;; ;;

;;
;; Clojure development environment config
;;

;; Configure lsp (Language Server Protocol)
(after! lsp-mode
  (setq lsp-clojure-custom-server-command '("bash" "-c" "clojure-lsp")))
;; Configure CIDER
(after! cider
  (setq cider-shadow-cljs-command "npx shadow-cljs"))
;;
;; End of Clojure development environment config
;;

;;
;; Docker development environment config
;; NOTE: Similar functionality is built-in to Emacs from version 29 onwards, so perhaps you don't need this package any more.
;; (use-package! docker-tramp
;;   :config
;;   (setq docker-tramp-use-names t))
;;
;; Docker development environment config
;;

;;
;; Maximize the window upon startup.
(when (display-graphic-p)
  (setq initial-frame-alist '((top . 1) (left . 1) (width . 114) (height . 32))))
;;(add-to-list 'initial-frame-alist '(maximized))

;;I like ligatures, but some of the ones that get enabled by the (ligatures +extra) module don’t work in the font I use, or I don’t like them, so I disable them.

;; (plist-put! +ligatures-extra-symbols
;;   :and           nil
;;   :or            nil
;;   :for           nil
;;   :not           nil
;;   :true          nil
;;   :false         nil
;;   :int           nil
;;   :float         nil
;;   :str           nil
;;   :bool          nil
;;   :list          nil
;; )
;; (let ((ligatures-to-disable '(:true :false :int :float :str :bool :list :and :or :for :not)))
;;   (dolist (sym ligatures-to-disable)
;;     (plist-put! +ligatures-extra-symbols sym nil)))

;; Enable showing a word count in the modeline. This is only shown for the modes listed in doom-modeline-continuous-word-count-modes (Markdown, GFM and Org by default).

(setq doom-modeline-enable-word-count t)

;; configuration markdown mode
(after! markdown-mode
  ;; insert ```mermaid, not ``` mermaid, when wrapping a region (SPC m i C)
  (setq markdown-spaces-after-code-fence 0)
  (map! :map markdown-mode-map
        :localleader
        :desc "Preview Mermaid" "m" #'markdown-mermaid-preview
        :desc "Preview file (HTML)" "P" #'zz/markdown-preview-html))

;; Whole-buffer preview: mmdc turns ```mermaid blocks into SVGs, pandoc builds one
;; self-contained HTML page, then it opens in the browser.
(defun zz/markdown-preview-html ()
  "Render the current Markdown buffer, Mermaid diagrams included, to HTML and open it."
  (interactive)
  (let* ((dir (make-temp-file "md-preview-" t))
         (src (expand-file-name "src.md" dir))
         (out (expand-file-name "out.md" dir))
         (html (expand-file-name "preview.html" dir))
         (q #'shell-quote-argument))
    (write-region nil nil src nil 'silent) ; buffer contents, so unsaved edits show too
    (message "Rendering Markdown preview...")
    (make-process
     :name "md-preview" :buffer (get-buffer-create "*md-preview*")
     :command (list shell-file-name shell-command-switch
                    (format "mmdc -q -i %s -o %s -e svg && pandoc %s -s --embed-resources --resource-path=%s --metadata pagetitle=%s -o %s"
                            (funcall q src) (funcall q out) (funcall q out)
                            (funcall q (concat dir path-separator default-directory))
                            (funcall q (buffer-name)) (funcall q html)))
     :sentinel (lambda (proc _event)
                 (when (memq (process-status proc) '(exit signal))
                   (if (and (zerop (process-exit-status proc)) (file-exists-p html))
                       (browse-url-of-file html)
                     (pop-to-buffer "*md-preview*")
                     (message "Markdown preview failed, see *md-preview*")))))))

;; mermaid-mode for .mmd files (C-c C-c compiles via mmdc)
(use-package! mermaid-mode
  :mode "\\.mmd\\'")


;; begin of configuration of GPTEL
;;

(use-package! gptel
  :defer t
  :config
  ;; OpenRouter (pay-per-use, small allowance): cheap models only.
  ;; Key lives in ~/.authinfo.gpg:  machine openrouter.ai login apikey password sk-or-...
  (setq gptel-backend
        (gptel-make-openai "OpenRouter"
          :host "openrouter.ai"
          :endpoint "/api/v1/chat/completions"
          :stream t
          :key (lambda () (auth-source-pick-first-password :host "openrouter.ai"))
          :models '(anthropic/claude-haiku-5.5
                    deepseek/deepseek-v4.1-flash
                    qwen/qwen3-coder-next)))
  (setq gptel-model 'anthropic/claude-haiku-5.5))
;;
;;
;;end of configuration of gptel
;;



;; Whenever you reconfigure a package, make sure to wrap your config in an
;; `after!' block, otherwise Doom's defaults may override your settings. E.g.
;;
;;   (after! PACKAGE
;;     (setq x y))
;;
;; The exceptions to this rule:
;;
;;   - Setting file/directory variables (like `org-directory')
;;   - Setting variables which explicitly tell you to set them before their
;;     package is loaded (see 'C-h v VARIABLE' to look up their documentation).
;;   - Setting doom variables (which start with 'doom-' or '+').
;;
;; Here are some additional functions/macros that will help you configure Doom.
;;
;; - `load!' for loading external *.el files relative to this one
;; - `use-package!' for configuring packages
;; - `after!' for running code after a package has loaded
;; - `add-load-path!' for adding directories to the `load-path', relative to
;;   this file. Emacs searches the `load-path' when you load packages with
;;   `require' or `use-package'.
;; - `map!' for binding new keys
;;
;; To get information about any of these functions/macros, move the cursor over
;; the highlighted symbol at press 'K' (non-evil users must press 'C-c c k').
;; This will open documentation for it, including demos of how they are used.
;; Alternatively, use `C-h o' to look up a symbol (functions, variables, faces,
;; etc).
;;
;; You can also try 'gd' (or 'C-c c d') to jump to their definition and see how
;; they are implemented.
