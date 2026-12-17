---
name: iterative-improve
description: Run a gate-enforced iterative improvement loop for a project, module, strategy, report pipeline, or product workflow. Use when the user gives an explicit command such as "/iterative-improve", "循环优化", or "iterative improvement", or asks an agent to repeatedly plan, implement, verify, review, and continue across rounds while obeying a mandatory gate, Plan Mode, worktrees or branch isolation, commits, and result artifacts.
---

# Iterative Improve

Controlled loop: **discover rules → activate gate → analyze prior result → plan → run substantive experiment/verification → review evidence → write result → merge/cleanup → choose next round**.

Generic by design: never hard-code one repo, metric, tool, branch name, layout, or Claude/Codex feature. Discover local rules and enforce the required gate before any mutating work.

## 0. Discover The Local Contract

Before round 1, inspect:
- Agent instructions: `AGENTS.md`, `CLAUDE.md`, `.agents/`, `.claude/`, `docs/agents/`.
- Existing iteration artifacts: `plans/`, `results/`, `reports/`, or project equivalents.
- Verification commands: config, README, package metadata, scripts, CI, prior results.
- Gate mechanisms: Codex/Claude Code hooks, Git hooks, wrapper scripts, workflow state, worktree/branch rules.

If the repo has stricter rules than this skill, follow the repo. Default artifact directories are `plans/*.md` and `results/*.md` at repo root (create only those if missing and not overridden).

## 1. Mandatory Gate

A real gate is part of the skill contract — never substitute prompt-only discipline.

- Trigger the project's documented gate entrypoint; if none exists and Codex/Claude Code hooks are available, run this skill repo's `install.sh` from target repo root. If no enforcement mechanism exists, stop before implementation and inform the user.
- Default line-based trigger commands: `/iterative-improve [<topic>]`, `循环优化[：<topic>]`, `iterative improvement[: <topic>]`. URLs, install prompts, quoted docs, and casual mentions do not activate it.
- Treat gate denials as real process errors: read the message and satisfy the missing requirement. Never delete state files unless exiting via documented paths.
- If the gate cannot activate, you may inspect and propose setup, but never edit code, run experiments, commit, merge, or clean up.
- **Optional auto-approve hooks**: `PermissionRequest` hooks for `ExitPlanMode` are optional UI helpers, never the required gate (do not install/vendor them). Enforcement comes from session-scoped `UserPromptSubmit` / `PreToolUse` hooks; `Allowed by PermissionRequest hook` approves only the dialog, not the plan.
- **Exiting**: `退出 gate` / `关闭循环优化` / `取消循环优化`, project reset command (e.g. `bash .claude/hooks/optimization-gate.sh --reset`), or documented state-file removal. After exit, state the loop is canceled and stop; restarting requires re-activating the gate.

## 2. Plan Phase

