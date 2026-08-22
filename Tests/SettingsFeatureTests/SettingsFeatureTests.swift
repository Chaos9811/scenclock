import AnalyticsCore
import AudioCore
import CoreDomain
import Foundation
import SettingsFeature
import XCTest

private enum PlanningSettingsTestError: Error, Equatable {
    case injected
}

private actor MorningTemplateStoreSpy: MorningTemplateStoring {
    private var templates: [MorningTemplate]
    private let error: PlanningSettingsTestError?

    init(templates: [MorningTemplate] = [], error: PlanningSettingsTestError? = nil) {
        self.templates = templates
        self.error = error
    }

    func loadAll() async throws -> [MorningTemplate] {
        if let error { throw error }
        return templates
    }

    func load(id: MorningTemplateID) async throws -> MorningTemplate? {
        if let error { throw error }
        return templates.first { $0.id == id }
    }

    func save(_ template: MorningTemplate) async throws {
        if let error { throw error }
        if let index = templates.firstIndex(where: { $0.id == template.id }) {
            templates[index] = template
        } else {
            templates.append(template)
        }
    }

    func delete(id: MorningTemplateID) async throws {
        if let error { throw error }
        templates.removeAll { $0.id == id }
    }

    func snapshot() -> [MorningTemplate] { templates }
}

private actor CalendarSelectionStoreSpy: CalendarSelectionStoring {
    private var selections: [CalendarSelection]
    private let error: PlanningSettingsTestError?

    init(selections: [CalendarSelection] = [], error: PlanningSettingsTestError? = nil) {
        self.selections = selections
        self.error = error
    }

    func loadSelections() async throws -> [CalendarSelection] {
        if let error { throw error }
        return selections
    }

    func save(_ selections: [CalendarSelection]) async throws {
        if let error { throw error }
        self.selections = selections
    }

    func snapshot() -> [CalendarSelection] { selections }
}

private actor CalendarProviderSpy: CalendarProviding {
    private let sources: [CalendarSource]
    private let error: PlanningSettingsTestError?

    nonisolated var changes: AsyncStream<CalendarChangeEvent> {
        AsyncStream { continuation in continuation.finish() }
    }

    init(sources: [CalendarSource], error: PlanningSettingsTestError? = nil) {
        self.sources = sources
        self.error = error
    }

    func authorizationStatus() async -> CalendarAuthorizationStatus { .fullAccess }

    func requestAuthorization() async throws -> CalendarAuthorizationStatus { .fullAccess }

    func visibleSources() async throws -> [CalendarSource] {
        if let error { throw error }
        return sources
    }

    func commitmentCandidates(from start: Date, to end: Date) async throws -> [Commitment] { [] }
}

private actor WeatherLocationStoreSpy: WeatherLocationStoring {
    private var preference: WeatherLocationPreference?
    private var saved: [WeatherLocationPreference] = []
    private let error: PlanningSettingsTestError?

    init(preference: WeatherLocationPreference? = nil, error: PlanningSettingsTestError? = nil) {
        self.preference = preference
        self.error = error
    }

    func loadPreference() async throws -> WeatherLocationPreference? {
        if let error { throw error }
        return preference
    }

    func save(_ preference: WeatherLocationPreference) async throws {
        if let error { throw error }
        self.preference = preference
        saved.append(preference)
    }

    func savedPreferences() -> [WeatherLocationPreference] { saved }
}

private actor ConfirmedDeletionStub: ConfirmedAppDataDeleting {
    var hasFuture = true
    private(set) var authorized = false
    private(set) var deleteCount = 0

    func hasScheduledFutureAlarms() async throws -> Bool { hasFuture }
    func authorizeDeletionAfterUserConfirmation() async { authorized = true }
    func deleteAllData() async throws -> DeletionReport {
        deleteCount += 1
        let status: ParticipantDeletionStatus = authorized ? .succeeded : .failed
        return DeletionReport(results: [
            ParticipantDeletionResult(
                participantID: "dev-b-alarm-runtime",
                status: status,
                deletedRecordCount: authorized ? 1 : 0
            )
        ])
    }
}

final class SettingsFeatureTests: XCTestCase {
    private func makeTemplate(id: String, name: String) -> MorningTemplate {
        MorningTemplate(
            id: MorningTemplateID(rawValue: id)!,
            name: name,
            format: .inPerson,
            preparation: Minutes(30)!,
            travel: Minutes(20)!,
            arrivalBuffer: Minutes(10)!,
            wakeBuffer: Minutes(5)!
        )!
    }

    func testTemplateSettingsModelLoadsAndDelegatesSaveAndDelete() async throws {
        let first = makeTemplate(id: "template-first", name: "上班")
        let second = makeTemplate(id: "template-second", name: "客户拜访")
        let store = MorningTemplateStoreSpy(templates: [first])
        let model = TemplateListSettingsModel(store: store)

        let initial = try await model.load()
        XCTAssertEqual(initial.templates, [first])
        XCTAssertEqual(initial.activeTemplateID, first.id)

        try await model.perform(.save(second))
        let afterSave = await store.snapshot()
        XCTAssertEqual(afterSave, [first, second])

        try await model.perform(.delete(first.id))
        let afterDelete = await store.snapshot()
        XCTAssertEqual(afterDelete, [second])
    }

