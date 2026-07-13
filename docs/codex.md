# Using agent-trace with Codex CLI (and other agents)

agent-trace's Claude Code integration is hook-based, but the CLI has a generic
API that any agent able to run shell commands can use. For OpenAI Codex CLI,
the recommended setup is an `AGENTS.md` instruction block.

## 1. Install the CLI

Run `./install.sh` (the Claude Code hook portion is skipped automatically if
you don't use Claude Code — it only touches `~/.claude` if it exists).
The CLI lands at `~/.agents/agent-trace/bin/agent-trace` and is symlinked to
`~/.local/bin/agent-trace` when that directory exists.

## 2. Add instructions to AGENTS.md

Add this to your project's `AGENTS.md` (or `~/.codex/AGENTS.md` for global use):

```markdown
## Session coordination (agent-trace)

Multiple AI agents may work on this project in parallel. Use `agent-trace`
to stay visible and avoid edit conflicts:

1. At the start of the session, register yourself (pick a stable session id,
   e.g. `codex-$(date +%Y%m%d-%H%M%S)` generated once and reused):
   `agent-trace register --session <ID> --agent codex --intent "<one-line task summary>"`
2. BEFORE editing any file, check for conflicts:
   `agent-trace check --session <ID> --file <path>`
   If it prints anything, another active session recently edited that file —
   proceed carefully or coordinate first (via agmsg if installed).
3. AFTER editing a file, record it:
   `agent-trace touch --session <ID> --file <path>`
4. To see the whole picture: `agent-trace status --all`
```

## 3. Notes

- All state lives in a local SQLite DB (`~/.agents/agent-trace/trace.db`,
  WAL mode) — no daemon, no network.
- `AGENT_TRACE_AGENT=codex` can be exported instead of passing `--agent`.
- Sessions idle for 6h (configurable via `AGENT_TRACE_ACTIVE_TTL`) stop
  counting as "active" and no longer trigger warnings.
