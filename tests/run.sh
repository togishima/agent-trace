#!/usr/bin/env bash
# agent-trace test suite — pure bash, no framework required.
set -uo pipefail

REPO_DIR=$(cd "$(dirname "$0")/.." && pwd)
BIN="$REPO_DIR/bin/agent-trace"
export AGENT_TRACE_HOME=$(mktemp -d "${TMPDIR:-/tmp}/agent-trace-test.XXXXXX")
trap 'rm -rf "$AGENT_TRACE_HOME"' EXIT

PASS=0; FAIL=0

check() {  # $1=description $2=actual $3=expected-substring
  if [[ "$2" == *"$3"* ]]; then
    PASS=$((PASS+1)); echo "ok: $1"
  else
    FAIL=$((FAIL+1)); echo "FAIL: $1"
    echo "  expected substring: $3"
    echo "  actual: $2"
  fi
}

check_empty() {  # $1=description $2=actual
  if [ -z "$2" ]; then
    PASS=$((PASS+1)); echo "ok: $1"
  else
    FAIL=$((FAIL+1)); echo "FAIL: $1 (expected empty output)"
    echo "  actual: $2"
  fi
}

hook() {  # $1=event  stdin=payload
  "$BIN" hook "$1"
}

PROJ="/tmp/example-project"

# --- session lifecycle via hooks -------------------------------------------

out=$(echo '{"session_id":"aaaa1111-1111","cwd":"'"$PROJ"'"}' | CLAUDE_PROJECT_DIR=$PROJ hook session-start)
check_empty "first session-start emits no context (no other sessions)" "$out"

echo '{"session_id":"aaaa1111-1111","cwd":"'"$PROJ"'","prompt":"認証モジュールのリファクタリング with '\''quotes'\'' and \"doubles\""}' | hook user-prompt

out=$(echo '{"session_id":"bbbb2222-2222","cwd":"'"$PROJ"'"}' | CLAUDE_PROJECT_DIR=$PROJ hook session-start)
check "second session-start sees the first session" "$out" "aaaa1111"
check "second session-start includes first session's intent" "$out" "認証モジュール"
check "session-start output is valid hook JSON" "$out" '"hookEventName":"SessionStart"'

# --- edit tracking & conflict warnings --------------------------------------

payload_edit() {  # $1=session $2=file
  printf '{"session_id":"%s","cwd":"%s","tool_name":"Edit","tool_input":{"file_path":"%s","old_string":"a","new_string":"b'\''s \\"tricky\\" content\\nline2"}}' "$1" "$PROJ" "$2"
}

out=$(payload_edit aaaa1111-1111 "$PROJ/src/auth.ts" | hook pre-edit)
check_empty "pre-edit with no prior touches emits nothing" "$out"

payload_edit aaaa1111-1111 "$PROJ/src/auth.ts" | hook post-edit

out=$(payload_edit bbbb2222-2222 "$PROJ/src/auth.ts" | hook pre-edit)
check "pre-edit warns about the other session's touch" "$out" "aaaa1111"
check "pre-edit warning names the file" "$out" "src/auth.ts"
check "pre-edit output is valid hook JSON" "$out" '"hookEventName":"PreToolUse"'

out=$(payload_edit aaaa1111-1111 "$PROJ/src/auth.ts" | hook pre-edit)
check_empty "pre-edit does not warn about your own touches" "$out"

# --- status / files ----------------------------------------------------------

out=$("$BIN" status --project "$PROJ")
check "status lists session a" "$out" "aaaa1111"
check "status lists session b" "$out" "bbbb2222"
check "status shows edited file" "$out" "src/auth.ts"

payload_edit bbbb2222-2222 "$PROJ/src/auth.ts" | hook post-edit
out=$("$BIN" files)
check "files (hotspots) lists file touched by 2 sessions" "$out" "2 active sessions"

out=$("$BIN" files "$PROJ/src/auth.ts")
check "files <path> shows touch history" "$out" "Edit"

# --- generic API (Codex path) ------------------------------------------------

