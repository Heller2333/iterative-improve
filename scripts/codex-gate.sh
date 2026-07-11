#!/bin/bash
# Generic Codex gate for iterative-improvement loops.
#
# Install this script inside a project as:
#   .codex/hooks/iterative-improve-gate.sh
#
# Codex does not need a PermissionRequest auto-approve hook for this workflow.
# The plan is approved by running this script explicitly:
#   .codex/hooks/iterative-improve-gate.sh --approve-plan plans/round-01.md

set -u

script_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_dir/../.." && pwd)"

state_dir="${ITERATIVE_IMPROVE_STATE_DIR:-$project_root/.scratch/agent-state}"
state_file_prefix="iterative-improve-gate"
last_plan_prefix="last-approved-plan"
state_file=""
last_plan_file=""

repo_name="$(basename "$project_root")"
plan_dirs="${ITERATIVE_IMPROVE_PLAN_DIRS:-plans .agents/plans reports/plans docs/plans code/reports/plans}"
result_dirs="${ITERATIVE_IMPROVE_RESULT_DIRS:-results .agents/results reports/results docs/results code/reports/results}"
worktree_prefix="${ITERATIVE_IMPROVE_WORKTREE_PREFIX:-$repo_name-improve-}"
worktree_prefixes="${ITERATIVE_IMPROVE_WORKTREE_PREFIXES:-$worktree_prefix $repo_name-opt-}"
branch_regex="${ITERATIVE_IMPROVE_BRANCH_REGEX:-improve/[[:alnum:]_./-]+|iter/[[:alnum:]_./-]+|feature/improve[-/][[:alnum:]_./-]+|codex/improve[-/][[:alnum:]_./-]+|opt/[[:alnum:]_./-]+|feature/opt[-/][[:alnum:]_./-]+|codex/opt[-/][[:alnum:]_./-]+}"
trigger_regex="${ITERATIVE_IMPROVE_TRIGGER_REGEX:-^(/iterative-improve([[:space:]].+)?)$|^(循环优化([:：][[:space:]]*.+)?)$|^(iterative improvement([:][[:space:]]*.+)?)$}"
reset_regex="${ITERATIVE_IMPROVE_RESET_REGEX:-退出[[:space:]]*(gate|Gate|循环优化|迭代优化)|关闭[[:space:]]*(gate|Gate|循环优化|迭代优化)|取消循环优化|停止循环优化|重置[[:space:]]*(gate|Gate|循环优化)|reset[[:space:]]+(gate|iterative[[:space:]]+improve|optimization[[:space:]]+gate)}"

first_word() {
  printf '%s\n' "$1" | awk '{print $1}'
}

primary_plan_dir="$(first_word "$plan_dirs")"
primary_result_dir="$(first_word "$result_dirs")"

artifact_dir_path() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s\n' "$project_root/$1" ;;
  esac
}

ensure_artifact_dirs() {
  mkdir -p "$(artifact_dir_path "$primary_plan_dir")" "$(artifact_dir_path "$primary_result_dir")"
}

trim_line() {
  printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

session_file_key() {
  local raw="$1"

  if [ -z "$raw" ]; then
    printf '\n'
    return 0
  fi

  printf '%s' "$raw" | tr -c '[:alnum:]._-' '_'
}

state_file_for_session() {
  local dir="$1"
  local sid="$2"
  local key
  key=$(session_file_key "$sid")

  if [ -n "$key" ]; then
    printf '%s/%s-%s.json\n' "$dir" "$state_file_prefix" "$key"
  else
    printf '%s/%s.json\n' "$dir" "$state_file_prefix"
  fi
}

last_plan_file_for_session() {
  local dir="$1"
  local sid="$2"
  local key
  key=$(session_file_key "$sid")

  if [ -n "$key" ]; then
    printf '%s/%s-%s.md\n' "$dir" "$last_plan_prefix" "$key"
  else
    printf '%s/%s.md\n' "$dir" "$last_plan_prefix"
  fi
}

set_session_files() {
  local sid="$1"
  state_file=$(state_file_for_session "$state_dir" "$sid")
  last_plan_file=$(last_plan_file_for_session "$state_dir" "$sid")
}

state_dir_for_root() {
  local root="$1"
  if [ -n "${ITERATIVE_IMPROVE_STATE_DIR:-}" ]; then
    printf '%s\n' "$ITERATIVE_IMPROVE_STATE_DIR"
  else
    printf '%s\n' "$root/.scratch/agent-state"
  fi
}

reset_state_dir() {
  local dir="$1"
  local scratch_root
  rm -f "$dir"/"$state_file_prefix"*.json "$dir"/"$state_file_prefix"*.json.tmp "$dir"/"$last_plan_prefix"*.md
  rmdir "$dir" 2>/dev/null || true
  scratch_root="$(dirname "$dir")"
  [ "$(basename "$scratch_root")" = ".scratch" ] && rmdir "$scratch_root" 2>/dev/null || true
}

reset_state() {
  local roots=()
  local root dir current_root worktree_root

  roots+=("$project_root")

  current_root=$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || true)
  if [ -n "$current_root" ]; then
    roots+=("$current_root")
  fi

  while IFS= read -r worktree_root; do
    [ -n "$worktree_root" ] && roots+=("$worktree_root")
  done < <(git -C "${current_root:-$project_root}" worktree list --porcelain 2>/dev/null | awk '$1 == "worktree" {print $2}')

  for root in "${roots[@]}"; do
    dir=$(state_dir_for_root "$root")
    reset_state_dir "$dir"
  done
}

