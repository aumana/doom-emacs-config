# Mermaid support in Doom Emacs — plan

## OpenRouter agent-shell (2026-12-08)
- [x] Inspect installed APIs, existing auth-source configuration, and Qwen CLI.
- [x] Confirm exact model ID in OpenRouter public catalog and document design.
- [x] Implement in `config.el` (advice on `agent-shell-pi-*`) instead of a separate Qwen module.
- [x] Verify running-Emacs ACP connection/model response.
- [x] Record results; preserve existing edits.

### OpenRouter review (verified 2026-12-09)
Approach used: Pi + `pi-acp` 0.0.35, model id `openrouter/anthropic/claude-haiku-5.5`
(the requested `deepseek/deepseek-v4.1-flash-1017` does not exist in
`~/.pi/agent/models-store.json`; catalog has `anthropic/claude-haiku-5.5`).

Evidence:
- `pi --model openrouter/anthropic/claude-haiku-5.5 -p ...` with `OPENROUTER_API_KEY` -> `PONG`.
- Raw ACP probe: `session/set_model` -> `-32601 Method not found`; `session/set_config_option`
  with `configId=model` -> switches to openrouter model, prompt -> `PONG`. So the
  request decorator translating `set_model` is required, not optional.
- In running daemon: client env has `OPENROUTER_API_KEY` (key absent from argv),
  decorator present, `:default-model-id` advises to the openrouter id.
- Live agent-shell: session created, `:model "openrouter/anthropic/claude-haiku-5.5"`,
  `:set-model t`, prompt `Reply with exactly: PONG` -> `PONG` in buffer.

The earlier `modules/openrouter-agent-shell.el` track was never implemented;
`docs/superpowers/specs/2026-12-08-openrouter-agent-shell.md` describes it and is
now superseded by the Pi-based approach in `config.el`.

### Pi shell rejects input (fixed 2026-12-09)
Symptom: `shell-maker-submit: Text is read-only` / `funcall-interactively: Text is read-only`
on every keystroke in a Pi agent-shell buffer.

Cause: `pi-acp` 0.0.35 sends its startup banner (Context/Skills/Extensions listing)
as a `session/update` `agent_message_chunk` via `sendStartupInfoIfPending()` right
after `session/new`. agent-shell 0.50.1 appends that chunk after the initial prompt,
so the buffer ends in read-only `output` text and the input area is gone. Verified:
point-max had `read-only t front-sticky (read-only)`, no `Pi> ` at end; Qwen/Gemini
buffers end with their prompt and stay editable.

Fix in `config.el` (`zz/agent-shell-pi-ensure-input-area`): when a Pi shell is idle and
read-only output sits past `comint-last-prompt`, re-run `shell-maker-finish-output` to
append a fresh prompt. Triggered from around-advice on `agent-shell--emit-event`
for `init-finished`/`prompt-ready` (0.5s and 3s after, since the banner races init).
A hook on `agent-shell-mode-hook` does not work: `agent-shell--start` binds it to nil.

Evidence: fresh Pi shell -> `:model "openrouter/anthropic/claude-haiku-5.5"`, tail `Pi> `,
insertion OK; simulated typing + `shell-maker-submit` -> reply `OK`, new `Pi> ` prompt,
still editable.

## Findings (2026-10-20, Ubuntu laptop)
- Already in `packages.el`: `ob-mermaid`, `markdown-mermaid` (both cloned in straight).
- `mmdc` 12.0.0 at `/home/linuxbrew/.linuxbrew/bin/mmdc`; test render `graph TD; A-->B` -> PNG OK.
- Bug: `config.el:939` hardcodes macOS path `/Users/aua/.nvm/.../mmdc`, overriding `"mmdc"` set at `config.el:397`. Babel mermaid blocks fail on Linux.
- `init.el` `+mermaid` flags on `markdown` and `org` are no-ops (Doom modules have no such flag).
- No `mermaid-mode`: `.mmd` files get no highlighting / compile command.
- Side note (not in scope): `init.el` `+draganddrop` is a typo; Doom flag is `+dragndrop`.

## Steps
- [x] 1. `config.el`: delete hardcoded macOS line 939; keep single `(setq ob-mermaid-cli-path "mmdc")` (PATH-resolved, works macOS + Linux).
      verify: `doom doctor` clean; `C-c C-c` on `#+begin_src mermaid :file /tmp/t.png` produces image.
- [x] 2. `packages.el`: add `(package! mermaid-mode)`; `config.el`: `(use-package! mermaid-mode :mode "\\.mmd\\'")`.
      verify: open `t.mmd`, mode line shows Mermaid, `C-c C-c` compiles.
- [x] 3. `init.el`: drop dead `+mermaid` flags (cosmetic, avoids confusion).
- [x] 4. `doom sync`, restart Emacs.
- [x] 5. Check markdown preview: `SPC m m` (`markdown-mermaid-preview`) in a `.md` with a ```mermaid fence.
- [x] 6. Commit in doom repo (branch + PR per workflow, or direct commit if you prefer for dotfiles).

## Optional (ask)
- Mermaid in org HTML/pandoc export (inline SVG via `:results file` already works for most exports).
- Make `emacs-everywhere`-style live preview — skipped, not requested.

## Review
- Markdown preview was broken by mmdc 12 (dropped `--width/--height`; markdown-mermaid passes them and shows empty PNG on failure). Fix: `npm i -g @mermaid-js/mermaid-cli@11` (11.17.0). Re-break risk on `npm update -g`.
- Verified in running daemon: org babel block -> PNG; `markdown-mermaid-preview` -> 1.5 KB PNG; `.mmd` opens in mermaid-mode, `mermaid-compile` -> PNG.
- Wrap region: select, `SPC m i C`, type `mermaid` (`markdown-insert-gfm-code-block`). `markdown-spaces-after-code-fence 0` gives ```mermaid.

## agent-shell leader menu (2026-12-09)
agent-shell defines no Doom leader keys (only `C-c C-*` buffer keys + an unbound
`agent-shell-help-menu` transient), which is why commands were only reachable via
`SPC :`. Added a `map!` block in `config.el` binding `SPC A` (free; `SPC a` is
embark-act) to start/toggle/new/fork/resume, model+mode selection, interrupt,
send dwim/file, insert file/shell output, copy session id, Pi and Claude Code
launchers, ACP logs, and the transient menu.
Verified all 20 keys resolve via `key-binding`; outside a shell they fail cleanly
with "Not in an agent-shell buffer".
A `:localleader` variant on `agent-shell-mode-map` does not register (`SPC m v`
stays nil) because evil's normal-state leader maps resolve before the mode map —
global leader is the working approach here.