    func testTemplateSettingsModelPropagatesStoreError() async {
        let model = TemplateListSettingsModel(
            store: MorningTemplateStoreSpy(error: .injected)
        )

        do {
            _ = try await model.load()
            XCTFail("模板读取错误必须原样抛出")
        } catch {
            XCTAssertEqual(error as? PlanningSettingsTestError, .injected)
        }
    }

    func testCalendarSourcesModelLoadsNormalizedSourcesAndDelegatesSelectionSave() async throws {
        let source = CalendarSource(
            id: CalendarSourceID(rawValue: "calendar-source")!,
            displayName: "工作"
        )
        let initial = CalendarSelection(sourceID: source.id, isEnabled: true, priority: 0)
        let updated = CalendarSelection(sourceID: source.id, isEnabled: false, priority: 2)
        let selectionStore = CalendarSelectionStoreSpy(selections: [initial])
        let model = CalendarSourcesSettingsModel(
            calendar: CalendarProviderSpy(sources: [source]),
            selections: selectionStore
        )

        let state = try await model.load()
        XCTAssertEqual(state.sources, [source])
        XCTAssertEqual(state.selections, [initial])
        XCTAssertTrue(state.syncHelp.visible)
        XCTAssertFalse(state.syncHelp.guidanceText.contains("Google"))

        try await model.perform(.save([updated]))
        let persisted = await selectionStore.snapshot()
        XCTAssertEqual(persisted, [updated])
    }

    func testCalendarSourcesModelPropagatesProviderError() async {
        let model = CalendarSourcesSettingsModel(
            calendar: CalendarProviderSpy(sources: [], error: .injected),
            selections: CalendarSelectionStoreSpy()
        )

        do {
            _ = try await model.load()
            XCTFail("日历来源读取错误必须原样抛出")
        } catch {
            XCTAssertEqual(error as? PlanningSettingsTestError, .injected)
        }
    }

    func testWeatherLocationModelPersistsFixedCityAndCurrentLocationOnDemand() async throws {
        let store = WeatherLocationStoreSpy()
        let model = WeatherLocationSettingsModel(store: store)
        let city = WeatherLocationPreference.FixedCity(
            name: "上海",
            timeZoneIdentifier: "Asia/Shanghai"
        )

        let initial = try await model.load()
        XCTAssertNil(initial.preference)
        XCTAssertTrue(initial.attribution.mustShowAttribution)
        XCTAssertFalse(initial.attribution.mayAppearInAnalytics)

        // 固定城市只保存偏好；该模型没有定位依赖或系统框架调用路径。
        try await model.perform(.chooseFixedCity(city))
        try await model.perform(.chooseCurrentLocation)
        let persisted = await store.savedPreferences()
        XCTAssertEqual(persisted, [.fixedCity(city), .currentLocationOnDemand])
    }

    func testWeatherLocationModelPropagatesStoreError() async {
        let city = WeatherLocationPreference.FixedCity(
            name: "北京",
            timeZoneIdentifier: "Asia/Shanghai"
        )
        let model = WeatherLocationSettingsModel(
            store: WeatherLocationStoreSpy(error: .injected)
        )

        do {
            try await model.perform(.chooseFixedCity(city))
            XCTFail("天气位置保存错误必须原样抛出")
        } catch {
            XCTAssertEqual(error as? PlanningSettingsTestError, .injected)
        }
    }

    func testDeletionFlowInspectsImpactBeforeAuthorizationAndDelete() async {
        let coordinator = ConfirmedDeletionStub()
        let model = DataDeletionFlowModel(coordinator: coordinator)

        let untouched = await model.confirmAndDelete()
        XCTAssertEqual(untouched, .idle)
        let deleteCountBefore = await coordinator.deleteCount
        XCTAssertEqual(deleteCountBefore, 0)

        let impact = await model.inspectImpact()
        XCTAssertEqual(impact, .confirmationRequired(hasScheduledFutureAlarms: true))
        let result = await model.confirmAndDelete()
        let authorized = await coordinator.authorized
        XCTAssertTrue(authorized)
        guard case let .completed(report) = result else {
            return XCTFail("expected full success")
        }
        XCTAssertTrue(report.isFullSuccess)
    }

    func testProtectionStateNeverClaimsRemoteCompanionSuccess() {
        let state = ProtectionSettingsViewState(localProtectionDefaultEnabled: true)
        XCTAssertTrue(state.localProtectionDefaultEnabled)
        XCTAssertEqual(state.remoteCompanionStatus, .notImplementedInMVP)
        XCTAssertFalse(state.remoteProtectionIsActive)
    }

    func testSoundSelectionPersistsWithoutAlarmPermissionPath() async throws {
        let store = InMemorySoundPreferenceStore()
        let preview = AudioPreviewCoordinator(
            catalog: AlarmSoundCatalog(inspector: SetBasedSoundResourceInspector(availableIdentifiers: [])),
            player: NoOpAudioPreviewPlayer()
        )
        let model = SoundSettingsModel(store: store, preview: preview)
        let saved = try await model.selectMain(.morningMist)
        XCTAssertEqual(saved.mainAlarm, .morningMist)
        let loaded = try await model.load()
        XCTAssertEqual(loaded.mainAlarm, .morningMist)

        let outcome = await model.preview(.morningMist)
        XCTAssertEqual(outcome, .unavailableUsingSystemDefault)
    }
}
