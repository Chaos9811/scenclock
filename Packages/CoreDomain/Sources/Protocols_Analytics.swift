// CoreDomain/Protocols_Analytics.swift
// 隐私安全分析契约（A0 冻结；B6 实现 AnalyticsCore）。
// 规则（AGENTS.md §5.8、B6）：
// - 只接受冻结的类型安全事件，不接受自由文本字典；
// - 不记录真实事件标题、地点、参与者、备注、精确位置、完整闹钟标签或系统错误原文；
// - 分析失败 / 未授权 / 无后端时静默 NoOp，绝不阻塞确认、排程、停止、Snooze、
//   Wake Check 或清醒确认。

import Foundation

/// 冻结事件目录（命名见 Contracts/Events.md；新增事件必须走 Contracts CR）。
public enum AnalyticsEvent: String, Codable, Sendable, CaseIterable {
    case onboardingCompleted
    case calendarConnectionOutcome
    case manualImportantDayUsed
    case planSuggested
    case planNeedsConfirmation
    case planConfirmed
    case planAdjusted
    case alarmScheduleOutcome
    case alarmTriggered
    case alarmStopped
    case wakeCheckShown
    case awakeConfirmed
    case backupTriggered
    case reconcileMismatch
    case permissionRecoveryOutcome
    case weatherAdviceShown
    case weatherAdviceHiddenReason
}

/// 事件结果的粗粒度分桶（不携带原文）。
public enum AnalyticsOutcomeBucket: String, Codable, Sendable, CaseIterable {
    case success
    case failure
    case skipped
    case unavailable
}

/// 时长分桶：只保留指标所需的最小粒度。
public enum AnalyticsDurationBucket: String, Codable, Sendable, CaseIterable {
    case under1Minute
    case between1And3Minutes
    case between3And10Minutes
    case over10Minutes
}

/// 类型安全的事件上下文（禁止自由文本字典）。
public struct AnalyticsEventContext: Hashable, Sendable, Codable {
    public let outcome: AnalyticsOutcomeBucket?
    public let durationBucket: AnalyticsDurationBucket?
    public let ringMode: RingMode?

    public init(
        outcome: AnalyticsOutcomeBucket? = nil,
        durationBucket: AnalyticsDurationBucket? = nil,
        ringMode: RingMode? = nil
    ) {
        self.outcome = outcome
        self.durationBucket = durationBucket
        self.ringMode = ringMode
    }

    public static let empty = AnalyticsEventContext()
}

/// 记录器协议。实现必须：敏感字段拒绝、失败 NoOp、不抛错阻塞调用方。
public protocol AnalyticsRecording: Sendable {
    func record(_ event: AnalyticsEvent, context: AnalyticsEventContext) async
}

public extension AnalyticsRecording {
    func record(_ event: AnalyticsEvent) async {
        await record(event, context: .empty)
    }
}

/// 可选远程产品分析的同意状态。默认关闭；不得成为使用核心闹钟的前提。
public enum AnalyticsConsent: String, Codable, Sendable, CaseIterable {
    case notRequested
    case granted
    case denied
}

public protocol AnalyticsConsentProviding: Sendable {
    func currentConsent() async -> AnalyticsConsent
    func setConsent(_ consent: AnalyticsConsent) async
}

/// 分析数据删除（统一删除的 participant 之一）。
/// 无远程后端时只报告本地删除，不得伪造服务器删除证明。
public protocol AnalyticsDeleting: Sendable {
    func deleteLocalAnalyticsData() async -> ParticipantDeletionResult
}