"$BIN" register --session codex-1 --agent codex --project "$PROJ" --intent "fix tests" >/dev/null
out=$("$BIN" check --session codex-1 --file "$PROJ/src/auth.ts")
check "check sees other sessions' touches" "$out" "aaaa1111"
"$BIN" touch --session codex-1 --file "$PROJ/src/db.ts"
out=$("$BIN" check --session bbbb2222-2222 --file "$PROJ/src/db.ts")
check "hooks-world sees codex touches" "$out" "codex"

# --- session end -------------------------------------------------------------

echo '{"session_id":"aaaa1111-1111"}' | hook session-end
out=$(payload_edit bbbb2222-2222 "$PROJ/src/auth.ts" | hook pre-edit)
check_empty "ended sessions no longer trigger warnings (only codex-1 never touched auth.ts)" "$out"

out=$("$BIN" status --project "$PROJ")
if [[ "$out" == *"aaaa1111"* ]]; then
  FAIL=$((FAIL+1)); echo "FAIL: ended session still shown in status"
else
  PASS=$((PASS+1)); echo "ok: ended session dropped from status"
fi

# --- prune -------------------------------------------------------------------

out=$("$BIN" prune 0)
check "prune runs" "$out" "pruned"
out=$("$BIN" status --project "$PROJ")
check "prune with 0 days clears everything" "$out" "no active sessions"

# --- worktree-aware conflict detection ----------------------------------------

WT_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/agent-trace-wt.XXXXXX")
git init -q "$WT_ROOT/main"
git -C "$WT_ROOT/main" -c user.name=test -c user.email=test@example.com \
  commit -q --allow-empty -m init
git -C "$WT_ROOT/main" worktree add -q "$WT_ROOT/wt" -b wt-branch

payload_edit_at() {  # $1=session $2=cwd $3=file
  printf '{"session_id":"%s","cwd":"%s","tool_name":"Edit","tool_input":{"file_path":"%s"}}' "$1" "$2" "$3"
}

echo '{"session_id":"cccc3333-3333","cwd":"'"$WT_ROOT/main"'"}' \
  | CLAUDE_PROJECT_DIR="$WT_ROOT/main" hook session-start >/dev/null
out=$(echo '{"session_id":"dddd4444-4444","cwd":"'"$WT_ROOT/wt"'"}' \
  | CLAUDE_PROJECT_DIR="$WT_ROOT/wt" hook session-start)
check "session-start in a linked worktree sees the main-worktree session" "$out" "cccc3333"

payload_edit_at cccc3333-3333 "$WT_ROOT/main" "$WT_ROOT/main/src/auth.ts" | hook post-edit
out=$(payload_edit_at dddd4444-4444 "$WT_ROOT/wt" "$WT_ROOT/wt/src/auth.ts" | hook pre-edit)
check "pre-edit warns about the same file edited in another worktree" "$out" "cccc3333"
check "cross-worktree warning says it came from another worktree" "$out" "another worktree"
check "cross-worktree warning shows the other worktree's path" "$out" "$WT_ROOT/main/src/auth.ts"

out=$(payload_edit_at dddd4444-4444 "$WT_ROOT/wt" "$WT_ROOT/wt/src/other.ts" | hook pre-edit)
check_empty "a different file in the other worktree does not warn" "$out"

out=$(payload_edit_at cccc3333-3333 "$WT_ROOT/main" "$WT_ROOT/main/src/auth.ts" | hook pre-edit)
check_empty "your own touches in your own worktree still do not warn" "$out"

out=$("$BIN" status --project "$WT_ROOT/wt")
check "status --project in one worktree lists sessions from the other" "$out" "cccc3333"

payload_edit_at dddd4444-4444 "$WT_ROOT/wt" "$WT_ROOT/wt/src/auth.ts" | hook post-edit
out=$("$BIN" files)
check "hotspots merge the same relative path across worktrees" "$out" "2 active sessions"

out=$("$BIN" check --session dddd4444-4444 --file "$WT_ROOT/wt/src/auth.ts")
check "generic check matches across worktrees" "$out" "cccc3333"

git -C "$WT_ROOT/main" worktree remove --force "$WT_ROOT/wt" 2>/dev/null
rm -rf "$WT_ROOT"

echo
echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
