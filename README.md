# IIG: Iterative Improvement Gate for Codex and Claude Code

English | [中文](README.zh-CN.md)

IIG is a gate-enforced Agent Skill for iterative coding work: activate a gate, plan first, isolate risky changes, verify with real commands, record results, commit deliberately, merge, clean up, and only then continue.

The repository and skill command are still named `iterative-improve`. IIG is repository-agnostic: use it for refactors, migrations, strategy experiments, report pipelines, data workflows, quality loops, and any task where an AI coding agent should improve in controlled rounds instead of drifting.

## Quick Start

Tell your AI coding agent:

> "Install https://github.com/Heller2333/iterative-improve in this project. Set up the required Codex or Claude Code gate hooks so iterative-improve requests must plan first, use worktree or branch isolation, verify changes, write result artifacts, commit, merge, and clean up. Read the AGENTS.md for the full technical reference on how everything works."

For Claude Code, the agent will:

1. Run `install.sh` from the target project root.
2. Copy `scripts/claude-code-gate.sh` into `.claude/hooks/`.
3. Merge the required hook configuration into `.claude/settings.json`.
4. Create `plans/` and `results/` at the project root for gate artifacts.
5. Add `.scratch/agent-state/` to `.gitignore`.
6. Refuse to run `/iterative-improve` implementation steps if the gate cannot be installed or activated.

For Codex, install the Codex target explicitly:

```bash
bash install.sh --target codex
```

The Codex target copies `scripts/codex-gate.sh` into `.codex/hooks/`, merges `.codex/hooks.json`, and approves plans with the gate command instead of a `PermissionRequest` auto-approve hook.

Direct install from a target project:

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash
```

Or install from a local clone:

```bash
git clone https://github.com/Heller2333/iterative-improve.git /tmp/iterative-improve
bash /tmp/iterative-improve/install.sh
```

Check for updates later:

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash -s -- --check
```

Update the project hook:

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash -s -- --update
```

After that, start a loop with:

```text
/iterative-improve improve the report generation pipeline
Goal: reduce noisy output and improve verification.
Max rounds: 3.
```

The default gate activates only when a prompt contains a dedicated command line matching one of these forms:

- `/iterative-improve`
- `/iterative-improve <topic>`
- `循环优化`
- `循环优化: <topic>`
- `循环优化：<topic>`
- `iterative improvement`
- `iterative improvement: <topic>`

The check is line-based. Repository URLs, install instructions, README quotes, and ordinary mentions of `iterative-improve` do not activate the gate.

## How It Works

```text
Trigger prompt
  -> read project rules
  -> activate required gate
  -> analyze previous result, except round 1
  -> plan one round
  -> approve planning through ExitPlanMode or --approve-plan
  -> create isolated worktree or branch
  -> implement the planned change
  -> verify with real commands
  -> write result artifact
  -> commit, merge, clean up
  -> decide whether to continue
```

- `SKILL.md` teaches the agent the iterative workflow.
- `scripts/claude-code-gate.sh` is the Claude Code gate hook for this workflow.
- `scripts/codex-gate.sh` is the Codex gate hook for this workflow.
- The gate stores temporary state under `.scratch/agent-state/` in the target project.
- Gate state is session-scoped, so one active iterative-improve loop does not block unrelated sessions in the same project.
- The gate uses `plans/` for plan files and `results/` for result files by default. The installer creates both directories.
- The gate is generic and configurable with environment variables; project-specific policy should live in the target project's own instructions.

## Mandatory Gate Contract

When this skill is used, the workflow must run under a gate. In Codex, install and enable `scripts/codex-gate.sh`; in Claude Code, install and enable `scripts/claude-code-gate.sh`. In other environments, use an equivalent enforcement mechanism before any mutating work.

The gate blocks:

- Code edits before a plan exists.
- Execution before the plan is approved.
- Editing in the main worktree after approval.
- Unsafe merge or cleanup commands outside allowed optimization branch/worktree patterns.
- Approving or exiting planning when the plan is missing key items such as goal, round, worktree or branch isolation, verification, concrete result file path, commit, merge, and cleanup.
- Approving or exiting planning for round 2+ when the plan does not analyze and cite the previous result file.

The gate does not activate just because a prompt mentions the repository or contains `https://github.com/Heller2333/iterative-improve`. Activation requires one of the dedicated command lines above.

The default public naming policy uses `improve/*` branches and `<repo>-improve-*` worktrees, while preserving compatibility with older `opt/*` branches and `<repo>-opt-*` worktrees.

If the gate cannot be installed or activated, the agent may inspect files and explain the missing setup, but must not continue into iterative-improvement implementation.

## Optional Auto-Approve Hooks

Auto-approving Claude Code's `ExitPlanMode` permission dialog is intentionally not bundled. This project focuses on enforcement: validating the plan, blocking unsafe tools, requiring worktree or branch isolation, and preserving result artifacts.

