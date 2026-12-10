# Lessons — Doom config

## agent-shell + pi-acp

- `pi-acp` owns slash commands, not agent-shell. Only these are interpreted:
  `/compact /autocompact /export /session /name /steering /follow-up /changelog`
  (plus `~/.pi/agent/prompts/*.md` and `<cwd>/.pi/prompts/*.md`, which are
  expanded into prompt text). Everything else (`/model`, `/help`, `/new`, …)
  reaches the model as literal text — pi's command interpreter lives in its TUI,
  not in `pi --mode rpc`.
- Model switching from the shell: `C-c C-v` (`agent-shell-set-session-model`).
  It reads `:session :models` (459 entries from pi-acp `models.availableModels`);
  `session/set_model` is translated to `session/set_config_option` by
  `zz/agent-shell-pi-request-decorator` because pi-acp answers `session/set_model`
  with `-32601`.
- Any agent output appended after the initial prompt leaves the buffer read-only
  and untypeable. Test: read-only text between `comint-last-prompt` and `point-max`
  (the prompt itself is read-only but `rear-nonsticky`, so "tail is read-only" is
  the wrong predicate and loops). `agent-shell-mode-hook` is bound to nil during
  `agent-shell--start`, so hook into `agent-shell--emit-event` instead.

## General

- Verify against the installed package sources and the live process, not assumptions
  about the protocol: 15 minutes of ACP traffic logging beat any amount of guessing.

## Default models (2026-12-09)

- pi's own default lives in `~/.pi/agent/settings.json` (`defaultProvider` +
  bare `defaultModel`, e.g. `openrouter` / `~deepseek/deepseek-flash-latest`).
  agent-shell's Pi default is separate: `zz/agent-shell-pi-default-model-id`,
  full `provider/id` form (`openrouter/~deepseek/deepseek-flash-latest`).
- Editing that `defvar` and reloading does nothing — `defvar` never rebinds an
  existing value. Use `M-x setq` on it or restart Emacs after changing it.
- A *running* pi process holds settings in memory and may write its whole copy
  back, reverting a settings.json edit made behind its back. Restart pi after
  editing.
