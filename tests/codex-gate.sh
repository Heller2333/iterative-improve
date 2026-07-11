#!/bin/bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_HOOK="$ROOT/scripts/codex-gate.sh"
TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

contains_deny() {
  printf '%s' "$1" | grep -Eq '"permissionDecision"[[:space:]]*:[[:space:]]*"deny"'
}

state_file() {
  local dir="$1"
  find "$dir/.scratch/agent-state" -maxdepth 1 -type f -name 'iterative-improve-gate*.json' -print | sed -n '1p'
}

state_value() {
  local dir="$1"
  jq -r '.state // empty' "$(state_file "$dir")"
}

previous_result_value() {
  local dir="$1"
  jq -r '.previous_result_file // empty' "$(state_file "$dir")"
}

waiting_job_value() {
  local dir="$1"
  jq -r '.waiting_job.id // empty' "$(state_file "$dir")"
}

make_project() {
  local name="$1"
  local dir="$TMP_ROOT/$name"
  mkdir -p "$dir/.codex/hooks"
  git -C "$dir" init -q
  git -C "$dir" -c user.name=Test -c user.email=test@example.com commit --allow-empty -m init -q
  cp "$SOURCE_HOOK" "$dir/.codex/hooks/iterative-improve-gate.sh"
  chmod +x "$dir/.codex/hooks/iterative-improve-gate.sh"
  printf '%s\n' "$dir"
}

run_prompt() {
  local dir="$1"
  local prompt="$2"
  local session_id="${3:-test-session}"
  local payload
  payload=$(jq -n \
    --arg prompt "$prompt" \
    --arg session_id "$session_id" \
    '{hook_event_name: "UserPromptSubmit", prompt: $prompt, session_id: $session_id}')
  printf '%s' "$payload" | "$dir/.codex/hooks/iterative-improve-gate.sh" >/dev/null
}

run_pretool_bash() {
  local dir="$1"
  local command="$2"
  local session_id="${3:-test-session}"
  local payload
  payload=$(jq -n \
    --arg cwd "$dir" \
    --arg command "$command" \
    --arg session_id "$session_id" \
    '{
      hook_event_name: "PreToolUse",
      tool_name: "Bash",
      cwd: $cwd,
      session_id: $session_id,
      tool_input: {command: $command}
    }')
  printf '%s' "$payload" | "$dir/.codex/hooks/iterative-improve-gate.sh"
}

run_pretool_patch() {
  local dir="$1"
  local patch="$2"
  local session_id="${3:-test-session}"
  local payload
  payload=$(jq -n \
    --arg cwd "$dir" \
    --arg command "$patch" \
    --arg session_id "$session_id" \
    '{
      hook_event_name: "PreToolUse",
      tool_name: "apply_patch",
      cwd: $cwd,
      session_id: $session_id,
      tool_input: {command: $command}
    }')
  printf '%s' "$payload" | "$dir/.codex/hooks/iterative-improve-gate.sh"
}

assert_denied() {
  local output="$1"
  local label="$2"
  if ! contains_deny "$output"; then
    echo "Expected deny: $label"
    printf '%s\n' "$output"
    exit 1
  fi
}

assert_allowed() {
  local output="$1"
  local label="$2"
  if contains_deny "$output"; then
    echo "Expected allow: $label"
    printf '%s\n' "$output"
    exit 1
  fi
}

write_r1_plan() {
  local dir="$1"
  mkdir -p "$dir/plans" "$dir/results"
  cat > "$dir/plans/r1.md" <<'EOF'
# R1 Plan

## Goal And Success Criteria
Goal: improve the report pipeline. Success criteria: verification passes.

## Round
R1. There is no previous result.

## Worktree And Branch Isolation
Use a project-improve-r1 worktree and an improve/r1 branch.

## Verification
Run focused tests and validation commands.

## Result Artifact
Write results/r1.md.

## Commit Merge Cleanup
Commit the round, merge the branch, and cleanup the worktree.
EOF
}

write_r2_plan_without_previous() {
  local dir="$1"
  cat > "$dir/plans/r2-bad.md" <<'EOF'
# R2 Plan

## Goal And Success Criteria
Goal: improve the next bottleneck. Success criteria: verification passes.

## Round
R2.

## Worktree And Branch Isolation
Use a project-improve-r2 worktree and an improve/r2 branch.

## Verification
Run focused tests and validation commands.

## Result Artifact
Write results/r2.md.

## Commit Merge Cleanup
Commit the round, merge the branch, and cleanup the worktree.
EOF
}

