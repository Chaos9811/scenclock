// CoreDomain/AutoAdvancePolicy.swift
// 自动提前策略（AGENTS.md §5.4、ADR-0003）。
// - 默认关闭；
// - 启用时只允许受控提前，永不自动延后；
// - 受控提前必须产出 change command 与旧/新时间和原因，供 UI 明确通知用户。

import Foundation

public struct AutoAdvancePolicy: Hashable, Sendable, Codable {
    /// 默认关闭。
    public var isEnabled: Bool
    /// 允许的最大提前幅度（受控边界）。
    public var maximumAdvance: Minutes

    public init(isEnabled: Bool = false, maximumAdvance: Minutes = Minutes(30)!) {
        self.isEnabled = isEnabled
        self.maximumAdvance = maximumAdvance
    }

    public static let disabled = AutoAdvancePolicy(isEnabled: false)

    /// 判断一个提前幅度是否被策略允许。延后永远返回 false（由调用方保证不进入本函数）。
    public func allowsAdvance(of advance: Minutes) -> Bool {
        isEnabled && advance > .zero && advance <= maximumAdvance
    }
}

/// PlanningCore 产出的受控提前变更命令。
/// 只表达意图；实际更新系统闹钟必须经 AlarmPlanCommanding（B1），
/// PlanningCore 不得直接触碰 AlarmKit（A2/A6）。
public struct PlanAdvanceChangeCommand: Hashable, Sendable, Codable {
    public let commandID: CommandID
    public let alarmPlanID: AlarmPlanID
    public let previousWakeAt: Date
    public let proposedWakeAt: Date
    public let reasonCode: AdvanceReasonCode

    public init(
        commandID: CommandID,
        alarmPlanID: AlarmPlanID,
        previousWakeAt: Date,
        proposedWakeAt: Date,
        reasonCode: AdvanceReasonCode
    ) {
        self.commandID = commandID
        self.alarmPlanID = alarmPlanID
        self.previousWakeAt = previousWakeAt
        self.proposedWakeAt = proposedWakeAt
        self.reasonCode = reasonCode
    }
}

/// 提前原因码（供 UI 通知用户；不携带日历原文）。
public enum AdvanceReasonCode: String, Codable, Sendable, CaseIterable {
    case eventStartMovedEarlier
    case travelTimeIncreased
    case userTemplateChanged
}
