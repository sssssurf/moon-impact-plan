# Moon Impact Plan

Moon Impact Plan 根据 Git 变更路径生成 CI 任务计划，也能审核修改任务清单后是否会漏跑原有任务。计划按依赖分批，每批中的任务可并行执行。计划和审核报告都给出任务入选的原因。

适用于维护多个应用和共享库的仓库。核心库由 MoonBit 实现，零第三方包依赖，支持 JS、native、Wasm 和 Wasm GC。命令行以 Node.js 运行，使用少量 JavaScript 绑定读取本地文件。

## 从源码运行

需要 [MoonBit 工具链](https://www.moonbitlang.com/download/) 和 Node.js。本项目用 moonc 1.0.0-rc1 与 Node.js 24 验证。

```sh
git clone https://github.com/sssssurf/moon-impact-plan.git
cd moon-impact-plan
moon build --target js
node _build/js/debug/build/cmd/plan/plan.js --help
```

| 场景 | 变更 | 预期结果 |
| --- | --- | --- |
| 独立文档 | `README.md` | 只选择 `docs` |
| API 应用改动 | `apps/api/handler.mbt` | 直接选择 `api`，向下游选中 `api-schema` 和 `integration`。`contracts` 和 `web` 作为前置任务加入 |
| 共享契约迁移 | 从 `libs/contracts/` 移到 `docs/` | 旧路径触发两个应用及集成测试，新路径触发文档。演示包含带中文与空格的文件名 |
| 循环依赖 | `examples/cycle.json` | 退出码 `2`，标准错误包含首尾闭合的依赖环 |

```sh
node _build/js/debug/build/cmd/plan/plan.js plan examples/monorepo.json -- README.md
node _build/js/debug/build/cmd/plan/plan.js plan examples/monorepo.json -- apps/api/handler.mbt
python3 -B scripts/verify_cli.py
```

真实 CI 中，将下面的 `BASE`、`HEAD` 替换为已获取的基线和候选提交，在 Git Bash 或 POSIX shell 中运行。禁用重命名折叠可以保留原路径和目标路径。保持 Git 命令成功后再生成计划。

```sh
git diff --name-only --no-renames -z BASE HEAD > changed.z &&
  node _build/js/debug/build/cmd/plan/plan.js plan examples/monorepo.json --reject-unmatched --changed-z changed.z
```

CLI 成功时在标准输出写单行 JSON。退出码 `0` 表示计划已生成，`2` 表示输入错误并在标准错误写结构化诊断，`3` 表示严格模式下存在未映射路径且计划已写出。CI 可按自身策略在退出码 `3` 时切换到完整构建或要求补充路径规则。CLI 读取不超过 8 MiB 的 UTF-8 普通文件，文件缺失、路径指向目录或文件超过上限时返回 `2`。

## 审核任务规则改动

在同一批变更里，另一个文件可能碰巧触发同一项任务。要检查修改监视规则是否缩小了原有覆盖范围，`audit` 会分别用每一条路径重放基线和候选清单。下面用本仓库两个公开版本之间的真实 Git 变更，对照一份将 `cmd/` 错改为 `cmd/main/` 的候选规则。请在 Git Bash 或 POSIX shell 中运行这段命令，保留 `git diff -z` 输出的原始字节。

```sh
git diff --name-only --no-renames -z v0.1.0 v0.1.1 -- > changed.z &&
  node _build/js/debug/build/cmd/plan/plan.js audit examples/rule-audit/baseline.json examples/rule-audit/candidate.json --changed-z changed.z
```

两份清单的整批计划选中相同的五项任务。逐路径审核检查了 8 条路径，发现单独修改 `cmd/plan/main.mbt` 时会漏掉 `cli-regression` 和下游的 `archive-consumer`，并返回退出码 `4`。对照清单和重放路径可核验这个结果。

Windows PowerShell 中可直接运行 `python -B scripts/verify_history.py`。脚本按字节读取 Git 输出，同时复现漏跑和规则恢复后的通过结果。

审核报告按路径提供 `checked_paths` 和 `regressions`。回归包括基线已覆盖的路径变为未映射（`path_uncovered`）、受影响任务缺失（`task_omitted`），以及受影响任务仅作为前置任务运行（`task_downgraded`）。任务诊断带原规则下的原因，降级诊断也给出候选规则下的前置关系。无回归时返回 `0`。判断范围以输入的路径为限。

CI 可以在两份清单之后增加 `--require-baseline-coverage`。严格审核在 JSON 中列出 `baseline_unmatched`，空输入或基线存在未映射路径时返回 `5`。同一次审核的回归仍会出现在报告中。基线覆盖完整时，存在回归返回 `4`，通过返回 `0`。审核遇到无效输入返回 `2`，标准错误的 `input` 字段标出 `baseline`、`candidate` 或 `changed_paths`。

## 清单和计划

```json
{
  "version": 1,
  "tasks": [
    {"id": "build", "depends_on": [], "watches": ["src/", "moon.mod"]},
    {"id": "test", "depends_on": ["build"], "watches": ["tests/"]}
  ]
}
```

- 各字段必填。任务 ID 允许 ASCII 字母、数字、点、下划线和连字符。任务 ID 和同一任务下的依赖边必须唯一，依赖必须指向已声明的任务。
- 以 `/` 结尾的规则匹配目录下的文件，其他规则精确匹配文件。路径使用仓库相对路径和正斜杠，区分大小写，保留 Unicode 与空格。空路径、空路径段、`.`、`..`、冒号、反斜杠和 NUL 均为非法输入。
- `stages` 以依赖顺序列出任务，每批按任务 ID 的字典顺序排列。`unmatched` 提供去重、排序后的未覆盖路径。所有已选择任务的依赖都出现在前面的批次。
- `direct` 携带命中的 `path` 与 `watch`。多个文件命中时取字典顺序最先的路径，优先记录精确规则，然后检查从浅到深的目录规则。
- 路径按 MoonBit 的字符串字典顺序比较，即逐个比较 UTF-16 码元。文件名保留原始 Unicode 和空格。
- `downstream` 的 `via` 指向一项受影响的依赖，`path` 指向触发这条最短影响链的文件。`prerequisite` 的 `via` 指向需要该前置任务的下游任务。跟随 `via` 可以找回原因链。

清单由调用方维护，包含任务依赖和输入路径范围。工具将计划交给 CI 调度器，由调用方配置命令、缓存和任务资源。

## 在 MoonBit 项目中使用

```sh
moon add sssssurf/moon-impact-plan@0.4.0
```

在调用方的 `moon.pkg` 中导入该包。

```moonbit
import {
  "sssssurf/moon-impact-plan" @impact,
}
```

```moonbit
fn main {
  let manifest =
    #|{"version":1,"tasks":[{"id":"build","depends_on":[],"watches":["src/"]}]}
  let plan = @impact.parse_manifest(manifest).plan(["src/main.mbt"])
  println(plan.to_json().stringify())
}
```

也可以用 `@impact.Graph::new` 直接传入任务数组，复用图索引生成多个计划。
两个已经验证的图可以通过 `baseline.audit(candidate, paths)` 得到审核报告。
需要列出基线未覆盖路径时，可以调用 `baseline.audit_with_coverage(candidate, paths)`。

## 验证和许可证

完整 Git 检出可运行 `python -B scripts/verify_acceptance.py`。如果使用[v0.4.0 源码 ZIP](https://github.com/sssssurf/moon-impact-plan/archive/refs/tags/v0.4.0.zip)，解压后在包含 `moon.mod` 的目录运行下面的命令。需要安装 Git、MoonBit、Node.js 和 Python 3。脚本会在临时 Git 仓库中验证真实重命名，并用随附的 8 条历史路径重放规则审核。完整检出还会把这些路径与两个发布标签的 Git 差异逐字节核对。

```sh
python -B scripts/verify_acceptance.py --source-archive
```

只验证 JS 后端时可运行以下命令。

```sh
moon check --target js --deny-warn
moon build --target js --deny-warn
moon test --target js --deny-warn
python3 -B scripts/verify_cli.py
python3 -B scripts/verify_oracle.py
```

[验收说明与单命令复验](docs/acceptance.md)覆盖申报场景和本期两次版本升级。[工程验证](docs/verification.md)记录同类方案、算法、验证范围和 AI 辅助内容。[Apache-2.0](LICENSE)
