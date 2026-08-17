# PLAN_TO_ALARM_HANDOFF.md — 计划确认层 → 闹钟运行时交接记录（A4）

> Owner: 开发者 A（ConfirmationFeature）｜ 消费方: 开发者 B（AlarmCore / AlarmPlanCommanding 实现）
> 依据：Prompt A4「Handoff acceptance」、Contracts/InterfaceContracts.md §2、AGENTS.md §3/§5/§6。
> 本文档记录字段、错误映射、加载/重试与幂等行为；B 若修改公开接口必须先走 CR，UI 内不得适配 AlarmKit 类型。

## 1. 交接字段（ConfirmationDraft → AlarmPlan）

确认层构造 `AlarmPlan`（`Packages/CoreDomain/Sources/AlarmPlan.swift`，冻结）并连同 `CommandID` 调用
`AlarmPlanCommanding.confirmAndSchedule(_:commandID:)`。字段来源：

| AlarmPlan 字段 | 来源 |
| --- | --- |
| `id` | `MorningPlan.id`（计划与闹钟共享同一 ID） |
| `commitmentID` | `MorningPlan.commitmentID` |
| `eventStartsAt` | `MorningPlan.eventStartsAt`（不因用户调整准备/通勤而变） |
| `hardDeadlineAt` / `latestActionAt` / `wakeAt` | `ConfirmationDraft.derivedTimes()`：复用 `PlanningTimeCalculator.deriveTimes`（A2 冻结公式），应用用户的准备/通勤/起床时间调整 |
| `timeZoneIdentifier` | `MorningPlan.timeZoneIdentifier`（所有时刻随该时区解释） |
| `reasonSummary` | `MorningPlan.reasonSummary`（展示用；不得进入 Analytics） |
| `ringMode` | 确认 Sheet 用户选择（daily / importantDay） |
| `importantDayProtection` | **本次计划值**：以设置页全局默认初始化，用户本次开关优先，SettingsFeature 不得覆盖（AGENTS.md §3）；`remoteCompanion` 恒 `.notImplementedInMVP` |
| `soundPreset` | 确认 Sheet 选择（MVP 默认 `.systemDefault`；OD-07 素材到位后扩展） |
| `wakeCheckPolicy` | MVP 默认 `.disabled`；开启后 Receipt 仍报告 `behindFeatureFlagDisabled`（OD-03） |
| `confirmedAt` | 注入的 `ClockProviding.now()`（禁止 Date.now） |

草稿校验（`invalidDraft` 阶段，不发起命令）：
- `wakeAtOverride` 必须严格早于重算后的 `latestActionAt`，否则 `AppError.invalidInput(fieldName: "wakeAt")`；
- 线上形态计划拒绝通勤调整：`.invalidInput(fieldName: "travel")`。

## 2. 错误映射（AppError → ConfirmationPhase）

| AppError（B1 抛出） | UI 阶段 | 用户可见语义 | 可否同 CommandID 重试 |
| --- | --- | --- | --- |
| `alarmPermissionDenied` | `.failed(.permissionDenied)` | 需要授权闹钟权限 | ✅ 授权后重试 |
| `alarmSchedulingFailed` | `.failed(.schedulingFailed)` | 设置失败，请重试 | ✅ |
| `alarmPersistenceFailed` | `.failed(.persistenceFailed)` | 设置失败，请重试 | ✅（B1 已补偿取消或进入 orphan） |
| `alarmUnsupportedSystem` | `.failed(.unsupportedSystem)` | 当前系统不支持 | ❌ 阻断 |
| `alarmOrphanNeedsAttention` / `alarmSystemMismatch` | `.needsAttention(error)` | 需要手动处理（阻断盲目重试） | ❌ |
| `alarmPlanAlreadyScheduled` | `.alreadyScheduled` | 该计划已设置闹钟（向用户解释，非报错） | ❌（换计划才允许新命令） |
| 非 AppError | `.needsAttention(.alarmSystemMismatch)` | 合同保证实现只抛 AppError；未知错误保守阻断 | ❌ |

排程失败绝不显示成功；`.scheduled(receipt)` 是唯一允许显示“闹钟已在本机设置”的阶段，
且要求 `receipt.isConsistent`（`state == .scheduled`）。

## 3. 加载 / 重试 / 幂等行为

- **CommandID 生命周期**：首次确认生成 `CommandID.generate()`；同一草稿的可重试失败重试
  **复用同一 CommandID**（B1 合同 ②，不产生重复闹钟）；草稿内容任何变化生成**新** CommandID。
- **阶段闸门**：`.scheduled` / `.alreadyScheduled` / `.confirming` 下再次确认不再发送命令（终态幂等）。
- **重复确认保护**：已排程计划收到新 CommandID 时按合同 ③ 抛 `alarmPlanAlreadyScheduled`，
  确认层映射为 `.alreadyScheduled`，只按 `AlarmPlanID` 判定，不同计划互不影响。
- **进行中状态**：`.confirming` 期间视图应禁用确认按钮（避免并发双发）。
- **模板保存**：`saveTemplate(named:from:)` 走 `MorningTemplateStoring`（A6 真实 Store 已合并，
  不使用 Fake 宣称持久化完成）；保存结果即事实来源，失败原样抛出 AppError。

## 4. 首页（TomorrowFeature）对 B 的依赖面

- 只消费 A6 `PlanViewState`（`LifecycleCore`）；`advanceProposed(command, newPlan)` 携带的
  `PlanAdvanceChangeCommand` 在**用户明确同意后**才交 B 的运行时执行（UI 必须先告知）；
  延后/取消/读取失败绝不复用提前入口。
- 天气 `WeatherAdvice` 为可选：nil 隐藏天气区；任何天气失败不影响已排程闹钟。
- 重要日保障摘要只描述本地保障；远程伴侣未实现时不得显示“已通知联系人”。

## 5. 剩余集成项（非阻塞）

1. SwiftUI 视图层与 Preview/无障碍验证：Windows 无法编译 SwiftUI，见 OD-16；视图层只做 State/Action 薄绑定。
2. `CoreDomain.PlanRefreshOutcome`（A0）与 `LifecycleCore.PlanRefreshOutcome`（A6）同名并存、
   `PlanRefreshCoordinating` 协议未被协调器实现：见 OD-17，由 A 发起 CR 收敛。
3. Wake Check 与自定义声音的真实能力以 B0/B1 真机证据为准（OD-02/OD-03/OD-07）。
