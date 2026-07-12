---
name: iterative-improve
description: Run a gate-enforced iterative improvement loop for a project, module, strategy, report pipeline, or product workflow. Use when the user gives an explicit command such as "/iterative-improve", "循环优化", or "iterative improvement", or asks an agent to repeatedly plan, implement, verify, review, and continue across rounds while obeying a mandatory gate, Plan Mode, worktrees or branch isolation, commits, and result artifacts.
---

# Iterative Improve

Run a controlled loop: **discover rules → activate gate → analyze prior result → plan → run a substantive experiment or product-quality verification → review evidence → write result → merge/cleanup → choose next round**.

This skill is generic. Do not hard-code one repository, metric, tool, branch name, directory layout, or Claude/Codex feature. Discover project rules from local files and enforce the required gate before any mutating iterative-improvement work.

## 0. Discover The Local Contract

Before the first round, inspect local sources of truth:

- Agent instructions: `AGENTS.md`, `CLAUDE.md`, `.agents/`, `.claude/`, docs under `docs/agents/` when present.
- Existing iteration artifacts: `plans/`, `results/`, `reports/`, or module/repository-specific equivalents.
- Verification commands from config, README, package metadata, scripts, CI files, or prior result files.
- Gate mechanisms: Codex hooks, Claude Code hooks, Git hooks, wrapper scripts, workflow state files, worktree rules, branch naming rules.

State assumptions only after this inspection. If the repo has stricter rules than this skill, follow the repo.

Default artifact directories are `plans/` and `results/` at the project root. If they are missing and the gate/installer did not already create them, create only those directories before writing the gate plan. Use `plans/*.md` for plan files and put the planned future result path under `results/*.md` unless project configuration explicitly overrides the gate directories.

## 1. Start Mandatory Gate

Using this skill requires a gate. Treat the gate as part of the skill contract, not an optional add-on.

Before planning or mutating files:

- If the project already defines an iteration gate, trigger it through the project's documented entrypoint.
- If the project does not define a gate and Codex or Claude Code hooks are available, run this repository's `install.sh` from the target project root to install the required project hook for the active tool.
- If no hook or equivalent enforcement mechanism is available, stop before implementation and tell the user that `/iterative-improve` cannot safely run without a gate.

Do not replace the gate with prompt-only discipline. Prompt discipline can explain what to do, but it is not a gate.

Default trigger commands:

- `/iterative-improve`
- `/iterative-improve <topic>`
- `循环优化`
- `循环优化：<topic>`
- `iterative improvement`
- `iterative improvement: <topic>`

The default gate is intentionally strict and line-based. Repository URLs, installation prompts, quoted docs, and ordinary mentions of `iterative-improve` do not activate it.

When the gate is active:

- Treat gate denial as a real process error, not an inconvenience.
- Read the denial message and satisfy the missing requirement.
- Do not delete state files unless the user asks to exit/cancel the loop or the gate provides a documented reset command.

If the gate cannot be activated, do not proceed with the loop. You may inspect files and propose installation steps, but do not edit project code, run experiments, commit, merge, or clean up as part of an iterative-improvement round.

### Optional Auto-Approve Hooks

`PermissionRequest` auto-approve hooks for `ExitPlanMode` are optional companion tools, not part of this skill's required gate. Do not install, vendor, or recreate third-party auto-approve hooks as part of `/iterative-improve`.

This skill's enforcement must come from the project gate, normally `UserPromptSubmit` and `PreToolUse`. Gate state should be session-scoped so one active loop does not block unrelated sessions in the same project. If a separate auto-approve hook is already installed, treat UI messages such as `Allowed by PermissionRequest hook` as approval of Claude Code's dialog only; the iterative-improve plan is valid only if the gate accepted the plan.

### Exiting A Gate

Use only documented exit paths. Typical examples:

- Ask the agent: `退出 gate`, `关闭循环优化`, `取消循环优化`, or equivalent.
- Run a project-provided reset command such as `bash .claude/hooks/optimization-gate.sh --reset`.
- As a last resort, use the documented state-file removal command, if the project explicitly supports it.

After exiting, state that the loop is canceled and stop iterative execution. Restarting requires activating the gate again.

