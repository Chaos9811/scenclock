// PlanningCore/PlanChangePolicy.swift | Owner: 开发者 A（A2）
// 已确认计划的变更策略（ADR-0003 边界）：
// - 提前默认需要确认；只有 AutoAdvancePolicy 明确允许时才产出受控 PlanAdvanceChangeCommand；
// - 延后永不静默推迟正式闹钟 → needsConfirmation；
// - 取消只产生“需要用户处理”，不直接删除闹钟 → cancelledNeedsAttention；
// - PlanningCore 只表达意图，绝不触碰 AlarmKit（实际更新经 AlarmPlanCommanding，B1）。

import Foundation
import CoreDomain

/// 需要用户确认的变更原因（UI 通知语义；不携带日历原文）。
public enum PlanChangeNeed: String, Codable, Sendable, CaseIterable {
    /// 驱动承诺换了一个（原承诺被取消或失去资格时另行产生 cancelledNeedsAttention）。
    case commitmentChanged
    /// 延后：永不静默。
    case wakeAtLater
    /// 提前超出 AutoAdvancePolicy 允许幅度。
    case wakeAtEarlierBeyondPolicy
    /// 重算出的起床时间已不晚于当前时刻。
    case wakeTimeInPast
}

/// 变更差异结果（A6 PlanRefreshCoordinator 消费）。
public enum PlanChangeOutcome: Hashable, Sendable {
    case unchanged
    /// 受控提前：携带 command 与新计划；UI 必须用旧/新时间和原因码通知用户。
    case advanceCommand(PlanAdvanceChangeCommand, newPlan: MorningPlan)
    case needsConfirmation(PlanChangeNeed, newPlan: MorningPlan?)
    /// 原承诺在最新候选中消失 / 失去资格：只提示用户处理，不删除闹钟（PRD §10）。
    case cancelledNeedsAttention(EventID)
}

public struct PlanChangePolicy: Sendable {
    private let clock: any ClockProviding

    public init(clock: any ClockProviding) {
        self.clock = clock
    }

    /// 对比已确认计划与最新候选重算结果。
    /// - Parameters:
    ///   - current: 已确认（可能已排程）的计划；
    ///   - candidates: 最新一轮规范化候选（未过滤，政策内部判断资格）；
    ///   - policy: 自动提前策略（默认关闭，OD-06）。
    public func evaluateChange(
        current: AlarmPlan,
        candidates: [Commitment],
        template: MorningTemplate? = nil,
        travelOverride: Minutes? = nil,
        advancePolicy: AutoAdvancePolicy
    ) throws -> PlanChangeOutcome {
        // 1) 原承诺消失或失去资格 → 取消语义（只提示，不删除）。
        let stillQualified = candidates.contains(where: {
            $0.id == current.commitmentID && $0.isQualifiedForPlanning
        })
        guard stillQualified else {
            return .cancelledNeedsAttention(current.commitmentID)
        }

        // 2) 重算新计划。
        let engine = PlanningEngine(clock: clock)
        let outcome = try engine.plan(PlanComputationRequest(
            candidates: candidates,
            template: template,
            travelOverride: travelOverride
        ))
        switch outcome {
        case .unavailable:
            // 读取失败类语义：保留现状，不得产生取消命令。
            return .unchanged
        case .needsConfirmation(let need, _, _):
            return .needsConfirmation(
                need == .wakeTimeInPast ? .wakeTimeInPast : .commitmentChanged,
                newPlan: nil
            )
        case .planned(let newPlan, _):
            return compare(current: current, newPlan: newPlan, advancePolicy: advancePolicy)
        }
    }

    private func compare(
        current: AlarmPlan,
        newPlan: MorningPlan,
        advancePolicy: AutoAdvancePolicy
    ) -> PlanChangeOutcome {
        guard newPlan.commitmentID == current.commitmentID else {
            return .needsConfirmation(.commitmentChanged, newPlan: newPlan)
        }
        let deltaSeconds = current.wakeAt.timeIntervalSince(newPlan.wakeAt)
        if deltaSeconds == 0 {
            return .unchanged
        }
        let now = clock.now()
        guard newPlan.wakeAt > now else {
            return .needsConfirmation(.wakeTimeInPast, newPlan: newPlan)
        }
        if deltaSeconds > 0 {
            // 提前：受控边界内产出 change command，否则交用户确认。
            let advance = Minutes(Int((deltaSeconds / 60).rounded())) ?? .zero
            guard advancePolicy.allowsAdvance(of: advance) else {
                return .needsConfirmation(.wakeAtEarlierBeyondPolicy, newPlan: newPlan)
            }
            let command = PlanAdvanceChangeCommand(
                commandID: Self.advanceCommandID(
                    planID: current.id,
                    proposedWakeAt: newPlan.wakeAt,
                    reasonCode: reasonCode(current: current, newPlan: newPlan)
                ),
                alarmPlanID: current.id,
                previousWakeAt: current.wakeAt,
                proposedWakeAt: newPlan.wakeAt,
                reasonCode: reasonCode(current: current, newPlan: newPlan)
            )
            return .advanceCommand(command, newPlan: newPlan)
        } else {
            // 延后：永不静默推迟正式闹钟。
            return .needsConfirmation(.wakeAtLater, newPlan: newPlan)
        }
    }

    /// 原因码推断（确定性）：事件开始时刻变化 → eventStartMovedEarlier；
    /// 否则视为通勤/模板侧变化 → travelTimeIncreased。
    private func reasonCode(current: AlarmPlan, newPlan: MorningPlan) -> AdvanceReasonCode {
        newPlan.eventStartsAt != current.eventStartsAt
            ? .eventStartMovedEarlier
            : .travelTimeIncreased
    }

    /// commandID 确定性派生（同计划 + 同提议时刻 + 同原因 → 同一 commandID，幂等）。
    public static func advanceCommandID(
        planID: AlarmPlanID,
        proposedWakeAt: Date,
        reasonCode: AdvanceReasonCode
    ) -> CommandID {
        let epochMillis = Int64((proposedWakeAt.timeIntervalSince1970 * 1000).rounded())
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in "\(planID.rawValue)|\(epochMillis)|\(reasonCode.rawValue)".utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        var hex = String(hash, radix: 16)
        while hex.count < 16 { hex = "0" + hex }
        return CommandID(rawValue: "adv:\(hex)")!
    }
}
