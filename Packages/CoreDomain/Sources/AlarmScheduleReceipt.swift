// CoreDomain/AlarmScheduleReceipt.swift
// 排程回执（A0 冻结）：只有系统排程成功且本地持久化成功后才允许签发（B1）。
// UI 只有在收到 Receipt 后才能显示“闹钟已在本机设置”（A4）。
// 字段覆盖开发者 B 提示词 §2 的全部证明要求。

import Foundation

/// Wake Check 备用闹钟的排程状态。
public enum WakeCheckSchedulingState: String, Codable, Sendable, CaseIterable {
    /// 本次计划未启用 Wake Check。
    case notApplicable
    /// feature flag 关闭（默认：MVP 未通过真机验证前保持关闭）。
    case behindFeatureFlagDisabled
    /// 已用第二个 AlarmKit 闹钟排程（flag 开启且真机验证通过后）。
    case scheduled
    /// 当前系统不支持。
    case unsupported
}

/// 排程成功回执。不得在失败路径返回本类型（抛 AppError）。
public struct AlarmScheduleReceipt: Hashable, Sendable, Codable {
    public let alarmPlanID: AlarmPlanID
    /// 领域封装后的系统主闹钟引用（可核对）；AlarmKit 原始类型不出 AlarmCore。
    public let mainAlarmID: MainAlarmID
    /// 产生本回执的命令 ID（幂等与重试核对用）。
    public let commandID: CommandID
    /// 排程成功的时刻。
    public let scheduledAt: Date
    /// 签发时必须为 .scheduled。
    public let state: AlarmLifecycleState
    /// 自定义声音不可用、已回退系统默认（不能因此让排程失败）。
    public let didFallBackToSystemDefaultSound: Bool
    public let wakeCheck: WakeCheckSchedulingState
    /// 本次重要日保障的本地部分是否生效。
    public let protectionLocalActive: Bool
    /// 远程伴侣状态；MVP 必须是 .notImplementedInMVP，
    /// 不得把本地提醒显示成“已通知联系人”。
    public let protectionRemoteCompanion: RemoteCompanionStatus

    public init(
        alarmPlanID: AlarmPlanID,
        mainAlarmID: MainAlarmID,
        commandID: CommandID,
        scheduledAt: Date,
        state: AlarmLifecycleState,
        didFallBackToSystemDefaultSound: Bool,
        wakeCheck: WakeCheckSchedulingState,
        protectionLocalActive: Bool,
        protectionRemoteCompanion: RemoteCompanionStatus
    ) {
        self.alarmPlanID = alarmPlanID
        self.mainAlarmID = mainAlarmID
        self.commandID = commandID
        self.scheduledAt = scheduledAt
        self.state = state
        self.didFallBackToSystemDefaultSound = didFallBackToSystemDefaultSound
        self.wakeCheck = wakeCheck
        self.protectionLocalActive = protectionLocalActive
        self.protectionRemoteCompanion = protectionRemoteCompanion
    }

    /// 有效性断言：成功回执必须处于 scheduled 状态。
    public var isConsistent: Bool { state == .scheduled }
}
