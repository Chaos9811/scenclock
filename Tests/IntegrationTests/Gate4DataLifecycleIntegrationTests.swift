// Gate 4：B 的统一删除协调器真实组合 A participant 与 JSON 持久化。
// Alarm 侧只使用可控闭包，不访问 AlarmKit，也不把 Mock 结果描述成真机证据。

import AnalyticsCore
import CoreDomain
import Foundation
import LifecycleCore
import TestSupport
import XCTest

private actor AlarmDeletionProbe {
    private(set) var cancellationCalls = 0

    func recordCancellation() {
        cancellationCalls += 1
    }
}

private struct StoredManualDayFixture: Codable {
    let localKey: String
    let title: String
    let startsAt: Date
    let endsAt: Date?
    let timeZoneIdentifier: String
}

final class Gate4DataLifecycleIntegrationTests: XCTestCase {
    private struct AOwnedFixture {
        let backing: any SettingsBacking
        let templates: MorningTemplateStore
        let selections: CalendarSelectionStore
        let weatherLocations: WeatherLocationStore
        let manualDays: ManualImportantDayStore
        let planCache: PlanCacheStore
        let participant: ADataDeletionParticipant
    }

    private func makeFixture(backing: any SettingsBacking) -> AOwnedFixture {
        let templates = MorningTemplateStore(backing: backing)
        let selections = CalendarSelectionStore(backing: backing)
        let weatherLocations = WeatherLocationStore(backing: backing)
        let manualDays = ManualImportantDayStore(backing: backing)
        let planCache = PlanCacheStore(backing: backing)
        return AOwnedFixture(
            backing: backing,
            templates: templates,
            selections: selections,
            weatherLocations: weatherLocations,
            manualDays: manualDays,
            planCache: planCache,
            participant: ADataDeletionParticipant(
                templates: templates,
                selections: selections,
                weatherLocations: weatherLocations,
                manualDays: manualDays,
                planCache: planCache
            )
        )
    }