Codex does not use `PermissionRequest` to approve iterative-improve plans. In Codex, approve a plan explicitly after writing the plan file:

```bash
bash .codex/hooks/iterative-improve-gate.sh --approve-plan plans/round-01.md
bash .codex/hooks/iterative-improve-gate.sh --next-round results/round-01.md
```

For a long job, pause the round instead of polling:

```bash
bash .codex/hooks/iterative-improve-gate.sh --wait-job job-123 --result results/round-01.md
bash .codex/hooks/iterative-improve-gate.sh --check-wait-job
```

`--wait-job` records one bound job id and blocks further writes. A Codex Desktop heartbeat can periodically run `--check-wait-job`; pending/running jobs should produce only a short status response. When the job reaches `done` or `failed`, the gate writes a consumed marker and restores `plan_approved` so the agent can write the result and then run `--next-round`.

If you want automatic approval of the Claude Code plan dialog, install a separate `PermissionRequest` hook such as [yigitkonur/auto-approve-claude-plan](https://github.com/yigitkonur/auto-approve-claude-plan) and keep its license and attribution intact. The iterative-improve installer does not install, copy, vendor, or recreate that hook.

When both are installed, the roles are:

- iterative-improve `PreToolUse`: validates or denies the iterative-improve plan.
- Optional `PermissionRequest` hook: approves Claude Code's own plan-mode dialog after the gate has allowed it.

Seeing `Allowed by PermissionRequest hook` means the optional approval hook ran. It does not replace iterative-improve gate validation.

## Manual Installation

Installing a skill directory only makes the instructions discoverable. The project-level gate hook is still required before `/iterative-improve` may implement changes.

### Codex

```bash
mkdir -p ~/.codex/skills
git clone https://github.com/Heller2333/iterative-improve.git ~/.codex/skills/iterative-improve
```

Update later:

```bash
git -C ~/.codex/skills/iterative-improve pull
```

### Claude Code

```bash
mkdir -p ~/.claude/skills
git clone https://github.com/Heller2333/iterative-improve.git ~/.claude/skills/iterative-improve
```

Update later:

```bash
git -C ~/.claude/skills/iterative-improve pull
```

### Required Claude Code Hook

The recommended project-level install is:

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash
```

The installer:

- Requires `jq`; it stops and asks you to install `jq` if missing.
- Only modifies the current project.
- Backs up `.claude/settings.json` before writing.
- Non-destructively merges hook configuration with `jq`.
- Installs `.claude/hooks/iterative-improve-gate.sh`.
- Creates `plans/` and `results/` in the current project.
- Writes install metadata to `.claude/iterative-improve.json`.
- Appends `.scratch/agent-state/` to `.gitignore` if needed.

Manual hook installation is also possible:

```bash
mkdir -p .claude/hooks
cp ~/.codex/skills/iterative-improve/scripts/claude-code-gate.sh .claude/hooks/iterative-improve-gate.sh
chmod +x .claude/hooks/iterative-improve-gate.sh
```

Then add the hooks shown in [AGENTS.md](AGENTS.md) to `.claude/settings.json`.

Reset the gate when you need to cancel a loop:

```bash
bash .claude/hooks/iterative-improve-gate.sh --reset
```

Uninstall the project hook:

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash -s -- --uninstall
```

### Required Codex Hook

Install the Codex hook target from a local checkout:

```bash
bash install.sh --target codex
```

Or from the raw installer:

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash -s -- --target codex
```

The installer writes `.codex/hooks/iterative-improve-gate.sh` and merges `UserPromptSubmit` plus `PreToolUse` hooks into `.codex/hooks.json`. It does not add `PermissionRequest`.

Pin a specific release or branch:

```bash
ITERATIVE_IMPROVE_REF=v0.3.3 \
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/v0.3.3/install.sh | bash
```

## Key Files

```text
iterative-improve/
├── SKILL.md                       # Agent Skill body
├── AGENTS.md                      # Technical reference for coding agents
├── README.md                      # English documentation
├── README.zh-CN.md                # Chinese documentation
├── VERSION                        # Current release version
├── install.sh                     # Project-level installer/uninstaller
├── scripts/
│   ├── claude-code-gate.sh        # Claude Code gate hook template
│   └── codex-gate.sh              # Codex gate hook template
└── LICENSE                        # MIT License
```

After installation, the target project gets `plans/` and `results/` directories for iterative-improve artifacts.

## Technical Reference

See [AGENTS.md](AGENTS.md) for hook configuration, installation details, environment variables, state files, plan requirements, and troubleshooting notes.

## Privacy

This repository is designed for public use. It does not include private project paths, credentials, API keys, data files, or personal workflow state. Before publishing changes, scan for local paths and secrets.

## License

MIT. See [LICENSE](LICENSE).
