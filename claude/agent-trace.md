---
description: 並列AIエージェントセッションの状況とファイル競合を表示
allowed-tools: Bash(__BIN__:*)
---

Run `__BIN__ status --all` and `__BIN__ files` (conflict hotspots), then summarize for the user:

- Which sessions are active (agent, branch, intent, last activity)
- Which files each session has been editing
- Any files touched by 2+ active sessions — flag these as conflict risks

If the user passed arguments, interpret them:
- `$ARGUMENTS` containing a file path → run `__BIN__ files <path>` to show who touched it
- "prune" → run `__BIN__ prune`

Keep the summary short. If another session is editing files this session also needs, suggest coordinating with that session before proceeding.
