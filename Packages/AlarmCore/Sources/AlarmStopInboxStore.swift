import CoreDomain
import Foundation

/// AlarmKit Stop Intent 交付使用的最小、随机、不含业务内容的事件 ID。
public struct AlarmStopEventID: Hashable, Sendable, Codable, RawRepresentable {
    public let rawValue: String

    public init?(rawValue: String) {
        guard let uuid = UUID(uuidString: rawValue) else { return nil }
        self.rawValue = uuid.uuidString.lowercased()
    }

    public init(uuid: UUID) {
        rawValue = uuid.uuidString.lowercased()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        guard let eventID = AlarmStopEventID(rawValue: value) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid alarm stop event ID"
            )
        }
        self = eventID
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// 系统 Stop 已独立完成后写入 inbox 的最小事实；不携带标签、系统错误或日历内容。
public struct AlarmStopEvent: Hashable, Sendable {
    public let eventID: AlarmStopEventID
    public let commandID: CommandID
    public let mainAlarmID: MainAlarmID
    public let occurredAt: Date

    public init(eventID: AlarmStopEventID, mainAlarmID: MainAlarmID, occurredAt: Date) {
        self.eventID = eventID
        commandID = Self.commandID(for: eventID)
        self.mainAlarmID = mainAlarmID
        self.occurredAt = occurredAt
    }

    public static func commandID(for eventID: AlarmStopEventID) -> CommandID {
        CommandID(rawValue: "alarm-stop:\(eventID.rawValue)")!
    }
}

public enum AlarmStopInboxState: String, Hashable, Sendable, Codable {
    case pending
    case processing
    case processed
    case needsAttention
}

/// 仅允许稳定、非敏感错误码落盘；绝不保存系统错误原文。
public enum AlarmStopInboxErrorCode: String, Hashable, Sendable, Codable {
    case eventPayloadConflict
    case recordIdentityMismatch
    case receiptMissing
    case receiptAmbiguous
    case receiptLookupFailed
    case wakeSessionMissing
    case wakeSessionAmbiguous
    case wakeSessionMismatch
    case wakeSessionLookupFailed
    case wakeStopFailed
    case inboxPersistenceFailed
}

public struct AlarmStopInboxRecord: Hashable, Sendable, Codable {
    public let eventID: AlarmStopEventID
    public let commandID: CommandID
    public let mainAlarmID: MainAlarmID
    public let occurredAt: Date
    public let state: AlarmStopInboxState
    public let attemptCount: Int
    public let lastAttemptAt: Date?
    public let stableErrorCode: AlarmStopInboxErrorCode?

    public init(
        eventID: AlarmStopEventID,
        commandID: CommandID,
        mainAlarmID: MainAlarmID,
        occurredAt: Date,
        state: AlarmStopInboxState,
        attemptCount: Int,
        lastAttemptAt: Date?,
        stableErrorCode: AlarmStopInboxErrorCode?
    ) {
        self.eventID = eventID
        self.commandID = commandID
        self.mainAlarmID = mainAlarmID
        self.occurredAt = occurredAt
        self.state = state
        self.attemptCount = attemptCount
        self.lastAttemptAt = lastAttemptAt
        self.stableErrorCode = stableErrorCode
    }