write_r2_plan_with_previous() {
  local dir="$1"
  cat > "$dir/plans/r2.md" <<'EOF'
# R2 Plan

## Goal And Success Criteria
Goal: improve the bottleneck found in R1. Success criteria: verification passes.

## Round
R2.

## Previous Result Analysis
Previous result file: results/r1.md. R1 passed basic verification but left the next bottleneck open.

## Worktree And Branch Isolation
Use a project-improve-r2 worktree and an improve/r2 branch.

## Verification
Run focused tests and validation commands.

## Result Artifact
Write results/r2.md.

## Commit Merge Cleanup
Commit the round, merge the branch, and cleanup the worktree.
EOF
}

dir=$(make_project "codex-gate")
run_prompt "$dir" "循环优化：report pipeline，最多 2 轮"

assert_allowed "$(run_pretool_bash "$dir" "rg -n Goal plans")" "read-only rg before approval"
assert_allowed "$(run_pretool_bash "$dir" "git diff --stat")" "git diff before approval"
assert_denied "$(run_pretool_bash "$dir" "python3 -m pytest")" "python before approval"
assert_denied "$(run_pretool_bash "$dir" "pytest tests")" "pytest before approval"
assert_denied "$(run_pretool_bash "$dir" "git commit -m test")" "git commit before approval"

plan_patch='*** Begin Patch
*** Add File: plans/from-patch.md
+# Plan
*** End Patch'
code_patch='*** Begin Patch
*** Add File: src/app.py
+print("no")
*** End Patch'
assert_allowed "$(run_pretool_patch "$dir" "$plan_patch")" "plan patch before approval"
assert_denied "$(run_pretool_patch "$dir" "$code_patch")" "code patch before approval"

mkdir -p "$dir/plans"
echo "# Bad plan" > "$dir/plans/bad.md"
if "$dir/.codex/hooks/iterative-improve-gate.sh" --approve-plan plans/bad.md >/tmp/iig-bad-approve.out 2>&1; then
  echo "Expected bad plan approval to fail"
  cat /tmp/iig-bad-approve.out
  exit 1
fi

write_r1_plan "$dir"
"$dir/.codex/hooks/iterative-improve-gate.sh" --approve-plan plans/r1.md >/dev/null
[ "$(state_value "$dir")" = "plan_approved" ] || {
  echo "Expected plan_approved after R1 approval"
  cat "$(state_file "$dir")"
  exit 1
}

assert_denied "$(run_pretool_patch "$dir" "$code_patch")" "main worktree patch after approval"
assert_denied "$(run_pretool_bash "$dir" "python3 script.py")" "main worktree python after approval"
assert_allowed "$(run_pretool_bash "$dir" "git worktree add ../codex-gate-improve-r1 -b improve/r1")" "worktree add after approval"

worktree_dir="$TMP_ROOT/codex-gate-improve-r1"
git -C "$dir" worktree add -q "$worktree_dir" -b improve/r1
assert_allowed "$(run_pretool_bash "$dir" "cd $worktree_dir && ln -sfn /tmp/source code/data/processed/")" "mutating bash after cd into non-main worktree"
assert_denied "$(run_pretool_bash "$dir" "cd $dir && ln -sfn /tmp/source code/data/processed/")" "mutating bash after cd into main worktree"

worktree_patch="*** Begin Patch
*** Add File: $worktree_dir/results/worktree.md
+# Worktree Result
*** End Patch"
main_abs_patch="*** Begin Patch
*** Add File: $dir/results/main.md
+# Main Result
*** End Patch"
assert_allowed "$(run_pretool_patch "$dir" "$worktree_patch")" "absolute patch into non-main worktree after approval"
assert_denied "$(run_pretool_patch "$dir" "$main_abs_patch")" "absolute patch into main worktree after approval"

cat > "$dir/results/r1.md" <<'EOF'
# R1 Result

Verification passed. Next bottleneck: result-driven planning.
EOF
"$dir/.codex/hooks/iterative-improve-gate.sh" --next-round results/r1.md >/dev/null
[ "$(state_value "$dir")" = "loop_pending_plan" ] || {
  echo "Expected loop_pending_plan after next-round"
  cat "$(state_file "$dir")"
  exit 1
}
[ "$(previous_result_value "$dir")" = "results/r1.md" ] || {
  echo "Expected previous_result_file to be results/r1.md"
  cat "$(state_file "$dir")"
  exit 1
}

write_r2_plan_without_previous "$dir"
if "$dir/.codex/hooks/iterative-improve-gate.sh" --approve-plan plans/r2-bad.md >/tmp/iig-r2-bad.out 2>&1; then
  echo "Expected R2 plan without previous result path to fail"
  cat /tmp/iig-r2-bad.out
  exit 1
fi

write_r2_plan_with_previous "$dir"
"$dir/.codex/hooks/iterative-improve-gate.sh" --approve-plan plans/r2.md >/dev/null
[ "$(state_value "$dir")" = "plan_approved" ] || {
  echo "Expected plan_approved after R2 approval"
  cat "$(state_file "$dir")"
  exit 1
}

