# CR-001：PlanRefreshOutcome 同名收敛与统一刷新入口正名

- 发起人：A
- 日期：2026-08-21
- 关联 ADR / OPEN_DECISIONS 编号：OD-17；ADR-0008（LifecycleCore）
- 涉及关口（Gate 1–6）：Gate 1（CoreDomain 冻结契约）、B3 App 装配（OD-01 前置）
- 触发：B5 审查（Docs/Coordination/B5-A-REVIEW.md）正式请求 A 发起本 CR；
  A5 审查（Docs/Coordination/A5-B-REVIEW.md P1-1）确认其为 App 装配前置项。
- 状态：**Implemented（2026-08-22）**——B 于 2026-08-21 Approve；A 已按 §2/§3 实施并验证，OD-17 关闭。

## 1. 变更动机

现状（债务事实）：

| 类型 | 位置 | 形态 |
|---|---|---|
| `PlanRefreshOutcome`（5 case：suggested/changed/unchanged/needsConfirmation/unavailable） | CoreDomain/Protocols_Lifecycle.swift（A0 冻结） | 无任何代码消费方，仅文档引用 |
| `PlanRefreshOutcome`（7 case：含 advanceProposed/changeNeedsConfirmation/cancelledNeedsAttention，suggested 携带 explanation） | LifecycleCore/PlanRefreshCoordinator.swift（A6） | 实际生产语义，TomorrowFeature/A4 消费 |
| `PlanRefreshCoordinating.refresh(trigger:) async -> PlanRefreshOutcome` | CoreDomain（A0 冻结） | `PlanRefreshCoordinator` 未实现；实际入口返回 `PlanViewState`（outcome+天气+stale） |

不改的后果：同时 import CoreDomain 与 LifecycleCore 的消费方（TomorrowFeatureTests 已踩到）
必须写模块限定名；B3/App 装配无法按冻结协议字面接线（当前用显式闭包规避）；
冻结文档与实际行为不一致会误导后续维护者。

## 2. 变更范围

- 目录 / 文件清单（批准后执行）：
  1. `Packages/CoreDomain/Sources/Protocols_Lifecycle.swift`：为 `PlanRefreshOutcome` 与
     `PlanRefreshCoordinating` 添加 `@available(*, deprecated, message: "由 LifecycleCore.PlanRefreshOutcome / PlanRefreshCoordinator.refresh(→PlanViewState) 取代，见 CR-001")`；
     `PlanRefreshTrigger` 保持不动（协调器实际消费它，无冲突）；
  2. `Contracts/InterfaceContracts.md` §1 对应行正名（见 §3）；
  3. `App/README.md` 中 `PlanRefreshCoordinating.refresh` 措辞改为
     `PlanRefreshCoordinator.refresh(trigger:) -> PlanViewState`。
- 是否触碰对方所有权目录：否（CoreDomain 与 Contracts 均为 A 属/公共契约，但契约文档变更仍需 B Approve）。
- 是否触碰公共项：是（Contracts/InterfaceContracts.md）。

## 3. 契约影响（Contract impact）

- 冻结契约是否变化：**有**。InterfaceContracts.md §1 行：
  `PlanRefreshCoordinating` → 改为登记实际入口
  `PlanRefreshCoordinator.refresh(trigger:) async -> PlanViewState`（LifecycleCore），
  语义列改为"七种结果语义（五类基线语义的超集，映射见下）；不直接排程/取消闹钟"。
  合同版本：Frozen v0.1 → v0.2（仅本行 + 废弃声明，其余条目不动）。
- 语义映射（旧 5 态 → 新 7 态，证明为超集而非收窄）：
  - suggested → suggested（+explanation）
  - unchanged → unchanged
  - changed → advanceProposed / changeNeedsConfirmation / cancelledNeedsAttention（三选一，均强制用户可见，不静默）
  - needsConfirmation → needsConfirmation
  - unavailable → unavailable（携带 PlanUnavailableReason）
- 对 B 侧影响：零代码影响。B3 已用显式闭包装配（B5-A-REVIEW 确认），WakeFeature/SettingsFeature
  不引用旧类型；App 装配（OD-01）届时按新行接线。
- 对 A 侧影响：CoreDomain 两个类型加废弃标注；TomorrowFeature 已用 LifecycleCore 类型，无需改动。

## 4. 隐私与可靠性影响（Data-Privacy / Reliability impact）

- 新增权限 / 数据采集：无。
- best-effort 能力是否被描述为可靠：否（刷新语义不变，本 CR 只收敛类型命名与入口登记）。

## 5. 验证证据（Verification）

- 本 CR 为提案阶段，未改代码；批准后的实施提交将附：
  `swift build` 全模块通过 + `swift test` 全量结果（当前基线 249 用例：244 passed / 0 failures / 5 skipped，
  实施后预期计数不变、新增 deprecation 警告数为 0——因为无代码消费旧类型）。
- 系统框架证据：不涉及（纯 Swift 类型变更）。

## 6. 回退方案

- 回退 = revert 实施提交（恢复旧类型可见性、合同行回退 v0.1 措辞）；
  纯编译期变更，无持久化数据、无已排程闹钟影响。

## 7. 决议

- [x] 双方 Approve（B：`currylyu975-ui`，2026-08-21）
- [x] 转入 Draft ADR / OPEN_DECISIONS（OD-17 已于 2026-08-22 关闭，见 OPEN_DECISIONS.md“已解除”）
- 结论记录：B Approve。确认本 CR 对 B 侧零代码影响；同意 A 按 §2 / §3 实施。实施提交须附 `swift build`、`swift test` 与 CI 结果。

### 实施记录（A，2026-08-22）

- CoreDomain 旧版 `PlanRefreshOutcome` / `PlanRefreshCoordinating` 已加 `@available(*, deprecated)`（保留不删）；
- `Contracts/InterfaceContracts.md` 升级 Frozen v0.2，§1 行正名；`App/README.md` 措辞同步；
- 验证：Windows `swift build` 通过；`swift test` 249 用例 0 failures / 5 skipped；deprecation 警告 0（符合 §5 预期）。
  CI（swift-test-macos）结果见本提交推送后的 Actions 运行。

### 备选方案（已拒绝，留档）

- B：让 `PlanRefreshCoordinator` 额外实现冻结协议（适配映射回 5 态）——拒绝：
  信息丢失（advanceProposed 等被迫降级），且双套语义继续并存。
- C：直接删除/改名 CoreDomain 旧类型——拒绝：对冻结公共类型是硬破坏；
  deprecated 过渡 + 后续清理提交更平滑，且当前本就无代码消费方。
