// TestSupport/FakeAlarmPlanCommanding.swift
// AlarmPlanCommanding 的 Fake 实现（A0 交付给 B 与 A4 的 Mock 黄金路径工具）。
// 语义刻意对齐 B1 的合同要求，Tests/ContractTests 以此为基准约束 B 的真实实现：
// - 同 commandID 重试幂等：返回同一 Receipt，不创建重复闹钟；
// - 已排程计划收到新的 commandID：抛 alarmPlanAlreadyScheduled（重复确认保护）；
// - 失败路径抛 AppError，绝不返回假成功；
// - 声音预设不可用时回退 systemDefault 但排程仍成功。

import Foundation
import CoreDomain

public actor FakeAlarmPlanCommanding: AlarmPlanCommanding {

    /// 可注入的失败模式，覆盖 B3 的独立失败状态。
    public enum FailureMode: Hashable, Sendable {
        case none
        case permissionDenied
        case schedulingFailed
        case persistenceFailed
        case unsupportedSystem
    }

    private let clock: ClockProviding
    private var failureMode: FailureMode
    private var soundPresetUnavailable: Bool
    private var receiptsByCommand: [CommandID: AlarmScheduleReceipt] = [:]
    private var scheduledPlanIDs: Set<AlarmPlanID> = []
    private var receivedCommands: [(planID: AlarmPlanID, commandID: CommandID)] = []

    public init(
        clock: ClockProviding,
        failureMode: FailureMode = .none,
        soundPresetUnavailable: Bool = false
    ) {
        self.clock = clock
        self.failureMode = failureMode
        self.soundPresetUnavailable = soundPresetUnavailable
    }

    public func setFailureMode(_ mode: FailureMode) { failureMode = mode }
    public func setSoundPresetUnavailable(_ unavailable: Bool) { soundPresetUnavailable = unavailable }

    /// 测试断言用：收到的命令序列。
    public var commands: [(planID: AlarmPlanID, commandID: CommandID)] { receivedCommands }

    /// 测试断言用：当前已“排程”的不同计划数（幂等核验）。
    public var distinctScheduledPlanCount: Int { scheduledPlanIDs.count }

    public func confirmAndSchedule(
        _ plan: AlarmPlan,
        commandID: CommandID
    ) async throws -> AlarmScheduleReceipt {
        receivedCommands.append((plan.id, commandID))

        // 幂等重试：同 commandID 返回同一回执。
        if let existing = receiptsByCommand[commandID] {
            return existing
        }

        // 重复确认保护：已排程计划不得接受新 commandID。
        if scheduledPlanIDs.contains(plan.id) {
            throw AppError.alarmPlanAlreadyScheduled(plan.id)
        }

        switch failureMode {
        case .permissionDenied: throw AppError.alarmPermissionDenied
        case .schedulingFailed: throw AppError.alarmSchedulingFailed
        case .persistenceFailed: throw AppError.alarmPersistenceFailed
        case .unsupportedSystem: throw AppError.alarmUnsupportedSystem
        case .none: break
        }

        let fellBackToSystemDefault =
            soundPresetUnavailable && plan.soundPreset != .systemDefault

        let receipt = AlarmScheduleReceipt(
            alarmPlanID: plan.id,
            mainAlarmID: MainAlarmID(rawValue: "fake-main-\(plan.id.rawValue)")!,
            commandID: commandID,
            scheduledAt: clock.now(),
            state: .scheduled,
            didFallBackToSystemDefaultSound: fellBackToSystemDefault,
            wakeCheck: plan.wakeCheckPolicy == .singleCheck
                ? .behindFeatureFlagDisabled
                : .notApplicable,
            protectionLocalActive: plan.importantDayProtection.localProtectionIsActive,
            protectionRemoteCompanion: .notImplementedInMVP
        )

        receiptsByCommand[commandID] = receipt
        scheduledPlanIDs.insert(plan.id)
        return receipt
    }
}
