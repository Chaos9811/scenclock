import CoreDomain
import Foundation

public protocol WakeSessionRuntimeStoring: WakeSessionStoring {
    func deleteAllWakeSessions() async throws -> Int
}

public actor InMemoryWakeSessionStore: WakeSessionRuntimeStoring {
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

    public func deleteAllWakeSessions() async throws -> Int {
        let count = sessions.count
        sessions.removeAll()
        return count
    }
}

public actor JSONFileWakeSessionStore: WakeSessionRuntimeStoring {
    private struct Snapshot: Codable { var sessions: [String: WakeSession] = [:] }

    private let fileURL: URL
    private var snapshot = Snapshot()
    private var hasLoaded = false

    public init(fileURL: URL) { self.fileURL = fileURL }

    private func loadIfNeeded() throws {
        guard !hasLoaded else { return }
        defer { hasLoaded = true }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: fileURL))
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

    public func deleteAllWakeSessions() async throws -> Int {
        try loadIfNeeded()
        let count = snapshot.sessions.count
        try persist(Snapshot())
        return count
    }
}
