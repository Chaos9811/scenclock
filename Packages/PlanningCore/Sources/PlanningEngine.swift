// PlanningCore/PlanningEngine.swift | Owner: 开发者 A（A2）
// 从规范化候选 → 唯一起床驱动承诺 → MorningPlan 的确定性引擎。
// 输入显式注入 Clock（禁止 Date.now）；墙钟格式化使用候选自带的 timeZoneIdentifier
// （航班等按出发地时区解释，A2 Tests "航班出发地语义"）。
// 输出可解释：携带 SelectionExplanation 与 PlanBreakdown，可重放（同输入同输出）。

import Foundation
import CoreDomain

/// 计划确认需求（needsConfirmation 的 View State 输入，不静默猜测）。
public enum PlanConfirmationNeed: String, Codable, Sendable, CaseIterable {
    case noQualifiedCandidates
    case closeCandidates
    /// 推导出的 wakeAt 已不晚于当前时刻：无法给出有效建议，交用户处理。
    case wakeTimeInPast
}

/// A2 输出（A6 刷新协调器映射为 suggested/needsConfirmation/unavailable，AGENTS.md §5.7）。
public enum PlanningOutcome: Hashable, Sendable {
    case planned(MorningPlan, explanation: SelectionExplanation)
    case needsConfirmation(need: PlanConfirmationNeed, candidateIDs: [EventID], computedAt: Date)
    /// 日历读取失败等：保留最近可显示状态由 A6 处理；绝不产生取消命令。
    case unavailable(computedAt: Date)
}

/// 一次计划计算的输入（模板可选：nil 时按推断形态使用内置默认模板）。
public struct PlanComputationRequest: Sendable {
    public let candidates: [Commitment]
    public let template: MorningTemplate?
    /// 用户当晚显式填写的通勤时长（MVP 只来自用户输入，ADR-0006）。
    public let travelOverride: Minutes?

    public init(
        candidates: [Commitment],
        template: MorningTemplate? = nil,
        travelOverride: Minutes? = nil
    ) {
        self.candidates = candidates
        self.template = template
        self.travelOverride = travelOverride
    }
}

/// 内置默认模板（数值与 PRD §5/§8 参考一致；与 TestSupport.DomainFixtures 同源语义）。
public enum PlanningDefaults {
    public static let officeTemplate = MorningTemplate(
        id: MorningTemplateID(rawValue: "builtin-template-office")!,
        name: "去办公室",
        format: .inPerson,
        preparation: Minutes(50)!,
        travel: Minutes(40)!,
        arrivalBuffer: Minutes(10)!,
        wakeBuffer: Minutes(10)!,
        isBuiltIn: true
    )!

    public static let onlineTemplate = MorningTemplate(
        id: MorningTemplateID(rawValue: "builtin-template-online")!,
        name: "线上会议",
        format: .online,
        preparation: Minutes(30)!,
        loginBuffer: Minutes(10)!,
        wakeBuffer: Minutes(10)!,
        isBuiltIn: true
    )!

    public static func defaultTemplate(for format: CommitmentFormat) -> MorningTemplate {
        switch format {
        case .inPerson: return officeTemplate
        case .online: return onlineTemplate
        }
    }
}

public struct PlanningEngine: Sendable {
    private let clock: any ClockProviding

    public init(clock: any ClockProviding) {
        self.clock = clock
    }

    /// 计算明早计划。纯函数语义：相同 (candidates, template, override, clock) 永远得到相同结果。
    public func plan(_ request: PlanComputationRequest) throws -> PlanningOutcome {
        let computedAt = clock.now()
        let selection: (selected: Commitment, explanations: [SelectionExplanation])
        do {
            selection = try CommitmentSelection.select(from: request.candidates)
        } catch let ambiguity as AmbiguityError {
            let need: PlanConfirmationNeed = switch ambiguity.reason {
            case .noQualifiedCandidates: .noQualifiedCandidates
            case .closeCandidates: .closeCandidates
            }
            return .needsConfirmation(need: need, candidateIDs: ambiguity.candidates, computedAt: computedAt)
        }
        let commitment = selection.selected
        let format = CommitmentSelection.inferredFormat(for: commitment)
        let template = request.template ?? PlanningDefaults.defaultTemplate(for: format)
        let breakdown = try PlanningTimeCalculator.breakdown(
            format: format,
            template: template,
            travelOverride: request.travelOverride
        )
        let times = PlanningTimeCalculator.deriveTimes(
            eventStartsAt: commitment.startsAt,
            breakdown: breakdown
        )
        guard times.wakeAt > computedAt else {
            return .needsConfirmation(
                need: .wakeTimeInPast,
                candidateIDs: [commitment.id],
                computedAt: computedAt
            )
        }
        let plan = MorningPlan(
            id: Self.planID(commitmentID: commitment.id, eventStartsAt: commitment.startsAt),
            commitmentID: commitment.id,
            eventStartsAt: commitment.startsAt,
            hardDeadlineAt: times.hardDeadlineAt,
            latestActionAt: times.latestActionAt,
            wakeAt: times.wakeAt,
            timeZoneIdentifier: commitment.timeZoneIdentifier,
            breakdown: breakdown,
            reasonSummary: Self.reasonSummary(for: commitment, computedAt: computedAt),
            computedAt: computedAt
        )
        return .planned(plan, explanation: selection.explanations.first!)
    }

    /// 计划 ID 确定性派生：同承诺 + 同开始时刻重算得到同一 ID（幂等重算，A2 Tests）。
    /// 与其确认后的 AlarmPlan 共享同一 ID（MorningPlan 契约）。
    public static func planID(commitmentID: EventID, eventStartsAt: Date) -> AlarmPlanID {
        let epochMillis = Int64((eventStartsAt.timeIntervalSince1970 * 1000).rounded())
        return AlarmPlanID(rawValue: "plan:\(fnv1a64Hex("\(commitmentID.rawValue)|\(epochMillis)"))")!
    }

    /// 起床原因文案：事件在其自身时区（出发地语义）的 HH:mm + 标题；
    /// 相对 computedAt 为次日时加“明天”前缀。不含参与者/备注（隐私，AGENTS.md §5.8）。
    public static func reasonSummary(for commitment: Commitment, computedAt: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: commitment.timeZoneIdentifier) ?? .gmt
        let hour = calendar.component(.hour, from: commitment.startsAt)
        let minute = calendar.component(.minute, from: commitment.startsAt)
        let time = String(format: "%02d:%02d", hour, minute)
        let isTomorrow = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: computedAt),
            to: calendar.startOfDay(for: commitment.startsAt)
        ).day == 1
        return isTomorrow ? "明天 \(time) \(commitment.title)" : "\(time) \(commitment.title)"
    }

    /// FNV-1a 64（确定性 ID 派生；与 CalendarCore 稳定键同算法，模块间不共享实现以保持独立）。
    private static func fnv1a64Hex(_ string: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        var hex = String(hash, radix: 16)
        while hex.count < 16 { hex = "0" + hex }
        return hex
    }
}
