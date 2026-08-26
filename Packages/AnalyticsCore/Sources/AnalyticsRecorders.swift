import CoreDomain
import Foundation

public struct RecordedAnalyticsEvent: Hashable, Codable, Sendable {
    public let event: AnalyticsEvent
    public let context: AnalyticsEventContext

    public init(event: AnalyticsEvent, context: AnalyticsEventContext) {
        self.event = event
        self.context = context
    }
}

public protocol AnalyticsEventSinking: Sendable {
    func send(_ record: RecordedAnalyticsEvent) async throws
    func deleteLocalRecords() async throws -> Int
}

public actor InMemoryAnalyticsSink: AnalyticsEventSinking {
    public private(set) var records: [RecordedAnalyticsEvent] = []
    private var shouldFail = false

    public init() {}
    public func setShouldFail(_ value: Bool) { shouldFail = value }

    public func send(_ record: RecordedAnalyticsEvent) async throws {
        if shouldFail { throw AnalyticsSinkFailure.unavailable }
        records.append(record)
    }

    public func deleteLocalRecords() async throws -> Int {
        if shouldFail { throw AnalyticsSinkFailure.unavailable }
        let count = records.count
        records.removeAll()
        return count
    }
}

public enum AnalyticsSinkFailure: Error { case unavailable }

public actor InMemoryAnalyticsConsentStore: AnalyticsConsentProviding, AppDataDeletionParticipant {
    public nonisolated let participantID = "dev-b-analytics-consent"
    private var consent: AnalyticsConsent
    public init(initial: AnalyticsConsent = .notRequested) { consent = initial }
    public func currentConsent() async -> AnalyticsConsent { consent }
    public func setConsent(_ consent: AnalyticsConsent) async { self.consent = consent }
    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        let count = consent == .notRequested ? 0 : 1
        consent = .notRequested
        return ParticipantDeletionResult(
            participantID: participantID,
            status: .succeeded,
            deletedRecordCount: count
        )
    }
}

public actor JSONFileAnalyticsConsentStore: AnalyticsConsentProviding, AppDataDeletionParticipant {
    public nonisolated let participantID = "dev-b-analytics-consent"
    private let fileURL: URL
    /// A failed consent write must not reactivate a previously persisted grant in this process.
    private var effectiveConsentOverride: AnalyticsConsent?
    /// Retained for an opportunistic retry on the next read or explicit consent change.
    private var pendingConsent: AnalyticsConsent?

    public init(fileURL: URL) { self.fileURL = fileURL }

    public func currentConsent() async -> AnalyticsConsent {
        if let pendingConsent {
            do {
                try persist(pendingConsent)
                effectiveConsentOverride = pendingConsent
                self.pendingConsent = nil
            } catch {
                // Keep the fail-closed in-memory value and retry on a later access.
            }
            return effectiveConsentOverride ?? .notRequested
        }
        if let effectiveConsentOverride { return effectiveConsentOverride }
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let value = try? JSONDecoder().decode(AnalyticsConsent.self, from: data) else {
            return .notRequested
        }
        return value
    }

    public func setConsent(_ consent: AnalyticsConsent) async {
        pendingConsent = consent
        // Granting is fail-closed until durable; revocation takes effect immediately even if disk fails.
        effectiveConsentOverride = consent == .granted ? .notRequested : consent
        do {
            try persist(consent)
            effectiveConsentOverride = consent
            pendingConsent = nil
        } catch {
            // Do not block the alarm path. The in-memory gate remains fail-closed and retryable.
        }
    }

    private func persist(_ consent: AnalyticsConsent) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(consent).write(to: fileURL, options: .atomic)
    }

    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        effectiveConsentOverride = .notRequested
        pendingConsent = .notRequested
        do {
            let existed = FileManager.default.fileExists(atPath: fileURL.path)
            if existed { try FileManager.default.removeItem(at: fileURL) }
            pendingConsent = nil
            return ParticipantDeletionResult(
                participantID: participantID,
                status: .succeeded,
                deletedRecordCount: existed ? 1 : 0
            )
        } catch {
            return ParticipantDeletionResult(
                participantID: participantID,
                status: .failed,
                deletedRecordCount: 0
            )
        }
    }
}

/// 远程产品分析只有在明确同意时发送；所有 sink 错误都静默降级。
public actor ConsentGatedAnalyticsRecorder: AnalyticsRecording, AnalyticsDeleting {
    private let consent: any AnalyticsConsentProviding
    private let sink: any AnalyticsEventSinking

    public init(consent: any AnalyticsConsentProviding, sink: any AnalyticsEventSinking) {
        self.consent = consent
        self.sink = sink
    }

    public func record(_ event: AnalyticsEvent, context: AnalyticsEventContext) async {
        guard await consent.currentConsent() == .granted else { return }
        try? await sink.send(RecordedAnalyticsEvent(event: event, context: context))
    }

    public func deleteLocalAnalyticsData() async -> ParticipantDeletionResult {
        do {
            let count = try await sink.deleteLocalRecords()
            return ParticipantDeletionResult(
                participantID: "dev-b-local-analytics",
                status: .succeeded,
                deletedRecordCount: count
            )
        } catch {
            return ParticipantDeletionResult(
                participantID: "dev-b-local-analytics",
                status: .failed,
                deletedRecordCount: 0
            )
        }
    }
}

public struct NoOpAnalyticsRecorder: AnalyticsRecording {
    public init() {}
    public func record(_ event: AnalyticsEvent, context: AnalyticsEventContext) async {}
}

public struct AnalyticsDeletionParticipant: AppDataDeletionParticipant {
    public let participantID = "dev-b-local-analytics"
    private let analytics: any AnalyticsDeleting

    public init(analytics: any AnalyticsDeleting) { self.analytics = analytics }

    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        await analytics.deleteLocalAnalyticsData()
    }
}
