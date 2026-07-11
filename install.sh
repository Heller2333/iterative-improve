#!/bin/bash
# Install, update, check, or uninstall iterative-improve gate hooks in the current project.

set -euo pipefail

repo_url="${ITERATIVE_IMPROVE_REPO_URL:-https://github.com/Heller2333/iterative-improve}"
repo_ref="${ITERATIVE_IMPROVE_REF:-main}"
repo_raw_url="${ITERATIVE_IMPROVE_RAW_URL:-https://raw.githubusercontent.com/Heller2333/iterative-improve/$repo_ref}"
project_root="$(pwd)"

claude_dir="$project_root/.claude"
claude_hooks_dir="$claude_dir/hooks"
claude_settings_file="$claude_dir/settings.json"
claude_metadata_file="$claude_dir/iterative-improve.json"
claude_hook_file="$claude_hooks_dir/iterative-improve-gate.sh"
claude_hook_command='"$CLAUDE_PROJECT_DIR"/.claude/hooks/iterative-improve-gate.sh'

codex_dir="$project_root/.codex"
codex_hooks_dir="$codex_dir/hooks"
codex_hooks_file="$codex_dir/hooks.json"
codex_metadata_file="$codex_dir/iterative-improve.json"
codex_hook_file="$codex_hooks_dir/iterative-improve-gate.sh"
codex_hook_command='"$(git rev-parse --show-toplevel)"/.codex/hooks/iterative-improve-gate.sh'

plan_dir="$project_root/plans"
result_dir="$project_root/results"
mode="install"
target="claude"
enable_codex_stop_hook="${ITERATIVE_IMPROVE_ENABLE_CODEX_STOP_HOOK:-0}"
script_dir=""

if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
fi

usage() {
  cat <<'EOF'
Usage:
  bash install.sh [--target claude|codex|both]
  bash install.sh --update [--target claude|codex|both]
  bash install.sh --check [--target claude|codex|both]
  bash install.sh --version [--target claude|codex|both]
  bash install.sh --uninstall [--target claude|codex|both]

Options:
  --target TARGET              Install target. Defaults to claude for backward compatibility.
  --enable-codex-stop-hook     Register the optional Codex Stop hook.

Run from the target project root. This script only modifies the current
project's .claude/ and/or .codex/ files plus .gitignore.
EOF
}

fail() {
  echo "install.sh: $*" >&2
  exit 1
}

timestamp() {
  date -u +"%Y%m%dT%H%M%SZ"
}

require_jq() {
  command -v jq >/dev/null 2>&1 || fail "jq is required to merge hook JSON safely. Install jq, then rerun this script."
}

require_curl() {
  command -v curl >/dev/null 2>&1 || fail "curl is required to fetch iterative-improve files from GitHub."
}

validate_target() {
  case "$target" in
    claude|codex|both)
      ;;
    *)
      fail "--target must be one of: claude, codex, both"
      ;;
  esac
}

target_includes() {
  case "$target:$1" in
    both:*|claude:claude|codex:codex)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

backup_file() {
  local file="$1"
  [ -f "$file" ] || return 0
  cp "$file" "$file.bak.$(timestamp)"
}

validate_json_if_present() {
  local file="$1"
  [ -f "$file" ] || return 0
  jq empty "$file" >/dev/null 2>&1 || fail "$file is not valid JSON. A backup was created; fix the JSON and rerun install.sh."
}

write_default_json_if_missing() {
  local dir="$1"
  local file="$2"

  if [ ! -f "$file" ]; then
    mkdir -p "$dir"
    printf '{}\n' > "$file"
  fi
}

install_hook_file() {
  local source_name="$1"
  local destination="$2"
  local source_hook
  source_hook="$script_dir/scripts/$source_name"

  mkdir -p "$(dirname "$destination")"

  if [ -n "$script_dir" ] && [ -f "$source_hook" ]; then
    cp "$source_hook" "$destination"
  else
    require_curl
    curl -fsSL "$repo_raw_url/scripts/$source_name" -o "$destination.tmp"
    mv "$destination.tmp" "$destination"
  fi

  chmod +x "$destination"
}

local_version() {
  if [ -n "$script_dir" ] && [ -f "$script_dir/VERSION" ]; then
    sed -n '1p' "$script_dir/VERSION"
  else
    printf 'unknown\n'
  fi
}

latest_version() {
  require_curl
  curl -fsSL "$repo_raw_url/VERSION"
}

source_version() {
  local version
  version=$(local_version)
  if [ "$version" != "unknown" ]; then
    printf '%s\n' "$version"
  else
    latest_version
  fi
}

installed_version_file() {
  local metadata_file="$1"
  if [ -f "$metadata_file" ]; then
    jq -r '.version // "unknown"' "$metadata_file" 2>/dev/null || printf 'unknown\n'
  else
    printf 'not installed\n'
  fi
}