is_active_file() {
  local file="$1"
  [ -f "$file" ] && [ "$(jq -r '.active // false' "$file" 2>/dev/null)" = "true" ]
}

select_cli_state_file() {
  local requested_session_id="$1"
  local matches match_count selected key

  mkdir -p "$state_dir"

  if [ -n "$requested_session_id" ]; then
    set_session_files "$requested_session_id"
    [ -f "$state_file" ] || {
      echo "iterative-improve gate: no active state for session $requested_session_id" >&2
      return 1
    }
    return 0
  fi

  matches=$(find "$state_dir" -maxdepth 1 -type f -name "$state_file_prefix*.json" -print 2>/dev/null | while IFS= read -r selected; do
    is_active_file "$selected" && printf '%s\n' "$selected"
  done)
  match_count=$(printf '%s\n' "$matches" | sed '/^$/d' | wc -l | tr -d ' ')

  if [ "$match_count" -eq 0 ]; then
    echo "iterative-improve gate: no active gate state; trigger an iterative-improve loop first" >&2
    return 1
  fi

  if [ "$match_count" -gt 1 ]; then
    echo "iterative-improve gate: multiple active sessions; rerun with --session-id <id>" >&2
    printf '%s\n' "$matches" >&2
    return 1
  fi

  state_file=$(printf '%s\n' "$matches" | sed -n '1p')
  selected="$(basename "$state_file")"
  key="${selected#"$state_file_prefix"}"
  key="${key%.json}"
  key="${key#-}"
  if [ -n "$key" ]; then
    last_plan_file="$state_dir/$last_plan_prefix-$key.md"
  else
    last_plan_file="$state_dir/$last_plan_prefix.md"
  fi
}

is_active() {
  is_active_file "$state_file"
}

state_value() {
  jq -r '.state // empty' "$state_file" 2>/dev/null
}

previous_result_file() {
  jq -r '.previous_result_file // empty' "$state_file" 2>/dev/null
}

waiting_job_id() {
  jq -r '.waiting_job.id // empty' "$state_file" 2>/dev/null
}

write_state() {
  local state="$1"
  local session_id="$2"
  local prompt="$3"
  local topic max_rounds

  topic=$(printf '%s\n' "$prompt" | sed -nE 's/^[[:space:]]*(\/iterative-improve|循环优化|iterative improvement)[[:space:]:：-]*(.*)$/\2/ip' | sed -n '1p')
  max_rounds=$(printf '%s\n' "$prompt" | grep -Eio '最多[[:space:]]*[0-9]+[[:space:]]*轮|max[[:space:]-]*rounds?[[:space:]:=]*[0-9]+' | grep -Eo '[0-9]+' | sed -n '1p')

  mkdir -p "$state_dir"
  jq -n \
    --arg state "$state" \
    --arg session_id "$session_id" \
    --arg prompt "$prompt" \
    --arg topic "$topic" \
    --arg max_rounds "$max_rounds" \
    --arg created_at "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" \
    '{
      active: true,
      state: $state,
      session_id: $session_id,
      trigger_prompt: $prompt,
      topic: $topic,
      max_rounds: ($max_rounds | if . == "" then null else tonumber end),
      current_round: 1,
      created_at: $created_at
    }' > "$state_file"
}

approve_plan_state() {
  local plan_file_arg="$1"
  local plan_text="$2"
  mkdir -p "$state_dir"
  jq \
    --arg state "plan_approved" \
    --arg plan_file "$plan_file_arg" \
    --arg approved_at "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" \
    '.state = $state | .plan_file = $plan_file | .plan_approved_at = $approved_at' \
    "$state_file" > "$state_file.tmp" && mv "$state_file.tmp" "$state_file"

  printf '%s' "$plan_text" > "$last_plan_file"
}

next_round_state() {
  local result_file_arg="$1"
  jq \
    --arg state "loop_pending_plan" \
    --arg result_file "$result_file_arg" \
    --arg recorded_at "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" \
    '.state = $state
      | .previous_result_file = $result_file
      | .previous_result_recorded_at = $recorded_at
      | .current_round = ((.current_round // 1) + 1)
      | del(.plan_file)
      | del(.plan_approved_at)
      | del(.waiting_job)' \
    "$state_file" > "$state_file.tmp" && mv "$state_file.tmp" "$state_file"
}

wait_job_state() {
  local job_id="$1"
  local result_file_arg="$2"
  local job_root_arg="$3"
  local heartbeat_minutes="$4"
  local timeout_hours="$5"

  jq \
    --arg state "waiting_job" \
    --arg job_id "$job_id" \
    --arg result_file "$result_file_arg" \
    --arg job_root "$job_root_arg" \
    --arg heartbeat_minutes "$heartbeat_minutes" \
    --arg timeout_hours "$timeout_hours" \
    --arg wait_started_at "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" \
    '.state = $state
      | .waiting_job = {
          id: $job_id,
          result_file: $result_file,
          job_root: $job_root,
          heartbeat_minutes: ($heartbeat_minutes | tonumber),
          timeout_hours: ($timeout_hours | tonumber),
          wait_started_at: $wait_started_at
        }' \
    "$state_file" > "$state_file.tmp" && mv "$state_file.tmp" "$state_file"
}

advance_waiting_job_state() {
  local status="$1"
  local marker_file="$2"
  local consumed_file="$3"

  jq \
    --arg state "plan_approved" \
    --arg status "$status" \
    --arg marker_file "$marker_file" \
    --arg consumed_file "$consumed_file" \
    --arg completed_at "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" \
    '.state = $state
      | .waiting_job.status = $status
      | .waiting_job.marker_file = $marker_file
      | .waiting_job.consumed_file = $consumed_file
      | .waiting_job.completed_at = $completed_at' \
    "$state_file" > "$state_file.tmp" && mv "$state_file.tmp" "$state_file"
}

deny_pretool() {
  local reason="$1"
  jq -n --arg reason "$reason" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: $reason
    }
  }'
}

