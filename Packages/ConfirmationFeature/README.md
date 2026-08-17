# ConfirmationFeature

- Owner: 开发者 A
- Status: A4 展示层已交付（纯 Swift State/Action/Service 与测试）；SwiftUI 视图层缓行至 macOS（OD-16）
- Follow-up task: OD-16 视图层薄绑定 + Preview/无障碍证据

确认 Sheet：默认显示结论、依据可展开；支持调整时间/准备/通勤、保存模板，并明确本次重要日保障策略。

## 交付内容（A4）

- `ConfirmationDraft`：来源 MorningPlan + 用户本次调整（wakeAtOverride / preparationOverride / travelOverride）；
  `derivedTimes()` 复用 PlanningCore 冻结公式重算时刻，非法调整抛 `AppError.invalidInput`。
- `ConfirmationFlowModel`（actor）：确认/重试/保存模板；阶段机 `ConfirmationPhase`
  （reviewing / invalidDraft / confirming / scheduled(receipt) / failed / needsAttention / alreadyScheduled）。
- 只调用 `AlarmPlanCommanding`，不直接调用 AlarmKit；只有获得 `AlarmScheduleReceipt(state==.scheduled)`
  后才允许显示“闹钟已在本机设置”。
- 幂等与重试：同一草稿的可重试失败复用同一 CommandID；草稿变化换新 CommandID；
  已排程计划收到新 CommandID 映射 `.alreadyScheduled`（重复确认保护）。
- 重要日保障是本次 AlarmPlan 的策略值：全局默认初始化、用户本次修改优先、远程伴侣恒 notImplementedInMVP。

## 交接记录

Docs/Coordination/PLAN_TO_ALARM_HANDOFF.md（字段、错误映射、加载/重试、幂等行为）。

Tests: Tests/ConfirmationFeatureTests（Mock 黄金路径 + 失败矩阵；FakeAlarmPlanCommanding；双端可跑）。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
