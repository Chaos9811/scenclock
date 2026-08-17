# TomorrowFeature

- Owner: 开发者 A
- Status: A4 展示层已交付（纯 Swift State/Action 模型与测试）；SwiftUI 视图层缓行至 macOS（OD-16）
- Follow-up task: OD-16 视图层薄绑定 + Preview/无障碍证据（OD-04 Liquid Glass 待 SDK 证据）

3 秒内回答为什么起、几点起、最晚何时行动；只显示一个主要计划；本次重要日保障写入 AlarmPlan。

## 交付内容（A4）

- `TomorrowScreenModel.render(_:PlanViewState)`：将 A6 刷新结论映射为 `TomorrowViewState`
  状态矩阵（suggested / confirmedUnchanged / advanceProposed / changeNeedsConfirmation /
  cancelledNeedsAttention / needsConfirmation / unavailable）；不复制推导逻辑。
- `TomorrowCard`：单卡片（reasonSummary / wakeAt / latestActionAt + 可选 WeatherAdvice + 本次保障值）。
- `ProtectionSummary`：远程伴侣未实现时只描述本地保障（不得显示“已通知联系人”）。

## 约束

- 只消费领域 View State（LifecycleCore `PlanViewState`），不直接依赖 EventKit/WeatherKit/AlarmKit/ModelContext。
- `advanceProposed` 携带的命令必须在 UI 告知用户并获同意后才交 AlarmPlanCommanding。
- 天气不可用 = 隐藏天气区，绝不影响已排程闹钟；stale 必须如实展示。

Tests: Tests/TomorrowFeatureTests（状态矩阵全覆盖；双端可跑）。
交接记录: Docs/Coordination/PLAN_TO_ALARM_HANDOFF.md。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
