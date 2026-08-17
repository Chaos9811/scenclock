// PlanningCore/PlanningTimeCalculator.swift | Owner: 开发者 A（A2）
// 时间推导引擎：纯 Swift、确定性、可解释、可重放（A2 Goal）。
// 公式（A2 Prompt，与 Contracts/DomainModels.md 冻结语义一致）：
// - 到场：hardDeadlineAt = eventStartsAt − arrivalBuffer
//         latestActionAt = hardDeadlineAt − travel
//         wakeAt         = latestActionAt − preparation − wakeBuffer
// - 线上：hardDeadlineAt = eventStartsAt
//         latestActionAt = eventStartsAt − loginBuffer
//         wakeAt         = latestActionAt − preparation − wakeBuffer
// 所有时刻为绝对 Date（epoch 秒减法不受 DST 影响）；墙钟解释一律显式注入 Calendar+TimeZone，
// 禁止 Date.now（A2 Required behavior）。

import Foundation
import CoreDomain

public enum PlanningTimeCalculator {

    /// 从模板与用户覆盖值组装计算依据（PlanBreakdown）。
    /// - travelOverride：用户当晚显式填写的通勤时长，优先于模板（MVP 只来自用户输入，ADR-0006）。
    /// - 非法时长：Minutes 可失败构造已拒绝负值/超过 24h；此处拒绝模板与形态不匹配。
    public static func breakdown(
        format: CommitmentFormat,
        template: MorningTemplate,
        travelOverride: Minutes? = nil
    ) throws -> PlanBreakdown {
        guard template.format == format else {
            throw AppError.conflict(reason: "templateFormatMismatch")
        }
        switch format {
        case .inPerson:
            guard let travel = travelOverride ?? template.travel,
                  let arrivalBuffer = template.arrivalBuffer else {
                throw AppError.invalidInput(fieldName: "travel")
            }
            return PlanBreakdown(
                format: format,
                preparation: template.preparation,
                travel: travel,
                arrivalBuffer: arrivalBuffer,
                loginBuffer: nil,
                wakeBuffer: template.wakeBuffer
            )
        case .online:
            guard let loginBuffer = template.loginBuffer else {
                throw AppError.invalidInput(fieldName: "loginBuffer")
            }
            return PlanBreakdown(
                format: format,
                preparation: template.preparation,
                travel: nil,
                arrivalBuffer: nil,
                loginBuffer: loginBuffer,
                wakeBuffer: template.wakeBuffer
            )
        }
    }

    /// 四个时刻的完整推导。返回值满足 wakeAt <= latestActionAt <= hardDeadlineAt <= eventStartsAt。
    public static func deriveTimes(
        eventStartsAt: Date,
        breakdown: PlanBreakdown
    ) -> (hardDeadlineAt: Date, latestActionAt: Date, wakeAt: Date) {
        switch breakdown.format {
        case .inPerson:
            let arrivalBuffer = breakdown.arrivalBuffer ?? .zero
            let travel = breakdown.travel ?? .zero
            let hardDeadlineAt = eventStartsAt.addingTimeInterval(-arrivalBuffer.seconds)
            let latestActionAt = hardDeadlineAt.addingTimeInterval(-travel.seconds)
            let wakeAt = latestActionAt.addingTimeInterval(
                -breakdown.preparation.seconds - breakdown.wakeBuffer.seconds
            )
            return (hardDeadlineAt, latestActionAt, wakeAt)
        case .online:
            let loginBuffer = breakdown.loginBuffer ?? .zero
            let hardDeadlineAt = eventStartsAt
            let latestActionAt = eventStartsAt.addingTimeInterval(-loginBuffer.seconds)
            let wakeAt = latestActionAt.addingTimeInterval(
                -breakdown.preparation.seconds - breakdown.wakeBuffer.seconds
            )
            return (hardDeadlineAt, latestActionAt, wakeAt)
        }
    }
}
