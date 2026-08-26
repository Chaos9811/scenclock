import CoreDomain
import Foundation

public enum AlarmRecoveryState: String, Codable, Sendable {
    /// 系统闹钟已成功补偿取消；同 commandID 可以安全重试。
    case compensatedFailure
    /// 无法证明系统闹钟已取消；必须先 reconcile，禁止盲目重试。
    case orphanNeedsAttention
}

/// 只保存恢复所需 ID 与时间，不保存日历标题、地点或系统错误原文。
public struct AlarmRecoveryRecord: Hashable, Codable, Sendable {
    public let alarmPlanID: AlarmPlanID
    public let commandID: CommandID
    public let mainAlarmID: MainAlarmID
    public let createdAt: Date
    public let state: AlarmRecoveryState

    public init(
        alarmPlanID: AlarmPlanID,
        commandID: CommandID,
        mainAlarmID: MainAlarmID,
        createdAt: Date,
        state: AlarmRecoveryState
    ) {
        self.alarmPlanID = alarmPlanID
        self.commandID = commandID
        self.mainAlarmID = mainAlarmID
        self.createdAt = createdAt
        self.state = state
    }
}

/// B 侧持久化扩展。CoreDomain 的 AlarmPlanStoring 仍是跨模块公共入口。
public protocol AlarmRuntimeStoring: AlarmPlanStoring {
    func loadAllReceipts() async throws -> [AlarmScheduleReceipt]
    func removePlan(alarmPlanID: AlarmPlanID) async throws
    func deleteAllAlarmRecords() async throws -> Int
}

public protocol AlarmRecoveryStoring: Sendable {
    func storeRecoveryRecord(_ record: AlarmRecoveryRecord) async throws
    func loadRecoveryRecords() async throws -> [AlarmRecoveryRecord]
    func removeRecoveryRecord(commandID: CommandID) async throws
    func deleteAllRecoveryRecords() async throws -> Int
}

public actor InMemoryAlarmRuntimeStore: AlarmRuntimeStoring, AlarmRecoveryStoring {
    private var plans: [AlarmPlanID: AlarmPlan] = [:]
    private var receipts: [AlarmPlanID: AlarmScheduleReceipt] = [:]
    private var recovery: [CommandID: AlarmRecoveryRecord] = [:]

    public init() {}

    public func store(_ plan: AlarmPlan, receipt: AlarmScheduleReceipt) async throws {
        plans[plan.id] = plan
        receipts[plan.id] = receipt
    }

    public func loadPlan(alarmPlanID: AlarmPlanID) async throws -> AlarmPlan? { plans[alarmPlanID] }
    public func loadReceipt(alarmPlanID: AlarmPlanID) async throws -> AlarmScheduleReceipt? { receipts[alarmPlanID] }
    public func loadScheduledPlans() async throws -> [AlarmPlan] { Array(plans.values) }
    public func loadAllReceipts() async throws -> [AlarmScheduleReceipt] { Array(receipts.values) }

    public func removePlan(alarmPlanID: AlarmPlanID) async throws {
        plans.removeValue(forKey: alarmPlanID)
        receipts.removeValue(forKey: alarmPlanID)
    }

    public func deleteAllAlarmRecords() async throws -> Int {
        let count = plans.count
        plans.removeAll()
        receipts.removeAll()
        return count
    }

    public func storeRecoveryRecord(_ record: AlarmRecoveryRecord) async throws {
        recovery[record.commandID] = record
    }

    public func loadRecoveryRecords() async throws -> [AlarmRecoveryRecord] { Array(recovery.values) }
    public func removeRecoveryRecord(commandID: CommandID) async throws { recovery.removeValue(forKey: commandID) }

    public func deleteAllRecoveryRecords() async throws -> Int {
        let count = recovery.count
        recovery.removeAll()
        return count
    }
}

/// 不引入共享 SwiftData schema 的原子 JSON 持久化适配器。
/// CR-002 / ADR-0008 已确认 MVP 继续 A/B 分域持久化；本类型只拥有 B 的 Alarm 数据。
public actor JSONFileAlarmRuntimeStore: AlarmRuntimeStoring, AlarmRecoveryStoring {
    private struct Snapshot: Codable {
        var plans: [String: AlarmPlan] = [:]
        var receipts: [String: AlarmScheduleReceipt] = [:]
        var recovery: [String: AlarmRecoveryRecord] = [:]
    }

    private let fileURL: URL
    private var snapshot = Snapshot()
    private var hasLoaded = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private func loadIfNeeded() throws {
        guard !hasLoaded else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            hasLoaded = true
            return
        }
        let restored = try JSONDecoder().decode(
            Snapshot.self,
            from: Data(contentsOf: fileURL)
        )
        snapshot = restored
        hasLoaded = true
    }

    private func persist(_ next: Snapshot) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(next)
        try data.write(to: fileURL, options: .atomic)
        snapshot = next
    }

    public func store(_ plan: AlarmPlan, receipt: AlarmScheduleReceipt) async throws {
        try loadIfNeeded()
        var next = snapshot
        next.plans[plan.id.rawValue] = plan
        next.receipts[plan.id.rawValue] = receipt
        try persist(next)
    }

    public func loadPlan(alarmPlanID: AlarmPlanID) async throws -> AlarmPlan? {
        try loadIfNeeded()
        return snapshot.plans[alarmPlanID.rawValue]
    }

    public func loadReceipt(alarmPlanID: AlarmPlanID) async throws -> AlarmScheduleReceipt? {
        try loadIfNeeded()
        return snapshot.receipts[alarmPlanID.rawValue]
    }

    public func loadScheduledPlans() async throws -> [AlarmPlan] {
        try loadIfNeeded()
        return snapshot.plans.values.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    public func loadAllReceipts() async throws -> [AlarmScheduleReceipt] {
        try loadIfNeeded()
        return snapshot.receipts.values.sorted { $0.alarmPlanID.rawValue < $1.alarmPlanID.rawValue }
    }

    public func removePlan(alarmPlanID: AlarmPlanID) async throws {
        try loadIfNeeded()
        var next = snapshot
        next.plans.removeValue(forKey: alarmPlanID.rawValue)
        next.receipts.removeValue(forKey: alarmPlanID.rawValue)
        try persist(next)
    }

    public func deleteAllAlarmRecords() async throws -> Int {
        try loadIfNeeded()
        let count = snapshot.plans.count
        var next = snapshot
        next.plans.removeAll()
        next.receipts.removeAll()
        try persist(next)
        return count
    }

    public func storeRecoveryRecord(_ record: AlarmRecoveryRecord) async throws {
        try loadIfNeeded()
        var next = snapshot
        next.recovery[record.commandID.rawValue] = record
        try persist(next)
    }

    public func loadRecoveryRecords() async throws -> [AlarmRecoveryRecord] {
        try loadIfNeeded()
        return snapshot.recovery.values.sorted { $0.createdAt < $1.createdAt }
    }

    public func removeRecoveryRecord(commandID: CommandID) async throws {
        try loadIfNeeded()
        var next = snapshot
        next.recovery.removeValue(forKey: commandID.rawValue)
        try persist(next)
    }

    public func deleteAllRecoveryRecords() async throws -> Int {
        try loadIfNeeded()
        let count = snapshot.recovery.count
        var next = snapshot
        next.recovery.removeAll()
        try persist(next)
        return count
    }
}
