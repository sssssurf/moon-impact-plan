# Moon Impact Plan 工程与验收说明

## 同类方案与本项目的交付

2026 年 12 月 7 日至 8 日查询了 Mooncakes 和 GitHub，关键词包括 `affected CI`、`change impact`、`dependency graph` 和 `topological sort`，并核对了按历史路径逐一比较两份任务规则的能力。

| 方案 | 对照 |
| --- | --- |
| bitflow | 同为 MoonBit 工作流基础库，覆盖任务 DAG、按变更路径选目标、执行和缓存，支持匹配任务的输入与输出路径。Moon Impact Plan 的当前交付以 Git 路径和 JSON 任务清单为输入，输出包含执行前置闭包及逐任务原因的调度批次。[bitflow 用法与边界](https://github.com/mizchi/bitflow) |
| moonlint / MoonImpact | 同样根据变更文件向下游传播并解释影响，面向 MoonBit 包和 JS/TS 测试选择。Moon Impact Plan 的清单能同时声明构建、测试和文档等任意任务，并在同一计划中补齐干净环境需要的前置任务。[MoonImpact 模型与复验](https://mooncakes.io/docs/ximo-156/moonlint%400.3.0) |
| MoonGraph | 其公开接口包括图存储与拓扑算法。此处交付的是改动路径映射、影响与执行前置两次闭包、原因链和 CI 输出。项目需要复用排序层判断循环，并使用同一个稳定顺序生成可复现见证。[MoonGraph](https://mooncakes.io/docs/moonbitstack/moongraph%400.3.0) |
| mooncakes-graph | 对象是 Mooncakes 注册表的包依赖。本项目的输入由调用方声明任务、依赖和变更路径，服务于任意 Git 仓库的 CI 计划。[mooncakes-graph](https://mooncakes.io/docs/gaato/mooncakes-graph%400.1.1) |
| ContinuityForge | 提供故障和中断场景的影响分析。这里的传播起点是 Git 文件路径，计算结果还包括从空工作区运行所需的完整前置闭包。[ContinuityForge](https://mooncakes.io/docs/lllg123/ContinuityForge) |
| Nx、Turborepo | 都提供按变更缩小 CI 范围的生产实践。本项目的交付是可嵌入 MoonBit 的计划 API、带原因的 JSON 及明确的未匹配路径策略。[Nx affected](https://nx.dev/ci/features/affected) · [Turborepo CI](https://turborepo.dev/docs/crafting-your-repository/constructing-ci) |

算法参考标准的拓扑分层和图遍历方法。测试仓库、清单、示例和验证脚本随项目编写。依赖仅使用 MoonBit 标准库和 Node.js 内置文件模块。项目许可证为 Apache-2.0。

0.2.0 在任务计划上增加逐路径规则审核。任务安排和影响解释分别可见于 bitflow 和 MoonImpact 的公开接口，本项目复用同一规划器逐路径对照两版清单，并保留任务丢失前的命中与依赖证据。验收样例用本仓库公开标签间的 Git 历史重放一个故意引入的候选规则错误。两份整批计划包含相同的五项任务，但逐路径审核找出了 CLI 改动会漏跑的两项。

## 算法与边界

构建图时检查任务、路径和依赖，逐批取出入度降至零的任务。剩余节点存在时，从残余图沿依赖边查找重复节点，将闭合环作为诊断。路径映射用索引查找精确路径及每一级目录规则。多源广度优先搜索找出直接命中任务的下游，随后向依赖方向取闭包补齐前置任务。第二次遍历仅补充执行依赖，使一个未改动的共享任务不会反向引入无关消费者。两个方向都保留一条见证边，避免为每个任务重复存储整条影响链。

图结构建立后可以反复查询。核心图遍历使用迭代实现。各阶段任务排序和路径查找另有成本，目录层数及规则命中量会影响查询时间。

任务规划预先记录每项任务能运行的最早批次。少量命中时只排序选中的任务和它们的前置任务。大量命中时沿用图中已排序的任务批次。以下基准用同一个 8,000 项任务的图反复规划，比较 `v0.3.0` 与优化提交 `f82ea57`。在 Windows 和 Node.js 24 上运行 MoonBit JS release 构建，每个版本各运行五组。每组 3,000 次三任务查询的中位数由 229.37 ms 降至 8.24 ms。每组 35 次、每次选中 7,997 项任务的中位数为 69.57 ms 和 68.66 ms，重复测量时密集查询的耗时范围有重叠。计时范围是已构图后的规划，不含启动、清单读取和输出序列化。[规划基准脚本](../scripts/benchmark_plan.py)

```sh
python -B scripts/benchmark_plan.py v0.3.0 f82ea57
```

逐路径审核以基线和候选分别命中的目录规则为依据，复用最近 8 组遍历结果。诊断仍保留每个文件自己的路径和见证。精确文件规则只可能命中一条去重后的路径，直接按该路径计算。计划和审核先排序、去重，再决定如何匹配目录。存在目录规则且至少有 64 条不同路径时，建立按路径段组织的索引。小批量按清单中的目录规则长度从短到长探测，只查找以 `/` 结尾且仍有文件路径后缀的前缀。两种方式均先校验整条路径。

Windows、Node.js 24、MoonBit JS 调试构建，比较 `d47a727` 和 `a64276a`。每组运行 5 次，以下为包含 CLI 启动、清单解析和 JSON 输出的整次审核中位数。六种样本的新旧报告均逐字节一致。

| 样本 | 上一轮 | 本轮 |
| --- | ---: | ---: |
| 3,000 条深层路径 | 0.512 秒 | 0.207 秒 |
| 1,500 条路径交错命中目录规则 | 0.212 秒 | 0.174 秒 |
| 1,500 条路径分别命中精确文件规则 | 0.224 秒 | 0.227 秒 |
| 1,500 条路径共用一个目录规则 | 0.092 秒 | 0.096 秒 |
| 1,000 条路径、4,000 项任务、少量任务命中 | 0.140 秒 | 0.144 秒 |
| 20 条路径、4,000 项任务、大量目录规则 | 0.124 秒 | 0.123 秒 |

分别在上述两个提交构建 JS CLI，再将两个生成的 `plan.js` 路径传给脚本。[审核基准脚本](../scripts/benchmark_audit.py)

```sh
python -B scripts/benchmark_audit.py --workload deep BASELINE_JS CANDIDATE_JS
python -B scripts/benchmark_audit.py --workload interleaved BASELINE_JS CANDIDATE_JS
python -B scripts/benchmark_audit.py --workload unique BASELINE_JS CANDIDATE_JS
```

## 12 月验收复查与最新调优

2026 年 12 月 9 日按公开验收要求复查了 `v0.3.0` 的 GitHub 仓库、CI、许可、README 和 Mooncakes 归档。从干净检出运行了本地优化前后的完整验收。另以固定种子生成清单和路径，对照公开版与当前分支的 77 次 CLI 调用。计划、普通审核、严格审核和错误输入的标准输出、标准错误及退出码一致。[验收要求与复现命令](acceptance.md)

下表比较优化前的 `ec7e4a8` 和优化后的 `f4ef44e`。同一台 Windows 机器使用 Node.js 24 和 MoonBit JS 调试构建，交替运行两个版本，各取 5 次中位数。计时包含 CLI 启动、清单解析和 JSON 输出。八组报告均逐字节一致。

| 审核样本 | 优化前 | 优化后 |
| --- | ---: | ---: |
| 20 条深层路径，每条经过 1,050 层子目录 | 0.642 秒 | 0.069 秒 |
| 16,000 条输入，去重后 8 条路径、4,000 项任务 | 0.140 秒 | 0.132 秒 |
| 1,000 条路径、4,000 项任务、少量任务命中 | 0.138 秒 | 0.139 秒 |
| 1,500 条路径共用一个目录规则 | 0.093 秒 | 0.092 秒 |
| 1,500 条路径分别命中精确文件规则 | 0.224 秒 | 0.218 秒 |
| 3,000 条深层路径 | 0.212 秒 | 0.212 秒 |
| 1,500 条路径交错命中目录规则 | 0.173 秒 | 0.170 秒 |
| 20 条路径、4,000 项任务、大量目录规则 | 0.125 秒 | 0.127 秒 |

深层小批量是本轮收益最明显的样本。重复输入耗时的改善较小，其他样本的中位数相差不超过 6 毫秒。下列命令可复现两组新增样本。[审核基准脚本](../scripts/benchmark_audit.py)

```sh
python -B scripts/benchmark_audit.py --workload few-deep BASELINE_JS CANDIDATE_JS
python -B scripts/benchmark_audit.py --workload duplicate-heavy BASELINE_JS CANDIDATE_JS
```

## 审核与验收脚本复查

以 `2bcd20f` 为起点，先检查公开验收证据、版本化接口、图遍历和路径边界、CLI 诊断、CI 入口和归档安装。公开包中的 21 个实现、接口和文档条目与 `v0.3.0` Git 标签一致。基线从干净检出通过全套验收。定向检查复现了审核通过时的前置遍历、退出码 `4` 的帮助说明歧义，以及版本变化后验收脚本仍查找旧归档的问题。[v0.3.0 CI](https://github.com/sssssurf/moon-impact-plan/actions/runs/48091331357)

按检查结果执行三项改动。

1. 审核先比较直接受影响和下游任务。只有候选清单里仍存在任务但它失去受影响角色时，才补齐候选的前置闭包以判断是漏跑还是降级。实际产生的任务诊断继续按基线批次和任务 ID 排序。
2. CLI 帮助明确区分审核发现回归和基线覆盖不足。独立对照新增严格模式的覆盖清单、退出码、诊断顺序和 UTF-16 路径顺序，单元测试补上了同一路径的遗漏及多级前置降级。
3. 本地验收和 CI 复用同一脚本。打包进入独立输出目录，消费端用工作区解析归档的真实版本。Mooncakes 复验随版本更新，`v0.4.1` 使用 `sssssurf/moon-impact-plan@0.4.1`。[验收脚本](../scripts/verify_acceptance.py)

在 Windows 使用 Node.js 24 和 MoonBit JS 调试构建，550 条不同的精确文件路径分别触发通过审核的任务。两份清单共有 1,802 项任务，其中 1,800 项为执行前置任务。与 `2bcd20f` 交替运行，各取 5 次包含启动和输出的中位数，审核由 0.251 秒降到 0.096 秒。其余八组继续复测精确规则、目录规则、重复路径和多种任务密度，九组报告均逐字节一致。[审核基准脚本](../scripts/benchmark_audit.py)

```sh
python -B scripts/benchmark_audit.py --workload prerequisite-heavy BASELINE_JS CANDIDATE_JS
```

## 12 月 11 日跨环境复查

在 `2bca944` 干净检出完成四后端验收后，逐项复查了目录匹配、真实 Git 输入、公开 CI 和独立安装。Windows PowerShell 5.1 会将历史示例的 145 字节 Git 输出重编码为 296 字节，CLI 将该文件判为无效输入。README 现注明使用 Git Bash 的重定向命令，并给出 Windows PowerShell 下按字节读取的 Python 回放命令。独立安装的临时目录移至 `_build`，避免 Windows 沙箱默认临时路径下编译器处理深层依赖路径时失败。[使用说明](../README.md) · [独立安装脚本](../scripts/verify_consumer.py)

优化前，一条很长但实际不匹配的目录规则会让小批量路径逐层探测。优化后，依据实际规则长度定位可匹配的分隔符，精确文件规则及浅层目录的优先顺序照旧。20 条深层路径、同一根目录下有一条很长的不相关规则时，Windows、Node.js 24 下的审核中位数从 0.591 秒降到 0.074 秒。两个 JS 调试构建交替运行各 5 次，包含启动和输出的耗时。其余九组的中位数相差不超过 6 毫秒，十组 JSON 报告逐字节一致。[审核基准脚本](../scripts/benchmark_audit.py)

```sh
python -B scripts/benchmark_audit.py --workload few-deep-mixed BASELINE_JS CANDIDATE_JS
```

## 共享目录规则与源码包复验

一批路径按字典顺序匹配时，第一次命中共享目录规则就已经选中了该规则的全部任务。后续文件继续检查路径覆盖和其他规则。已处理规则的记录仅用于本次规划。逐路径审核独立计算每个文件的覆盖变化。

在 Windows、Node.js 24 和 MoonBit JS release 构建上，比较 `0bef467` 和 `4a4bc57`。每个版本运行 5 组并取中位数。每组对已构建的图规划 3 次，每次输入 1,000 条路径，选中同一目录下的 7,997 项任务，耗时由 451.24 毫秒降至 16.95 毫秒。单路径稀疏、密集两组的耗时分别由 14.33 和 103.81 毫秒变为 15.14 和 104.33 毫秒，两组新旧测量范围均有重叠。计时只覆盖规划和结果计数。[规划基准](../scripts/benchmark_plan.py)

```sh
python -B scripts/benchmark_plan.py 0bef467 4a4bc57
```

完整检出执行验收时会用两个标签的 Git 差异验证路径快照。`v0.4.1` 源码 ZIP 可在解压后运行 `python -B scripts/verify_acceptance.py --source-archive`。该模式将生成的接口与解压时的接口文件对照，并使用随附快照复现审核。[验收说明](acceptance.md)

## 复现清单

- [README](../README.md) 包含安装、输入输出约定、公开库调用和三种正常使用场景。
- [单元测试](../plan_wbtest.mbt) 覆盖影响方向、前置依赖、最短见证、空输入、无映射路径和 1,500 节点链。其他测试覆盖循环、清单结构和版本化输出。
- [CLI 复验](../scripts/verify_cli.py) 用独立 Git 仓库产生跨目录重命名的真实 NUL 分隔输入，另查退出码、错误诊断和 UTF-8 路径。临时提交禁用签名，可在启用了 Git 提交签名的机器上复验。0.1.1 增加缺失文件、目录和超限文件的错误复测。
- [独立算法对照](../scripts/verify_oracle.py) 用全图多轮扫描计算集合和批次。固定种子验证 48 个 DAG、48 次输入重排及 48 次严格清单审核，并核对审核原因中的源路径、匹配规则、最短下游关系和降级任务的前置依赖边。
- [独立消费者复验](../scripts/verify_consumer.py) 从本地发布归档或固定的 Mooncakes 版本安装，在单独模块调用计划和审核 API。
- [CI 工作流](https://github.com/sssssurf/moon-impact-plan/blob/v0.4.1/.github/workflows/ci.yml) 在四个 MoonBit 后端执行检查、构建与测试。JS 作业还检查 CLI、独立对照结果、格式、接口和发布包内 Markdown 相对链接的目标文件。

## AI 辅助记录

Codex 协助选题调研、代码实现、回归测试和文档整理。端到端复测发现 MoonBit 默认字符串比较会优先按长度排序，因此对任务和路径改用显式字典比较。UTF-8 用例验证了清单 BOM 与路径文件开头 U+FEFF 字符需要分别处理。参赛者复核时可从两个验证脚本入手，重点说明影响闭包、前置闭包和无法判断文件覆盖时的退出行为。
