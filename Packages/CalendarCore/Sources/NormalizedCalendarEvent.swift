// CalendarCore/NormalizedCalendarEvent.swift | Owner: 开发者 A（A1）
// Adapter（EventKit 或 Fake）产出的规范化中间记录。
// 边界约束：EKEvent / EKSource 等系统类型只存在于 Adapter 内部，
// 业务与测试一律使用本类型与领域类型（AGENTS.md、A1 Prompt）。
// 隐私约束：title/location 仅供本机 UI 与计算使用，永不进入日志/Analytics（AGENTS.md §5.8）。

import Foundation
import CoreDomain

/// 日历事件的原始形态（A1 标准化输入）。
public enum CalendarEventKind: String, Codable, Sendable, CaseIterable {
    /// 常规事件。
    case regular
    /// 生日类事件（低置信度：不驱动起床）。
    case birthday
    /// 节假日类事件（低置信度：不驱动起床）。
    case holiday
}

/// Adapter 产出的规范化事件记录（重复事件已按 occurrence 展开为多条）。
public struct NormalizedCalendarEvent: Hashable, Sendable {
    /// 提供方标识（如 "eventkit"）。不得按日历名称猜测提供方（PRD §15.3）。
    public let providerID: String
    /// 来源内日历标识。
    public let calendarID: String
    /// 事件标识（重复事件的所有 occurrence 共享同一值）。
    public let eventID: String
    /// 本次 occurrence 的开始时刻。
    public let occurrenceStart: Date
    public let title: String
    public let endsAt: Date?
    /// 事件发生地的 IANA 时区标识（如 Asia/Shanghai）。
    public let timeZoneIdentifier: String
    public let location: String?
    public let hasMeetingLink: Bool
    public let acceptance: CommitmentAcceptance
    /// Free（忙碌状态为空闲）：低置信度输入（A1 Prompt）。
    public let isFree: Bool
    public let isAllDay: Bool
    public let isCancelled: Bool
    public let kind: CalendarEventKind

    public init(
        providerID: String,
        calendarID: String,
        eventID: String,
        occurrenceStart: Date,
        title: String,
        endsAt: Date? = nil,
        timeZoneIdentifier: String,
        location: String? = nil,
        hasMeetingLink: Bool = false,
        acceptance: CommitmentAcceptance = .unknown,
        isFree: Bool = false,
        isAllDay: Bool = false,
        isCancelled: Bool = false,
        kind: CalendarEventKind = .regular
    ) {
        self.providerID = providerID
        self.calendarID = calendarID
        self.eventID = eventID
        self.occurrenceStart = occurrenceStart
        self.title = title
        self.endsAt = endsAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.location = location
        self.hasMeetingLink = hasMeetingLink
        self.acceptance = acceptance
        self.isFree = isFree
        self.isAllDay = isAllDay
        self.isCancelled = isCancelled
        self.kind = kind
    }
}