block_stop() {
  local reason="$1"
  jq -n --arg reason "$reason" '{
    decision: "block",
    reason: $reason
  }'
}

user_context() {
  local title="$1"
  local context="$2"
  jq -n --arg title "$title" --arg context "$context" '{
    hookSpecificOutput: {
      hookEventName: "UserPromptSubmit",
      sessionTitle: $title,
      additionalContext: $context
    }
  }'
}

line_matches_trigger() {
  local line
  line=$(trim_line "$1")
  [ -n "$line" ] && printf '%s\n' "$line" | grep -Eiq "$trigger_regex"
}

prompt_has_trigger() {
  local prompt="$1"
  local line

  while IFS= read -r line || [ -n "$line" ]; do
    if line_matches_trigger "$line"; then
      return 0
    fi
  done <<EOF
$prompt
EOF

  return 1
}

resolve_project_path() {
  local candidate="$1"
  case "$candidate" in
    /*) printf '%s\n' "$candidate" ;;
    *) printf '%s\n' "$project_root/$candidate" ;;
  esac
}

display_project_path() {
  local path="$1"
  case "$path" in
    "$project_root"/*) printf '%s\n' "${path#"$project_root/"}" ;;
    *) printf '%s\n' "$path" ;;
  esac
}

is_plan_file() {
  local path="$1"
  local resolved dir
  resolved=$(resolve_project_path "$path")
  for dir in $plan_dirs; do
    case "$resolved" in
      "$(artifact_dir_path "$dir")"/*.md)
        return 0
        ;;
    esac
  done
  return 1
}

is_result_file() {
  local path="$1"
  local resolved dir
  resolved=$(resolve_project_path "$path")
  for dir in $result_dirs; do
    case "$resolved" in
      "$(artifact_dir_path "$dir")"/*.md)
        return 0
        ;;
    esac
  done
  return 1
}

regex_escape() {
  printf '%s' "$1" | sed 's/[][\/.^$*+?(){}|]/\\&/g'
}

worktree_prefix_regex() {
  local prefix escaped joined
  joined=""
  for prefix in $worktree_prefixes; do
    escaped=$(regex_escape "$prefix")
    if [ -z "$joined" ]; then
      joined="$escaped"
    else
      joined="$joined|$escaped"
    fi
  done
  printf '%s' "$joined"
}

main_worktree() {
  git -C "$project_root" worktree list --porcelain 2>/dev/null \
    | awk 'NR == 1 && $1 == "worktree" {print $2}'
}

leading_cd_cwd() {
  local cmd path
  cmd=$(printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  path=$(printf '%s' "$cmd" | sed -nE 's/^cd[[:space:]]+([^;&|[:space:]]+)[[:space:]]*&&.*$/\1/p' | sed -n '1p')

  case "$path" in
    /*) printf '%s\n' "$path" ;;
    "") printf '\n' ;;
    *) printf '%s\n' "$project_root/$path" ;;
  esac
}

is_main_worktree() {
  local check_cwd repo_root main_root
  check_cwd="${effective_cwd:-${cwd:-}}"
  repo_root=""
  [ -n "$check_cwd" ] && repo_root=$(git -C "$check_cwd" rev-parse --show-toplevel 2>/dev/null || true)
  main_root=$(main_worktree)
  [ -n "$repo_root" ] && [ -n "$main_root" ] && [ "$repo_root" = "$main_root" ]
}

repo_root_for_path() {
  local path="$1"
  local dir

  case "$path" in
    /*) dir="$(dirname "$path")" ;;
    *) dir="$(dirname "${effective_cwd:-${cwd:-$project_root}}/$path")" ;;
  esac

  while [ ! -d "$dir" ] && [ "$dir" != "/" ]; do
    dir="$(dirname "$dir")"
  done

  [ -d "$dir" ] || return 1
  git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true
}

is_non_main_worktree_path() {
  local path="$1"
  local repo_root main_root

  repo_root=$(repo_root_for_path "$path")
  main_root=$(main_worktree)
  [ -n "$repo_root" ] && [ -n "$main_root" ] && [ "$repo_root" != "$main_root" ]
}

is_readonly_bash() {
  local cmd
  cmd=$(printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

  if printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])(rm|mv|cp|touch|chmod|chown|ln|python|python3|uv|pip|pytest|streamlit)\b'; then
    return 1
  fi

  if printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])git([[:space:]]+-C[[:space:]]+[^;&|[:space:]]+)?[[:space:]]+(add|commit|merge|push|checkout|switch|reset|clean|branch[[:space:]]+-D|worktree[[:space:]]+(add|remove))\b'; then
    return 1
  fi

  if printf '%s' "$cmd" | grep -Eq '^git[[:space:]]+-C[[:space:]]+[^;&|[:space:]]+[[:space:]]+(status|branch[[:space:]]+--show-current|worktree[[:space:]]+list|diff|log|show|ls-files|rev-parse[[:space:]]+--show-toplevel)([[:space:]].*)?$'; then
    if printf '%s' "$cmd" | grep -Eq '>[>|]?|tee '; then
      return 1
    fi
    return 0
  fi

  case "$cmd" in
    ""|pwd|ls|ls\ *|rg\ *|grep\ *|sed\ -n\ *|cat\ *|head\ *|tail\ *|wc\ *|find\ *|jq\ *|ps\ *|command\ -v\ *|which\ *|git\ status*|git\ branch\ --show-current*|git\ worktree\ list*|git\ diff*|git\ log*|git\ show*|git\ ls-files*)
      if printf '%s' "$cmd" | grep -Eq 'find .* -delete|>[>|]?|tee '; then
        return 1
      fi
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_artifact_dir_setup_command() {
  local cmd plan_dir result_dir
  cmd=$(printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  plan_dir=$(regex_escape "$primary_plan_dir")
  result_dir=$(regex_escape "$primary_result_dir")

  printf '%s' "$cmd" | grep -Eq '^mkdir[[:space:]]+-p[[:space:]]+('"$plan_dir"'|'"$result_dir"')([[:space:]]+('"$plan_dir"'|'"$result_dir"'))*[[:space:]]*$'
}

normalize_gate_command() {
  printf '%s' "$1" \
    | sed 's/[[:space:]]*2>&1//g' \
    | sed 's/[[:space:]]*&&[[:space:]]*echo[[:space:]][[:space:]]*.*$//' \
    | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

is_gate_cli_command() {
  local cmd script_codex script_claude
  cmd=$(normalize_gate_command "$1")
  script_codex="$project_root/.codex/hooks/iterative-improve-gate.sh"
  script_claude="$project_root/.claude/hooks/iterative-improve-gate.sh"

  case "$cmd" in
    "bash .codex/hooks/iterative-improve-gate.sh --reset"|"./.codex/hooks/iterative-improve-gate.sh --reset"|"bash $script_codex --reset"|"$script_codex --reset")
      return 0
      ;;
    "bash .claude/hooks/iterative-improve-gate.sh --reset"|"./.claude/hooks/iterative-improve-gate.sh --reset"|"bash $script_claude --reset"|"$script_claude --reset")
      return 0
      ;;
  esac

  printf '%s' "$cmd" | grep -Eq '^((bash[[:space:]]+)?(\./)?\.codex/hooks/iterative-improve-gate\.sh|'"$(regex_escape "$script_codex")"')[[:space:]]+--approve-plan[[:space:]]+[^;&|]+([[:space:]]+--session-id[[:space:]]+[^;&|]+)?$' && return 0
  printf '%s' "$cmd" | grep -Eq '^((bash[[:space:]]+)?(\./)?\.codex/hooks/iterative-improve-gate\.sh|'"$(regex_escape "$script_codex")"')[[:space:]]+--next-round[[:space:]]+[^;&|]+([[:space:]]+--session-id[[:space:]]+[^;&|]+)?$' && return 0
  printf '%s' "$cmd" | grep -Eq '^((bash[[:space:]]+)?(\./)?\.codex/hooks/iterative-improve-gate\.sh|'"$(regex_escape "$script_codex")"')[[:space:]]+--wait-job[[:space:]]+[^;&|]+([[:space:]]+[^;&|]+)*$' && return 0
  printf '%s' "$cmd" | grep -Eq '^((bash[[:space:]]+)?(\./)?\.codex/hooks/iterative-improve-gate\.sh|'"$(regex_escape "$script_codex")"')[[:space:]]+--check-wait-job([[:space:]]+[^;&|]+)*$' && return 0
  return 1
}

is_cleanup_command() {
  local cmd wt br merge reset wt_prefix_regex
  cmd=$(normalize_gate_command "$1")
  wt_prefix_regex=$(worktree_prefix_regex)

  wt='git[[:space:]]+worktree[[:space:]]+remove[[:space:]]+((\.\./)?('"$wt_prefix_regex"')[[:alnum:]_.-]+|/[^[:space:]]*/('"$wt_prefix_regex"')[[:alnum:]_.-]+)'
  br='git[[:space:]]+branch[[:space:]]+-d[[:space:]]+('"$branch_regex"')'
  merge='git[[:space:]]+merge[[:space:]]+(--no-edit[[:space:]]+)?('"$branch_regex"')([[:space:]]+--no-edit)?'
  reset='rm[[:space:]]+-f[[:space:]]+(\.scratch/agent-state/iterative-improve-gate[^[:space:]]*\.json|'"$state_file"')([[:space:]]+(\.scratch/agent-state/last-approved-plan[^[:space:]]*\.md|'"$last_plan_file"'))*'

  printf '%s' "$cmd" | grep -Eq "^($merge|$wt|$br|$reset)$|^$merge[[:space:]]*&&[[:space:]]*$wt[[:space:]]*&&[[:space:]]*$br([[:space:]]*&&[[:space:]]*$reset)?$|^$wt[[:space:]]*&&[[:space:]]*$br([[:space:]]*&&[[:space:]]*$reset)?$|^$wt[[:space:]]*&&[[:space:]]*$reset$|^$br[[:space:]]*&&[[:space:]]*$reset$|^git[[:space:]]+worktree[[:space:]]+prune$"
}