## 2. Plan Phase

Use real Plan Mode when available. If Plan Mode tools are unavailable or cannot be auto-approved safely, use the gate's read-only planning state; if no gate can enforce that state, stop before implementation.

### Required Call Order (do not reorder)

The gate and Plan Mode have a strict dependency. Follow this exact sequence:

1. **Enter planning state** — in Claude Code, call `EnterPlanMode`; in Codex, rely on the active gate state created by the trigger prompt.
2. **Read** relevant code/config/results. For round 2+, read the previous result file.
3. **Write the plan file** to the path returned by `EnterPlanMode` or to the configured plan directory. The gate only allows writes to plan-directory files while `state != "plan_approved"`.
4. **Approve the plan** — in Claude Code, call `ExitPlanMode`; in Codex, run `.codex/hooks/iterative-improve-gate.sh --approve-plan <plan.md>`. The gate validates the plan content and transitions to `plan_approved`.

Do NOT write implementation files before entering planning state. The gate will deny implementation writes until a valid plan is approved.

### Planning Rules

- Read relevant code/config/results before designing changes.
- For round 2 and later, read the previous round's result file before writing the next plan.
- The next plan must explicitly analyze the previous result: what passed, what failed, what was kept/discarded, and why the next bottleneck follows from that evidence.
- Do not edit code, run migrations, run long experiments, or commit during planning.
- Plan only the next round. Do not pre-plan all future rounds.
- Choose one primary bottleneck for the round.
- Prefer structural improvements over blind parameter tuning unless the user asked for tuning.
- Write the actual gate plan as a Markdown file under `plans/` by default. Do not rely on an internal UI task plan or checklist as the gate plan.

Each plan file must include:

- Goal and success criteria.
- Current state and previous-round findings. For round 1, state that there is no previous result. For round 2 and later, include a `Previous Result Analysis` section with the previous result file path.
- Scope and explicit non-goals.
- Implementation approach with affected subsystems.
- Verification commands and acceptance criteria.
- Risk/revert plan.
- A concrete result file path under the project's result directory.
- Execution logistics required by the project: worktree, branch, commit, merge, cleanup, or deployment steps.

The gate must validate the plan before implementation. Make the plan satisfy the active gate exactly. At approval time, the plan file must exist in a configured plan directory; the planned result file path must be named under a configured result directory, but the result file does not need to exist yet.

## 3. Worktree And Branch Isolation

Before mutating files, follow the project's isolation policy.

Default generic policy:

- Use a dedicated worktree/branch for multi-round loops or risky changes.
- Use one worktree for the whole loop, not one worktree per round.
- Do not hard-code the base branch; discover it with Git.
- Prefer generic `improve/*` branches and `<repo>-improve-*` worktrees unless project rules specify another naming scheme. Existing `opt/*` naming is acceptable when the project uses it.
- Do not merge from inside the loop worktree unless project rules explicitly allow it.
- If the project has data directories or large local artifacts, follow its symlink/copy safety rules exactly.

For tiny documentation-only or single-file fixes, a worktree may be unnecessary only if the active gate and project rules explicitly allow direct edits.

## 4. Execute One Round

For each round:

1. Confirm the plan for this round exists.
2. Implement only the planned change.
3. Remove only unused code created by this round.
4. Run the planned verification.
5. Generate or inspect real output when output quality matters.
6. Commit if the project workflow requires per-round commits.
7. Write the result file (see §6).
8. **Reset the gate for the next round** (see §6.5): use the active tool's gate script, for example `bash .codex/hooks/iterative-improve-gate.sh --next-round <result.md>` or `bash .claude/hooks/iterative-improve-gate.sh --next-round`.

Do not continue to the next round just because implementation finished. Verification and review are part of the round.

### 4.1. What Counts As A Round

A round counts only when it answers the user's improvement question with substantive evidence.

For strategy, research, ranking, portfolio, product-metric, or performance optimization work, a counted round must include:

- A baseline or current-state comparator.
- One explicit candidate hypothesis, intervention, or configuration under test.
- A verification artifact that measures the candidate against the comparator. Use the project's domain metrics, for example Sharpe, CAGR, MDD, exposure, turnover, freshness, lineage, execution feasibility, latency, accuracy, conversion, or defect rate.
- A keep/discard/continue decision grounded in that evidence.
- A next bottleneck that follows from the measured result, not from implementation convenience.

