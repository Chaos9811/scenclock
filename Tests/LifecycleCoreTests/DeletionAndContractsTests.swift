// Tests/LifecycleCoreTests/DeletionAndContractsTests.swift
// A6 测试：A 侧删除参与者（成功汇总 / 部分失败不得显示全部成功）与给 B 的 View 契约。

import CalendarCore
import CoreDomain
import Foundation
import LifecycleCore
import TestSupport
import WeatherCore
import XCTest

final class DeletionAndContractsTests: XCTestCase {

    /// 全部操作均失败的 backing：只注入单个 Store，模拟该域持久化损坏。
    private struct AlwaysFailingBacking: SettingsBacking {
        func loadData(key: String) throws -> Data? { throw AppError.alarmPersistenceFailed }
        func saveData(_ data: Data, key: String) throws { throw AppError.alarmPersistenceFailed }
        func remove(key: String) throws { throw AppError.alarmPersistenceFailed }
        func removeAll() throws -> Int { throw AppError.alarmPersistenceFailed }
    }

    private func makeParticipantAndStores(
        backing: InMemorySettingsBacking,
        planCacheBacking: (any SettingsBacking)? = nil
    ) -> (participant: ADataDeletionParticipant, templates: MorningTemplateStore, selections: CalendarSelectionStore, weatherLocations: WeatherLocationStore, manualDays: ManualImportantDayStore, planCache: PlanCacheStore) {
        let templates = MorningTemplateStore(backing: backing)
        let selections = CalendarSelectionStore(backing: backing)
        let weatherLocations = WeatherLocationStore(backing: backing)
        let manualDays = ManualImportantDayStore(backing: backing)
        let planCache = PlanCacheStore(backing: planCacheBacking ?? backing)
        let participant = ADataDeletionParticipant(
            templates: templates,
            selections: selections,
            weatherLocations: weatherLocations,
            manualDays: manualDays,
            planCache: planCache
        )
        return (participant, templates, selections, weatherLocations, manualDays, planCache)
    }

    private func seedAllData(
        templates: MorningTemplateStore,
        selections: CalendarSelectionStore,
        weatherLocations: WeatherLocationStore,
        manualDays: ManualImportantDayStore,
        planCache: PlanCacheStore,
        seedPlanCache: Bool = true
    ) async throws {
        try await templates.save(DomainFixtures.makeOfficeTemplate())
        try await selections.save([
            CalendarSelection(sourceID: CalendarSourceID(rawValue: "src-a")!, isEnabled: true, priority: 1),
            CalendarSelection(sourceID: CalendarSourceID(rawValue: "src-b")!, isEnabled: false, priority: 2),
        ])
        try await weatherLocations.save(.currentLocationOnDemand)
        try await manualDays.save(try ManualImportantDayInput(
            localKey: "del-1",
            title: "面试",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: "Asia/Shanghai"
        ))
        try await manualDays.save(try ManualImportantDayInput(
            localKey: "del-2",
            title: "体检",
            startsAt: DomainFixtures.eventStartsAt.addingTimeInterval(3600),
            timeZoneIdentifier: "Asia/Shanghai"
        ))
        guard seedPlanCache else { return }
        try await planCache.save(StoredPlanRecord(
            lastSuggestedPlan: DomainFixtures.makeMorningPlan(),
            confirmedAlarm: nil,
            confirmedPlan: nil,
            storedAt: LifecycleTestEnvironment.now
        ))
    }

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lifecycle-deletion-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - 删除

    func test_deleteAllOwnedData_fullSuccess_aggregatesCounts() async throws {
        let backing = InMemorySettingsBacking()
        let built = makeParticipantAndStores(backing: backing)
        try await seedAllData(
            templates: built.templates,
            selections: built.selections,
            weatherLocations: built.weatherLocations,
            manualDays: built.manualDays,
            planCache: built.planCache
        )

        let result = await built.participant.deleteAllOwnedData()
        XCTAssertEqual(result.participantID, "dev-a-plan-settings")
        XCTAssertEqual(result.status, .succeeded)
        // 1 模板 + 2 选择 + 1 位置偏好 + 2 手动日 + 1 计划缓存 = 7。
        XCTAssertEqual(result.deletedRecordCount, 7)

        let templatesAfter = try await built.templates.loadAll()
        XCTAssertEqual(templatesAfter, [])
        let selectionsAfter = try await built.selections.loadSelections()
        XCTAssertEqual(selectionsAfter, [])
        let preferenceAfter = try await built.weatherLocations.loadPreference()
        XCTAssertNil(preferenceAfter)
        let manualDaysAfter = try await built.manualDays.loadAll()
        XCTAssertEqual(manualDaysAfter, [])
        let planCacheAfter = try await built.planCache.load()
        XCTAssertNil(planCacheAfter)

        // B6 协调器汇总语义：全部成功才允许显示删除成功。
        let report = DeletionReport(results: [result])
        XCTAssertTrue(report.isFullSuccess)
        XCTAssertFalse(report.needsAttention)
    }

