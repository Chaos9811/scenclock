// ConfirmationFeature/ConfirmationFlowModel.swift | Owner: 开发者 A（A4）
// 确认 Sheet 的应用服务（State/Action/Service；纯 Swift，不依赖 SwiftUI）：
// - 只调用 AlarmPlanCommanding，不直接调用 AlarmKit；UI 不出现 AlarmKit 类型；
// - 只有获得 AlarmScheduleReceipt（state == .scheduled）后才允许显示
//   “闹钟已在本机设置”（Prompt A4 Architecture）；
// - 幂等与重试：同一次确认的可重试失败复用同一 CommandID（B1 合同 ②）；
//   草稿内容变化才生成新的 CommandID；
// - 字段、错误映射、加载/重试语义记录在 Docs/Coordination/PLAN_TO_ALARM_HANDOFF.md。

import Foundation
import CoreDomain
import PlanningCore

/// 确认草稿：来源计划 + 用户本次调整（调整时间、准备、通勤）。
public struct ConfirmationDraft: Hashable, Sendable {
    public let source: MorningPlan
    public var ringMode: RingMode
    /// 本次重要日保障值：以全局默认初始化；用户本次修改优先于全局默认（AGENTS.md §3）。
    public var protectionEnabled: Bool
    public var soundPreset: AlarmSoundPreset
    public var wakeCheckPolicy: WakeCheckPolicy
    /// 用户直接调整的起床时间：必须严格早于 latestActionAt，否则拒绝。
    public var wakeAtOverride: Date?
    /// 用户调整的准备时长：按 A2 冻结公式重算 wakeAt。
    public var preparationOverride: Minutes?
    /// 用户调整的通勤时长（仅到场形态）：重算 latestActionAt 与 wakeAt。
    public var travelOverride: Minutes?

    public init(
        source: MorningPlan,
        ringMode: RingMode = .importantDay,
        protectionEnabled: Bool,
        soundPreset: AlarmSoundPreset = .systemDefault,
        wakeCheckPolicy: WakeCheckPolicy = .disabled
    ) {
        self.source = source
        self.ringMode = ringMode
        self.protectionEnabled = protectionEnabled
        self.soundPreset = soundPreset
        self.wakeCheckPolicy = wakeCheckPolicy
        self.wakeAtOverride = nil
        self.preparationOverride = nil
        self.travelOverride = nil
    }

    /// 应用用户调整后的三个时刻（hardDeadlineAt / latestActionAt / wakeAt）。
    /// 复用 PlanningTimeCalculator 的冻结公式，不在 UI 侧重复推导。
    public func derivedTimes() throws -> (hardDeadlineAt: Date, latestActionAt: Date, wakeAt: Date) {
        var breakdown = source.breakdown
        if let preparation = preparationOverride {
            breakdown = PlanBreakdown(
                format: breakdown.format,
                preparation: preparation,
                travel: breakdown.travel,
                arrivalBuffer: breakdown.arrivalBuffer,
                loginBuffer: breakdown.loginBuffer,
                wakeBuffer: breakdown.wakeBuffer
            )
        }
        if let travel = travelOverride {
            guard breakdown.format == .inPerson else {
                throw AppError.invalidInput(fieldName: "travel")
            }
            breakdown = PlanBreakdown(
                format: breakdown.format,
                preparation: breakdown.preparation,
                travel: travel,
                arrivalBuffer: breakdown.arrivalBuffer,
                loginBuffer: breakdown.loginBuffer,
                wakeBuffer: breakdown.wakeBuffer
            )
        }
        var times = PlanningTimeCalculator.deriveTimes(
            eventStartsAt: source.eventStartsAt,
            breakdown: breakdown
        )
        if let wakeAtOverride {
            guard wakeAtOverride < times.latestActionAt else {
                throw AppError.invalidInput(fieldName: "wakeAt")
            }
            times.wakeAt = wakeAtOverride
        }
        return times
    }
}

/// 确认失败原因（可重试性跟随 AppError.isRetryableWithSameCommand）。
public enum ConfirmationFailure: Hashable, Sendable {
    /// 闹钟权限被拒：用户授权后可用同一 CommandID 重试。
    case permissionDenied
    /// 系统排程失败：同一 CommandID 可安全重试。
    case schedulingFailed
    /// 本地持久化失败：同一 CommandID 可安全重试（B1 补偿语义）。
    case persistenceFailed
    /// 系统不支持：不得重试。
    case unsupportedSystem

    public var isRetryable: Bool { self != .unsupportedSystem }
}

/// 确认流程阶段。
public enum ConfirmationPhase: Hashable, Sendable {
    case reviewing
    /// 草稿校验失败（如起床时间不早于最晚行动时间）：不发起排程命令。
    case invalidDraft(AppError)
    /// 排程请求进行中。
    case confirming
    /// 唯一允许显示“闹钟已在本机设置”的阶段。
    case scheduled(AlarmScheduleReceipt)
    case failed(ConfirmationFailure)
    /// orphan / 状态不一致：阻断盲目重试，提供手动处理入口（B1 合同 ⑤）。
    case needsAttention(AppError)
    /// 已排程计划收到新 CommandID：重复确认保护（B1 合同 ③），向用户解释而非报错。
    case alreadyScheduled
}

