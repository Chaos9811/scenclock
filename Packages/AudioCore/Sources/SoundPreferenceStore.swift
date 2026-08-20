import CoreDomain
import Foundation

public struct SoundPreferences: Hashable, Codable, Sendable {
    public var mainAlarm: AlarmSoundPreset
    public var wakeCheck: AlarmSoundPreset

    public init(mainAlarm: AlarmSoundPreset = .systemDefault, wakeCheck: AlarmSoundPreset = .wakeCheck) {
        self.mainAlarm = mainAlarm
        self.wakeCheck = wakeCheck
    }
}

public protocol SoundPreferenceStoring: Sendable {
    func load() async throws -> SoundPreferences
    func save(_ preferences: SoundPreferences) async throws
    func deleteAllOwnedData() async -> ParticipantDeletionResult
}

public actor InMemorySoundPreferenceStore: SoundPreferenceStoring {
    private var preferences: SoundPreferences?
    public init() {}
    public func load() async throws -> SoundPreferences { preferences ?? SoundPreferences() }
    public func save(_ preferences: SoundPreferences) async throws { self.preferences = preferences }
    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        let count = preferences == nil ? 0 : 1
        preferences = nil
        return ParticipantDeletionResult(
            participantID: "dev-b-sound-preferences",
            status: .succeeded,
            deletedRecordCount: count
        )
    }
}

public actor JSONFileSoundPreferenceStore: SoundPreferenceStoring {
    private let fileURL: URL
    public init(fileURL: URL) { self.fileURL = fileURL }

    public func load() async throws -> SoundPreferences {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return SoundPreferences() }
        return try JSONDecoder().decode(SoundPreferences.self, from: Data(contentsOf: fileURL))
    }

    public func save(_ preferences: SoundPreferences) async throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(preferences).write(to: fileURL, options: .atomic)
    }

    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        do {
            let existed = FileManager.default.fileExists(atPath: fileURL.path)
            if existed { try FileManager.default.removeItem(at: fileURL) }
            return ParticipantDeletionResult(
                participantID: "dev-b-sound-preferences",
                status: .succeeded,
                deletedRecordCount: existed ? 1 : 0
            )
        } catch {
            return ParticipantDeletionResult(
                participantID: "dev-b-sound-preferences",
                status: .failed,
                deletedRecordCount: 0
            )
        }
    }
}