patch_touched_files() {
  printf '%s' "$1" | awk '
    /^\*\*\* (Add|Update|Delete) File: / {
      sub(/^\*\*\* (Add|Update|Delete) File: /, "")
      print
    }
  '
}

is_plan_patch() {
  local patch="$1"
  local touched file count

  touched=$(patch_touched_files "$patch")
  count=$(printf '%s\n' "$touched" | sed '/^$/d' | wc -l | tr -d ' ')
  [ "$count" -gt 0 ] || return 1

  while IFS= read -r file || [ -n "$file" ]; do
    [ -n "$file" ] || continue
    is_plan_file "$file" || return 1
  done <<EOF
$touched
EOF

  return 0
}

is_non_main_worktree_patch() {
  local patch="$1"
  local touched file count

  touched=$(patch_touched_files "$patch")
  count=$(printf '%s\n' "$touched" | sed '/^$/d' | wc -l | tr -d ' ')
  [ "$count" -gt 0 ] || return 1

  while IFS= read -r file || [ -n "$file" ]; do
    [ -n "$file" ] || continue
    is_non_main_worktree_path "$file" || return 1
  done <<EOF
$touched
EOF

  return 0
}

plan_has_result_path() {
  local plan="$1"
  local dir escaped

  for dir in $result_dirs; do
    escaped=$(regex_escape "$dir")
    if printf '%s' "$plan" | grep -Eq "(^|[^[:alnum:]_./-])$escaped/[^[:space:]'\"\`)]+\.md([^[:alnum:]_-]|$)"; then
      return 0
    fi
  done

  return 1
}

