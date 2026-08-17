// CoreDomain/WakeSession.swift
// 清醒会话：一次响铃到清醒确认（或升级）的记录（B1 WakeSessionCore 的领域模型）。
// iPhone 是清醒状态的唯一事实源（AGENTS.md §3）。

import Foundation

/// 清醒会话生命周期状态（与闹钟生命周期状态机协作，见 Contracts/StateMachines.md）。
public enum WakeSessionState: String, Codable, Sendable, CaseIterable {
    /// 闹钟已触发，会话建立，尚未停止。
    case active
    /// 用户已停止主闹钟，等待一次清醒确认。
    case stoppedPendingCheck
    /// 用户已确认清醒（BackupRinging 之后仍允许到达本状态，B1）。
    case awakeConfirmed
    /// Wake Check 超时，备用提醒响铃中（feature flag 方案）。
    case backupRinging
    /// 重要日保障升级（MVP 本地语义；远程伴侣为 NoOp）。
    case escalated
    /// 会话完成。
    case completed
    /// 会话取消（如计划被用户安全取消、提前确认清醒后取消备用提醒的收尾）。
    case cancelled
}

/// 一次响铃会话。时间字段语义：
/// - triggeredAt        主闹钟触发时刻；
/// - stoppedAt          用户停止主闹钟时刻；
/// - awakeConfirmedAt   清醒确认时刻。
public struct WakeSession: Identifiable, Hashable, Sendable, Codable {
    public let id: WakeSessionID
    public let alarmPlanID: AlarmPlanID
    public let mainAlarmID: MainAlarmID
    /// 第二个 AlarmKit 闹钟（feature flag 后）的引用；未启用为 nil。
    public var wakeCheckAlarmID: WakeCheckAlarmID?
    public let triggeredAt: Date
    public var stoppedAt: Date?
    public var awakeConfirmedAt: Date?
    public var state: WakeSessionState

    public init(
        id: WakeSessionID,
        alarmPlanID: AlarmPlanID,
        mainAlarmID: MainAlarmID,
        wakeCheckAlarmID: WakeCheckAlarmID? = nil,
        triggeredAt: Date,
        stoppedAt: Date? = nil,
        awakeConfirmedAt: Date? = nil,
        state: WakeSessionState = .active
    ) {
        self.id = id
        self.alarmPlanID = alarmPlanID
        self.mainAlarmID = mainAlarmID
        self.wakeCheckAlarmID = wakeCheckAlarmID
        self.triggeredAt = triggeredAt
        self.stoppedAt = stoppedAt
        self.awakeConfirmedAt = awakeConfirmedAt
        self.state = state
    }
}
