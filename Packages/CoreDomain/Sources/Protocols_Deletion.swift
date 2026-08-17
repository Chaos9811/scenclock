// CoreDomain/Protocols_Deletion.swift
// 统一数据删除契约（A0 冻结；B6 实现 AppDataDeletionCoordinator，
// A 与 B 各自提供 deletion participant）。
// 核心规则（AGENTS.md §3/§5.8）：
// - 删除必须跨模块核对结果；部分失败不得显示“全部删除成功”；
// - 存在未来已排程闹钟时，先说明影响并确认，再安全取消、持久化、reconcile；
// - 没有远程后端时不得伪造服务器删除证明。

import Foundation

public enum ParticipantDeletionStatus: String, Codable, Sendable {
    case succeeded
    case failed
}

/// 单个 participant 的删除结果。
public struct ParticipantDeletionResult: Hashable, Sendable, Codable {
    public let participantID: String
    public let status: ParticipantDeletionStatus
    public let deletedRecordCount: Int

    public init(participantID: String, status: ParticipantDeletionStatus, deletedRecordCount: Int) {
        self.participantID = participantID
        self.status = status
        self.deletedRecordCount = deletedRecordCount
    }
}

/// 删除参与者：A 侧覆盖模板、日历选择、天气位置、计划缓存与偏好；
/// B 侧覆盖 AlarmPlan、WakeSession、声音偏好与 Analytics。
/// participant 不删除不属于自己的数据（A 不得直接删 B 已排程闹钟）。
public protocol AppDataDeletionParticipant: Sendable {
    var participantID: String { get }
    /// 返回结构化结果；内部可重试，但不得吞掉失败。
    func deleteAllOwnedData() async -> ParticipantDeletionResult
}

/// 跨 participant 的删除总报告。
public struct DeletionReport: Hashable, Sendable, Codable {
    public let results: [ParticipantDeletionResult]

    public init(results: [ParticipantDeletionResult]) {
        self.results = results
    }

    public var isFullSuccess: Bool {
        !results.isEmpty && results.allSatisfy { $0.status == .succeeded }
    }

    public var failedParticipantIDs: [String] {
        results.filter { $0.status == .failed }.map(\.participantID)
    }

    /// partialFailure / needsAttention：UI 必须允许安全重试。
    public var needsAttention: Bool { !isFullSuccess }
}

/// 统一删除协调入口（B6 实现）。App 层只装配 participants，不实现删除业务。
public protocol AppDataDeleting: Sendable {
    /// 是否存在未来已排程闹钟（删除前必须向用户说明影响并确认）。
    func hasScheduledFutureAlarms() async throws -> Bool
    func deleteAllData() async throws -> DeletionReport
}
