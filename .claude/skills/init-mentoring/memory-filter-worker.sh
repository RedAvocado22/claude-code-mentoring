#!/usr/bin/env bash
# Background worker, launched detached by memory-filter.sh (the Stop hook
# trigger) — never invoked directly by Claude Code. Does the actual (slow)
# work: runs a cheap/fast model (Haiku) in a separate process so the check
# never pollutes the main session's context — a NO verdict leaves zero
# trace anywhere. A YES verdict is written to a pending file that
# memory-pending-check.sh (a UserPromptSubmit hook) picks up and surfaces
# on the user's next message, instead of blocking the current turn.
#
# Fails open on purpose: any missing dependency or parse error just exits 0
# silently. This must never be the reason a session breaks.
set -uo pipefail

FILTER_MODEL="claude-haiku-4-5-20251001"
TRANSCRIPT_PATH="${1:-}"
PROJECT_DIR="${2:-}"
PENDING_FILE="$PROJECT_DIR/.claude/hooks/.memory-pending.json"

command -v jq >/dev/null 2>&1 || exit 0
command -v claude >/dev/null 2>&1 || exit 0

[ -z "$TRANSCRIPT_PATH" ] && exit 0
[ -z "$PROJECT_DIR" ] && exit 0
[ ! -f "$TRANSCRIPT_PATH" ] && exit 0

# The actual "last turn" = the most recent real user message, plus every
# bit of assistant narration since then. A wide stretch of raw lines near
# the end is often pure tool_use/tool_result with no text (heavy tool-use
# turns), so this finds the last USER entry first and takes everything from
# there forward — not just a positional slice, which can land entirely on
# assistant status blurbs and miss what the user actually asked.
LAST_TURN=$(tail -n 400 "$TRANSCRIPT_PATH" 2>/dev/null | jq -rs '
  [.[] | select(.type == "user" or .type == "assistant")
       | (.type) as $t
       | (.message.content // [])
       | (if type == "string" then [{"type":"text","text":.}] else . end)
       | map(select(.type == "text") | .text)
       | join("\n")
       | select(length > 0)
       | {type: $t, text: .}
  ] as $entries
  | ($entries | to_entries | map(select(.value.type == "user")) | last | .key // 0) as $idx
  | $entries[$idx:]
  | map("\(.type): \(.text)")
  | join("\n---\n")
' 2>/dev/null)

[ -z "${LAST_TURN:-}" ] && exit 0

RUBRIC='You are a cheap filter for an AI mentor'"'"'s memory system.
Read the conversation turn below and decide whether it falls into one of these
4 categories:

1. DECISION - a technical decision or trade-off that was just settled
2. FEEDBACK - the user corrected the AI'"'"'s approach, or confirmed an unusual
   approach was right
3. PROGRESS - a new fact about the status of a service/module/task
4. PATTERN - the user independently recognized a correct pattern or insight,
   without the AI suggesting it first

If NONE apply (chit-chat, a purely informational question, banter that does
not lead to any decision) - reply with exactly one word: NO

If ONE applies - reply in exactly this format: YES: <category> - <one-line
summary, under 30 words, same language as the conversation>

Reply only in one of these two formats. No explanation, no markdown.'

# Piped via stdin, not interpolated into a shell argument — the transcript
# text is untrusted conversation content and must never be re-parsed as
# shell syntax (backticks/$() inside a double-quoted argument would still be
# literal here, but stdin keeps this robust regardless of size or content).
RESULT=$(printf '%s\n\n---\n%s' "$RUBRIC" "$LAST_TURN" | timeout 45 claude -p --model "$FILTER_MODEL" 2>/dev/null)

[ -z "${RESULT:-}" ] && exit 0

if [[ "$RESULT" == YES:* ]]; then
  SUMMARY="${RESULT#YES: }"
  mkdir -p "$(dirname "$PENDING_FILE")"
  jq -n --arg ctx "Memory filter flagged a recent turn as save-worthy: ${SUMMARY}. Check ./memory/ (mentoring_rules.md -> SESSION UPDATE PROTOCOL) and persist it if appropriate, using the established file/format." \
    '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $ctx}}' \
    > "$PENDING_FILE.tmp" && mv "$PENDING_FILE.tmp" "$PENDING_FILE"
fi

exit 0
