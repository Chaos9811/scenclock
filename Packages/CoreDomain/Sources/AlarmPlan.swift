// CoreDomain/AlarmPlan.swift
// 已确认的闹钟计划：开发者 A 交给开发者 B 运行时的最终领域结果（A0 冻结）。
// 字段与开发者 A 提示词 §2 交接语义一一对应；具体行为由 AlarmPlanCommanding 承载。
// 不得创建第二套 ImportantEvent / SmartAlarm / WakeEventModel（同文件约束）。

import Foundation

/// 响铃模式（AGENTS.md §5.1）。
/// - daily：系统次操作优先 Snooze；
/// - importantDay：系统次操作优先 Open App，进入天气起床页。
/// AlarmKit 系统界面只有一个可选次操作，两者不得同时假设可见。
public enum RingMode: String, Codable, Sendable, CaseIterable {
    case daily
    case importantDay
}

/// 远程伴侣兜底状态。MVP 无后端：永远是 notImplementedInMVP。
/// 设置页不得把本地备用提醒显示成“已通知联系人”（B3）。
public enum RemoteCompanionStatus: String, Codable, Sendable, CaseIterable {
    case notImplementedInMVP
    case disabled
    case unavailable
}

/// 单次重要日保障策略（写入本次 AlarmPlan 的值，不等同于设置页全局默认）。
/// 设置页只提供默认值；用户对本次计划的明确选择不得被全局值覆盖（AGENTS.md §3）。
public struct ImportantDayProtectionPolicy: Hashable, Sendable, Codable {
    public var isEnabled: Bool
    public var remoteCompanion: RemoteCompanionStatus

    public init(isEnabled: Bool, remoteCompanion: RemoteCompanionStatus = .notImplementedInMVP) {
        self.isEnabled = isEnabled
        self.remoteCompanion = remoteCompanion
    }

    /// MVP 只有本地保障（一次 Wake Check + 可选备用提醒）。
    public var localProtectionIsActive: Bool { isEnabled }

    public static let off = ImportantDayProtectionPolicy(isEnabled: false)
}

/// Wake Check 策略。默认只检查一次；第二个 AlarmKit 闹钟方案必须在 feature flag 后
/// 且经真机验证（AGENTS.md §5.2、ADR-0002）。
public enum WakeCheckPolicy: String, Codable, Sendable, CaseIterable {
    case disabled
    case singleCheck
}

/// 已确认计划 → 闹钟运行时的交接对象。
/// `commandID` 不在此结构中：它随 `AlarmPlanCommanding.confirmAndSchedule(_:commandID:)`
/// 传递，用于幂等与重试（重试必须复用同一 commandID）。
public struct AlarmPlan: Identifiable, Hashable, Sendable, Codable {
    public let id: AlarmPlanID
    public let commitmentID: EventID
    public let eventStartsAt: Date
    public let hardDeadlineAt: Date
    public let latestActionAt: Date
    public let wakeAt: Date
    public let timeZoneIdentifier: String
    /// 系统响铃界面与起床页展示的起床原因。
    public let reasonSummary: String
    public let ringMode: RingMode
    public let importantDayProtection: ImportantDayProtectionPolicy
    public let soundPreset: AlarmSoundPreset
    public let wakeCheckPolicy: WakeCheckPolicy
    /// 用户确认时刻（confirmedAt）。
    public let confirmedAt: Date

    public init(
        id: AlarmPlanID,
        commitmentID: EventID,
        eventStartsAt: Date,
        hardDeadlineAt: Date,
        latestActionAt: Date,
        wakeAt: Date,
        timeZoneIdentifier: String,
        reasonSummary: String,
        ringMode: RingMode,
        importantDayProtection: ImportantDayProtectionPolicy,
        soundPreset: AlarmSoundPreset,
        wakeCheckPolicy: WakeCheckPolicy,
        confirmedAt: Date
    ) {
        self.id = id
        self.commitmentID = commitmentID
        self.eventStartsAt = eventStartsAt
        self.hardDeadlineAt = hardDeadlineAt
        self.latestActionAt = latestActionAt
        self.wakeAt = wakeAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.reasonSummary = reasonSummary
        self.ringMode = ringMode
        self.importantDayProtection = importantDayProtection
        self.soundPreset = soundPreset
        self.wakeCheckPolicy = wakeCheckPolicy
        self.confirmedAt = confirmedAt
    }
}
