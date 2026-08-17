// PlanningCore/CommitmentSelection.swift | Owner: 开发者 A（A2）
// 唯一起床驱动承诺的选择（AGENTS.md §3：一个早晨只有一个主要明早计划）。
// 纯 Swift、确定性：排序完全由规则表决定，同输入同输出。
// 规则（A2 Required behavior）：
// - “绝对最早事件”不得自动等同于“起床驱动承诺”：时间只是末位次序，不是主导因子；
// - 候选接近时返回 ambiguity，不静默猜测；
// - 日历优先级字段在 A1 契约中不存在（Commitment 无该字段）：本期不消费，已登记 OD-13。

import Foundation
import CoreDomain

/// 评分依据（使“为什么选它”可解释，A2 Success criteria；供 UI/合同测试断言）。
public enum SelectionReason: String, Codable, Sendable, CaseIterable {
    case userMarkedImportant
    case importantDayKeyword
    case acceptedStatus
    case hasLocationOrMeetingLink
    case templateFormatMatch
}

/// 一次评分的完整解释。
public struct SelectionExplanation: Hashable, Sendable, Codable {
    public let commitmentID: EventID
    public let score: Int
    public let matchedReasons: [SelectionReason]

    public init(commitmentID: EventID, score: Int, matchedReasons: [SelectionReason]) {
        self.commitmentID = commitmentID
        self.score = score
        self.matchedReasons = matchedReasons
    }
}

/// 选择失败的原因（不静默猜测，A2 Required behavior）。
public enum AmbiguityReason: String, Codable, Sendable, CaseIterable {
    /// 无合格候选（全部被 isQualifiedForPlanning 过滤或输入为空）。
    case noQualifiedCandidates
    /// 前两名评分接近，需用户确认选谁。
    case closeCandidates
}

public enum CommitmentSelection {

    /// 明确重要日关键词（MVP 固定表；不用 AI/网络分类，A2 Constraints）。
    /// 只做包含匹配，不猜测日历名称（PRD §15.3 精神）。
    public static let importantDayKeywords: [String] = [
        "面试", "航班", "飞机", "高铁", "火车", "考试", "体检", "手术", "婚礼", "签证",
    ]

    /// 前两名得分差 <= 该值即视为接近，返回 ambiguity。
    public static let closeScoreThreshold = 10

    // 权重（固定常量，保证可重放）。
    private static let weightUserMarked = 400
    private static let weightKeyword = 200
    private static let weightAccepted = 50
    private static let weightLocationOrLink = 30
    private static let weightTemplateMatch = 10

    /// 推断事件形态：含会议链接 → 线上；否则到场（PRD §8 两形态 MVP 边界）。
    public static func inferredFormat(for commitment: Commitment) -> CommitmentFormat {
        commitment.hasMeetingLink ? .online : .inPerson
    }

    /// 对单个候选评分。
    public static func score(
        _ commitment: Commitment,
        preferredFormat: CommitmentFormat? = nil
    ) -> SelectionExplanation {
        var score = 0
        var reasons: [SelectionReason] = []
        if commitment.userMarkedImportant {
            score += weightUserMarked
            reasons.append(.userMarkedImportant)
        }
        if containsImportantDayKeyword(commitment.title) {
            score += weightKeyword
            reasons.append(.importantDayKeyword)
        }
        if commitment.acceptance == .accepted {
            score += weightAccepted
            reasons.append(.acceptedStatus)
        }
        if commitment.hasMeetingLink || commitment.location != nil {
            score += weightLocationOrLink
            reasons.append(.hasLocationOrMeetingLink)
        }
        if let preferredFormat, inferredFormat(for: commitment) == preferredFormat {
            score += weightTemplateMatch
            reasons.append(.templateFormatMatch)
        }
        return SelectionExplanation(commitmentID: commitment.id, score: score, matchedReasons: reasons)
    }

    /// 唯一承诺选择。
    /// - Returns: (胜出候选, 按分数降序的全部解释)。
    /// - Throws: `AmbiguityError` 当无合格候选或前两名接近。
    public static func select(
        from candidates: [Commitment],
        preferredFormat: CommitmentFormat? = nil
    ) throws -> (selected: Commitment, explanations: [SelectionExplanation]) {
        let qualified = candidates.filter { $0.isQualifiedForPlanning }
        guard !qualified.isEmpty else {
            throw AmbiguityError(reason: .noQualifiedCandidates, candidates: [])
        }
        // 确定性排序：分数降序 → 开始时间升序 → 稳定键升序（末位次序才是时间）。
        let ranked = qualified.sorted { lhs, rhs in
            let sl = score(lhs, preferredFormat: preferredFormat).score
            let sr = score(rhs, preferredFormat: preferredFormat).score
            if sl != sr { return sl > sr }
            if lhs.startsAt != rhs.startsAt { return lhs.startsAt < rhs.startsAt }
            return lhs.id.rawValue < rhs.id.rawValue
        }
        let explanations = ranked.map { score($0, preferredFormat: preferredFormat) }
        if ranked.count >= 2 {
            let gap = explanations[0].score - explanations[1].score
            if gap <= closeScoreThreshold {
                throw AmbiguityError(
                    reason: .closeCandidates,
                    candidates: [ranked[0].id, ranked[1].id]
                )
            }
        }
        return (ranked[0], explanations)
    }

    private static func containsImportantDayKeyword(_ title: String) -> Bool {
        let lowercased = title.lowercased()
        return importantDayKeywords.contains { lowercased.contains($0.lowercased()) }
    }
}

/// 选择歧义（领域错误，不是系统错误：不需要进入 AppError 目录）。
public struct AmbiguityError: Error, Hashable, Sendable {
    public let reason: AmbiguityReason
    /// 需要用户裁决的候选稳定键（closeCandidates 时为前两名；noQualified 时为空）。
    public let candidates: [EventID]

    public init(reason: AmbiguityReason, candidates: [EventID]) {
        self.reason = reason
        self.candidates = candidates
    }
}
