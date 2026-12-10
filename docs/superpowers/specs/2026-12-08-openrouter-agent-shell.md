# OpenRouter agent-shell command

## Goal
Provide `M-x my/agent-shell-openrouter` using installed Qwen Code 0.13.0 and
agent-shell 0.50.1 with `deepseek/deepseek-v4.1-flash-1017` on OpenRouter.
Keep the existing Qwen OAuth command and all other agents unchanged.

## User story
Start an agentic DeepSeek session from Emacs using the existing encrypted
OpenRouter auth-source entry, without changing subscription-backed sessions.

## Scope and acceptance
- A separate interactive command creates a distinct OpenRouter buffer/config.
- Offline checks: command availability, exact model/endpoint/auth arguments,
  deferred client callback, missing-key error, unchanged Qwen globals.
- Integration: start ACP session in running Emacs and obtain a short model reply.
- No dependency upgrades, global credentials, API keys in argv, or OAuth changes.
- No unrelated edits or staging of pre-existing changes.

## Runtime observation
Agent-shell buffer shows connection/authentication/model errors and responses.
Use `M-x agent-shell-view-acp-logs` only for diagnosis; logs can contain prompts
and responses. Do not enable API request logging or record credentials.
Record test results and any blocked verification in tasks/todo.md.
