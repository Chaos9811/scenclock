// CoreDomain/Protocols_System.swift
// 时间与日历的最小冻结协议（A0）。
// 命名说明：提示词中的 `Clock` 协议在本项目命名为 `ClockProviding`，
// 以避免与 Swift 标准库 _Concurrency.Clock 冲突（记录于 Contracts/InterfaceContracts.md）。

import Foundation

/// 时间源。所有时间计算必须显式注入本类型；测试使用 FixedClock，禁止依赖 Date.now。
public protocol ClockProviding: Sendable {
    func now() -> Date
}

/// EventKit 授权状态（规范化后；EKEvent/EKSource 类型不得离开 CalendarCore）。
public enum CalendarAuthorizationStatus: String, Codable, Sendable, CaseIterable {
    case notDetermined
    case denied
    case restricted
    case fullAccess
}

/// 设备可见日历来源（PRD §15.3：不按名称猜测提供方）。
public struct CalendarSource: Identifiable, Hashable, Sendable, Codable {
    public let id: CalendarSourceID
    public let displayName: String

    public init(id: CalendarSourceID, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

/// 日历变化信号（A6 PlanRefreshCoordinator 消费）。
public enum CalendarChangeEvent: Hashable, Sendable {
    case storeDidChange
    case sourceVanished(CalendarSourceID)
}

/// 日历能力契约（A1 实现 EventKitCalendarProvider）。
/// MVP 约束：
/// - App 启动时不主动弹权限；
/// - 读取失败不得产生取消已排程闹钟的命令；
/// - 无权限时手动重要日仍须产生等价领域候选（A1）。
public protocol CalendarProviding: Sendable {
    func authorizationStatus() async -> CalendarAuthorizationStatus
    func requestAuthorization() async throws -> CalendarAuthorizationStatus
    func visibleSources() async throws -> [CalendarSource]
    /// 读取时间区间内的承诺候选（重复事件按 occurrence 展开，稳定键见 EventID）。
    func commitmentCandidates(from start: Date, to end: Date) async throws -> [Commitment]
    /// 变化流：A6 刷新协调器订阅；Feature / App 生命周期不得自行监听系统 API。
    var changes: AsyncStream<CalendarChangeEvent> { get }
}