    func test_partialFailure_returnsFailedAndNeverClaimsSuccess() async throws {
        let backing = InMemorySettingsBacking()
        // 只让计划缓存域的 backing 损坏（重试一次后仍失败）；其余域必须照常删除。
        let built = makeParticipantAndStores(backing: backing, planCacheBacking: AlwaysFailingBacking())
        try await seedAllData(
            templates: built.templates,
            selections: built.selections,
            weatherLocations: built.weatherLocations,
            manualDays: built.manualDays,
            planCache: built.planCache,
            seedPlanCache: false  // 损坏域无法写入；只验证删除路径的失败上报
        )

        let result = await built.participant.deleteAllOwnedData()
        XCTAssertEqual(result.status, .failed, "部分失败必须上报 failed，不得显示全部成功")
        XCTAssertEqual(result.deletedRecordCount, 6, "计数只统计成功删除的部分")

        let templatesAfterFailure = try await built.templates.loadAll()
        XCTAssertEqual(templatesAfterFailure, [], "失败域不得阻断其余域删除")
        // 损坏域的读取/删除均抛错：绝不伪装删除成功。
        do {
            _ = try await built.planCache.load()
            XCTFail("失败域读取必须抛错")
        } catch {
            XCTAssertEqual(error as? AppError, .alarmPersistenceFailed)
        }

        let report = DeletionReport(results: [result])
        XCTAssertTrue(report.needsAttention)
        XCTAssertEqual(report.failedParticipantIDs, ["dev-a-plan-settings"])
    }

    func test_partialFailureCanBeRetriedAndClearsRemainingOwnedData() async throws {
        let backing = InMemorySettingsBacking()
        let built = makeParticipantAndStores(backing: backing)
        try await seedAllData(
            templates: built.templates,
            selections: built.selections,
            weatherLocations: built.weatherLocations,
            manualDays: built.manualDays,
            planCache: built.planCache
        )

        backing.setFailingKeys(["a6.planCache"])
        let first = await built.participant.deleteAllOwnedData()
        XCTAssertEqual(first.status, .failed)
        XCTAssertEqual(first.deletedRecordCount, 6)

        backing.setFailingKeys([])
        let retried = await built.participant.deleteAllOwnedData()
        XCTAssertEqual(retried.status, .succeeded)
        XCTAssertEqual(retried.deletedRecordCount, 1)
        XCTAssertEqual(backing.storedKeyCount, 0, "安全重试后 A 侧持久化不得留残余键")
    }

    func test_jsonBackedDeletionLeavesNoAOwnedDataAfterRestart() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backing = JSONFileSettingsBacking(directoryURL: directory)
        let templates = MorningTemplateStore(backing: backing)
        let selections = CalendarSelectionStore(backing: backing)
        let weatherLocations = WeatherLocationStore(backing: backing)
        let manualDays = ManualImportantDayStore(backing: backing)
        let planCache = PlanCacheStore(backing: backing)
        let participant = ADataDeletionParticipant(
            templates: templates,
            selections: selections,
            weatherLocations: weatherLocations,
            manualDays: manualDays,
            planCache: planCache
        )
        try await seedAllData(
            templates: templates,
            selections: selections,
            weatherLocations: weatherLocations,
            manualDays: manualDays,
            planCache: planCache
        )

        let result = await participant.deleteAllOwnedData()
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertEqual(result.deletedRecordCount, 7)

        // 模拟删除后的 App 重启：重新创建 backing/Store，五域仍必须为空。
        let reopened = JSONFileSettingsBacking(directoryURL: directory)
        let templatesAfterRestart = try await MorningTemplateStore(backing: reopened).loadAll()
        let selectionsAfterRestart = try await CalendarSelectionStore(backing: reopened).loadSelections()
        let weatherAfterRestart = try await WeatherLocationStore(backing: reopened).loadPreference()
        let manualDaysAfterRestart = try await ManualImportantDayStore(backing: reopened).loadAll()
        let planAfterRestart = try await PlanCacheStore(backing: reopened).load()
        XCTAssertEqual(templatesAfterRestart, [])
        XCTAssertEqual(selectionsAfterRestart, [])
        XCTAssertNil(weatherAfterRestart)
        XCTAssertEqual(manualDaysAfterRestart, [])
        XCTAssertNil(planAfterRestart)
    }

    // MARK: - 给 B 的 View 契约

    func test_calendarSyncHelpText_isProviderAgnostic() {
        let help = CalendarSyncHelpState.providerAgnosticDefault
        XCTAssertTrue(help.visible)
        XCTAssertFalse(help.guidanceText.contains("Google"), "不得根据来源名称断言某个账户一定是 Google")
        XCTAssertFalse(help.guidanceText.contains("OAuth"), "帮助文案不涉及 OAuth 实现")
        XCTAssertTrue(help.guidanceText.contains("日历"), "文案必须指向系统日历账户设置")
    }

    func test_weatherAttributionContract_mustShowAndNeverAnalytics() {
        let attribution = WeatherAttributionRequirement()
        XCTAssertTrue(attribution.mustShowAttribution, "使用 Apple Weather 数据必须展示归因")
        XCTAssertEqual(attribution.serviceName, "Apple Weather")
        XCTAssertFalse(attribution.mayAppearInAnalytics, "归因不得进入 Analytics（隐私边界）")
    }

    func test_weatherLocationAction_onlyCurrentLocationMayTriggerPositioning() {
        // 类型层契约：chooseFixedCity 携带城市值；只有 chooseCurrentLocation 允许触发定位。
        let fixed = WeatherLocationAction.chooseFixedCity(.init(name: "上海", timeZoneIdentifier: "Asia/Shanghai"))
        let current = WeatherLocationAction.chooseCurrentLocation
        switch (fixed, current) {
        case (.chooseFixedCity(let city), .chooseCurrentLocation):
            XCTAssertEqual(city.name, "上海")
        default:
            XCTFail("动作契约形状变化必须先更新此测试与 B 侧文档")
        }
    }

    func test_planningSettingsRoutes_areValueComparable() {
        // B 用 Route 驱动导航：必须可哈希且编辑器路由区分新建/编辑。
        let routes: Set<PlanningSettingsRoute> = [
            .templateList,
            .templateEditor(nil),
            .templateEditor(MorningTemplateID(rawValue: "t-1")!),
            .calendarSources,
            .weatherLocation,
            .calendarSyncHelp,
        ]
        XCTAssertEqual(routes.count, 6)
    }
}