plan_is_first_round() {
  local plan="$1"
  printf '%s' "$plan" | grep -Eiq '(^|[^[:alnum:]])R0?1([^[:alnum:]]|$)|round[[:space:]:#-]*0?1([^0-9]|$)|iteration[[:space:]:#-]*0?1([^0-9]|$)|first[[:space:]-]*round|第一轮|第[[:space:]]*1[[:space:]]*轮|首轮|no previous result|无上一轮|没有上一轮'
}

plan_has_previous_result_analysis() {
  local plan="$1"
  printf '%s' "$plan" | grep -Eiq 'previous result analysis|prior result analysis|previous[[:space:]-]*round|prior[[:space:]-]*round|last[[:space:]-]*result|latest[[:space:]-]*result|上一轮结果分析|上一轮|前一轮|上轮|上一轮结果|前一轮结果'
}

plan_mentions_path() {
  local plan="$1"
  local path="$2"
  local escaped
  escaped=$(regex_escape "$path")
  printf '%s' "$plan" | grep -Eq "$escaped"
}

plan_missing_reason() {
  local plan="$1"
  local previous_result="$2"
  local missing=()

  printf '%s' "$plan" | grep -Eiq 'goal|objective|success criteria|目标|主题' || missing+=("goal/objective")
  printf '%s' "$plan" | grep -Eiq 'round|iteration|轮次|R[0-9]+' || missing+=("round")
  printf '%s' "$plan" | grep -Eiq 'worktree|branch|隔离|分支' || missing+=("worktree/branch isolation")
  printf '%s' "$plan" | grep -Eiq 'verify|test|validation|验证|测试' || missing+=("verification")
  printf '%s' "$plan" | grep -Eiq 'result|report|结果|报告' || missing+=("result artifact")
  plan_has_result_path "$plan" || missing+=("concrete result file path")

  if [ -n "$previous_result" ]; then
    plan_has_previous_result_analysis "$plan" || missing+=("previous result analysis")
    plan_mentions_path "$plan" "$previous_result" || missing+=("previous result file path")
  else
    plan_is_first_round "$plan" || missing+=("round 1/no previous result statement")
  fi

  printf '%s' "$plan" | grep -Eiq 'commit|提交' || missing+=("commit")
  printf '%s' "$plan" | grep -Eiq 'merge|合并' || missing+=("merge")
  printf '%s' "$plan" | grep -Eiq 'cleanup|worktree remove|清理|删除 worktree' || missing+=("cleanup")

  if [ "${#missing[@]}" -gt 0 ]; then
    printf 'iterative-improve plan is missing: %s. Update the plan file and approve it again.' "$(IFS=', '; echo "${missing[*]}")"
    return 0
  fi

  return 1
}

approve_plan_cli() {
  local plan_arg="$1"
  local requested_session_id="$2"
  local resolved_plan plan_text previous_result state

  select_cli_state_file "$requested_session_id" || return 1
  is_active || {
    echo "iterative-improve gate: selected state is not active" >&2
    return 1
  }

  state=$(state_value)
  [ "$state" = "loop_pending_plan" ] || {
    echo "iterative-improve gate: current state is $state, expected loop_pending_plan" >&2
    return 1
  }

  resolved_plan=$(resolve_project_path "$plan_arg")
  [ -f "$resolved_plan" ] || {
    echo "iterative-improve gate: plan file not found: $plan_arg" >&2
    return 1
  }
  is_plan_file "$resolved_plan" || {
    echo "iterative-improve gate: plan file must be under configured plan dirs: $plan_arg" >&2
    return 1
  }

  plan_text=$(cat "$resolved_plan")
  previous_result=$(previous_result_file)
  if reason=$(plan_missing_reason "$plan_text" "$previous_result"); then
    echo "iterative-improve gate: $reason" >&2
    return 1
  fi

  approve_plan_state "$(display_project_path "$resolved_plan")" "$plan_text"
  echo "iterative-improve gate: plan approved: $(display_project_path "$resolved_plan")"
}

