# Iterative Improve — Phase Rubrics, Result Contract & Long-Job Heartbeats

Detailed plan/result rubrics, setup-repair separation, and Codex heartbeat rules
supporting `SKILL.md`.

## 1. Required Plan File Sections (`plans/*.md`)

Every round plan file must contain:
- Goal and success criteria.
- Current state and previous-round findings:
  - Round 1: state that there is no previous result.
  - Round 2+: include a `Previous Result Analysis` section citing the previous result file
    path (what passed, what failed, what was kept/discarded, why the next bottleneck follows).
- Scope and explicit non-goals.
- Implementation approach with affected subsystems.
- Verification commands and acceptance criteria.
- Risk/revert plan.
- A concrete future result file path under the configured results directory (`results/*.md`
  by default; the result file does not need to exist yet at approval time).
- Required project logistics: worktree, branch, commit, merge, cleanup, or deployment steps.

## 2. What Counts As A Round vs Setup Repair

Maintain two separate ledgers throughout the loop:
- **Setup repair ledger**: gate fixes, Plan Mode plumbing, hook installation, worktree/symlink
  setup, queue registration, heartbeat wiring, preflight/input-closure/job-YAML/artifact-path/
  dependency fixes, report-template work, or failed long jobs whose only finding is
  infrastructure failure.
- **Experiment round ledger**: user-counted rounds that answer the user's improvement
  question with substantive empirical evidence.

A counted round for strategy, research, ranking, portfolio, product-metric, or performance
optimization MUST include:
- A baseline or current-state comparator.
- One explicit candidate hypothesis, intervention, or configuration under test.
- A verification artifact measuring candidate vs comparator on domain metrics (e.g. Sharpe,
  CAGR, MDD, exposure, turnover, freshness, lineage, execution feasibility, latency, accuracy,
  conversion, defect rate).
- A keep/discard/continue decision grounded in that evidence.
- A next bottleneck following from measured results, not implementation convenience.

Setup repair handling:
1. Record the repair in the current plan/result or a small setup note.
2. Fix only as far as needed to unblock the planned experiment.
3. Re-run the same experiment round after the repair without advancing the user's round
   budget (`N` requested rounds = `N` experiment rounds).
4. If the gate increments mechanically on any result file, mark `round_not_counted: setup_repair`
   in the result and keep the same substantive round number in the next plan title/body.

Green preflights, queued jobs, heartbeats, and static wiring checks are setup milestones,
never counted optimization rounds.

## 3. Long Jobs And Codex Heartbeats

When planned verification exceeds interactive session time, submit via the project's queue
and put the Codex gate into durable wait state:

```bash
bash .codex/hooks/iterative-improve-gate.sh \
  --wait-job <job-id> \
  --result <future-result.md>
```

- Records bound job id, future result file, job root, and heartbeat timing in session-scoped
  gate state. While in `waiting_job`, only read-only checks and gate commands are allowed;
  code edits, result writes, commits, merges, and cleanup stay blocked until `done` or `failed`.
- Attach a Codex Desktop heartbeat automation to the current task whose prompt does ONLY:
  1. Run `bash .codex/hooks/iterative-improve-gate.sh --check-wait-job`.
  2. If `pending`, `running`, or missing from queue: reply with a short status only — do NOT
     read logs, inspect artifacts, or mutate files.
  3. If `done`: read ONLY the done marker, job YAML, declared summary/outputs, and at most
     the last 200 log lines; write the round result, commit/merge/cleanup per project rules,
     and run `--next-round <result.md>`.
  4. If `failed`: read ONLY the failed marker, job YAML, declared failed-analysis report or
     summary, and at most the last 200 log lines; write a failure result and run
     `--next-round <result.md>` or stop if user judgment is required.
- `--check-wait-job` writes `.scratch/jobs/auto_analyze/<job-id>.consumed` on `done`/`failed`
  and restores the gate to `plan_approved`. Always bind to one job id only — never scan the
  global job queue, latest-completed pointers, or unrelated reports.
- Job workers never call Codex, change code, merge branches, or decide the next experiment;
  they only produce durable markers, logs, summaries, and outputs.

## 4. Review & Experiment-Grade Result File (`results/*.md`)

Review every round using the strongest available method (project review skill/tool, tests/CI,
focused self-review of diff and real output, web research only when needed) across:
correctness against plan, regression risk, data/schema/interface compatibility, safety
constraints / forbidden side effects, and domain output or metric quality.

Each round writes exactly one result file containing:
- What changed.
- Verification commands and outcomes (read actual files/logs/results; never report from memory).
- Output/metric comparison table (required for quantitative optimization):
  - Baseline/current strategy or behavior vs candidate/intervention;
  - Measurement window or dataset;
  - Primary metrics, practical constraints, and relative deltas vs baseline;
  - Freshness, lineage, provenance, causal, safety, or production-readiness checks;
  - Decision: keep, discard, retry current round after setup repair, or continue exploring.
- Review findings by severity.
- Single biggest bottleneck for the next round.
- `Next Round Handoff` section naming the evidence-backed next bottleneck, recommended next
  plan focus, and stop conditions.

Quant-style strategy work: a result lacking Sharpe/CAGR/MDD/exposure/cash/trade or equivalent
lot/execution metrics is NOT a completed optimization round unless the plan explicitly scoped
a non-metric diagnostic accepted by the user. Failed jobs before metric output are recorded
as failure results/blockers, never as strategy hypothesis verdicts (unless failure itself was
the hypothesis).
