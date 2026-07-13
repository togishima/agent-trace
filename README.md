# agent-trace

**Session visibility & file-conflict warnings for parallel AI coding agents.**

[日本語版 README](README.ja.md)

When you run multiple AI coding agents (Claude Code, Codex, Gemini CLI, …) on
the same project in parallel, they occasionally clobber each other's edits.
agent-trace makes each session visible to the others:

- **Session registry** — each session registers itself (agent, branch, intent)
  when it starts
- **Edit footprint** — every file edit is recorded per session
- **Conflict warnings** — before a session edits a file that another *active*
  session recently touched, a warning is injected into its context
- **Status view** — `agent-trace status` shows who is working on what, right now

It is deliberately boring technology: **bash + SQLite (WAL mode), no daemon,
no network, no MCP server**. Integration with Claude Code is pure hooks, so it
costs zero context tokens until something is actually worth saying.

agent-trace pairs well with [agmsg](https://github.com/fujibee/agmsg), which
handles the *messaging* side (agents talking to each other). agent-trace
handles the *awareness* side (who is editing what). Conflict warnings suggest
coordinating via agmsg when it is installed.

## Requirements

- `bash` and `sqlite3` ≥ 3.38 (both ship with macOS; most Linux distros have them)

## Install

```bash
git clone https://github.com/togishima/agent-trace.git
cd agent-trace
./install.sh
```

This will:

1. Copy the CLI to `~/.agents/agent-trace/bin/agent-trace`
   (and symlink it into `~/.local/bin` if that exists)
2. Merge five hooks into `~/.claude/settings.json` (a timestamped backup is
   made first; skipped if agent-trace hooks are already present)
3. Install the `/agent-trace` command for Claude Code

Restart your Claude Code sessions afterwards so the hooks take effect.

## How it works

| Hook | What it does |
|------|--------------|
| `SessionStart` | registers the session; tells it about other active sessions in the same project |
| `UserPromptSubmit` | captures the first prompt as the session's "intent" |
| `PreToolUse` (Edit/Write) | warns if another active session recently edited the same file |
| `PostToolUse` (Edit/Write) | records the edit |
| `SessionEnd` | marks the session ended |

All state lives in `~/.agents/agent-trace/trace.db` (SQLite, WAL mode —
multiple readers, safe concurrent writers). Sessions idle for 6 hours stop
counting as active (configurable via `AGENT_TRACE_ACTIVE_TTL`).

A conflict warning looks like this, injected into the editing session's context:

```
agent-trace WARNING: another active session is editing /path/src/auth.ts:
- [a1b2c3d4] claude-code (branch: feat/login) edited it 12 min ago — intent: refactor the auth module
Your edit may conflict with theirs. Consider coordinating (e.g. via agmsg) or
checking the file state carefully before and after editing.
```

## CLI

```
agent-trace status [--all|--project DIR]   show active sessions and what they edit
agent-trace files [FILE]                   who touched FILE / list conflict hotspots
agent-trace prune [DAYS]                   delete records older than DAYS (default 7)
```

### Generic API (Codex, Gemini CLI, scripts, …)

Any agent that can run shell commands can participate — no hooks required:

```
agent-trace register --session ID [--agent NAME] [--project DIR] [--intent TEXT]
agent-trace touch    --session ID --file PATH [--op OP]
agent-trace check    --file PATH [--session ID]
agent-trace end      --session ID
```

See [docs/codex.md](docs/codex.md) for the recommended Codex CLI setup via
`AGENTS.md` instructions.

## Configuration

| Env var | Default | Meaning |
|---------|---------|---------|
| `AGENT_TRACE_HOME` | `~/.agents/agent-trace` | data directory |
| `AGENT_TRACE_AGENT` | `claude-code` | agent label recorded for sessions |
| `AGENT_TRACE_ACTIVE_TTL` | `21600` (6h) | seconds of inactivity before a session stops counting as active |

## Limitations

- Conflict detection matches **absolute paths**, so two sessions editing the
  same logical file in *different git worktrees* are not flagged — that
  scenario is already git's job to merge, and worktree separation is the
  recommended way to run parallel sessions in the first place.
- Warnings are advisory (context injection), not blocking. The editing agent
  decides what to do with them.

## Tests

```bash
tests/run.sh
```

## License

[MIT](LICENSE)
