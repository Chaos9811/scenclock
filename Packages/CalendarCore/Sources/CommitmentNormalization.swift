// CalendarCore/CommitmentNormalization.swift | Owner: 开发者 A（A1）
// 规范化事件记录 → 领域候选（Commitment）的纯函数标准化引擎。
// 纯 Swift、确定性：同一输入永远产生同一输出；无 I/O、无 Date.now、无系统框架依赖。
// 输出保留全部候选并用标志表达低置信度（取消 / Free / 生日 / 节假日 / 全天），
// 可解释、可追踪；A2 使用 `isQualifiedForPlanning` 做最终资格过滤。

import Foundation
import CoreDomain

public enum CommitmentNormalization {

    /// 单条规范化。映射规则（低置信度输入统一收敛到冻结的 CommitmentAcceptance）：
    /// - Free → `.declined`：空闲时段不要求到场，不驱动起床；
    /// - 生日 / 节假日 → `.declined`：低置信度，不驱动起床（A1 Prompt）；
    /// - 取消：`isCancelled = true` 原样保留，供 A2/UI 解释；
    /// - 全天：`isAllDay = true` 原样保留（A2 资格过滤排除）。
    public static func normalize(_ event: NormalizedCalendarEvent) -> Commitment {
        let acceptance: CommitmentAcceptance
        if event.isFree || event.kind != .regular {
            acceptance = .declined
        } else {
            acceptance = event.acceptance
        }
        return Commitment(
            id: CommitmentStableKey.systemEventID(
                providerID: event.providerID,
                calendarID: event.calendarID,
                eventID: event.eventID,
                occurrenceStart: event.occurrenceStart
            ),
            sourceKind: .systemCalendar,
            calendarSourceID: CalendarSourceID(rawValue: event.calendarID),
            title: event.title,
            startsAt: event.occurrenceStart,
            endsAt: event.endsAt,
            timeZoneIdentifier: event.timeZoneIdentifier,
            location: event.location,
            hasMeetingLink: event.hasMeetingLink,
            acceptance: acceptance,
            isAllDay: event.isAllDay,
            isCancelled: event.isCancelled,
            userMarkedImportant: false
        )
    }

    /// 批量规范化：按稳定键去重（同一键保留先出现者，重复展开重叠时的可预测行为），
    /// 按开始时刻升序输出。
    public static func normalizeAll(_ events: [NormalizedCalendarEvent]) -> [Commitment] {
        var seen = Set<EventID>()
        var result: [Commitment] = []
        for event in events {
            let commitment = normalize(event)
            if seen.insert(commitment.id).inserted {
                result.append(commitment)
            }
        }
        return result.sorted { $0.startsAt < $1.startsAt }
    }

    /// 合并系统候选与手动重要日候选（无日历权限时的等价路径，A1 Prompt）。
    /// 稳定键空间不冲突（`cal:` 前缀 vs `manual:` 前缀），直接拼接后按开始时刻排序；
    /// 键冲突（理论上不可能）时手动候选优先，保证用户输入不被系统数据覆盖。
    public static func merge(
        system: [Commitment],
        manual: [Commitment]
    ) -> [Commitment] {
        let manualIDs = Set(manual.map(\.id))
        let filteredSystem = system.filter { !manualIDs.contains($0.id) }
        return (filteredSystem + manual).sorted { $0.startsAt < $1.startsAt }
    }
}

extension Commitment {
    /// A2 唯一承诺选择的最终资格（A1 输出保证）：
    /// 未取消、接受状态为 `.accepted`（tentative / unknown / declined 均不合格）、非全天。
    /// 注：A0 冻结的 `isEligibleForPlanning` 为最小前置判断，本属性是 A1 收紧后的完整规则；
    /// A2 与 UI 一律使用本属性（决策见 Docs/ADR/ADR-0007）。
    public var isQualifiedForPlanning: Bool {
        !isCancelled && acceptance == .accepted && !isAllDay
    }
}