/// 确认流程服务。
public actor ConfirmationFlowModel {
    private let commanding: any AlarmPlanCommanding
    private let templates: any MorningTemplateStoring
    private let clock: any ClockProviding

    private var commandID: CommandID?
    private var lastSubmittedDraft: ConfirmationDraft?

    public private(set) var phase: ConfirmationPhase = .reviewing

    public init(
        commanding: any AlarmPlanCommanding,
        templates: any MorningTemplateStoring,
        clock: any ClockProviding
    ) {
        self.commanding = commanding
        self.templates = templates
        self.clock = clock
    }

    /// 仅当处于可重试失败阶段时允许 retry；复用同一 CommandID。
    public func retry() async -> ConfirmationPhase {
        guard case .failed(let failure) = phase, failure.isRetryable,
              let draft = lastSubmittedDraft, let commandID else {
            return phase
        }
        return await submit(draft, commandID: commandID)
    }

    /// 确认并排程。草稿不变则复用 CommandID（幂等重试）；草稿变化生成新 CommandID。
    /// 已排程 / 已判定重复的状态下不再发送新命令。
    @discardableResult
    public func confirm(_ draft: ConfirmationDraft) async -> ConfirmationPhase {
        switch phase {
        case .scheduled, .alreadyScheduled, .confirming:
            return phase
        default:
            break
        }
        let resolvedCommandID: CommandID
        if let existing = commandID, draft == lastSubmittedDraft {
            resolvedCommandID = existing
        } else {
            resolvedCommandID = .generate()
        }
        return await submit(draft, commandID: resolvedCommandID)
    }

    /// 保存模板（A6 MorningTemplateStoring）。Fake 状态下不得宣称持久化完成：
    /// 本调用结果即事实来源，失败原样抛出 AppError。
    public func saveTemplate(named name: String, from draft: ConfirmationDraft) async throws {
        let breakdown = draft.source.breakdown
        guard let template = MorningTemplate(
            id: .generate(),
            name: name,
            format: breakdown.format,
            preparation: draft.preparationOverride ?? breakdown.preparation,
            travel: draft.travelOverride ?? breakdown.travel,
            arrivalBuffer: breakdown.arrivalBuffer,
            loginBuffer: breakdown.loginBuffer,
            wakeBuffer: breakdown.wakeBuffer
        ) else {
            throw AppError.invalidInput(fieldName: "template")
        }
        try await templates.save(template)
    }

    // MARK: - 内部

    private func submit(_ draft: ConfirmationDraft, commandID: CommandID) async -> ConfirmationPhase {
        let alarmPlan: AlarmPlan
        do {
            alarmPlan = try buildAlarmPlan(from: draft)
        } catch let error as AppError {
            // 草稿校验失败：不接触 AlarmPlanCommanding，也不消耗 CommandID。
            phase = .invalidDraft(error)
            return phase
        } catch {
            // 草稿构建只抛 AppError；未知错误保守阻断。
            phase = .invalidDraft(.alarmSystemMismatch)
            return phase
        }
        phase = .confirming
        do {
            let receipt = try await commanding.confirmAndSchedule(alarmPlan, commandID: commandID)
            self.commandID = commandID
            lastSubmittedDraft = draft
            guard receipt.isConsistent else {
                // 合同保证成功回执 state == .scheduled；不一致按异常态处理。
                phase = .needsAttention(.alarmSystemMismatch)
                return phase
            }
            phase = .scheduled(receipt)
        } catch let error as AppError {
            self.commandID = commandID
            lastSubmittedDraft = draft
            phase = Self.map(error)
        } catch {
            // 合同规定实现只抛 AppError；未知错误按状态不一致保守处理。
            self.commandID = commandID
            lastSubmittedDraft = draft
            phase = .needsAttention(.alarmSystemMismatch)
        }
        return phase
    }

    private func buildAlarmPlan(from draft: ConfirmationDraft) throws -> AlarmPlan {
        let times = try draft.derivedTimes()
        return AlarmPlan(
            id: draft.source.id,
            commitmentID: draft.source.commitmentID,
            eventStartsAt: draft.source.eventStartsAt,
            hardDeadlineAt: times.hardDeadlineAt,
            latestActionAt: times.latestActionAt,
            wakeAt: times.wakeAt,
            timeZoneIdentifier: draft.source.timeZoneIdentifier,
            reasonSummary: draft.source.reasonSummary,
            ringMode: draft.ringMode,
            importantDayProtection: ImportantDayProtectionPolicy(
                isEnabled: draft.protectionEnabled,
                remoteCompanion: .notImplementedInMVP
            ),
            soundPreset: draft.soundPreset,
            wakeCheckPolicy: draft.wakeCheckPolicy,
            confirmedAt: clock.now()
        )
    }

    private static func map(_ error: AppError) -> ConfirmationPhase {
        switch error {
        case .alarmPermissionDenied:
            return .failed(.permissionDenied)
        case .alarmSchedulingFailed:
            return .failed(.schedulingFailed)
        case .alarmPersistenceFailed:
            return .failed(.persistenceFailed)
        case .alarmUnsupportedSystem:
            return .failed(.unsupportedSystem)
        case .alarmPlanAlreadyScheduled:
            return .alreadyScheduled
        case .alarmOrphanNeedsAttention, .alarmSystemMismatch:
            return .needsAttention(error)
        default:
            // 非排程域错误不该出现在本流程；保守阻断。
            return .needsAttention(.alarmSystemMismatch)
        }
    }
}

public enum ConfirmationFeatureModuleInfo {
    public static let owner = "开发者 A"
    public static let status = "a4-presentation-layer"
}
