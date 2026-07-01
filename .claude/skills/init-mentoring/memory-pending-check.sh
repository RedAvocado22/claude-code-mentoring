#!/usr/bin/env bash
# UserPromptSubmit hook: consumes whatever memory-filter-worker.sh (running
# in the background since the last Stop) left in the pending file, and
# surfaces it as additionalContext for this prompt. Read-once — the file is
# deleted after being read, so a reminder never fires twice.
#
# If the background worker hasn't finished yet (user replied faster than
# the ~5-35s Haiku call), there's simply nothing here yet — best-effort,
# not guaranteed-immediate. It'll catch up on a later turn instead of ever
# blocking the user.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

INPUT=$(cat)
PROJECT_DIR=$(echo "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)
[ -z "$PROJECT_DIR" ] && exit 0

PENDING_FILE="$PROJECT_DIR/.claude/hooks/.memory-pending.json"
[ ! -f "$PENDING_FILE" ] && exit 0

cat "$PENDING_FILE" 2>/dev/null
rm -f "$PENDING_FILE"

exit 0
