#!/usr/bin/env bash
# agent-trace installer
#  - copies the CLI to ~/.agents/agent-trace/bin/
#  - merges Claude Code hooks into ~/.claude/settings.json (with backup)
#  - installs the /agent-trace command for Claude Code
set -euo pipefail

REPO_DIR=$(cd "$(dirname "$0")" && pwd)
INSTALL_DIR="${AGENT_TRACE_HOME:-$HOME/.agents/agent-trace}"
BIN="$INSTALL_DIR/bin/agent-trace"
CLAUDE_DIR="$HOME/.claude"
SETTINGS="$CLAUDE_DIR/settings.json"

command -v sqlite3 >/dev/null || { echo "error: sqlite3 is required" >&2; exit 1; }

echo "agent-trace installer"
echo "─────────────────────"

# 1. CLI
mkdir -p "$INSTALL_DIR/bin"
cp "$REPO_DIR/bin/agent-trace" "$BIN"
chmod +x "$BIN"
echo "+ installed CLI to $BIN"

# Optional: symlink into ~/.local/bin if it exists and is on PATH
if [ -d "$HOME/.local/bin" ]; then
  ln -sf "$BIN" "$HOME/.local/bin/agent-trace"
  echo "+ symlinked to ~/.local/bin/agent-trace"
fi

# 2. Claude Code hooks
mkdir -p "$CLAUDE_DIR"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"

if grep -q 'agent-trace' "$SETTINGS"; then
  echo "= Claude Code hooks already present in $SETTINGS — skipping"
else
  cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"

  hook_entry() {  # $1=matcher(optional) $2=event
    if [ -n "$1" ]; then
      printf '{"matcher":"%s","hooks":[{"type":"command","command":"%s hook %s"}]}' "$1" "$BIN" "$2"
    else
      printf '{"hooks":[{"type":"command","command":"%s hook %s"}]}' "$BIN" "$2"
    fi
  }

  TMP=$(mktemp)
  cp "$SETTINGS" "$TMP"

  add_hook() {  # $1=event $2=entry-json
    # NOTE: multi-pair json_set does not compose edits in older SQLite (3.39):
    # a later pair can't see a key created by an earlier pair. Nest the calls.
    local out
    out=$(mktemp)
    sqlite3 -batch :memory: "SELECT json_insert(
        json_set(
          json_set(readfile('$TMP'),
            '\$.hooks', json(coalesce(json_extract(readfile('$TMP'), '\$.hooks'), '{}'))),
          '\$.hooks.$1', json(coalesce(json_extract(readfile('$TMP'), '\$.hooks.$1'), '[]'))),
        '\$.hooks.$1[#]', json('$2'));" > "$out"
    [ -s "$out" ] || { echo "error: hook merge produced empty output for $1" >&2; exit 1; }
    mv "$out" "$TMP"
  }

  EDIT_MATCHER='Edit|Write|MultiEdit|NotebookEdit'
  add_hook SessionStart     "$(hook_entry ''             session-start)"
  add_hook UserPromptSubmit "$(hook_entry ''             user-prompt)"
  add_hook PreToolUse       "$(hook_entry "$EDIT_MATCHER" pre-edit)"
  add_hook PostToolUse      "$(hook_entry "$EDIT_MATCHER" post-edit)"
  add_hook SessionEnd       "$(hook_entry ''             session-end)"

  # pretty-print via node if available (sqlite emits compact JSON)
  if command -v node >/dev/null; then
    node -e "const fs=require('fs');fs.writeFileSync(process.argv[1],JSON.stringify(JSON.parse(fs.readFileSync(process.argv[1],'utf8')),null,2)+'\n')" "$TMP"
  fi
  mv "$TMP" "$SETTINGS"
  echo "+ merged hooks into $SETTINGS (backup: $SETTINGS.bak.*)"
fi

# 3. /agent-trace command for Claude Code
mkdir -p "$CLAUDE_DIR/commands"
sed "s|__BIN__|$BIN|g" "$REPO_DIR/claude/agent-trace.md" > "$CLAUDE_DIR/commands/agent-trace.md"
echo "+ installed /agent-trace command to ~/.claude/commands/"

echo
echo "✓ agent-trace installed."
echo
echo "Next steps:"
echo "  1. Restart Claude Code sessions to activate the hooks"
echo "  2. Run 'agent-trace status' (or /agent-trace in Claude Code) to see active sessions"
echo "  3. For Codex / other agents, see docs/codex.md for the generic CLI integration"
