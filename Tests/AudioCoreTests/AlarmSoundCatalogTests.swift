import AudioCore
import CoreDomain
import XCTest

private actor PreviewSpy: AudioPreviewPlaying {
    private(set) var playedIdentifiers: [String] = []
    private(set) var stopCount = 0
    func playPreview(resourceIdentifier: String) async throws { playedIdentifiers.append(resourceIdentifier) }
    func stopPreview() async { stopCount += 1 }
}

final class AlarmSoundCatalogTests: XCTestCase {
    func testStableCatalogCoversEveryCustomPreset() {
        let custom = Set(AlarmSoundPreset.allCases.filter { $0 != .systemDefault })
        XCTAssertEqual(Set(AlarmSoundCatalog.stableResources.keys), custom)
        XCTAssertEqual(Set(AlarmSoundCatalog.stableResources.values.map(\.resourceIdentifier)).count, custom.count)
    }

    func testMissingResourceFallsBackWithoutFailure() {
        let catalog = AlarmSoundCatalog(inspector: SetBasedSoundResourceInspector(availableIdentifiers: []))
        let resolution = catalog.resolve(.importantDay)
        XCTAssertEqual(resolution.effectivePreset, .systemDefault)
        XCTAssertTrue(resolution.didFallBackToSystemDefault)
        XCTAssertNil(resolution.resource)
    }

    func testSystemDefaultNeverClaimsFallback() {
        let catalog = AlarmSoundCatalog(inspector: SetBasedSoundResourceInspector(availableIdentifiers: []))
        let resolution = catalog.resolve(.systemDefault)
        XCTAssertEqual(resolution.effectivePreset, .systemDefault)
        XCTAssertFalse(resolution.didFallBackToSystemDefault)
    }

    func testPreviewUsesOnlyPreviewPlayer() async {
        let identifier = AlarmSoundCatalog.stableResources[.departure]!.resourceIdentifier
        let catalog = AlarmSoundCatalog(
            inspector: SetBasedSoundResourceInspector(availableIdentifiers: [identifier])
        )
        let player = PreviewSpy()
        let coordinator = AudioPreviewCoordinator(catalog: catalog, player: player)
        let outcome = await coordinator.preview(.departure)
        let played = await player.playedIdentifiers
        XCTAssertEqual(outcome, .playing(.departure))
        XCTAssertEqual(played, [identifier])
    }
}
