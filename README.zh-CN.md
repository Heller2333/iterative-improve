# IIG：Codex / Claude Code 循环优化 Gate

[English](README.md) | 中文

IIG 是一个用于循环优化工作的强制 gate Agent Skill：先激活 gate，再计划，隔离高风险改动，用真实命令验证，记录结果，谨慎提交，合并，清理，然后再决定是否继续下一轮。

仓库名和 skill 命令仍然是 `iterative-improve`。IIG 不绑定具体仓库，适合重构、迁移、策略实验、报告生成流程、数据工作流、质量改进循环，以及任何不希望 AI 编程代理一路跑偏的任务。

## 快速开始

告诉你的 AI 编程代理：

> “在这个项目中安装 https://github.com/Heller2333/iterative-improve。设置必需的 Codex 或 Claude Code gate hooks，让 iterative-improve 请求必须先写计划、使用 worktree 或分支隔离、验证改动、写结果文件、提交、合并并清理。阅读 AGENTS.md，了解完整技术参考。”

Claude Code 目标会执行：

1. 在目标项目根目录运行 `install.sh`。
2. 将 `scripts/claude-code-gate.sh` 复制到 `.claude/hooks/`。
3. 把必需的 hook 配置合并进 `.claude/settings.json`。
4. 在项目根目录创建 `plans/` 和 `results/`，用于 gate artifact。
5. 将 `.scratch/agent-state/` 加入 `.gitignore`。
6. 如果 gate 不能安装或激活，就拒绝继续执行 `/iterative-improve` 的实施步骤。

Codex 目标需要显式安装：

```bash
bash install.sh --target codex
```

Codex 目标会把 `scripts/codex-gate.sh` 复制到 `.codex/hooks/`，合并 `.codex/hooks.json`，并通过 gate 命令批准计划，而不是依赖 `PermissionRequest` 自动批准。

在目标项目中直接安装：

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash
```

或者从本地 clone 安装：

```bash
git clone https://github.com/Heller2333/iterative-improve.git /tmp/iterative-improve
bash /tmp/iterative-improve/install.sh
```

后续检查更新：

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash -s -- --check
```

更新项目 hook：

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash -s -- --update
```

之后可以这样启动循环：

```text
/iterative-improve 对数据处理模块做循环优化
目标：提升稳定性和可验证性。
最多 3 轮。
```

默认 gate 只会在提示中出现下面这些独立命令行时激活：

- `/iterative-improve`
- `/iterative-improve <topic>`
- `循环优化`
- `循环优化: <topic>`
- `循环优化：<topic>`
- `iterative improvement`
- `iterative improvement: <topic>`

匹配按“逐行”进行。仓库 URL、安装说明、README 引文，以及普通语句里提到 `iterative-improve` 都不会激活 gate。

## 工作方式

```text
触发提示
  -> 读取项目规则
  -> 激活必需 gate
  -> 分析上一轮结果，首轮除外
  -> 规划一轮任务
  -> 通过 ExitPlanMode 或 --approve-plan 批准计划
  -> 创建隔离 worktree 或分支
  -> 实施计划中的改动
  -> 用真实命令验证
  -> 写结果文件
  -> 提交、合并、清理
  -> 决定是否继续
```

- `SKILL.md` 教 Agent 按循环优化流程工作。
- `scripts/claude-code-gate.sh` 是 Claude Code gate hook。
- `scripts/codex-gate.sh` 是 Codex gate hook。
- gate 的临时状态保存在目标项目的 `.scratch/agent-state/` 下。
- gate 状态按 session 隔离，因此同一项目中的一个循环不会阻塞其他无关会话。
- gate 默认使用 `plans/` 写计划文件，使用 `results/` 写结果文件。installer 会创建这两个目录。
- gate 是通用脚本，可通过环境变量配置；项目特定规则应写在目标项目自己的说明文件中。

## 强制 Gate 合约

使用这个 Skill 时，流程必须运行在 gate 约束下。在 Codex 中，需要安装并启用 `scripts/codex-gate.sh`；在 Claude Code 中，需要安装并启用 `scripts/claude-code-gate.sh`。在其他环境中，也必须先使用等价的阻断机制，然后才能执行任何会修改项目的循环优化步骤。

gate 会阻断：

- 没有计划前修改代码。
- 计划未批准前执行改动或验证命令。
- 计划批准后仍在主 worktree 直接编辑。
- 在非允许的优化分支或 worktree 模式下执行 merge/cleanup。
- 计划缺少目标、轮次、worktree 或分支隔离、验证、具体结果文件路径、提交、合并、清理等关键项时，阻止批准或退出计划阶段。
- 第 2 轮及以后，如果计划没有分析并引用上一轮 result 文件，则阻止批准或退出计划阶段。

如果提示里只是提到仓库，或者包含 `https://github.com/Heller2333/iterative-improve` 这样的 URL，gate 不会激活。只有上面列出的独立命令行才会触发。

公开默认命名策略使用 `improve/*` 分支和 `<repo>-improve-*` worktree，同时兼容旧的 `opt/*` 分支和 `<repo>-opt-*` worktree。

如果 gate 不能安装或激活，Agent 可以检查文件并说明缺少的设置，但不能继续进入循环优化实施阶段。

## 可选自动批准 Hook

自动批准 Claude Code 的 `ExitPlanMode` 权限弹窗不是本项目内置功能。本项目专注于强制约束：校验计划、阻断不安全工具、要求 worktree 或分支隔离，并保留结果文件。

