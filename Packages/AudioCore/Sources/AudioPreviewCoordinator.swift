import CoreDomain
import Foundation

/// 只负责 App 内试听；接口中不存在闹钟创建能力。
public protocol AudioPreviewPlaying: Sendable {
    func playPreview(resourceIdentifier: String) async throws
    func stopPreview() async
}

public struct NoOpAudioPreviewPlayer: AudioPreviewPlaying {
    public init() {}
    public func playPreview(resourceIdentifier: String) async throws {}
    public func stopPreview() async {}
}

public enum AudioPreviewOutcome: Hashable, Sendable {
    case playing(AlarmSoundPreset)
    case unavailableUsingSystemDefault
    case failed
}

public actor AudioPreviewCoordinator {
    private let catalog: AlarmSoundCatalog
    private let player: any AudioPreviewPlaying

    public init(catalog: AlarmSoundCatalog, player: any AudioPreviewPlaying) {
        self.catalog = catalog
        self.player = player
    }

    public func preview(_ preset: AlarmSoundPreset) async -> AudioPreviewOutcome {
        let resolution = catalog.resolve(preset)
        guard let resource = resolution.resource else {
            await player.stopPreview()
            return .unavailableUsingSystemDefault
        }
        do {
            try await player.playPreview(resourceIdentifier: resource.resourceIdentifier)
            return .playing(resolution.effectivePreset)
        } catch {
            await player.stopPreview()
            return .failed
        }
    }

    public func stop() async { await player.stopPreview() }
}