merge_claude_settings() {
  local tmp
  tmp="$(mktemp)"

  jq --arg cmd "$claude_hook_command" '
    .hooks = (.hooks // {}) |
    .hooks.UserPromptSubmit = (
      (.hooks.UserPromptSubmit // []) as $arr |
      if any($arr[]?; any(.hooks[]?; .command == $cmd)) then
        $arr
      else
        $arr + [{"hooks": [{"type": "command", "command": $cmd}]}]
      end
    ) |
    .hooks.PreToolUse = (
      (.hooks.PreToolUse // []) as $arr |
      if any($arr[]?; any(.hooks[]?; .command == $cmd)) then
        $arr
      else
        $arr + [{"matcher": "Bash|Edit|Write|ExitPlanMode", "hooks": [{"type": "command", "command": $cmd}]}]
      end
    )
  ' "$claude_settings_file" > "$tmp"

  mv "$tmp" "$claude_settings_file"
}

merge_codex_hooks() {
  local tmp
  tmp="$(mktemp)"

  jq --arg cmd "$codex_hook_command" --argjson enable_stop "$enable_codex_stop_hook" '
    .hooks = (.hooks // {}) |
    .hooks.UserPromptSubmit = (
      (.hooks.UserPromptSubmit // []) as $arr |
      if any($arr[]?; any(.hooks[]?; .command == $cmd)) then
        $arr
      else
        $arr + [{"hooks": [{"type": "command", "command": $cmd}]}]
      end
    ) |
    .hooks.PreToolUse = (
      (.hooks.PreToolUse // []) as $arr |
      if any($arr[]?; any(.hooks[]?; .command == $cmd)) then
        $arr
      else
        $arr + [{"matcher": "Bash|apply_patch|Edit|Write", "hooks": [{"type": "command", "command": $cmd}]}]
      end
    ) |
    if $enable_stop == 1 then
      .hooks.Stop = (
        (.hooks.Stop // []) as $arr |
        if any($arr[]?; any(.hooks[]?; .command == $cmd)) then
          $arr
        else
          $arr + [{"hooks": [{"type": "command", "command": ("ITERATIVE_IMPROVE_ENABLE_STOP_CONTINUE=1 " + $cmd)}]}]
        end
      )
    else
      .
    end
  ' "$codex_hooks_file" > "$tmp"

  mv "$tmp" "$codex_hooks_file"
}

unmerge_claude_settings() {
  [ -f "$claude_settings_file" ] || return 0

  local tmp
  tmp="$(mktemp)"

  jq --arg cmd "$claude_hook_command" '
    .hooks = (.hooks // {}) |
    .hooks.UserPromptSubmit = [
      (.hooks.UserPromptSubmit // [])[]
      | .hooks = [(.hooks // [])[] | select(.command != $cmd)]
      | select((.hooks | length) > 0)
    ] |
    .hooks.PreToolUse = [
      (.hooks.PreToolUse // [])[]
      | .hooks = [(.hooks // [])[] | select(.command != $cmd)]
      | select((.hooks | length) > 0)
    ]
  ' "$claude_settings_file" > "$tmp"

  mv "$tmp" "$claude_settings_file"
}

unmerge_codex_hooks() {
  [ -f "$codex_hooks_file" ] || return 0

  local tmp
  tmp="$(mktemp)"

  jq --arg cmd "$codex_hook_command" '
    .hooks = (.hooks // {}) |
    .hooks.UserPromptSubmit = [
      (.hooks.UserPromptSubmit // [])[]
      | .hooks = [(.hooks // [])[] | select(.command != $cmd)]
      | select((.hooks | length) > 0)
    ] |
    .hooks.PreToolUse = [
      (.hooks.PreToolUse // [])[]
      | .hooks = [(.hooks // [])[] | select(.command != $cmd)]
      | select((.hooks | length) > 0)
    ] |
    .hooks.Stop = [
      (.hooks.Stop // [])[]
      | .hooks = [(.hooks // [])[] | select(.command != $cmd and .command != ("ITERATIVE_IMPROVE_ENABLE_STOP_CONTINUE=1 " + $cmd))]
      | select((.hooks | length) > 0)
    ]
  ' "$codex_hooks_file" > "$tmp"

  mv "$tmp" "$codex_hooks_file"
}

append_gitignore() {
  local gitignore="$project_root/.gitignore"

  if [ -f "$gitignore" ] && grep -Eq '(^|/)\.scratch/|^\.scratch/agent-state/?$' "$gitignore"; then
    return 0
  fi

  {
    [ -s "$gitignore" ] && printf '\n'
    printf '# iterative-improve local gate state\n'
    printf '.scratch/agent-state/\n'
  } >> "$gitignore"
}

ensure_artifact_dirs() {
  mkdir -p "$plan_dir" "$result_dir"
}

write_metadata() {
  local metadata_file="$1"
  local target_name="$2"
  local version="$3"
  local hook_path="$4"
  local settings_path="$5"
  local tmp
  tmp="$(mktemp)"

  jq -n \
    --arg repo "$repo_url" \
    --arg ref "$repo_ref" \
    --arg raw_url "$repo_raw_url" \
    --arg version "$version" \
    --arg target "$target_name" \
    --arg installed_at "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" \
    --arg hook_path "$hook_path" \
    --arg settings_path "$settings_path" \
    '{
      repo: $repo,
      ref: $ref,
      raw_url: $raw_url,
      version: $version,
      target: $target,
      installed_at: $installed_at,
      hook_path: $hook_path,
      settings_path: $settings_path
    }' > "$tmp"

  mv "$tmp" "$metadata_file"
}

install_claude_gate() {
  local version="$1"
  mkdir -p "$claude_dir"
  backup_file "$claude_settings_file"
  validate_json_if_present "$claude_settings_file"
  write_default_json_if_missing "$claude_dir" "$claude_settings_file"
  install_hook_file "claude-code-gate.sh" "$claude_hook_file"
  merge_claude_settings
  write_metadata "$claude_metadata_file" "claude" "$version" ".claude/hooks/iterative-improve-gate.sh" ".claude/settings.json"
  echo "iterative-improve Claude Code gate installed in $project_root"
}

install_codex_gate() {
  local version="$1"
  mkdir -p "$codex_dir"
  backup_file "$codex_hooks_file"
  validate_json_if_present "$codex_hooks_file"
  write_default_json_if_missing "$codex_dir" "$codex_hooks_file"
  install_hook_file "codex-gate.sh" "$codex_hook_file"
  merge_codex_hooks
  write_metadata "$codex_metadata_file" "codex" "$version" ".codex/hooks/iterative-improve-gate.sh" ".codex/hooks.json"
  echo "iterative-improve Codex gate installed in $project_root"
}

install_gate() {
  local version
  require_jq
  version=$(source_version)

  target_includes claude && install_claude_gate "$version"
  target_includes codex && install_codex_gate "$version"

  ensure_artifact_dirs
  append_gitignore

  echo "version: $version"
  if target_includes claude; then
    echo "Restart Claude Code or reload project settings before using /iterative-improve."
  fi
  if target_includes codex; then
    echo "Restart Codex or reload project settings before using /iterative-improve."
  fi
}

uninstall_claude_gate() {
  require_jq
  mkdir -p "$claude_dir"
  backup_file "$claude_settings_file"
  validate_json_if_present "$claude_settings_file"
  write_default_json_if_missing "$claude_dir" "$claude_settings_file"
  unmerge_claude_settings
  rm -f "$claude_hook_file"
  rm -f "$claude_metadata_file"
  echo "iterative-improve Claude Code gate uninstalled from $project_root"
}

uninstall_codex_gate() {
  require_jq
  mkdir -p "$codex_dir"
  backup_file "$codex_hooks_file"
  validate_json_if_present "$codex_hooks_file"
  write_default_json_if_missing "$codex_dir" "$codex_hooks_file"
  unmerge_codex_hooks
  rm -f "$codex_hook_file"
  rm -f "$codex_metadata_file"
  echo "iterative-improve Codex gate uninstalled from $project_root"
}

uninstall_gate() {
  target_includes claude && uninstall_claude_gate
  target_includes codex && uninstall_codex_gate
  echo "The .gitignore entry and .scratch/agent-state/ are left in place intentionally."
}

check_gate() {
  local latest
  require_jq
  latest=$(latest_version)

  if target_includes claude; then
    echo "claude installed: $(installed_version_file "$claude_metadata_file")"
  fi
  if target_includes codex; then
    echo "codex installed:  $(installed_version_file "$codex_metadata_file")"
  fi
  echo "latest:           $latest"
}

print_version() {
  echo "installer: $(source_version)"
  if target_includes claude && [ -f "$claude_metadata_file" ]; then
    echo "claude installed: $(installed_version_file "$claude_metadata_file")"
  fi
  if target_includes codex && [ -f "$codex_metadata_file" ]; then
    echo "codex installed:  $(installed_version_file "$codex_metadata_file")"
  fi
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --target)
      [ "$#" -ge 2 ] || fail "--target requires a value"
      target="$2"
      shift 2
      ;;
    --target=*)
      target="${1#--target=}"
      shift
      ;;
    --enable-codex-stop-hook)
      enable_codex_stop_hook=1
      shift
      ;;
    --update)
      mode="update"
      shift
      ;;
    --check)
      mode="check"
      shift
      ;;
    --version)
      mode="version"
      shift
      ;;
    --uninstall)
      mode="uninstall"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage
      exit 1
      ;;
  esac
done

validate_target

case "$mode" in
  install|update)
    install_gate
    ;;
  check)
    check_gate
    ;;
  version)
    print_version
    ;;
  uninstall)
    uninstall_gate
    ;;
esac