    private enum CodingKeys: String, CodingKey {
        case eventID
        case commandID
        case mainAlarmID
        case occurredAt
        case state
        case attemptCount
        case lastAttemptAt
        case stableErrorCode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawEventID = try container.decode(String.self, forKey: .eventID)
        let rawCommandID = try container.decode(String.self, forKey: .commandID)
        let rawMainAlarmID = try container.decode(String.self, forKey: .mainAlarmID)
        guard let eventID = AlarmStopEventID(rawValue: rawEventID),
              let commandID = CommandID(rawValue: rawCommandID),
              let mainAlarmID = MainAlarmID(rawValue: rawMainAlarmID) else {
            throw DecodingError.dataCorruptedError(
                forKey: .eventID,
                in: container,
                debugDescription: "Invalid alarm stop record identity"
            )
        }
        let rawState = try container.decode(String.self, forKey: .state)
        let decodedState = AlarmStopInboxState(rawValue: rawState)
        self.init(
            eventID: eventID,
            commandID: commandID,
            mainAlarmID: mainAlarmID,
            occurredAt: try container.decode(Date.self, forKey: .occurredAt),
            state: decodedState ?? .needsAttention,
            attemptCount: try container.decode(Int.self, forKey: .attemptCount),
            lastAttemptAt: try container.decodeIfPresent(Date.self, forKey: .lastAttemptAt),
            stableErrorCode: decodedState == nil
                ? .recordIdentityMismatch
                : try container.decodeIfPresent(
                    AlarmStopInboxErrorCode.self,
                    forKey: .stableErrorCode
                )
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(eventID.rawValue, forKey: .eventID)
        try container.encode(commandID.rawValue, forKey: .commandID)
        try container.encode(mainAlarmID.rawValue, forKey: .mainAlarmID)
        try container.encode(occurredAt, forKey: .occurredAt)
        try container.encode(state, forKey: .state)
        try container.encode(attemptCount, forKey: .attemptCount)
        try container.encodeIfPresent(lastAttemptAt, forKey: .lastAttemptAt)
        try container.encodeIfPresent(stableErrorCode, forKey: .stableErrorCode)
    }
}

public protocol AlarmStopInboxStoring: Sendable {
    func enqueue(_ event: AlarmStopEvent) async throws -> AlarmStopInboxRecord
    func loadRecords() async throws -> [AlarmStopInboxRecord]
    func claim(
        eventID: AlarmStopEventID,
        at: Date,
        processingLease: TimeInterval
    ) async throws -> AlarmStopInboxRecord?
    func markPendingForRetry(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws
    func markProcessed(eventID: AlarmStopEventID, at: Date) async throws
    func markNeedsAttention(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws
    func deleteAllRecords() async throws -> Int
}

private func newRecord(for event: AlarmStopEvent) -> AlarmStopInboxRecord {
    AlarmStopInboxRecord(
        eventID: event.eventID,
        commandID: event.commandID,
        mainAlarmID: event.mainAlarmID,
        occurredAt: event.occurredAt,
        state: .pending,
        attemptCount: 0,
        lastAttemptAt: nil,
        stableErrorCode: nil
    )
}

private func replacing(
    _ record: AlarmStopInboxRecord,
    state: AlarmStopInboxState,
    attemptCount: Int? = nil,
    lastAttemptAt: Date?,
    stableErrorCode: AlarmStopInboxErrorCode?
) -> AlarmStopInboxRecord {
    AlarmStopInboxRecord(
        eventID: record.eventID,
        commandID: record.commandID,
        mainAlarmID: record.mainAlarmID,
        occurredAt: record.occurredAt,
        state: state,
        attemptCount: attemptCount ?? record.attemptCount,
        lastAttemptAt: lastAttemptAt,
        stableErrorCode: stableErrorCode
    )
}

private func upsertedStopEvent(
    _ event: AlarmStopEvent,
    into records: inout [String: AlarmStopInboxRecord]
) -> AlarmStopInboxRecord {
    let key = event.eventID.rawValue
    guard let existing = records[key] else {
        let created = newRecord(for: event)
        records[key] = created
        return created
    }
    guard existing.commandID == event.commandID,
          existing.mainAlarmID == event.mainAlarmID,
          existing.occurredAt == event.occurredAt else {
        let conflicted = replacing(
            existing,
            state: .needsAttention,
            lastAttemptAt: existing.lastAttemptAt,
            stableErrorCode: .eventPayloadConflict
        )
        records[key] = conflicted
        return conflicted
    }
    return existing
}

private func claimed(
    eventID: AlarmStopEventID,
    records: inout [String: AlarmStopInboxRecord],
    at now: Date,
    processingLease: TimeInterval
) -> AlarmStopInboxRecord? {
    let key = eventID.rawValue
    guard let existing = records[key] else { return nil }
    let isExpiredProcessing: Bool
    if existing.state == .processing {
        guard let lastAttemptAt = existing.lastAttemptAt else {
            isExpiredProcessing = true
            return claim(existing, key: key, records: &records, at: now)
        }
        isExpiredProcessing = now.timeIntervalSince(lastAttemptAt) >= max(0, processingLease)
    } else {
        isExpiredProcessing = false
    }
    guard existing.state == .pending || isExpiredProcessing else { return nil }
    return claim(existing, key: key, records: &records, at: now)
}

private func claim(
    _ existing: AlarmStopInboxRecord,
    key: String,
    records: inout [String: AlarmStopInboxRecord],
    at now: Date
) -> AlarmStopInboxRecord? {
    let (nextAttemptCount, overflowed) = existing.attemptCount.addingReportingOverflow(1)
    guard !overflowed else {
        records[key] = replacing(
            existing,
            state: .needsAttention,
            lastAttemptAt: now,
            stableErrorCode: .recordIdentityMismatch
        )
        return nil
    }
    let next = replacing(
        existing,
        state: .processing,
        attemptCount: nextAttemptCount,
        lastAttemptAt: now,
        stableErrorCode: existing.stableErrorCode
    )
    records[key] = next
    return next
}

private func updatedRecord(
    eventID: AlarmStopEventID,
    records: inout [String: AlarmStopInboxRecord],
    state: AlarmStopInboxState,
    at now: Date,
    errorCode: AlarmStopInboxErrorCode?
) throws {
    let key = eventID.rawValue
    guard let existing = records[key] else { throw AppError.alarmPersistenceFailed }
    records[key] = replacing(
        existing,
        state: state,
        lastAttemptAt: now,
        stableErrorCode: errorCode
    )
}

public actor InMemoryAlarmStopInboxStore: AlarmStopInboxStoring {
    private var records: [String: AlarmStopInboxRecord] = [:]

    public init() {}

    public func enqueue(_ event: AlarmStopEvent) async throws -> AlarmStopInboxRecord {
        upsertedStopEvent(event, into: &records)
    }

    public func loadRecords() async throws -> [AlarmStopInboxRecord] {
        sortedRecords(records)
    }

    public func claim(
        eventID: AlarmStopEventID,
        at: Date,
        processingLease: TimeInterval
    ) async throws -> AlarmStopInboxRecord? {
        claimed(eventID: eventID, records: &records, at: at, processingLease: processingLease)
    }

    public func markPendingForRetry(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        try updatedRecord(
            eventID: eventID,
            records: &records,
            state: .pending,
            at: at,
            errorCode: errorCode
        )
    }

    public func markProcessed(eventID: AlarmStopEventID, at: Date) async throws {
        try updatedRecord(
            eventID: eventID,
            records: &records,
            state: .processed,
            at: at,
            errorCode: nil
        )
    }

    public func markNeedsAttention(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        try updatedRecord(
            eventID: eventID,
            records: &records,
            state: .needsAttention,
            at: at,
            errorCode: errorCode
        )
    }

    public func deleteAllRecords() async throws -> Int {
        let count = records.count
        records.removeAll()
        return count
    }
}

private struct AlarmStopInboxSnapshotV1: Hashable, Codable {
    let schemaVersion: Int
    var records: [String: AlarmStopInboxRecord]

    init(records: [String: AlarmStopInboxRecord] = [:]) {
        schemaVersion = 1
        self.records = records
    }
}

private func sortedRecords(
    _ records: [String: AlarmStopInboxRecord]
) -> [AlarmStopInboxRecord] {
    records.values.sorted {
        if $0.occurredAt == $1.occurredAt {
            return $0.eventID.rawValue < $1.eventID.rawValue
        }
        return $0.occurredAt < $1.occurredAt
    }
}

/// CR-006 批准的独立 Schema；不读写 alarm-runtime.json / wake-session-runtime.json。
public actor JSONFileAlarmStopInboxStore: AlarmStopInboxStoring {
    private let fileURL: URL
    private var snapshot = AlarmStopInboxSnapshotV1()
    private var hasLoaded = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private func validated(_ decoded: AlarmStopInboxSnapshotV1) throws -> AlarmStopInboxSnapshotV1 {
        guard decoded.schemaVersion == 1 else { throw AppError.alarmPersistenceFailed }
        var records = decoded.records
        for (key, record) in decoded.records {
            let identityMatches = key == record.eventID.rawValue
                && record.commandID == AlarmStopEvent.commandID(for: record.eventID)
                && record.attemptCount >= 0
                && record.attemptCount < Int.max
            guard identityMatches else {
                records[key] = replacing(
                    record,
                    state: .needsAttention,
                    lastAttemptAt: record.lastAttemptAt,
                    stableErrorCode: .recordIdentityMismatch
                )
                continue
            }
        }
        return AlarmStopInboxSnapshotV1(records: records)
    }

    private func loadIfNeeded() throws {
        guard !hasLoaded else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            hasLoaded = true
            return
        }
        let decoded = try JSONDecoder().decode(
            AlarmStopInboxSnapshotV1.self,
            from: Data(contentsOf: fileURL)
        )
        snapshot = try validated(decoded)
        hasLoaded = true
    }

    private func persist(_ next: AlarmStopInboxSnapshotV1) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(next)
        let temporaryURL = directory.appendingPathComponent(
            ".alarm-stop-inbox-v1-\(UUID().uuidString).tmp"
        )
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        try data.write(to: temporaryURL, options: .atomic)
        let staged = try validated(JSONDecoder().decode(
            AlarmStopInboxSnapshotV1.self,
            from: Data(contentsOf: temporaryURL)
        ))
        guard staged == next else { throw AppError.alarmPersistenceFailed }

        try data.write(to: fileURL, options: .atomic)
        let verified = try validated(JSONDecoder().decode(
            AlarmStopInboxSnapshotV1.self,
            from: Data(contentsOf: fileURL)
        ))
        guard verified == next else { throw AppError.alarmPersistenceFailed }
        snapshot = verified
    }

