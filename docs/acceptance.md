# 12 月赛项目验收说明

项目为 Moon Impact Plan，验收版本为 `v0.4.1`。申报基线为 `v0.2.0`。核心交付是 MoonBit 任务计划库、Node.js CLI 和逐路径 CI 规则审核。报告覆盖输入路径、显式任务关系及监视规则，由调用方的 CI 执行计划。

## 公开验收证据

| 核对项 | 对应证据 |
| --- | --- |
| 验收源码 | [GitHub v0.4.1 发布页](https://github.com/sssssurf/moon-impact-plan/releases/tag/v0.4.1) · [源码 ZIP](https://github.com/sssssurf/moon-impact-plan/archive/refs/tags/v0.4.1.zip) |
| 本期开发记录 | [严格审核与历史回放 PR](https://github.com/sssssurf/moon-impact-plan/pull/5) · [本次优化](https://github.com/sssssurf/moon-impact-plan/compare/v0.3.0...v0.4.1) · [申报以来的变更](https://github.com/sssssurf/moon-impact-plan/compare/v0.2.0...v0.4.1) |
| 构建和测试 | JS、native、Wasm 和 Wasm GC 每个后端运行 31 项 MoonBit 测试。JS 作业另查 CLI、历史回放、算法对照和归档安装。[GitHub CI](https://github.com/sssssurf/moon-impact-plan/actions/workflows/ci.yml) |
| 库发布物 | `sssssurf/moon-impact-plan@0.4.1`。[Mooncakes 包文档](https://mooncakes.io/docs/sssssurf/moon-impact-plan%400.4.1) · [归档下载](https://download.mooncakes.io/user/sssssurf/moon-impact-plan/0.4.1.zip) |

## 申报场景和复现

| 场景 | 操作与预期结果 |
| --- | --- |
| 只改文档 | 用 `examples/monorepo.json` 计划 `README.md`，任务列表只有 `docs`。 |
| 修改 API | 输入 `apps/api/handler.mbt`，按 `contracts → api / web → api-schema / integration` 分批，报告分别标出直接命中、下游和前置原因。 |
| 审核 CI 规则改动 | 重放 `v0.1.0` 和 `v0.1.1` 间的 8 条真实路径。故意缩窄候选清单后，两份整批计划仍各含同样的 5 项任务。逐路径审核按预期指出 `cmd/plan/main.mbt` 会漏跑两项，恢复规则后通过。 |

前两个场景由 CLI 回归脚本验证，第三个由独立 Git 历史回放脚本验证。[使用文档](../README.md) · [CLI 复验](../scripts/verify_cli.py) · [历史回放](../scripts/verify_history.py)

## 从申报基线到 v0.3.0 的五轮开发

| 轮次 | 改动与证据 |
| --- | --- |
| 1 | 严格审核输出基线缺失路径。空输入或基线覆盖不全时返回 `5`，并保留同一报告中已发现的回归。原 `audit` API 和默认 CLI JSON 契约保留。 |
| 2 | 复用同一选任务逻辑，逐路径审核只遍历命中与相关任务。固定样本为 1,000 条路径、4,000 项任务，输出 1,500 项发现，`v0.2.0` 与 `v0.3.0` 默认报告逐字节相同。本机 Windows、Node.js 24、MoonBit JS 调试构建，各运行 5 次的中位数为 0.209 秒和 0.155 秒。[基准脚本](../scripts/benchmark_audit.py) |
| 3 | 审核输入错误带 `input` 标识，区分基线、候选和路径。缺失文件、畸形路径清单、两侧循环依赖均有命令行复测。 |
| 4 | 在 GitHub CI 回放真实历史，用严格模式验证漏跑与修复。 |
| 5 | 将四后端检查、构建、测试与回放合成单命令验收。对发布归档和 Mooncakes 精确版本用独立消费模块调用计划与严格审核 API。 |

## v0.4.0 优化和验证

- 复用图的任务顺序，减少少量命中时的排序和无关遍历。同一批路径中，共享目录规则只展开一次任务列表，每条路径仍独立检查是否被覆盖。
- 审核复用相同命中组合的计算结果，并保留每条路径的漏跑证据。独立实现对照覆盖 48 个依赖图、48 次输入重排、48 次严格审核，以及 63、64、128 条不同路径的规则匹配。
- 提前拒绝 NUL 分隔清单内的空路径。新增源码 ZIP 复验。为适配 MoonBit 1.0.0-rc3，`Graph` 改用不透明类型声明，公开方法签名和报告格式保持不变。[测量方法与结果](verification.md)

## v0.4.1 发布包文档修复

Mooncakes 发布包不含 GitHub 工作流目录。工程验证文档改为直接链接到本版本的 GitHub 工作流。验收脚本会在安装前逐项核对归档中 Markdown 相对文件链接的目标。库和命令行行为与 v0.4.0 一致。

## 验收命令

需要 Git、MoonBit 工具链、Node.js 24 和 Python 3。接口检查在临时副本中重新生成文件，仅统一 moonc `1.0.0-rc1` 和 `1.0.0-rc3` 的两种首行生成器注释。历史回放需要 `v0.1.0` 和 `v0.1.1` 两个标签。以下命令使用默认的完整 Git 克隆。

```sh
git clone https://github.com/sssssurf/moon-impact-plan.git
cd moon-impact-plan
git checkout v0.4.1
python -B scripts/verify_acceptance.py
```

如果只需复现参赛演示，可在同一个 `v0.4.1` 检出运行下面的命令。Git Bash 和 PowerShell 都可以直接执行。回放会打印实际检查的路径数、发现的漏跑项数，以及恢复规则后的验证结果。

```sh
moon build --target js --frozen --deny-warn
node _build/js/debug/build/cmd/plan/plan.js plan examples/monorepo.json -- README.md
node _build/js/debug/build/cmd/plan/plan.js plan examples/monorepo.json -- apps/api/handler.mbt
python -B scripts/verify_history.py
```

核对 Mooncakes 发布版。

```sh
moon update
python -B scripts/verify_consumer.py --registry
```

下载已发布的 ZIP 后，也可以用 `python -B scripts/verify_consumer.py --archive` 加上归档路径，在独立模块中验证计划和审核 API。请使用上表中的 Mooncakes 归档。

## GitHub 源码 ZIP 复验

解压后在包含 `moon.mod` 的目录运行 `python -B scripts/verify_acceptance.py --source-archive`。需要安装 Git、MoonBit、Node.js 和 Python 3。脚本会检查四个后端、格式和公开接口，运行 CLI、独立算法对照、打包与消费端验证。输出中的 `Bundled snapshot` 表示使用随附的历史路径快照。

源码 ZIP 模式在临时副本中初始化 Git 仓库并打包，避免上级仓库的忽略规则导致空包。复验结束后自动清理副本，解压目录不会新增 Git 仓库。

在完整 Git 检出运行 `python -B scripts/verify_acceptance.py`。脚本会直接读取两个发布标签的差异，核对快照后用 Git 原始输出回放。另支持 `--target js`、`--target native`、`--target wasm` 和 `--target wasm-gc` 单独复验各后端。[历史路径快照](../examples/rule-audit/history.json)

## 对照公开验收要求

- 核心和命令行由 MoonBit 实现，四后端运行检查、构建和回归。
- 公开仓库保留提交、Issue、PR、发布和更新记录。
- README 提供安装、使用示例、输出约定和退出码，独立脚本覆盖核心功能。
- 发布至 Mooncakes，采用 Apache-2.0 许可，同类方案和 AI 辅助范围有明确记录。

[公开参赛流程与验收要求](https://moonbitlang.github.io/Hackathon2026/#process) · [赛事章程](https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd) · [开源许可证](../LICENSE) · [同类方案和 AI 辅助记录](verification.md)
