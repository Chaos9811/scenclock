// CalendarCore/ManualImportantDay.swift | Owner: 开发者 A（A1）
// 手动重要日输入的领域路径。
// 契约（A1 Prompt）：无日历权限时，手动重要日必须能产生与日历来源等价的领域候选
// （acceptance = .accepted、可进入 A2 资格过滤、稳定键不依赖系统日历）。
// 输入校验失败抛 AppError.invalidInput（只携带字段名，AGENTS.md §6）。

import Foundation
import CoreDomain

/// 用户手动录入的重要日输入（值对象；合法性在 init 校验）。
public struct ManualImportantDayInput: Hashable, Sendable {
    /// 创建时本地生成的唯一键（UUID 字符串）；成为稳定键 `manual:<localKey>` 的一部分。
    public let localKey: String
    public let title: String
    /// 需要到场 / 上线的时刻（eventStartsAt）。
    public let startsAt: Date
    public let endsAt: Date?
    /// 事件发生地的 IANA 时区标识。
    public let timeZoneIdentifier: String

    public init(
        localKey: String,
        title: String,
        startsAt: Date,
        endsAt: Date? = nil,
        timeZoneIdentifier: String
    ) throws {
        guard !localKey.isEmpty else { throw AppError.invalidInput(fieldName: "localKey") }
        guard !title.isEmpty else { throw AppError.invalidInput(fieldName: "title") }
        guard TimeZone(identifier: timeZoneIdentifier) != nil else {
            throw AppError.invalidInput(fieldName: "timeZoneIdentifier")
        }
        if let endsAt {
            guard endsAt > startsAt else { throw AppError.invalidInput(fieldName: "endsAt") }
        }
        self.localKey = localKey
        self.title = title
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.timeZoneIdentifier = timeZoneIdentifier
    }
}

extension Commitment {
    /// 手动重要日 → 领域候选。等价性保证（A1 Prompt）：
    /// `acceptance == .accepted`、`isQualifiedForPlanning == true`，与系统日历候选同权参与 A2 选择。
    public init(manual input: ManualImportantDayInput) {
        self.init(
            // localKey 已在 init 校验非空，manualEventID 不会返回 nil。
            id: CommitmentStableKey.manualEventID(localKey: input.localKey)!,
            sourceKind: .manualImportantDay,
            calendarSourceID: nil,
            title: input.title,
            startsAt: input.startsAt,
            endsAt: input.endsAt,
            timeZoneIdentifier: input.timeZoneIdentifier,
            location: nil,
            hasMeetingLink: false,
            acceptance: .accepted,
            isAllDay: false,
            isCancelled: false,
            userMarkedImportant: true
        )
    }
}