mkdir -p "$dir/.scratch/jobs/pending" "$dir/.scratch/jobs/running" "$dir/.scratch/jobs/done" "$dir/.scratch/jobs/failed"
cat > "$dir/.scratch/jobs/pending/job-r2.yaml" <<'EOF'
id: job-r2
command: echo ok
log: .scratch/jobs/logs/job-r2.log
EOF

"$dir/.codex/hooks/iterative-improve-gate.sh" --wait-job job-r2 --result results/r2.md >/dev/null
[ "$(state_value "$dir")" = "waiting_job" ] || {
  echo "Expected waiting_job after --wait-job"
  cat "$(state_file "$dir")"
  exit 1
}
[ "$(waiting_job_value "$dir")" = "job-r2" ] || {
  echo "Expected waiting job id to be job-r2"
  cat "$(state_file "$dir")"
  exit 1
}

assert_allowed "$(run_pretool_bash "$dir" "git status --short")" "read-only bash while waiting for job"
assert_denied "$(run_pretool_bash "$dir" "python3 script.py")" "python while waiting for job"
assert_denied "$(run_pretool_patch "$dir" "$code_patch")" "patch while waiting for job"

pending_check=$("$dir/.codex/hooks/iterative-improve-gate.sh" --check-wait-job)
printf '%s' "$pending_check" | jq -e '.status == "pending"' >/dev/null || {
  echo "Expected pending wait-job check"
  printf '%s\n' "$pending_check"
  exit 1
}
[ "$(state_value "$dir")" = "waiting_job" ] || {
  echo "Expected waiting_job after pending check"
  cat "$(state_file "$dir")"
  exit 1
}

rm -f "$dir/.scratch/jobs/pending/job-r2.yaml"
cat > "$dir/.scratch/jobs/done/job-r2.json" <<'EOF'
{"id":"job-r2","status":"done","summary":".scratch/jobs/summaries/job-r2.json"}
EOF
done_check=$("$dir/.codex/hooks/iterative-improve-gate.sh" --check-wait-job)
printf '%s' "$done_check" | jq -e '.status == "done" and .result_file == "results/r2.md"' >/dev/null || {
  echo "Expected done wait-job check"
  printf '%s\n' "$done_check"
  exit 1
}
[ "$(state_value "$dir")" = "plan_approved" ] || {
  echo "Expected plan_approved after done check"
  cat "$(state_file "$dir")"
  exit 1
}
[ -f "$dir/.scratch/jobs/auto_analyze/job-r2.consumed" ] || {
  echo "Expected consumed marker for job-r2"
  exit 1
}

cat > "$dir/results/r2.md" <<'EOF'
# R2 Result

Job completed and result was recovered.
EOF
"$dir/.codex/hooks/iterative-improve-gate.sh" --next-round results/r2.md >/dev/null
[ "$(state_value "$dir")" = "loop_pending_plan" ] || {
  echo "Expected loop_pending_plan after R2 next-round"
  cat "$(state_file "$dir")"
  exit 1
}
[ "$(previous_result_value "$dir")" = "results/r2.md" ] || {
  echo "Expected previous_result_file to be results/r2.md"
  cat "$(state_file "$dir")"
  exit 1
}
if jq -e 'has("waiting_job")' "$(state_file "$dir")" >/dev/null; then
  echo "Expected waiting_job state to be cleared after next-round"
  cat "$(state_file "$dir")"
  exit 1
fi

write_r2_plan_with_previous "$dir"
sed 's/results\/r1.md/results\/r2.md/g' "$dir/plans/r2.md" > "$dir/plans/r3.md"
"$dir/.codex/hooks/iterative-improve-gate.sh" --approve-plan plans/r3.md >/dev/null
"$dir/.codex/hooks/iterative-improve-gate.sh" --wait-job job-r3 --result results/r3.md >/dev/null
cat > "$dir/.scratch/jobs/failed/job-r3.json" <<'EOF'
{"id":"job-r3","status":"failed","summary":".scratch/jobs/failed_analysis/job-r3.md"}
EOF
failed_check=$("$dir/.codex/hooks/iterative-improve-gate.sh" --check-wait-job)
printf '%s' "$failed_check" | jq -e '.status == "failed" and .result_file == "results/r3.md"' >/dev/null || {
  echo "Expected failed wait-job check"
  printf '%s\n' "$failed_check"
  exit 1
}
[ "$(state_value "$dir")" = "plan_approved" ] || {
  echo "Expected plan_approved after failed check"
  cat "$(state_file "$dir")"
  exit 1
}
[ -f "$dir/.scratch/jobs/auto_analyze/job-r3.consumed" ] || {
  echo "Expected consumed marker for job-r3"
  exit 1
}

echo "codex gate cases passed"
