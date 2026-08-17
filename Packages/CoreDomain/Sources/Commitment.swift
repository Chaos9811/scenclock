// CoreDomain/Commitment.swift
// 规范化承诺候选（A1 的输出 / A2 的输入）。
// 隐私约束：title/location 仅供本机 UI 与计算使用，
// 永远不得进入 Analytics、日志或任何远程通道（AGENTS.md §5.8）。

import Foundation

/// 候选来源类型。MVP 只有系统日历（EventKit 可见来源）与手动重要日两类。
public enum CommitmentSourceKind: String, Codable, Sendable, CaseIterable {
    case systemCalendar
    case manualImportantDay
}

/// 接受状态（A1 标准化；未接受 / 拒绝 / Free 不进入正式候选）。
public enum CommitmentAcceptance: String, Codable, Sendable, CaseIterable {
    case accepted
    case tentative
    case declined
    case unknown
}

/// 事件形态：到场 / 线上。决定时间计算公式（PRD §8）。
public enum CommitmentFormat: String, Codable, Sendable, CaseIterable {
    case inPerson
    case online
}

/// 一条可用于驱动起床的承诺候选。
///
/// `id` 是稳定键：系统日历候选为 providerID+calendarID+eventID+occurrenceStart 的组合；
/// 手动重要日为 `manual:` 前缀的本地键（见 EventID 注释）。
public struct Commitment: Identifiable, Hashable, Sendable, Codable {
    public let id: EventID
    public let sourceKind: CommitmentSourceKind
    /// 手动重要日没有系统来源，为 nil。
    public let calendarSourceID: CalendarSourceID?
    public let title: String
    /// 事件开始时间（eventStartsAt）。跨午夜 / DST 由显式 Calendar+TimeZone 计算保证。
    public let startsAt: Date
    public let endsAt: Date?
    /// 事件发生地的 IANA 时区标识（如 Asia/Shanghai）。航班按出发地时区。
    public let timeZoneIdentifier: String
    public let location: String?
    public let hasMeetingLink: Bool
    public let acceptance: CommitmentAcceptance
    public let isAllDay: Bool
    public let isCancelled: Bool
    /// 用户手动标记为重要（置信度最高信号，PRD §9）。
    public let userMarkedImportant: Bool

    public init(
        id: EventID,
        sourceKind: CommitmentSourceKind,
        calendarSourceID: CalendarSourceID? = nil,
        title: String,
        startsAt: Date,
        endsAt: Date? = nil,
        timeZoneIdentifier: String,
        location: String? = nil,
        hasMeetingLink: Bool = false,
        acceptance: CommitmentAcceptance = .unknown,
        isAllDay: Bool = false,
        isCancelled: Bool = false,
        userMarkedImportant: Bool = false
    ) {
        self.id = id
        self.sourceKind = sourceKind
        self.calendarSourceID = calendarSourceID
        self.title = title
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.location = location
        self.hasMeetingLink = hasMeetingLink
        self.acceptance = acceptance
        self.isAllDay = isAllDay
        self.isCancelled = isCancelled
        self.userMarkedImportant = userMarkedImportant
    }

    /// A2 资格过滤的最小前置判断：
    /// 取消、未接受（declined）、全天事件不进入正式候选。
    public var isEligibleForPlanning: Bool {
        !isCancelled && acceptance != .declined && !isAllDay
    }

    /// A2 唯一承诺选择的最终资格（A1 交付，ADR-0007 §2）：
    /// 未取消、接受状态为 `.accepted`（tentative / unknown / declined 均不合格）、非全天。
    /// A2 与 UI 一律使用本属性；`isEligibleForPlanning` 保留为最小前置判断。
    public var isQualifiedForPlanning: Bool {
        !isCancelled && acceptance == .accepted && !isAllDay
    }
}
