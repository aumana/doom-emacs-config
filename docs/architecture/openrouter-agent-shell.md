# OpenRouter agent-shell architecture and spec

Existing: config.el loads modules and configures Qwen OAuth; gptel already reads
the OpenRouter key through auth-source. agent-shell 0.50.1 does not accept
`:openai-api-key` in its Qwen authentication constructor.

New flow: interactive command -> Qwen-derived config with distinct identity ->
custom client callback -> auth-source secret lookup -> Qwen ACP process using
OpenAI-compatible auth -> OpenRouter -> selected DeepSeek model.

The custom callback explicitly sets `--auth-type openai`, `--model` and
`--openai-base-url`; the key is passed only as `OPENAI_API_KEY` in the child
environment. Retrieve the key on each client creation, including restarts.
Disable the Qwen OAuth authentication callback for this config only. Do not
depend on temporary dynamic bindings surviving asynchronous initialization.
Missing/empty credentials produce a user-error before starting a process.
Existing Qwen globals and saved Qwen settings must remain unchanged.

| File | Change |
| --- | --- |
| modules/openrouter-agent-shell.el | Separate interactive command and client callback |
| config.el | Load the new module beside existing agent configuration |
| tasks/todo.md | Plan and verification evidence |

No package upgrade or Doom sync is required. Load the module in the running
Emacs after offline validation. Keep logs off by default; inspect agent-shell
errors and ACP logs only as needed, never print the credential.