    public func enqueue(_ event: AlarmStopEvent) async throws -> AlarmStopInboxRecord {
        try loadIfNeeded()
        var next = snapshot
        let record = upsertedStopEvent(event, into: &next.records)
        if next != snapshot { try persist(next) }
        return record
    }

    public func loadRecords() async throws -> [AlarmStopInboxRecord] {
        try loadIfNeeded()
        return sortedRecords(snapshot.records)
    }

    public func claim(
        eventID: AlarmStopEventID,
        at: Date,
        processingLease: TimeInterval
    ) async throws -> AlarmStopInboxRecord? {
        try loadIfNeeded()
        var next = snapshot
        let record = claimed(
            eventID: eventID,
            records: &next.records,
            at: at,
            processingLease: processingLease
        )
        if next != snapshot { try persist(next) }
        return record
    }

    public func markPendingForRetry(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        try loadIfNeeded()
        var next = snapshot
        try updatedRecord(
            eventID: eventID,
            records: &next.records,
            state: .pending,
            at: at,
            errorCode: errorCode
        )
        try persist(next)
    }

    public func markProcessed(eventID: AlarmStopEventID, at: Date) async throws {
        try loadIfNeeded()
        var next = snapshot
        try updatedRecord(
            eventID: eventID,
            records: &next.records,
            state: .processed,
            at: at,
            errorCode: nil
        )
        try persist(next)
    }