Do not count these as improvement rounds:

- Gate setup, Plan Mode plumbing, hook installation, worktree creation, symlink setup, queue registration, heartbeat wiring, or report-template work.
- Preflight, input-closure, job-YAML, artifact-path, dependency, or environment fixes that merely make an experiment runnable.
- A failed long job whose only finding is missing files, broken paths, invalid CLI arguments, queue visibility, or other infrastructure failure.
- Static wiring checks when the user's requested goal requires empirical optimization.

Treat those as **setup repair** or **round repair**. Fix them when safe and required, write a setup/repair note if useful, but resume the same round until a real experiment result exists. If the active gate increments rounds mechanically after any result file, the result must clearly say `round_not_counted: setup_repair` or equivalent, and the next plan must continue the same substantive round number in its title/body.

When in doubt, ask: "Did this round produce new evidence about the thing the user wanted improved?" If the answer is no, do not claim it consumed a user-requested round.

### 4.2. Separate Setup Repair From Experiment Rounds

Maintain two ledgers during the loop:

- **Setup repair ledger**: gate fixes, worktree setup, queue plumbing, preflight coverage, missing input closure, dependency fixes, artifact-path fixes, retry scaffolding, and any work needed only to make the experiment runnable.
- **Experiment round ledger**: user-counted rounds that test an improvement hypothesis and produce comparable evidence against a baseline.

Setup repair can happen before or inside an experiment round, but it does not consume the user's requested round budget. If the user asked for `N` rounds, deliver `N` experiment rounds unless the loop stops for user judgment, missing data, budget, permissions, or an explicit stop condition.

When a setup repair is needed:

1. Record the repair in the current plan/result or a small setup note.
2. Fix it only as far as needed to unblock the planned experiment.
3. Re-run the same experiment round after the repair.
4. Keep the experiment round number unchanged until comparable strategy/product evidence exists.

Do not let automation artifacts define success. A green preflight, a queued job, a heartbeat, or a passed static readiness check is a setup milestone. It becomes an experiment round only after it yields the user's target evidence, such as a metric comparison, output quality review, or accepted empirical diagnosis.

### 4.5. Long Jobs And Codex Heartbeats

If a planned verification or experiment is expected to take longer than the current interactive session should wait, do not poll in the agent session. Submit the project's long-running job through its queue, then put the Codex gate into a durable wait state:

```bash
bash .codex/hooks/iterative-improve-gate.sh \
  --wait-job <job-id> \
  --result <future-result.md>
```

This records the bound job id, the future result file, the job root, and heartbeat timing in the session-scoped gate state. While the gate is in `waiting_job`, only read-only checks and gate commands are allowed. Code edits, result writes, commits, merges, and cleanup stay blocked until the bound job reaches `done` or `failed`.

For Codex Desktop, create a heartbeat automation attached to the current task after `--wait-job` succeeds. The heartbeat prompt should do only this:

- Run `bash .codex/hooks/iterative-improve-gate.sh --check-wait-job`.
- If the job is `pending`, `running`, or missing from the queue, reply with a short status only. Do not read logs, inspect artifacts, or mutate files.
- If the job is `done`, read only the done marker, job YAML, declared summary/outputs, and at most the last 200 log lines; then write the round result, commit/merge/cleanup according to project rules, and run `--next-round <result.md>`.
- If the job is `failed`, read only the failed marker, job YAML, declared failed-analysis report or summary, and at most the last 200 log lines; then write a failure result and run `--next-round <result.md>` or stop if the failure needs user judgment.

`--check-wait-job` writes `.scratch/jobs/auto_analyze/<job-id>.consumed` when it observes `done` or `failed`, then restores the gate to `plan_approved` so the same round can finish normally. It must bind to one job id only; never scan the global job queue, latest-completed pointers, or unrelated reports.

The job worker must not call Codex, change code, merge branches, or decide the next experiment. Its responsibility is only to produce durable markers, logs, summaries, and outputs. Codex resumes the iterative loop after the heartbeat observes the marker.

