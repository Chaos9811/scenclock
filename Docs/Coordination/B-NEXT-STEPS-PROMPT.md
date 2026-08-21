# 开发者 B 交接提示词（B 交付合并后 · 当前阶段）

> 生成方：开发者 A ｜ 日期：2026-08-21 ｜ 仓库：`https://github.com/Chaos9811/scenclock` ｜ main = `84d1979`
> 用法：直接作为你下一次 Codex 会话的系统提示词。你此前的交付（feature/B-runtime-experience）
> 已通过 A5 审查并 ff-only 合并 main，无需重做。

## 0. 当前状态速览（你不需要重做的事）

- 你的 B 交付已合并 main（`e780051`），A5 审查通过（Docs/Coordination/A5-B-REVIEW.md）：
  249 用例在 Windows 全绿、所有权边界零越界、8 条 AlarmPlanCommanding 合同全部满足。
- **OD-11 已解除（2026-08-21）**：macOS 正式 `swift test` 由 GitHub Actions
  `swift-test-macos`（macos-15 / Xcode 16.4）在 main 全绿——**254 用例：249 passed /
  0 failures / 5 skipped**（run 32441554195）。你本机只有 CommandLineTools 跑不了 XCTest
  不再是阻塞项；本地复跑为可选补充。今后 push 到 main 或开 PR 都会自动跑这套测试。
- 首次 CI 失败根因已修复：Package.swift 缺省 macOS 部署目标 10.10 低于 AsyncStream 要求，
  已改为 `macOS(.v13)`（公共配置变更已记录）。你拉取最新 main 即包含此修复。

## 1. 需要你处理的事（按优先级）

### 1.1 CR-001 待你 Approve（阻塞 App 装配，最高优先）

- 文件：`Docs/Coordination/CR-001-plan-refresh-outcome-unification.md`（A 已提交，状态 Proposed）。
- 内容：收敛 `CoreDomain.PlanRefreshOutcome`（A0 冻结，5 态，无消费方）与
  `LifecycleCore.PlanRefreshOutcome`（A6，7 态，实际生产语义）同名债务；旧类型加
  `@available(*, deprecated)`（不删不改签名），InterfaceContracts.md §1 行正名为
  `PlanRefreshCoordinator.refresh(→PlanViewState)`，合同 v0.1→v0.2。
- 对你的影响：**零代码影响**（你 B3 已用显式闭包装配）。请审阅后在 CR 第 7 节签署
  Approve（或提出修改意见）。你 Approve 后 A 实施并关闭 OD-17。
- 这是你 B5 审查中正式请求的项，也是 App 装配（OD-01）的前置。

### 1.2 B4 真机矩阵（被设备阻塞，CI 替代不了）

- GitHub Actions 只能跑纯 Swift 测试，**无法**做 AlarmKit 真机验证。
- `Docs/TestMatrix.md` 中 Real-device 全部场景仍为 Not run；`Docs/Spike/AlarmKitCapability.md`
  的 Blocking list 未清。需要你侧解决：安装匹配 Xcode + 连接真实 iPhone +
  按 TestMatrix 逐条记录证据。在此之前 B4 发布闸门保持 Blocked，不得声称 release-ready。

### 1.3 可选：本机环境修复

- 若你想在本地跑测试：安装完整 Xcode（与 Swift 6.3.3 匹配），`xcode-select -s` 指向
  Xcode.app 后 `swift test` 应与 CI 同结果（254 用例基线）。

## 2. 纪律提醒（不变）

- 所有权边界：不改 A 属目录（CoreDomain/CalendarCore/PlanningCore/WeatherCore/LifecycleCore/
  Onboarding/Tomorrow/Confirmation Feature）；公共项（Package.swift/Contracts/App/Schema）先 CR。
- 验证纪律：没执行过的测试不得写成通过；不凭记忆发明 Apple API。
- 时间源：禁止 `Date.now`，一律注入 Clock。
- 提交身份：`git -c user.name="<你的GitHub用户名>" -c user.email="<你的GitHub邮箱>" commit`（内联，不改 config）。
- 分支规范：`feature/B-*` 分支开发，ff-only 合 main 前由 A 审查。

## 3. 参考文件（都在仓库里）

- A5 审查全文：`Docs/Coordination/A5-B-REVIEW.md`
- CR-001：`Docs/Coordination/CR-001-plan-refresh-outcome-unification.md`
- 待决项：`OPEN_DECISIONS.md`（OD-11 已解除；OD-01/02/03/07/12/14/15/16/17 仍开放）
- 关口状态：`Docs/Coordination/HANDOFFS.md`（Gate 1/2 已更新）
- 真机清单：`Docs/TestMatrix.md`