    public func markNeedsAttention(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        try loadIfNeeded()
        var next = snapshot
        try updatedRecord(
            eventID: eventID,
            records: &next.records,
            state: .needsAttention,
            at: at,
            errorCode: errorCode
        )
        try persist(next)
    }

    public func deleteAllRecords() async throws -> Int {
        try loadIfNeeded()
        let count = snapshot.records.count
        try persist(AlarmStopInboxSnapshotV1())
        return count
    }
}

public enum AlarmReceiptResolution: Hashable, Sendable {
    case missing
    case unique(AlarmScheduleReceipt)
    case ambiguous
}

public protocol AlarmReceiptResolving: Sendable {
    func resolveReceipt(mainAlarmID: MainAlarmID) async throws -> AlarmReceiptResolution
}

public struct AlarmRuntimeReceiptResolver: AlarmReceiptResolving {
    private let store: any AlarmRuntimeStoring

    public init(store: any AlarmRuntimeStoring) {
        self.store = store
    }

    public func resolveReceipt(mainAlarmID: MainAlarmID) async throws -> AlarmReceiptResolution {
        let matches = try await store.loadAllReceipts().filter { $0.mainAlarmID == mainAlarmID }
        switch matches.count {
        case 0: return .missing
        case 1: return .unique(matches[0])
        default: return .ambiguous
        }
    }
}

public struct AlarmStopInboxDeletionParticipant: AppDataDeletionParticipant {
    public static let id = "dev-b-alarm-stop-inbox"
    public let participantID = id
    private let store: any AlarmStopInboxStoring

    public init(store: any AlarmStopInboxStoring) {
        self.store = store
    }

    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        do {
            let count = try await store.deleteAllRecords()
            return ParticipantDeletionResult(
                participantID: participantID,
                status: .succeeded,
                deletedRecordCount: count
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