    private func seedAllAOwnedData(_ fixture: AOwnedFixture) async throws {
        try await fixture.templates.save(DomainFixtures.makeOfficeTemplate())
        try await fixture.selections.save([
            CalendarSelection(
                sourceID: CalendarSourceID(rawValue: "gate4-calendar-source")!,
                isEnabled: true,
                priority: 0
            ),
        ])
        try await fixture.weatherLocations.save(.fixedCity(
            .init(name: "北京", timeZoneIdentifier: "Asia/Shanghai")
        ))
        let manualRecord = StoredManualDayFixture(
            localKey: "gate4-manual-day",
            title: "客户拜访",
            startsAt: DomainFixtures.eventStartsAt,
            endsAt: nil,
            timeZoneIdentifier: "Asia/Shanghai"
        )
        try fixture.backing.saveData(
            JSONEncoder().encode([manualRecord]),
            key: "a6.manualImportantDays"
        )
        try await fixture.planCache.save(StoredPlanRecord(
            lastSuggestedPlan: DomainFixtures.makeMorningPlan(),
            confirmedAlarm: DomainFixtures.makeAlarmPlan(),
            confirmedPlan: DomainFixtures.makeMorningPlan(),
            storedAt: DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 0)
        ))
    }

    private func makeCoordinator(
        hasFutureAlarms: Bool,
        alarmStatus: ParticipantDeletionStatus,
        probe: AlarmDeletionProbe,
        participant: ADataDeletionParticipant
    ) -> AppDataDeletionCoordinator {
        AppDataDeletionCoordinator(
            alarmActions: ScheduledAlarmDeletionActions(
                hasScheduledFutureAlarms: { hasFutureAlarms },
                cancelReconcileAndDeleteLocalReferences: {
                    await probe.recordCancellation()
                    return ParticipantDeletionResult(
                        participantID: "dev-b-alarm-runtime",
                        status: alarmStatus,
                        deletedRecordCount: alarmStatus == .succeeded ? 1 : 0
                    )
                }
            ),
            participants: [participant]
        )
    }

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gate4-integration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testNoFutureAlarmDeletesThroughRealCoordinatorAndLeavesNoDataAfterRestart() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = makeFixture(backing: JSONFileSettingsBacking(directoryURL: directory))
        try await seedAllAOwnedData(fixture)
        let probe = AlarmDeletionProbe()
        let coordinator = makeCoordinator(
            hasFutureAlarms: false,
            alarmStatus: .succeeded,
            probe: probe,
            participant: fixture.participant
        )

        let report = try await coordinator.deleteAllData()
        XCTAssertTrue(report.isFullSuccess)
        XCTAssertEqual(report.results.map(\.participantID), [
            "dev-b-alarm-runtime",
            ADataDeletionParticipant.id,
        ])
        XCTAssertEqual(report.results.map(\.deletedRecordCount), [1, 5])
        let cancellationCalls = await probe.cancellationCalls
        XCTAssertEqual(cancellationCalls, 1)

        let reopenedBacking = JSONFileSettingsBacking(directoryURL: directory)
        let reopened = makeFixture(backing: reopenedBacking)
        let templates = try await reopened.templates.loadAll()
        let selections = try await reopened.selections.loadSelections()
        let weather = try await reopened.weatherLocations.loadPreference()
        let plan = try await reopened.planCache.load()
        XCTAssertEqual(templates, [])
        XCTAssertEqual(selections, [])
        XCTAssertNil(weather)
        XCTAssertNil(try reopenedBacking.loadData(key: "a6.manualImportantDays"))
        XCTAssertNil(plan)
    }

    func testFutureAlarmRequiresConfirmationBeforeAlarmOrADataDeletion() async throws {
        let backing = InMemorySettingsBacking()
        let fixture = makeFixture(backing: backing)
        try await seedAllAOwnedData(fixture)
        let probe = AlarmDeletionProbe()
        let coordinator = makeCoordinator(
            hasFutureAlarms: true,
            alarmStatus: .succeeded,
            probe: probe,
            participant: fixture.participant
        )

        do {
            _ = try await coordinator.deleteAllData()
            XCTFail("未来闹钟存在时，未确认不得开始删除")
        } catch {
            XCTAssertEqual(
                error as? AppError,
                .conflict(reason: "scheduledAlarmDeletionRequiresConfirmation")
            )
        }
        let callsBeforeConfirmation = await probe.cancellationCalls
        XCTAssertEqual(callsBeforeConfirmation, 0)
        XCTAssertEqual(backing.storedKeyCount, 5)

        await coordinator.authorizeDeletionAfterUserConfirmation()
        let report = try await coordinator.deleteAllData()
        XCTAssertTrue(report.isFullSuccess)
        let callsAfterConfirmation = await probe.cancellationCalls
        XCTAssertEqual(callsAfterConfirmation, 1)
        XCTAssertEqual(backing.storedKeyCount, 0)
    }

    func testAlarmCancellationFailurePreservesAllAOwnedData() async throws {
        let backing = InMemorySettingsBacking()
        let fixture = makeFixture(backing: backing)
        try await seedAllAOwnedData(fixture)
        let probe = AlarmDeletionProbe()
        let coordinator = makeCoordinator(
            hasFutureAlarms: false,
            alarmStatus: .failed,
            probe: probe,
            participant: fixture.participant
        )

        let report = try await coordinator.deleteAllData()
        XCTAssertTrue(report.needsAttention)
        XCTAssertEqual(report.results.map(\.participantID), ["dev-b-alarm-runtime"])
        XCTAssertEqual(backing.storedKeyCount, 5, "系统取消未核对成功时不得运行 A participant")
        let retainedPlan = try await fixture.planCache.load()
        XCTAssertNotNil(retainedPlan)
    }

    func testAParticipantPartialFailureIsReportedAndRetryClearsRemainder() async throws {
        let backing = InMemorySettingsBacking()
        let fixture = makeFixture(backing: backing)
        try await seedAllAOwnedData(fixture)
        backing.setFailingKeys(["a6.planCache"])
        let probe = AlarmDeletionProbe()
        let coordinator = makeCoordinator(
            hasFutureAlarms: false,
            alarmStatus: .succeeded,
            probe: probe,
            participant: fixture.participant
        )

        let first = try await coordinator.deleteAllData()
        XCTAssertTrue(first.needsAttention)
        XCTAssertEqual(first.failedParticipantIDs, [ADataDeletionParticipant.id])
        XCTAssertEqual(backing.storedKeyCount, 1)

        backing.setFailingKeys([])
        let retried = try await coordinator.deleteAllData()
        XCTAssertTrue(retried.isFullSuccess)
        XCTAssertEqual(backing.storedKeyCount, 0)
        XCTAssertEqual(retried.results.last?.deletedRecordCount, 1)
    }
}
