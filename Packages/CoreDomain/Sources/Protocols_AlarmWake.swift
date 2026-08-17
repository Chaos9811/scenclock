// CoreDomain/Protocols_AlarmWake.swift
// Plan-to-Alarm 交接协议与起床事件扩展点（A0 冻结）。
// B 的真实实现必须满足 Tests/ContractTests 中的合同测试。

import Foundation

/// 计划 -> 闹钟运行时的唯一命令入口（开发者 B 实现，AlarmCore 内）。
/// 语义（B1）：
/// - 只有系统排程成功且本地持久化成功后才返回 Receipt；
/// - 同 commandID 重试幂等，不得创建重复闹钟；
/// - 失败抛 AppError，绝不返回假成功。
public protocol AlarmPlanCommanding: Sendable {
    func confirmAndSchedule(_ plan: AlarmPlan, commandID: CommandID) async throws -> AlarmScheduleReceipt
}

/// 闹钟计划持久化（B1；SwiftData 实体不得泄漏到 Domain/UI）。
public protocol AlarmPlanStoring: Sendable {
    func store(_ plan: AlarmPlan, receipt: AlarmScheduleReceipt) async throws
    func loadPlan(alarmPlanID: AlarmPlanID) async throws -> AlarmPlan?
    func loadReceipt(alarmPlanID: AlarmPlanID) async throws -> AlarmScheduleReceipt?
    func loadScheduledPlans() async throws -> [AlarmPlan]
}

/// 清醒会话持久化（B1）。
public protocol WakeSessionStoring: Sendable {
    func store(_ session: WakeSession) async throws
    func loadActiveSession() async throws -> WakeSession?
    func load(wakeSessionID: WakeSessionID) async throws -> WakeSession?
}

// MARK: - 起床事件扩展点（PRD §15.1）

/// 通用起床事件类型（MVP 只发布，不消费真实外设）。
public enum WakeEventKind: String, Codable, Sendable, CaseIterable {
    case alarmDidRing
    case alarmDidSnooze
    case alarmDidStop
    case wakeDidConfirm
    case wakeCheckDidTimeout
}

/// 起床事件。数据最小化：只携带 ID、类型与时间，不携带日历标题 / 地点 / 参与者。
public struct WakeEvent: Hashable, Sendable, Codable {
    public let kind: WakeEventKind
    public let mainAlarmID: MainAlarmID
    public let wakeSessionID: WakeSessionID?
    public let occurredAt: Date

    public init(
        kind: WakeEventKind,
        mainAlarmID: MainAlarmID,
        wakeSessionID: WakeSessionID? = nil,
        occurredAt: Date
    ) {
        self.kind = kind
        self.mainAlarmID = mainAlarmID
        self.wakeSessionID = wakeSessionID
        self.occurredAt = occurredAt
    }
}

/// 扩展消费者协议。MVP 注入 NoOpWakeEventHandler；
/// 任何扩展执行失败不得影响停止、Snooze、Wake Check 或本地闹钟状态。
public protocol WakeEventHandling: Sendable {
    func handle(_ event: WakeEvent) async
}

// MARK: - Apple Watch 桥接（PRD §15.2）

/// 起床会话快照（iPhone -> Watch）。隐私最小化：只含原因摘要与必要时间。
public struct WakeSessionSnapshot: Hashable, Sendable, Codable {
    public let wakeSessionID: WakeSessionID
    public let mainAlarmID: MainAlarmID
    public let scheduledAt: Date
    public let reasonSummary: String
    public let state: WakeSessionState
    public let latestActionAt: Date

    public init(
        wakeSessionID: WakeSessionID,
        mainAlarmID: MainAlarmID,
        scheduledAt: Date,
        reasonSummary: String,
        state: WakeSessionState,
        latestActionAt: Date
    ) {
        self.wakeSessionID = wakeSessionID
        self.mainAlarmID = mainAlarmID
        self.scheduledAt = scheduledAt
        self.reasonSummary = reasonSummary
        self.state = state
        self.latestActionAt = latestActionAt
    }
}

/// 手表连接状态：仅用于界面提示与传输策略，不参与本机闹钟判定。
public enum WatchConnectionStatus: String, Codable, Sendable, CaseIterable {
    case notPaired
    case pairedNotInstalled
    case unreachable
    case reachable
}

/// Watch -> iPhone 的用户意图。每条指令绑定 commandID，重复 / 过期 / 不匹配安全忽略。
public enum WatchWakeCommand: Hashable, Sendable, Codable {
    case confirmAwake(commandID: CommandID, wakeSessionID: WakeSessionID)
    case snooze(commandID: CommandID, wakeSessionID: WakeSessionID)
    case openOnPhone(commandID: CommandID, wakeSessionID: WakeSessionID)
}

/// 双向桥接协议。MVP 注入 NoOpWatchWakeBridge；不创建 watchOS target。
public protocol WatchWakeBridging: Sendable {
    func publish(_ snapshot: WakeSessionSnapshot) async
    func connectionStatus() async -> WatchConnectionStatus
    var commands: AsyncStream<WatchWakeCommand> { get }
}
