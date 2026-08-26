import AlarmCore
import CoreDomain
import Foundation
import TestSupport
import XCTest

final class AlarmRuntimeStoreTests: XCTestCase {
    private func makeReceipt(for plan: AlarmPlan) -> AlarmScheduleReceipt {
        AlarmScheduleReceipt(
            alarmPlanID: plan.id,
            mainAlarmID: MainAlarmID(rawValue: "alarm-runtime-retry-main")!,
            commandID: CommandID(rawValue: "alarm-runtime-retry-command")!,
            scheduledAt: DomainFixtures.date(
                year: 2026,
                month: 8,
                day: 17,
                hour: 21,
                minute: 0
            ),
            state: .scheduled,
            didFallBackToSystemDefaultSound: false,
            wakeCheck: .notApplicable,
            protectionLocalActive: false,
            protectionRemoteCompanion: .notImplementedInMVP
        )
    }

    private func makeValidSnapshot(
        in directory: URL,
        plan: AlarmPlan,
        receipt: AlarmScheduleReceipt
    ) async throws -> Data {
        let seedURL = directory.appendingPathComponent("valid-alarm-runtime.json")
        let seedStore = JSONFileAlarmRuntimeStore(fileURL: seedURL)
        try await seedStore.store(plan, receipt: receipt)
        return try Data(contentsOf: seedURL)
    }

    func testDecodeFailureCanRetryAfterRepairUsingSameStoreInstance() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AlarmRuntimeDecodeRetry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("alarm-runtime.json")
        let plan = DomainFixtures.makeAlarmPlan()
        let receipt = makeReceipt(for: plan)
        let validSnapshot = try await makeValidSnapshot(
            in: directory,
            plan: plan,
            receipt: receipt
        )
        try Data("not-json".utf8).write(to: fileURL)
        let store = JSONFileAlarmRuntimeStore(fileURL: fileURL)

        do {
            _ = try await store.loadReceipt(alarmPlanID: plan.id)
            XCTFail("invalid JSON must fail instead of being cached as an empty snapshot")
        } catch {
            XCTAssertTrue(error is DecodingError)
        }

        try validSnapshot.write(to: fileURL, options: .atomic)

        let restored = try await store.loadReceipt(alarmPlanID: plan.id)
        XCTAssertEqual(restored, receipt)
    }

    func testReadFailureCanRetryAfterRepairUsingSameStoreInstance() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AlarmRuntimeReadRetry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("alarm-runtime.json")
        let plan = DomainFixtures.makeAlarmPlan()
        let receipt = makeReceipt(for: plan)
        let validSnapshot = try await makeValidSnapshot(
            in: directory,
            plan: plan,
            receipt: receipt
        )
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
        let store = JSONFileAlarmRuntimeStore(fileURL: fileURL)

        do {
            _ = try await store.loadReceipt(alarmPlanID: plan.id)
            XCTFail("a directory at the snapshot path must surface a read failure")
        } catch {
            XCTAssertFalse(error is AppError)
        }

        try FileManager.default.removeItem(at: fileURL)
        try validSnapshot.write(to: fileURL, options: .atomic)

        let restored = try await store.loadReceipt(alarmPlanID: plan.id)
        XCTAssertEqual(restored, receipt)
    }
}
