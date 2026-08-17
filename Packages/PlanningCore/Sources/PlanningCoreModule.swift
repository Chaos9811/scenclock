// PlanningCore | Owner: 开发者 A
// A2 已交付：时间推导引擎、唯一承诺选择（ambiguity 不静默）、变更策略（提前受控/延后不静默/取消交用户）。
// 纯 Swift、确定性、可解释、可重放；不依赖 EventKit/WeatherKit/AlarmKit/SwiftUI/SwiftData；
// wakeAt 计算必须显式注入 Clock/Calendar/TimeZone；不直接触碰 AlarmKit（变更经 AlarmPlanCommanding，B1）。
// Details: Packages/PlanningCore/README.md, Contracts/InterfaceContracts.md, AGENTS.md.

public enum PlanningCoreModuleInfo {
    public static let owner = "开发者 A"
    public static let status = "A2-delivered"
}
