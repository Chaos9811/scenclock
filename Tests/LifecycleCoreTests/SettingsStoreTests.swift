// Tests/LifecycleCoreTests/SettingsStoreTests.swift
// A6 测试：设置 Store CRUD、非法输入拒绝、预置模板保护、JSON 文件持久化与重启恢复。

import CalendarCore
import CoreDomain
import Foundation
import LifecycleCore
import TestSupport
import XCTest

final class SettingsStoreTests: XCTestCase {

    // MARK: - 模板 CRUD

    func test_templateSaveLoadUpdateDelete() async throws {
        let store = MorningTemplateStore(backing: InMemorySettingsBacking())
        let template = DomainFixtures.makeOfficeTemplate()
        try await store.save(template)
        let savedAll = try await store.loadAll()
        XCTAssertEqual(savedAll, [template])
        let loaded = try await store.load(id: template.id)
        XCTAssertEqual(loaded, template)

        var renamed = template
        renamed.name = "去办公室（改）"
        try await store.save(renamed)
        let all = try await store.loadAll()
        XCTAssertEqual(all.count, 1, "同 ID 保存必须是更新而非新增")
        XCTAssertEqual(all.first?.name, "去办公室（改）")

        try await store.delete(id: template.id)
        let afterDelete = try await store.loadAll()
        XCTAssertEqual(afterDelete, [])
        try await store.delete(id: template.id)  // 幂等：重复删除不抛错
    }

    func test_builtInTemplateCannotBeDeleted() async {
        let store = MorningTemplateStore(backing: InMemorySettingsBacking())
        let builtIn = MorningTemplate(
            id: MorningTemplateID(rawValue: "builtin-template-office")!,
            name: "去办公室",
            format: .inPerson,
            preparation: Minutes(50)!,
            travel: Minutes(40)!,
            arrivalBuffer: Minutes(10)!,
            wakeBuffer: Minutes(10)!,
            isBuiltIn: true
        )!
        try? await store.save(builtIn)
        do {
            try await store.delete(id: builtIn.id)
            XCTFail("预置模板不可删除")
        } catch {
            XCTAssertEqual(error as? AppError, .conflict(reason: "builtInTemplateIsImmutable"))
        }
    }

    func test_illegalTemplateDurationsAreRejectedByModel() {
        // 非法时长与形态错配在 MorningTemplate 模型层拒绝（Store 不复制校验）。
        XCTAssertNil(Minutes(-5), "负数时长必须非法")
        XCTAssertNil(MorningTemplate(
            id: MorningTemplateID(rawValue: "bad")!,
            name: "坏模板",
            format: .inPerson,
            preparation: Minutes(10)!,
            travel: nil,
            arrivalBuffer: nil,
            wakeBuffer: Minutes(10)!
        ), "到场模板缺 travel/arrivalBuffer 必须被拒绝")
    }

    // MARK: - 日历选择 / 天气位置

    func test_calendarSelectionRoundTrip() async throws {
        let store = CalendarSelectionStore(backing: InMemorySettingsBacking())
        let selections = [
            CalendarSelection(sourceID: CalendarSourceID(rawValue: "src-a")!, isEnabled: true, priority: 1),
            CalendarSelection(sourceID: CalendarSourceID(rawValue: "src-b")!, isEnabled: false, priority: 2),
        ]
        try await store.save(selections)
        let loadedSelections = try await store.loadSelections()
        XCTAssertEqual(loadedSelections, selections)
    }

    func test_weatherLocationRoundTrip() async throws {
        let store = WeatherLocationStore(backing: InMemorySettingsBacking())
        let initial = try await store.loadPreference()
        XCTAssertNil(initial)
        let preference = WeatherLocationPreference.fixedCity(.init(name: "北京", timeZoneIdentifier: "Asia/Shanghai"))
        try await store.save(preference)
        let savedPreference = try await store.loadPreference()
        XCTAssertEqual(savedPreference, preference)
        try await store.save(.currentLocationOnDemand)
        let onDemand = try await store.loadPreference()
        XCTAssertEqual(onDemand, .currentLocationOnDemand)
    }

    // MARK: - 手动重要日

    func test_manualImportantDaySaveLoadDelete() async throws {
        let store = ManualImportantDayStore(backing: InMemorySettingsBacking())
        let input = try ManualImportantDayInput(
            localKey: "key-1",
            title: "面试",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: "Asia/Shanghai"
        )
        try await store.save(input)
        let savedDays = try await store.loadAll()
        XCTAssertEqual(savedDays, [input])
        try await store.delete(localKey: "key-1")
        let remainingDays = try await store.loadAll()
        XCTAssertEqual(remainingDays, [])
    }