## 5. Review

Run the strongest available review method:

- Project-specific review skill/tool when present.
- Existing test/CI/report validation.
- A focused self-review of the diff and output.
- External/web research only when the topic benefits from current information or the project requires it.

Review for:

- Correctness against the plan.
- Regression risk.
- Data/schema/interface compatibility.
- Safety constraints and forbidden side effects.
- Output quality or metric quality, as appropriate for the module.

Do not invent a universal metric. Use the project's domain metrics when they exist; otherwise use observable quality criteria.

## 6. Result File

Each round writes exactly one result file in the discovered results directory. Use `results/` by default unless project configuration explicitly overrides it.

Include:

- What changed.
- Verification commands and outcomes.
- Output/metric comparison when applicable.
- Review findings by severity.
- Keep/discard decision for the round.
- The single biggest bottleneck for the next round.
- A `Next Round Handoff` section that names the evidence-backed next bottleneck, recommends the next plan focus, and lists any stop conditions.

Do not report final success from memory; read the actual files/logs/results.

### 6.1. Experiment-Grade Results

When the user asked for optimization or iterative improvement, the result file must make the evidence easy to audit. If the project has quantitative metrics, include a compact comparison table with at least:

- Baseline/current strategy or behavior.
- Candidate/intervention.
- Measurement window or dataset.
- Primary metrics and practical constraints relevant to the request.
- Relative deltas versus baseline.
- Freshness, lineage, provenance, causal, safety, or production-readiness checks when the project has those contracts.
- Decision: keep, discard, retry current round after setup repair, or continue exploring.

For Quant-style strategy work, a result that lacks Sharpe/CAGR/MDD/exposure/cash/trade or equivalent lot/execution metrics is not a completed optimization round unless the plan explicitly scoped a non-metric diagnostic and the user accepted that scope. Record it as setup repair or diagnostic, not as a counted optimization round.

If a job fails before producing the intended metric artifact, write a failure result, diagnose the blocker, and continue or stop according to project policy. Do not present that failure as evidence that the strategy hypothesis succeeded or failed unless the failure itself is the hypothesis under test.

## 6.5. Reset Gate Between Rounds

**After writing the result file and committing, reset the gate state before starting the next round.** This is mandatory — without it, the gate stays at `plan_approved` and all subsequent rounds skip planning.

Run the gate's documented next-round command. In Codex, pass the result file path so the next plan must cite it:

```bash
bash .codex/hooks/iterative-improve-gate.sh --next-round results/round-01.md
```

In Claude Code, use:

```bash
bash .claude/hooks/iterative-improve-gate.sh --next-round
```

This transitions the gate state from `plan_approved` back to `loop_pending_plan`, which means:
- The next round's code changes will be blocked until a new plan is approved
- the next round must go through the tool-appropriate planning approval path again

**Do not start the next round without running this command.** If the gate state is still `plan_approved`, the agent will skip planning and go straight to implementation, violating the iterative-improve contract.

If the round was paused with `--wait-job`, call `--check-wait-job` first. Only after it reports `done` or `failed` and restores `plan_approved` should the agent write the result and call `--next-round`.

## 7. Continue Or Stop

Continue when:

- Max rounds has not been reached.
- Verification passed or produced actionable findings.
- The next bottleneck is clear and in scope.
- The next plan can cite and analyze the latest result file.

Stop when:

- Max rounds reached.
- Two consecutive rounds produce no substantive findings.
- Further work needs user judgment, credentials, new data, budget, or external access.
- The latest result shows the approach is not worth continuing.
- The previous result file is missing, unreadable, or too ambiguous to justify the next round.
- The user exits/cancels the gate.

When stopping, summarize the loop with links/paths to plans, results, commits, and remaining risks.

## 8. Safety Defaults

- Never bypass hooks or gates silently.
- Never run this skill in implementation mode without an active gate.
- Never use destructive Git commands unless the user explicitly asks and project rules allow them.
- Never overwrite unrelated user changes.
- Never treat a failed gate as permission to manually mutate state.
- Keep changes surgical: every changed line must trace to the current round's plan.
- Prefer deterministic scripts/hooks for fragile enforcement; use prompts only for judgment.
