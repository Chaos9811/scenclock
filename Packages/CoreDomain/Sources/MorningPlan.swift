// CoreDomain/MorningPlan.swift
// 明早计划（A2 PlanningCore 的输出，ConfirmationFeature 的展示对象）。
//
// 时间字段语义（冻结，见 Contracts/DomainModels.md）：
// - eventStartsAt    事件开始时间；
// - hardDeadlineAt   硬截止时间：必须到场 / 上线 / 登机的时间点；
// - latestActionAt   最晚行动时间：到场=最晚出门；线上=最晚上线；
// - wakeAt           建议起床时间。
// 所有时刻必须与 timeZoneIdentifier 一起解释；计算一律显式注入 Clock/Calendar/TimeZone。

import Foundation

/// 计划的时间分解依据，使每个 MorningPlan 可解释、可重放（A2 Success criteria）。
public struct PlanBreakdown: Hashable, Sendable, Codable {
    public let format: CommitmentFormat
    public let preparation: Minutes
    public let travel: Minutes?
    public let arrivalBuffer: Minutes?
    public let loginBuffer: Minutes?
    public let wakeBuffer: Minutes

    public init(
        format: CommitmentFormat,
        preparation: Minutes,
        travel: Minutes? = nil,
        arrivalBuffer: Minutes? = nil,
        loginBuffer: Minutes? = nil,
        wakeBuffer: Minutes
    ) {
        self.format = format
        self.preparation = preparation
        self.travel = travel
        self.arrivalBuffer = arrivalBuffer
        self.loginBuffer = loginBuffer
        self.wakeBuffer = wakeBuffer
    }
}

/// 一个早晨只有一个主要明早计划（AGENTS.md §3）。
public struct MorningPlan: Identifiable, Hashable, Sendable, Codable {
    /// 计划 ID 与其确认后的 AlarmPlan 共享同一 ID。
    public let id: AlarmPlanID
    public let commitmentID: EventID
    public let eventStartsAt: Date
    public let hardDeadlineAt: Date
    public let latestActionAt: Date
    public let wakeAt: Date
    public let timeZoneIdentifier: String
    public let breakdown: PlanBreakdown
    /// 简短起床原因（UI 展示用；不得进入 Analytics）。
    public let reasonSummary: String
    /// 计算时刻（用于展示“计划最后更新时间”，区分 stale）。
    public let computedAt: Date

    public init(
        id: AlarmPlanID,
        commitmentID: EventID,
        eventStartsAt: Date,
        hardDeadlineAt: Date,
        latestActionAt: Date,
        wakeAt: Date,
        timeZoneIdentifier: String,
        breakdown: PlanBreakdown,
        reasonSummary: String,
        computedAt: Date
    ) {
        self.id = id
        self.commitmentID = commitmentID
        self.eventStartsAt = eventStartsAt
        self.hardDeadlineAt = hardDeadlineAt
        self.latestActionAt = latestActionAt
        self.wakeAt = wakeAt
        self.timeZoneIdentifier = timeZoneIdentifier
        self.breakdown = breakdown
        self.reasonSummary = reasonSummary
        self.computedAt = computedAt
    }
}
