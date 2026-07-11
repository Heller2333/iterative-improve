#!/bin/bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

make_project() {
  local name="$1"
  local dir="$TMP_ROOT/$name"
  mkdir -p "$dir"
  git -C "$dir" init -q
  printf '%s\n' "$dir"
}

codex_project=$(make_project "codex-install")
mkdir -p "$codex_project/.codex"
cat > "$codex_project/.codex/hooks.json" <<'JSON'
{
  "hooks": {
    "UserPromptSubmit": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "echo existing-user-prompt-hook"
          }
        ]
      }
    ]
  }
}
JSON

(cd "$codex_project" && bash "$ROOT/install.sh" --target codex >/tmp/iig-codex-install.out)

[ -x "$codex_project/.codex/hooks/iterative-improve-gate.sh" ] || {
  echo "Expected Codex hook file to be installed and executable"
  exit 1
}

jq -e '
  .hooks.UserPromptSubmit
  | any(.[]?; any(.hooks[]?; .command == "echo existing-user-prompt-hook"))
' "$codex_project/.codex/hooks.json" >/dev/null || {
  echo "Expected existing Codex UserPromptSubmit hook to be preserved"
  cat "$codex_project/.codex/hooks.json"
  exit 1
}

jq -e '
  .hooks.UserPromptSubmit
  | any(.[]?; any(.hooks[]?; .command | contains(".codex/hooks/iterative-improve-gate.sh")))
' "$codex_project/.codex/hooks.json" >/dev/null || {
  echo "Expected Codex UserPromptSubmit hook to be added"
  cat "$codex_project/.codex/hooks.json"
  exit 1
}

jq -e '
  .hooks.PreToolUse
  | any(.matcher == "Bash|apply_patch|Edit|Write" and any(.hooks[]?; .command | contains(".codex/hooks/iterative-improve-gate.sh")))
' "$codex_project/.codex/hooks.json" >/dev/null || {
  echo "Expected Codex PreToolUse hook to be added"
  cat "$codex_project/.codex/hooks.json"
  exit 1
}

if jq -e '.hooks.PermissionRequest // empty' "$codex_project/.codex/hooks.json" >/dev/null; then
  echo "Codex installer must not generate PermissionRequest hooks"
  cat "$codex_project/.codex/hooks.json"
  exit 1
fi

[ ! -e "$codex_project/.claude/settings.json" ] || {
  echo "Codex-only install should not create Claude settings"
  exit 1
}

both_project=$(make_project "both-install")
mkdir -p "$both_project/.claude"
cat > "$both_project/.claude/settings.json" <<'JSON'
{
  "hooks": {
    "PermissionRequest": [
      {
        "matcher": "ExitPlanMode",
        "hooks": [
          {
            "type": "command",
            "command": "echo existing-permission-hook"
          }
        ]
      }
    ]
  }
}
JSON

(cd "$both_project" && bash "$ROOT/install.sh" --target both >/tmp/iig-both-install.out)

[ -x "$both_project/.claude/hooks/iterative-improve-gate.sh" ] || {
  echo "Expected Claude hook to be installed in both target"
  exit 1
}
[ -x "$both_project/.codex/hooks/iterative-improve-gate.sh" ] || {
  echo "Expected Codex hook to be installed in both target"
  exit 1
}

jq -e '
  .hooks.PermissionRequest
  | any(.[]?; any(.hooks[]?; .command == "echo existing-permission-hook"))
' "$both_project/.claude/settings.json" >/dev/null || {
  echo "Expected existing Claude PermissionRequest hook to be preserved"
  cat "$both_project/.claude/settings.json"
  exit 1
}

echo "install target cases passed"
