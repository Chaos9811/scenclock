# PlanningCore

- Owner: 开发者 A
- Status: A2 已交付（时间推导、唯一承诺选择、变更策略，真实测试通过）
- Follow-up task: A6 PlanRefreshCoordinator 消费本模块输出映射五种刷新结果

已交付（纯 Swift、确定性、可解释、可重放；不依赖 EventKit/WeatherKit/AlarmKit/SwiftUI/SwiftData）：

- `PlanningTimeCalculator`：到场 = eventStart − arrivalBuffer → hardDeadline，− travel → latestAction，− preparation − wakeBuffer → wakeAt；线上 = eventStart − loginBuffer → latestAction。绝对时刻减法，DST/跨午夜安全；墙钟解释显式注入 Calendar+TimeZone。
- `CommitmentSelection`：评分权重 手动标记 400 > 重要日关键词 200 > accepted 50 > 地点/会议链接 30 > 模板匹配 10；时间为末位次序（最早事件不自动成为驱动承诺）；前两名得分差 ≤ 10 → ambiguity（不静默猜测）。
- `PlanningEngine`：产出 `PlanningOutcome`（planned / needsConfirmation / unavailable）；`MorningPlan` 携带 `PlanBreakdown` 与 `reasonSummary`（事件自身时区，航班=出发地语义）；计划 ID 由 commitmentID+eventStart 确定性派生（幂等重算）。
- `PlanChangePolicy`：提前默认需确认；`AutoAdvancePolicy` 允许范围内产出 `PlanAdvanceChangeCommand`（旧/新时间+原因码，commandID 确定性派生）；延后永不静默；取消只产生 `cancelledNeedsAttention`，绝不删除闹钟；PlanningCore 不触碰 AlarmKit。

计算一律显式注入 Clock（测试用 FixedClock，禁止 Date.now）。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
