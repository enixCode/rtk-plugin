#!/usr/bin/env bash
# End-to-end smoke test with the real RTK binary, shared by validate.yml and
# upstream-watch.yml: bootstrap the pinned release into a throwaway DATA dir,
# then check dispatch.mjs rewrites through `rtk hook claude` and passes through
# everything else. Needs node, jq and network access to github.com.
set -euo pipefail
cd "$(dirname "$0")/.."
export CLAUDE_PLUGIN_DATA="$(mktemp -d)"
rm -f bin/rtk bin/rtk.exe

hook() { jq -n --arg c "$1" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' | node bin/dispatch.mjs; }
expect_rewrite() {
  local got
  got=$(hook "$1" | jq -r '.hookSpecificOutput.updatedInput.command // empty')
  [ "$got" = "$2" ] || { echo "FAIL rewrite: '$1' gave '$got', expected '$2'"; exit 1; }
  echo "ok: '$1' -> '$2'"
}
expect_pass() {
  local out
  out=$(printf '%s' "$1" | node bin/dispatch.mjs)
  [ -z "$out" ] || { echo "FAIL passthrough: '$1' gave '$out'"; exit 1; }
  echo "ok: passthrough '$1'"
}

# No binary yet: everything passes through.
expect_pass '{"tool_input":{"command":"git status"}}'

node scripts/bootstrap-rtk.mjs
[ -e bin/rtk ] || [ -e bin/rtk.exe ] || { echo "FAIL: binary not published to bin/"; exit 1; }

expect_rewrite "git status" "rtk git status"
expect_rewrite "cd sub && git log -5 2>&1" "cd sub && rtk git log -5 2>&1"
expect_rewrite "cat README.md" "rtk read README.md"
expect_pass '{"tool_input":{"command":"whoami"}}'
expect_pass '{"tool_input":{"command":"rtk git status"}}'
expect_pass 'garbage'

# The rewritten command must resolve through the plugin's bin/ on PATH.
PATH="$PWD/bin:$PATH" rtk --version