Use real Plan Mode when available (or the gate's read-only planning state).

**Required call order (do not reorder)**:
1. **Enter planning state** — Claude Code: `EnterPlanMode`; Codex: active gate state from trigger prompt.
2. **Read** relevant code/config/results (round 2+: MUST read previous round's result file).
3. **Write plan file** to the `EnterPlanMode` path or configured `plans/` directory (gate blocks non-plan writes while `state != "plan_approved"`).
4. **Approve plan** — Claude Code: `ExitPlanMode`; Codex: `.codex/hooks/iterative-improve-gate.sh --approve-plan <plan.md>`.

Planning rules:
- Plan only the next round (never pre-plan all future rounds); pick one primary bottleneck; prefer structural improvements over blind parameter tuning unless requested.
- Do not edit code, run migrations/long experiments, or commit during planning.
- Write an actual Markdown file under `plans/` (never rely on an internal UI checklist). At approval time, the plan must exist in `plans/` and name a future result path under `results/` (result file need not exist yet).
- Round 2+ plans must include a `Previous Result Analysis` section citing the prior result path.
- Full required plan-file checklist → [references/round_rubrics_and_long_jobs.md](references/round_rubrics_and_long_jobs.md).

## 3. Worktree & Branch Isolation

- Use one dedicated worktree/branch for the whole loop (not one per round) for multi-round or risky changes.
- Discover base branch with Git (never hard-code); prefer `improve/*` branches and `<repo>-improve-*` worktrees (`opt/*` acceptable if project convention).
- Do not merge from inside the loop worktree unless project rules allow it; follow project symlink/copy rules for large data dirs.
- Direct edits without a worktree are allowed only for tiny doc/single-file fixes explicitly permitted by gate and project rules.

## 4. Execute One Round

1. Confirm current round plan exists.
2. Implement only the planned change; remove only unused code created by this round.
3. Run planned verification and inspect real outputs.
4. Review diff & evidence using strongest available method (project review skill, tests/CI, focused self-review; external search only if needed).
5. Commit if project workflow requires per-round commits.
6. Write exactly one result file under `results/` (read actual files/logs — never report from memory; include `Next Round Handoff`).
7. **Reset gate for next round** (see §5).

### Experiment Rounds vs Setup Repair

A round counts ONLY when it produces substantive evidence answering the user's improvement question (baseline comparator + candidate hypothesis + measured domain metrics + keep/discard decision + evidence-backed next bottleneck).

Maintain two ledgers: **Setup repair ledger** (gate/worktree/queue/preflight/dependency/path fixes, failed infrastructure jobs) vs **Experiment round ledger** (user-counted rounds). Setup repairs never consume the user's round budget; if a gate increments mechanically, mark `round_not_counted: setup_repair` and keep the substantive round number.
Full round-counting and experiment-grade result rubrics → [references/round_rubrics_and_long_jobs.md](references/round_rubrics_and_long_jobs.md).

### Long Jobs & Codex Heartbeats

For long experiments, submit via the project's queue (never poll inline) and pause the Codex gate:
```bash
bash .codex/hooks/iterative-improve-gate.sh \
  --wait-job <job-id> \
  --result <future-result.md>
```
While in `waiting_job`, only read-only checks and gate commands are permitted. Attach a Codex Desktop heartbeat bound strictly to that single job calling `--check-wait-job` (never scan global queues). Full heartbeat prompt contract & worker boundaries → [references/round_rubrics_and_long_jobs.md](references/round_rubrics_and_long_jobs.md).

## 5. Reset Gate Between Rounds (Mandatory)

After writing the result file and committing, reset the gate from `plan_approved` back to `loop_pending_plan` before starting the next round (otherwise planning is skipped):

```bash
# Codex (pass result path so next plan must cite it):
bash .codex/hooks/iterative-improve-gate.sh --next-round results/round-01.md

# Claude Code:
bash .claude/hooks/iterative-improve-gate.sh --next-round
```

If paused with `--wait-job`, run `--check-wait-job` first; only after it observes `done`/`failed` and restores `plan_approved` may you write the result and run `--next-round`.

## 6. Continue Or Stop

- **Continue** when: max rounds not reached; verification passed or yielded actionable findings; next bottleneck is clear and in scope; next plan can cite/analyze the latest result file.
- **Stop** when: max rounds reached; 2 consecutive rounds yield no substantive findings; further work needs user judgment/credentials/new data/budget/external access; latest result shows the approach is not worth continuing; previous result file is missing/unreadable/ambiguous; user exits the gate.
- On stop, summarize with links/paths to plans, results, commits, and remaining risks.

## 7. Safety Defaults

- Never bypass hooks/gates silently or run implementation mode without an active gate.
- Never use destructive Git commands unless explicitly requested and allowed by project rules.
- Never overwrite unrelated user changes or treat gate denial as permission to mutate state manually.
- Keep edits surgical (every changed line traces to current round's plan); prefer deterministic scripts/hooks over prompt-only enforcement.