Codex 不使用 `PermissionRequest` 来批准 iterative-improve 计划。Codex 中写完计划文件后显式运行：

```bash
bash .codex/hooks/iterative-improve-gate.sh --approve-plan plans/round-01.md
bash .codex/hooks/iterative-improve-gate.sh --next-round results/round-01.md
```

如果这一轮需要长 job，不要在会话里轮询等待，而是暂停这一轮：

```bash
bash .codex/hooks/iterative-improve-gate.sh --wait-job job-123 --result results/round-01.md
bash .codex/hooks/iterative-improve-gate.sh --check-wait-job
```

`--wait-job` 只绑定一个 job id，并阻断后续写操作。Codex Desktop heartbeat 可以定时运行 `--check-wait-job`；job 仍在 pending/running 时只返回短状态，不读日志、不分析产物、不改文件。job 进入 done 或 failed 后，gate 会写入 consumed marker 并恢复到 `plan_approved`，此时 agent 才能回收结果、写 result，再运行 `--next-round`。

如果你希望 Claude Code 的计划弹窗被自动批准，可以单独安装 `PermissionRequest` hook，例如 [yigitkonur/auto-approve-claude-plan](https://github.com/yigitkonur/auto-approve-claude-plan)，并保留它自己的 license 和署名。本项目的 installer 不会安装、复制、内置或重写这个 hook。

两者同时存在时，职责边界是：

- iterative-improve 的 `PreToolUse`：校验或拒绝循环优化计划。
- 可选的 `PermissionRequest` hook：在 gate 放行后，批准 Claude Code 自己的计划模式弹窗。

看到 `Allowed by PermissionRequest hook` 只表示可选批准 hook 运行了。它不能替代 iterative-improve gate 校验。

## 手动安装

安装 skill 目录只会让 agent 能发现这套说明。真正执行 `/iterative-improve` 前，项目级 gate hook 仍然必须安装。

### Codex

```bash
mkdir -p ~/.codex/skills
git clone https://github.com/Heller2333/iterative-improve.git ~/.codex/skills/iterative-improve
```

后续更新：

```bash
git -C ~/.codex/skills/iterative-improve pull
```

### Claude Code

```bash
mkdir -p ~/.claude/skills
git clone https://github.com/Heller2333/iterative-improve.git ~/.claude/skills/iterative-improve
```

后续更新：

```bash
git -C ~/.claude/skills/iterative-improve pull
```

### 必需 Claude Code Hook

推荐的项目级安装方式：

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash
```

installer 会：

- 依赖 `jq`；缺少 `jq` 时停止并提示安装。
- 只修改当前项目。
- 写入前备份 `.claude/settings.json`。
- 用 `jq` 非破坏性合并 hook 配置。
- 安装 `.claude/hooks/iterative-improve-gate.sh`。
- 在当前项目中创建 `plans/` 和 `results/`。
- 将安装元数据写入 `.claude/iterative-improve.json`。
- 按需追加 `.scratch/agent-state/` 到 `.gitignore`。

也可以手动安装 hook：

```bash
mkdir -p .claude/hooks
cp ~/.codex/skills/iterative-improve/scripts/claude-code-gate.sh .claude/hooks/iterative-improve-gate.sh
chmod +x .claude/hooks/iterative-improve-gate.sh
```

然后将 [AGENTS.md](AGENTS.md) 中的 hooks 配置加入 `.claude/settings.json`。

需要取消循环时重置 gate：

```bash
bash .claude/hooks/iterative-improve-gate.sh --reset
```

卸载项目 hook：

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash -s -- --uninstall
```

### 必需 Codex Hook

从本地 checkout 安装 Codex 目标：

```bash
bash install.sh --target codex
```

或使用远端 installer：

```bash
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/main/install.sh | bash -s -- --target codex
```

installer 会写入 `.codex/hooks/iterative-improve-gate.sh`，并把 `UserPromptSubmit` 与 `PreToolUse` hooks 合并进 `.codex/hooks.json`。它不会添加 `PermissionRequest`。

固定使用某个 release 或分支：

```bash
ITERATIVE_IMPROVE_REF=v0.3.3 \
curl -fsSL https://raw.githubusercontent.com/Heller2333/iterative-improve/v0.3.3/install.sh | bash
```

## 关键文件

```text
iterative-improve/
├── SKILL.md                       # Agent Skill 主体
├── AGENTS.md                      # 给 coding agent 的技术参考
├── README.md                      # 英文说明
├── README.zh-CN.md                # 中文说明
├── VERSION                        # 当前发布版本
├── install.sh                     # 项目级安装/卸载脚本
├── scripts/
│   ├── claude-code-gate.sh        # Claude Code gate hook 模板
│   └── codex-gate.sh              # Codex gate hook 模板
└── LICENSE                        # MIT License
```

安装后，目标项目会得到 `plans/` 和 `results/` 目录，用来保存 iterative-improve artifacts。

## 技术参考

见 [AGENTS.md](AGENTS.md)，其中包含 hook 配置、安装细节、环境变量、状态文件、计划要求和排错说明。

## 隐私

这个仓库面向公开发布，不包含私人项目路径、凭据、API key、数据文件或个人运行状态。发布前仍建议扫描本地路径和敏感信息。

## 许可证

MIT。见 [LICENSE](LICENSE)。
