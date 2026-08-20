import AnalyticsCore
import AudioCore
import CoreDomain
import SettingsFeature
import XCTest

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