wait_job_cli() {
  local job_id="$1"
  local requested_session_id="$2"
  local result_arg="$3"
  local job_root_arg="$4"
  local heartbeat_minutes="$5"
  local timeout_hours="$6"
  local resolved_result state

  select_cli_state_file "$requested_session_id" || return 1
  is_active || {
    echo "iterative-improve gate: selected state is not active" >&2
    return 1
  }

  state=$(state_value)
  [ "$state" = "plan_approved" ] || {
    echo "iterative-improve gate: current state is $state, expected plan_approved" >&2
    return 1
  }

  [ -n "$job_id" ] || {
    echo "iterative-improve gate: --wait-job requires a job id" >&2
    return 1
  }
  [ -n "$result_arg" ] || {
    echo "iterative-improve gate: --wait-job requires --result <result.md>" >&2
    return 1
  }

  resolved_result=$(resolve_project_path "$result_arg")
  is_result_file "$resolved_result" || {
    echo "iterative-improve gate: result file must be under configured result dirs: $result_arg" >&2
    return 1
  }

  wait_job_state "$job_id" "$(display_project_path "$resolved_result")" "$job_root_arg" "$heartbeat_minutes" "$timeout_hours"
  echo "iterative-improve gate: waiting for job $job_id; heartbeat should run --check-wait-job and resume only after done/failed"
}

job_marker_path() {
  local job_root="$1"
  local status="$2"
  local job_id="$3"
  job_marker_path_ext "$job_root" "$status" "$job_id" "json"
}

job_marker_path_ext() {
  local job_root="$1"
  local status="$2"
  local job_id="$3"
  local ext="$4"
  local root
  root=$(resolve_project_path "$job_root")
  printf '%s/%s/%s.%s\n' "$root" "$status" "$job_id" "$ext"
}

job_consumed_path() {
  local job_root="$1"
  local job_id="$2"
  local root
  root=$(resolve_project_path "$job_root")
  printf '%s/auto_analyze/%s.consumed\n' "$root" "$job_id"
}

emit_wait_job_status() {
  local status="$1"
  local job_id="$2"
  local marker="$3"
  local consumed="$4"
  local result_file="$5"
  local next_action="$6"

  jq -n \
    --arg status "$status" \
    --arg job_id "$job_id" \
    --arg marker "$marker" \
    --arg consumed "$consumed" \
    --arg result_file "$result_file" \
    --arg next_action "$next_action" \
    '{
      status: $status,
      job_id: $job_id,
      marker: (if $marker == "" then null else $marker end),
      consumed: (if $consumed == "" then null else $consumed end),
      result_file: (if $result_file == "" then null else $result_file end),
      next_action: $next_action
    }'
}

check_wait_job_cli() {
  local requested_session_id="$1"
  local state job_id job_root result_file done_marker failed_marker running_marker running_marker_json running_marker_yaml pending_marker pending_marker_json pending_marker_yaml consumed_marker marker status

  select_cli_state_file "$requested_session_id" || return 1
  is_active || {
    echo "iterative-improve gate: selected state is not active" >&2
    return 1
  }

  state=$(state_value)
  case "$state" in
    waiting_job|plan_approved)
      ;;
    *)
      echo "iterative-improve gate: current state is $state, expected waiting_job" >&2
      return 1
      ;;
  esac

  job_id=$(waiting_job_id)
  [ -n "$job_id" ] || {
    echo "iterative-improve gate: no waiting job recorded" >&2
    return 1
  }
  job_root=$(jq -r '.waiting_job.job_root // ".scratch/jobs"' "$state_file")
  result_file=$(jq -r '.waiting_job.result_file // empty' "$state_file")

  done_marker=$(job_marker_path "$job_root" "done" "$job_id")
  failed_marker=$(job_marker_path "$job_root" "failed" "$job_id")
  running_marker_json=$(job_marker_path_ext "$job_root" "running" "$job_id" "json")
  running_marker_yaml=$(job_marker_path_ext "$job_root" "running" "$job_id" "yaml")
  pending_marker_json=$(job_marker_path_ext "$job_root" "pending" "$job_id" "json")
  pending_marker_yaml=$(job_marker_path_ext "$job_root" "pending" "$job_id" "yaml")
  consumed_marker=$(job_consumed_path "$job_root" "$job_id")

  if [ -f "$done_marker" ]; then
    status="done"
    marker="$done_marker"
  elif [ -f "$failed_marker" ]; then
    status="failed"
    marker="$failed_marker"
  elif [ -f "$running_marker_json" ] || [ -f "$running_marker_yaml" ]; then
    if [ -f "$running_marker_json" ]; then
      running_marker="$running_marker_json"
    else
      running_marker="$running_marker_yaml"
    fi
    emit_wait_job_status "running" "$job_id" "$(display_project_path "$running_marker")" "" "$result_file" "job still running; do not analyze logs or mutate files"
    return 0
  elif [ -f "$pending_marker_yaml" ] || [ -f "$pending_marker_json" ]; then
    if [ -f "$pending_marker_yaml" ]; then
      pending_marker="$pending_marker_yaml"
    else
      pending_marker="$pending_marker_json"
    fi
    emit_wait_job_status "pending" "$job_id" "$(display_project_path "$pending_marker")" "" "$result_file" "job still pending; do not analyze logs or mutate files"
    return 0
  else
    emit_wait_job_status "missing" "$job_id" "" "" "$result_file" "job marker not found in pending/running/done/failed; inspect queue state read-only"
    return 0
  fi

  mkdir -p "$(dirname "$consumed_marker")"
  jq -n \
    --arg job_id "$job_id" \
    --arg status "$status" \
    --arg marker "$(display_project_path "$marker")" \
    --arg consumed_at "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" \
    '{job_id: $job_id, status: $status, marker: $marker, consumed_at: $consumed_at}' \
    > "$consumed_marker"

  if [ "$state" = "waiting_job" ]; then
    advance_waiting_job_state "$status" "$(display_project_path "$marker")" "$(display_project_path "$consumed_marker")"
  fi

  emit_wait_job_status "$status" "$job_id" "$(display_project_path "$marker")" "$(display_project_path "$consumed_marker")" "$result_file" "read marker, declared summary/outputs, and at most the last 200 log lines; then write the result file and run --next-round"
}

