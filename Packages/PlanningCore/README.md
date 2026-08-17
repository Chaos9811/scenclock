# PlanningCore

- Owner: 开发者 A
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: A2 PlanningCore、唯一承诺选择与时间计算

纯 Swift、确定性、可解释、可重放；不依赖 EventKit/WeatherKit/AlarmKit/SwiftUI/SwiftData；wakeAt 计算必须显式注入 Clock/Calendar/TimeZone。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
