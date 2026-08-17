// LifecycleCore/ADataDeletionParticipant.swift | Owner: 开发者 A（A6）
// A 侧统一删除参与者（冻结契约 AppDataDeletionParticipant）。
// 覆盖：模板、日历选择、天气位置、手动重要日、计划缓存。
// 边界：绝不触碰 B 的 AlarmPlan/WakeSession；部分失败返回 failed，
// 由 B6 的 AppDataDeletionCoordinator 汇总为 DeletionReport（不得显示全部成功）。

import CoreDomain
import Foundation

public struct ADataDeletionParticipant: AppDataDeletionParticipant {
    public static let id = "dev-a-plan-settings"
    public var participantID: String { Self.id }

    private let templates: MorningTemplateStore
    private let selections: CalendarSelectionStore
    private let weatherLocations: WeatherLocationStore
    private let manualDays: ManualImportantDayStore
    private let planCache: PlanCacheStore

    public init(
        templates: MorningTemplateStore,
        selections: CalendarSelectionStore,
        weatherLocations: WeatherLocationStore,
        manualDays: ManualImportantDayStore,
        planCache: PlanCacheStore
    ) {
        self.templates = templates
        self.selections = selections
        self.weatherLocations = weatherLocations
        self.manualDays = manualDays
        self.planCache = planCache
    }

    /// 逐域删除并汇总：任一域失败（重试一次后仍失败）→ 整体 failed，
    /// 删除计数只统计成功部分；失败不得吞掉。
    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        var deleted = 0
        var failed = false

        await deleteWithRetry({ try await templates.deleteAllOwned() }) { count in deleted += count } failure: { failed = true }
        await deleteWithRetry({ try await selections.deleteAllOwned() }) { count in deleted += count } failure: { failed = true }
        await deleteWithRetry({ try await weatherLocations.deleteAllOwned() }) { count in deleted += count } failure: { failed = true }
        await deleteWithRetry({ try await manualDays.deleteAllOwned() }) { count in deleted += count } failure: { failed = true }
        await deleteWithRetry({ try await planCache.deleteAllOwned() }) { count in deleted += count } failure: { failed = true }

        return ParticipantDeletionResult(
            participantID: participantID,
            status: failed ? .failed : .succeeded,
            deletedRecordCount: deleted
        )
    }

    /// 内部可重试一次，但不得吞掉失败。
    private func deleteWithRetry(
        _ operation: @escaping () async throws -> Int,
        success: (Int) -> Void,
        failure: () -> Void
    ) async {
        for attempt in 0..<2 {
            do {
                let count = try await operation()
                success(count)
                return
            } catch {
                if attempt == 1 { failure() }
            }
        }
    }
}