next_round_cli() {
  local result_arg="$1"
  local requested_session_id="$2"
  local resolved_result state

  select_cli_state_file "$requested_session_id" || return 1
  is_active || {
    echo "iterative-improve gate: selected state is not active" >&2
    return 1
  }

  state=$(state_value)
  [ "$state" = "plan_approved" ] || {
    echo "iterative-improve gate: current state is $state, expected plan_approved" >&2
    return 1
  }

  resolved_result=$(resolve_project_path "$result_arg")
  [ -f "$resolved_result" ] || {
    echo "iterative-improve gate: result file not found: $result_arg" >&2
    return 1
  }
  is_result_file "$resolved_result" || {
    echo "iterative-improve gate: result file must be under configured result dirs: $result_arg" >&2
    return 1
  }

  next_round_state "$(display_project_path "$resolved_result")"
  echo "iterative-improve gate: next round — state reset to loop_pending_plan with previous result $(display_project_path "$resolved_result")"
}

parse_cli_session_id() {
  local session_id_arg=""
  shift 2
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --session-id)
        [ "$#" -ge 2 ] || {
          echo "iterative-improve gate: --session-id requires a value" >&2
          return 1
        }
        session_id_arg="$2"
        shift 2
        ;;
      *)
        echo "iterative-improve gate: unknown argument: $1" >&2
        return 1
        ;;
    esac
  done
  printf '%s\n' "$session_id_arg"
}

parse_wait_job_cli() {
  wait_job_cli_job_id="$1"
  wait_job_cli_result=""
  wait_job_cli_job_root=".scratch/jobs"
  wait_job_cli_session_id=""
  wait_job_cli_heartbeat_minutes="10"
  wait_job_cli_timeout_hours="6"
  shift

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --result)
        [ "$#" -ge 2 ] || {
          echo "iterative-improve gate: --result requires a value" >&2
          return 1
        }
        wait_job_cli_result="$2"
        shift 2
        ;;
      --job-root)
        [ "$#" -ge 2 ] || {
          echo "iterative-improve gate: --job-root requires a value" >&2
          return 1
        }
        wait_job_cli_job_root="$2"
        shift 2
        ;;
      --heartbeat-minutes)
        [ "$#" -ge 2 ] || {
          echo "iterative-improve gate: --heartbeat-minutes requires a value" >&2
          return 1
        }
        wait_job_cli_heartbeat_minutes="$2"
        shift 2
        ;;
      --timeout-hours)
        [ "$#" -ge 2 ] || {
          echo "iterative-improve gate: --timeout-hours requires a value" >&2
          return 1
        }
        wait_job_cli_timeout_hours="$2"
        shift 2
        ;;
      --session-id)
        [ "$#" -ge 2 ] || {
          echo "iterative-improve gate: --session-id requires a value" >&2
          return 1
        }
        wait_job_cli_session_id="$2"
        shift 2
        ;;
      *)
        echo "iterative-improve gate: unknown argument: $1" >&2
        return 1
        ;;
    esac
  done
}

parse_check_wait_job_cli() {
  check_wait_job_cli_session_id=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --session-id)
        [ "$#" -ge 2 ] || {
          echo "iterative-improve gate: --session-id requires a value" >&2
          return 1
        }
        check_wait_job_cli_session_id="$2"
        shift 2
        ;;
      *)
        echo "iterative-improve gate: unknown argument: $1" >&2
        return 1
        ;;
    esac
  done
}

if [ "${1:-}" = "--reset" ]; then
  reset_state
  echo "iterative-improve gate reset"
  exit 0
fi

if [ "${1:-}" = "--approve-plan" ]; then
  [ "$#" -ge 2 ] || {
    echo "Usage: $0 --approve-plan <plan.md> [--session-id <id>]" >&2
    exit 1
  }
  plan_cli_arg="$2"
  session_cli_arg=$(parse_cli_session_id "$@") || exit 1
  approve_plan_cli "$plan_cli_arg" "$session_cli_arg"
  exit $?
fi

if [ "${1:-}" = "--next-round" ]; then
  [ "$#" -ge 2 ] || {
    echo "Usage: $0 --next-round <result.md> [--session-id <id>]" >&2
    exit 1
  }
  result_cli_arg="$2"
  session_cli_arg=$(parse_cli_session_id "$@") || exit 1
  next_round_cli "$result_cli_arg" "$session_cli_arg"
  exit $?
fi

if [ "${1:-}" = "--wait-job" ]; then
  [ "$#" -ge 2 ] || {
    echo "Usage: $0 --wait-job <job-id> --result <result.md> [--job-root .scratch/jobs] [--heartbeat-minutes 10] [--timeout-hours 6] [--session-id <id>]" >&2
    exit 1
  }
  shift
  parse_wait_job_cli "$@" || exit 1
  wait_job_cli "$wait_job_cli_job_id" "$wait_job_cli_session_id" "$wait_job_cli_result" "$wait_job_cli_job_root" "$wait_job_cli_heartbeat_minutes" "$wait_job_cli_timeout_hours"
  exit $?
