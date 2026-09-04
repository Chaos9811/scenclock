import CoreDomain
import Foundation

public protocol WakeSessionRuntimeStoring: WakeSessionStoring {
    func deleteAllWakeSessions() async throws -> Int
}

/// CR-006 的 B-owned 只读查询边界；不修改 CoreDomain 的 WakeSessionStoring。
public protocol WakeSessionMainAlarmQuerying: Sendable {
    func loadWakeSessions(mainAlarmID: MainAlarmID) async throws -> [WakeSession]
}

public enum WakeSessionResolution: Hashable, Sendable {
    case missing
    case unique(WakeSession)
    case ambiguous
}

public protocol WakeSessionResolving: Sendable {
    func resolveWakeSession(mainAlarmID: MainAlarmID) async throws -> WakeSessionResolution
}

public struct WakeSessionRuntimeResolver: WakeSessionResolving {
    private let store: any WakeSessionMainAlarmQuerying

    public init(store: any WakeSessionMainAlarmQuerying) {
        self.store = store
    }

    public func resolveWakeSession(mainAlarmID: MainAlarmID) async throws -> WakeSessionResolution {
        let matches = try await store.loadWakeSessions(mainAlarmID: mainAlarmID)
        switch matches.count {
        case 0: return .missing
        case 1: return .unique(matches[0])
        default: return .ambiguous
        }
    }
}

public actor InMemoryWakeSessionStore: WakeSessionRuntimeStoring, WakeSessionMainAlarmQuerying {
    private var sessions: [WakeSessionID: WakeSession] = [:]

    public init() {}

    public func store(_ session: WakeSession) async throws { sessions[session.id] = session }

    public func loadActiveSession() async throws -> WakeSession? {
        sessions.values
            .filter { ![.completed, .cancelled].contains($0.state) }
            .sorted { $0.triggeredAt > $1.triggeredAt }
            .first
    }

    public func load(wakeSessionID: WakeSessionID) async throws -> WakeSession? { sessions[wakeSessionID] }

    public func loadWakeSessions(mainAlarmID: MainAlarmID) async throws -> [WakeSession] {
        sessions.values
            .filter { $0.mainAlarmID == mainAlarmID }
            .sorted { $0.id.rawValue < $1.id.rawValue }
    }

    public func deleteAllWakeSessions() async throws -> Int {
        let count = sessions.count
        sessions.removeAll()
        return count
    }
}

public actor JSONFileWakeSessionStore: WakeSessionRuntimeStoring, WakeSessionMainAlarmQuerying {
    private struct Snapshot: Codable { var sessions: [String: WakeSession] = [:] }

    private let fileURL: URL
    private var snapshot = Snapshot()
    private var hasLoaded = false

    public init(fileURL: URL) { self.fileURL = fileURL }

    private func loadIfNeeded() throws {
        guard !hasLoaded else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            hasLoaded = true
            return
        }
        let restored = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: fileURL))
        snapshot = restored
        hasLoaded = true
    }

    private func persist(_ next: Snapshot) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(next).write(to: fileURL, options: .atomic)
        snapshot = next
    }

    public func store(_ session: WakeSession) async throws {
        try loadIfNeeded()
        var next = snapshot
        next.sessions[session.id.rawValue] = session
        try persist(next)
    }

    public func loadActiveSession() async throws -> WakeSession? {
        try loadIfNeeded()
        return snapshot.sessions.values
            .filter { ![.completed, .cancelled].contains($0.state) }
            .sorted { $0.triggeredAt > $1.triggeredAt }
            .first
    }

    public func load(wakeSessionID: WakeSessionID) async throws -> WakeSession? {
        try loadIfNeeded()
        return snapshot.sessions[wakeSessionID.rawValue]
    }

    public func loadWakeSessions(mainAlarmID: MainAlarmID) async throws -> [WakeSession] {
        try loadIfNeeded()
        return snapshot.sessions.values
            .filter { $0.mainAlarmID == mainAlarmID }
            .sorted { $0.id.rawValue < $1.id.rawValue }
    }

    public func deleteAllWakeSessions() async throws -> Int {
        try loadIfNeeded()
        let count = snapshot.sessions.count
        try persist(Snapshot())
        return count
    }
}