    // MARK: - JSON 文件持久化与重启恢复

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lifecycle-core-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func test_jsonFileBackingSurvivesRestartForTemplates() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let template = DomainFixtures.makeOfficeTemplate()
        do {
            let store = MorningTemplateStore(backing: JSONFileSettingsBacking(directoryURL: directory))
            try await store.save(template)
        }
        // “重启”：同一目录上新建 Store，数据必须恢复（A4 保存模板的验收要求）。
        let reopened = MorningTemplateStore(backing: JSONFileSettingsBacking(directoryURL: directory))
        let restored = try await reopened.loadAll()
        XCTAssertEqual(restored, [template])
    }

    func test_jsonFileBackingSurvivesRestartForAllAOwnedStores() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let template = DomainFixtures.makeOfficeTemplate()
        let selections = [
            CalendarSelection(
                sourceID: CalendarSourceID(rawValue: "restart-source")!,
                isEnabled: true,
                priority: 0
            ),
        ]
        let weatherPreference = WeatherLocationPreference.fixedCity(
            .init(name: "北京", timeZoneIdentifier: "Asia/Shanghai")
        )
        let manualDay = try ManualImportantDayInput(
            localKey: "restart-manual-day",
            title: "客户拜访",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: "Asia/Shanghai"
        )
        let planRecord = StoredPlanRecord(
            lastSuggestedPlan: DomainFixtures.makeMorningPlan(),
            confirmedAlarm: DomainFixtures.makeAlarmPlan(),
            confirmedPlan: DomainFixtures.makeMorningPlan(),
            storedAt: LifecycleTestEnvironment.now
        )

        do {
            let backing = JSONFileSettingsBacking(directoryURL: directory)
            try await MorningTemplateStore(backing: backing).save(template)
            try await CalendarSelectionStore(backing: backing).save(selections)
            try await WeatherLocationStore(backing: backing).save(weatherPreference)
            try await ManualImportantDayStore(backing: backing).save(manualDay)
            try await PlanCacheStore(backing: backing).save(planRecord)
        }

        // 模拟 App 重启：所有 Store 与 backing 都重新创建，五域必须完整恢复。
        let reopenedBacking = JSONFileSettingsBacking(directoryURL: directory)
        let restoredTemplates = try await MorningTemplateStore(backing: reopenedBacking).loadAll()
        let restoredSelections = try await CalendarSelectionStore(backing: reopenedBacking).loadSelections()
        let restoredWeather = try await WeatherLocationStore(backing: reopenedBacking).loadPreference()
        let restoredManualDays = try await ManualImportantDayStore(backing: reopenedBacking).loadAll()
        let restoredPlan = try await PlanCacheStore(backing: reopenedBacking).load()
        XCTAssertEqual(restoredTemplates, [template])
        XCTAssertEqual(restoredSelections, selections)
        XCTAssertEqual(restoredWeather, weatherPreference)
        XCTAssertEqual(restoredManualDays, [manualDay])
        XCTAssertEqual(restoredPlan, planRecord)
    }

    func test_corruptedJSONIsReportedAsPersistenceFailureNotEmptyData() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backing = JSONFileSettingsBacking(directoryURL: directory)
        try backing.saveData(Data("not-json".utf8), key: "a6.morningTemplates")

        do {
            _ = try await MorningTemplateStore(backing: backing).loadAll()
            XCTFail("损坏持久化数据不得被解释为空设置")
        } catch {
            XCTAssertEqual(error as? AppError, .alarmPersistenceFailed)
        }
    }

    func test_jsonFileBackingRemoveAndRemoveAll() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backing = JSONFileSettingsBacking(directoryURL: directory)

        try backing.saveData(Data("1".utf8), key: "k1")
        try backing.saveData(Data("2".utf8), key: "k2")
        XCTAssertNotNil(try backing.loadData(key: "k1"))
        try backing.remove(key: "k1")
        XCTAssertNil(try backing.loadData(key: "k1"))
        XCTAssertEqual(try backing.removeAll(), 1)
        XCTAssertNil(try backing.loadData(key: "k2"))
    }

    func test_jsonFileBackingEscapesUnsafeKeyCharacters() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let backing = JSONFileSettingsBacking(directoryURL: directory)
        try backing.saveData(Data("v".utf8), key: "a6.plan/cache")
        XCTAssertEqual(try backing.loadData(key: "a6.plan/cache"), Data("v".utf8))
    }

    // MARK: - 计划缓存

    func test_planCacheRecordRoundTrip() async throws {
        let store = PlanCacheStore(backing: InMemorySettingsBacking())
        let empty = try await store.load()
        XCTAssertNil(empty)
        let record = StoredPlanRecord(
            lastSuggestedPlan: DomainFixtures.makeMorningPlan(),
            confirmedAlarm: DomainFixtures.makeAlarmPlan(),
            confirmedPlan: DomainFixtures.makeMorningPlan(),
            storedAt: LifecycleTestEnvironment.now
        )
        try await store.save(record)
        let loadedRecord = try await store.load()
        XCTAssertEqual(loadedRecord, record)
    }
}