fi

if [ "${1:-}" = "--check-wait-job" ]; then
  shift
  parse_check_wait_job_cli "$@" || exit 1
  check_wait_job_cli "$check_wait_job_cli_session_id"
  exit $?
fi

input=$(cat)

event=$(printf '%s' "$input" | jq -r '.hook_event_name // empty' 2>/dev/null)
tool_name=$(printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null)
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
tool_cwd=$(printf '%s' "$input" | jq -r '.tool_input.workdir // .tool_input.cwd // .tool_input.working_directory // .tool_input.directory // empty' 2>/dev/null)
effective_cwd="${tool_cwd:-$cwd}"
session_id=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)
set_session_files "$session_id"

if [ "$event" = "UserPromptSubmit" ]; then
  prompt=$(printf '%s' "$input" | jq -r '.prompt // empty' 2>/dev/null)

  if printf '%s' "$prompt" | grep -Eiq "$reset_regex"; then
    reset_state
    user_context "iterative-improve gate reset" "The iterative-improve gate has been reset. Stop the loop unless the user explicitly starts a new one."
    exit 0
  fi

  if prompt_has_trigger "$prompt"; then
    ensure_artifact_dirs
    write_state "loop_pending_plan" "$session_id" "$prompt"
    user_context "iterative-improve gate" "An iterative-improve request was detected. The gate has ensured the primary artifact directories exist: $primary_plan_dir/ and $primary_result_dir/. Before mutating files, perform a read-only planning phase, inspect local project rules, write a Markdown plan file under $primary_plan_dir/, then run .codex/hooks/iterative-improve-gate.sh --approve-plan <plan-file>. The plan must include goal, round, worktree/branch isolation, verification, one concrete future result file path under $primary_result_dir/, commit, merge, and cleanup. Round 1 must state that there is no previous result. For round 2 and later, the plan must analyze and cite the previous result file recorded by --next-round."
  fi

  exit 0
fi

if ! is_active; then
  exit 0
fi

command=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)
file_path=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
command_cwd=$(leading_cd_cwd "$command")
gate_state=$(state_value)
effective_cwd="${tool_cwd:-${command_cwd:-$cwd}}"

if [ "$event" = "Stop" ] && [ "${ITERATIVE_IMPROVE_ENABLE_STOP_CONTINUE:-0}" = "1" ]; then
  case "$gate_state" in
    loop_pending_plan)
      block_stop "iterative-improve gate: loop is waiting for a plan. Continue by writing a plan file and approving it with --approve-plan, or reset the gate."
      ;;
    plan_approved)
      block_stop "iterative-improve gate: plan is approved but the round is not closed. Continue implementation, verification, result writing, commit/merge/cleanup, then run --next-round or --reset."
      ;;
    waiting_job)
      exit 0
      ;;
  esac
  exit 0
fi

if [ "$event" = "PreToolUse" ]; then
  if [ "$tool_name" = "Bash" ] && is_gate_cli_command "$command"; then
    exit 0
  fi

  if [ "$gate_state" = "waiting_job" ]; then
    case "$tool_name" in
      Bash)
        if is_readonly_bash "$command"; then
          exit 0
        fi
        deny_pretool "iterative-improve gate: loop is waiting for job $(waiting_job_id). Only read-only checks and --check-wait-job are allowed."
        exit 0
        ;;
      apply_patch|Edit|Write)
        deny_pretool "iterative-improve gate: loop is waiting for job $(waiting_job_id). Do not write files until --check-wait-job reports done or failed."
        exit 0
        ;;
    esac
  fi

  if [ "$gate_state" != "plan_approved" ]; then
    case "$tool_name" in
      apply_patch)
        if is_plan_patch "$command"; then
          exit 0
        fi
        deny_pretool "iterative-improve gate: before plan approval, apply_patch may only write configured plan files."
        exit 0
        ;;
      Edit|Write)
        if is_plan_file "$file_path"; then
          exit 0
        fi
        deny_pretool "iterative-improve gate: before plan approval, only plan files may be written."
        exit 0
        ;;
      Bash)
        if is_readonly_bash "$command" || is_artifact_dir_setup_command "$command"; then
          exit 0
        fi
        deny_pretool "iterative-improve gate: before plan approval, only read-only exploration commands and explicit --approve-plan are allowed."
        exit 0
        ;;
    esac
  fi

  if [ "$gate_state" = "plan_approved" ] && is_main_worktree; then
    case "$tool_name" in
      apply_patch)
        if is_non_main_worktree_patch "$command"; then
          exit 0
        fi
        deny_pretool "iterative-improve gate: plan is approved, but this is the main worktree. Create and enter the planned worktree before editing code."
        exit 0
        ;;
      Edit|Write)
        if is_non_main_worktree_path "$file_path"; then
          exit 0
        fi
        deny_pretool "iterative-improve gate: plan is approved, but this is the main worktree. Create and enter the planned worktree before editing code."
        exit 0
        ;;
      Bash)
        if is_readonly_bash "$command" || is_cleanup_command "$command" || printf '%s' "$command" | grep -Eq 'git[[:space:]]+worktree[[:space:]]+add'; then
          exit 0
        fi
        deny_pretool "iterative-improve gate: in the main worktree, only read-only checks, git worktree add, restricted merge/cleanup, and gate CLI commands are allowed."
        exit 0
        ;;
    esac
  fi
fi

exit 0
