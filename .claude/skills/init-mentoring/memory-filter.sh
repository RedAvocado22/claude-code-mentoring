#!/usr/bin/env bash
# Stop hook trigger. Stop hooks are synchronous — Claude Code waits for this
# script to exit before ending the turn — so this file does almost nothing:
# it hands off to memory-filter-worker.sh as a detached background process
# and returns immediately. The worker does the actual (slow, ~5-35s) Haiku
# call without adding any of that latency to the user's turn.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

INPUT=$(cat)
TRANSCRIPT_PATH=$(echo "$INPUT" | jq -r '.transcript_path // empty' 2>/dev/null)
PROJECT_DIR=$(echo "$INPUT" | jq -r '.cwd // empty' 2>/dev/null)

[ -z "$TRANSCRIPT_PATH" ] && exit 0
[ -z "$PROJECT_DIR" ] && exit 0

nohup bash "$SCRIPT_DIR/memory-filter-worker.sh" "$TRANSCRIPT_PATH" "$PROJECT_DIR" \
  >/dev/null 2>&1 &
disown

exit 0
