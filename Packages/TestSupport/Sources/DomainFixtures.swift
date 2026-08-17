// TestSupport/DomainFixtures.swift
// Preview / 测试工厂（A0 交付）。全部使用合成数据（A1 Privacy 要求），
// 时间基于固定参考日与显式 Calendar + TimeZone 构造，绝不使用 Date.now。

import Foundation
import CoreDomain

public enum DomainFixtures {

    /// 参考时区（测试与 Preview 的默认时区）。
    public static let timeZoneIdentifier = "Asia/Shanghai"

    /// 显式构造的格里历日历（注入时区），保证跨平台一致。
    public static func calendar(timeZoneIdentifier: String = timeZoneIdentifier) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier) ?? .gmt
        return calendar
    }

    /// 确定性时刻构造。
    public static func date(
        year: Int, month: Int, day: Int, hour: Int, minute: Int,
        timeZoneIdentifier: String = timeZoneIdentifier
    ) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        let calendar = Self.calendar(timeZoneIdentifier: timeZoneIdentifier)
        guard let date = calendar.date(from: components) else {
            fatalError("DomainFixtures: invalid date components")
        }
        return date
    }

    /// 参考事件：明天 09:00 办公室周会（PRD §5 黄金路径）。
    public static let eventStartsAt = date(year: 2026, month: 8, day: 18, hour: 9, minute: 0)
    /// 参考硬截止：08:50 到场（提前 10 分钟）。
    public static let hardDeadlineAt = date(year: 2026, month: 8, day: 18, hour: 8, minute: 50)
    /// 参考最晚出门：08:10（硬截止 - 通勤 40）。
    public static let latestActionAt = date(year: 2026, month: 8, day: 18, hour: 8, minute: 10)
    /// 参考建议起床：07:10（最晚出门 - 准备 50 - 缓冲 10）。
    public static let wakeAt = date(year: 2026, month: 8, day: 18, hour: 7, minute: 10)

    public static func makeCommitment(
        id: EventID = EventID(rawValue: "fixture-event-office-weekly")!,
        title: String = "办公室周会"
    ) -> Commitment {
        Commitment(
            id: id,
            sourceKind: .systemCalendar,
            calendarSourceID: CalendarSourceID(rawValue: "fixture-source-icloud")!,
            title: title,
            startsAt: eventStartsAt,
            endsAt: date(year: 2026, month: 8, day: 18, hour: 10, minute: 0),
            timeZoneIdentifier: timeZoneIdentifier,
            location: "办公室",
            hasMeetingLink: false,
            acceptance: .accepted,
            isAllDay: false,
            isCancelled: false,
            userMarkedImportant: false
        )
    }

    public static func makeManualImportantDay(
        id: EventID = EventID(rawValue: "manual:fixture-interview")!,
        title: String = "面试"
    ) -> Commitment {
        Commitment(
            id: id,
            sourceKind: .manualImportantDay,
            calendarSourceID: nil,
            title: title,
            startsAt: eventStartsAt,
            timeZoneIdentifier: timeZoneIdentifier,
            location: nil,
            acceptance: .accepted,
            userMarkedImportant: true
        )
    }

    /// 到场模板：准备 50 / 通勤 40 / 提前 10 / 起床缓冲 10（PRD §5）。
    public static func makeOfficeTemplate() -> MorningTemplate {
        MorningTemplate(
            id: MorningTemplateID(rawValue: "fixture-template-office")!,
            name: "去办公室",
            format: .inPerson,
            preparation: Minutes(50)!,
            travel: Minutes(40)!,
            arrivalBuffer: Minutes(10)!,
            loginBuffer: nil,
            wakeBuffer: Minutes(10)!
        )!
    }

    /// 线上模板：准备 30 / 登录缓冲 10 / 起床缓冲 10（PRD §8 线上示例）。
    public static func makeOnlineTemplate() -> MorningTemplate {
        MorningTemplate(
            id: MorningTemplateID(rawValue: "fixture-template-online")!,
            name: "线上会议",
            format: .online,
            preparation: Minutes(30)!,
            travel: nil,
            arrivalBuffer: nil,
            loginBuffer: Minutes(10)!,
            wakeBuffer: Minutes(10)!
        )!
    }

    public static func makeMorningPlan(
        id: AlarmPlanID = AlarmPlanID(rawValue: "fixture-plan-2026-08-18")!,
        commitmentID: EventID = EventID(rawValue: "fixture-event-office-weekly")!
    ) -> MorningPlan {
        MorningPlan(
            id: id,
            commitmentID: commitmentID,
            eventStartsAt: eventStartsAt,
            hardDeadlineAt: hardDeadlineAt,
            latestActionAt: latestActionAt,
            wakeAt: wakeAt,
            timeZoneIdentifier: timeZoneIdentifier,
            breakdown: PlanBreakdown(
                format: .inPerson,
                preparation: Minutes(50)!,
                travel: Minutes(40)!,
                arrivalBuffer: Minutes(10)!,
                loginBuffer: nil,
                wakeBuffer: Minutes(10)!
            ),
            reasonSummary: "明天 09:00 办公室周会",
            computedAt: date(year: 2026, month: 8, day: 17, hour: 21, minute: 0)
        )
    }

    /// 已确认计划（日常模式、单次 Wake Check、未开重要日保障）。
    public static func makeAlarmPlan(
        id: AlarmPlanID = AlarmPlanID(rawValue: "fixture-plan-2026-08-18")!,
        ringMode: RingMode = .daily,
        protection: ImportantDayProtectionPolicy = .off,
        soundPreset: AlarmSoundPreset = .systemDefault,
        wakeCheckPolicy: WakeCheckPolicy = .singleCheck
    ) -> AlarmPlan {
        AlarmPlan(
            id: id,
            commitmentID: EventID(rawValue: "fixture-event-office-weekly")!,
            eventStartsAt: eventStartsAt,
            hardDeadlineAt: hardDeadlineAt,
            latestActionAt: latestActionAt,
            wakeAt: wakeAt,
            timeZoneIdentifier: timeZoneIdentifier,
            reasonSummary: "明天 09:00 办公室周会",
            ringMode: ringMode,
            importantDayProtection: protection,
            soundPreset: soundPreset,
            wakeCheckPolicy: wakeCheckPolicy,
            confirmedAt: date(year: 2026, month: 8, day: 17, hour: 21, minute: 30)
        )
    }

    public static func makeWakeSession(
        id: WakeSessionID = WakeSessionID(rawValue: "fixture-session-1")!,
        state: WakeSessionState = .active
    ) -> WakeSession {
        WakeSession(
            id: id,
            alarmPlanID: AlarmPlanID(rawValue: "fixture-plan-2026-08-18")!,
            mainAlarmID: MainAlarmID(rawValue: "fixture-main-alarm-1")!,
            triggeredAt: wakeAt,
            state: state
        )
    }
}
