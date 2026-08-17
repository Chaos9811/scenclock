// ContractTests/AlarmPlanCommandingContractTests.swift
// AlarmPlanCommanding 合同测试（A0 冻结基准，Gate 2 出口验收件）。
// 依据 Contracts/InterfaceContracts.md §2 的 8 条合同。
//
// 结构说明：
// - AlarmPlanCommandingContractTests 是抽象套件，只依赖协议语义，
//   任何实现（Fake 或 B1 的真实 AlarmKit 适配器）都必须通过；
// - B1 接入方式：新建子类并覆写 makeSubject() 返回真实实现（附故障注入手段）。
//
// ⚠️→✅ 验证状态：Fake 基准套件已通过（swift test，Swift 6.3.3 / windows-msvc，2026-08-17）。
// 抽象基类 5 用例在未覆写时自动跳过（XCTSkip），B1 接入真实实现后同一套件在 macOS 复验。

import XCTest
import CoreDomain
import TestSupport

// MARK: - 抽象合同套件（实现无关）
//
// 注意：XCTest 会直接实例化并执行本基类。未覆写 makeSubject() 时所有用例
// 自动跳过（而非 fatalError）；真实验证以子类套件为准。

open class AlarmPlanCommandingContractTests: XCTestCase {

    /// 被测实现。子类必须覆写。每次调用返回全新、隔离的实例。
    /// 返回 nil 表示未覆写：基类直接运行时全部用例跳过。
    open func makeSubject() -> (any AlarmPlanCommanding)? {
        nil
    }

    private func makeRequiredSubject() throws -> any AlarmPlanCommanding {
        guard let subject = makeSubject() else {
            throw XCTSkip("抽象基类：子类必须覆写 makeSubject()")
        }
        return subject
    }

    /// 合同 1：成功排程必须返回一致回执（state == .scheduled）。
    open func testSuccessReturnsConsistentReceipt() async throws {
        let subject = try makeRequiredSubject()
        let plan = DomainFixtures.makeAlarmPlan()
        let commandID = CommandID(rawValue: "contract-cmd-1")!

        let receipt = try await subject.confirmAndSchedule(plan, commandID: commandID)

        XCTAssertEqual(receipt.state, .scheduled)
        XCTAssertTrue(receipt.isConsistent)
        XCTAssertEqual(receipt.alarmPlanID, plan.id)
        XCTAssertEqual(receipt.commandID, commandID)
        // MVP 远程伴侣必须如实报告未实现，不得伪装已通知联系人。
        XCTAssertEqual(receipt.protectionRemoteCompanion, .notImplementedInMVP)
    }

    /// 合同 2：同 commandID 重试幂等——返回同一回执，不产生重复闹钟。
    open func testRetryWithSameCommandIDIsIdempotent() async throws {
        let subject = try makeRequiredSubject()
        let plan = DomainFixtures.makeAlarmPlan()
        let commandID = CommandID(rawValue: "contract-cmd-retry")!

        let first = try await subject.confirmAndSchedule(plan, commandID: commandID)
        let second = try await subject.confirmAndSchedule(plan, commandID: commandID)

        XCTAssertEqual(first, second, "同 commandID 重试必须返回同一回执")
    }

    /// 合同 3：已排程计划收到新 commandID 必须抛 alarmPlanAlreadyScheduled（重复确认保护）。
    open func testNewCommandIDOnScheduledPlanIsRejected() async throws {
        let subject = try makeRequiredSubject()
        let plan = DomainFixtures.makeAlarmPlan()

        _ = try await subject.confirmAndSchedule(plan, commandID: CommandID(rawValue: "contract-cmd-first")!)

        do {
            _ = try await subject.confirmAndSchedule(plan, commandID: CommandID(rawValue: "contract-cmd-second")!)
            XCTFail("已排程计划不得接受新 commandID")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmPlanAlreadyScheduled(plan.id))
        }
    }

    /// 合同 3b：重复确认保护只按 AlarmPlanID 判定，不同计划互不影响。
    open func testDifferentPlansScheduleIndependently() async throws {
        let subject = try makeRequiredSubject()
        let planA = DomainFixtures.makeAlarmPlan(id: AlarmPlanID(rawValue: "contract-plan-a")!)
        let planB = DomainFixtures.makeAlarmPlan(id: AlarmPlanID(rawValue: "contract-plan-b")!)

        let receiptA = try await subject.confirmAndSchedule(planA, commandID: CommandID(rawValue: "contract-cmd-a")!)
        let receiptB = try await subject.confirmAndSchedule(planB, commandID: CommandID(rawValue: "contract-cmd-b")!)

        XCTAssertEqual(receiptA.alarmPlanID, planA.id)
        XCTAssertEqual(receiptB.alarmPlanID, planB.id)
        XCTAssertNotEqual(receiptA.mainAlarmID, receiptB.mainAlarmID, "不同计划必须得到不同的系统闹钟引用")
    }

    /// 合同 7：Wake Check 状态如实报告（flag 默认关闭 → behindFeatureFlagDisabled）。
    open func testWakeCheckReportsFeatureFlagState() async throws {
        let subject = try makeRequiredSubject()
        let planWithCheck = DomainFixtures.makeAlarmPlan(wakeCheckPolicy: .singleCheck)
        let receipt = try await subject.confirmAndSchedule(planWithCheck, commandID: CommandID(rawValue: "contract-cmd-wc")!)
        XCTAssertEqual(receipt.wakeCheck, .behindFeatureFlagDisabled)

        let subject2 = try makeRequiredSubject()
        let planWithoutCheck = DomainFixtures.makeAlarmPlan(wakeCheckPolicy: .disabled)
        let receipt2 = try await subject2.confirmAndSchedule(planWithoutCheck, commandID: CommandID(rawValue: "contract-cmd-nowc")!)
        XCTAssertEqual(receipt2.wakeCheck, .notApplicable)
    }
}

// MARK: - Fake 基准：TestSupport.FakeAlarmPlanCommanding 必须满足全部合同

final class FakeAlarmPlanCommandingContractTests: AlarmPlanCommandingContractTests {

    private static let scheduleInstant = DomainFixtures.date(
        year: 2026, month: 8, day: 17, hour: 21, minute: 30)

    override func makeSubject() -> (any AlarmPlanCommanding)? {
        FakeAlarmPlanCommanding(clock: FixedClock(Self.scheduleInstant))
    }

    override func testSuccessReturnsConsistentReceipt() async throws {
        try await super.testSuccessReturnsConsistentReceipt()
        // Fake 特有断言：scheduledAt 必须来自注入时钟（绝不 Date.now）。
        let subject = FakeAlarmPlanCommanding(clock: FixedClock(Self.scheduleInstant))
        let receipt = try await subject.confirmAndSchedule(
            DomainFixtures.makeAlarmPlan(), commandID: CommandID(rawValue: "contract-cmd-clock")!)
        XCTAssertEqual(receipt.scheduledAt, Self.scheduleInstant)
    }

    // ── 合同 4/5：失败语义（故障注入基准；B1 真实实现需以等价手段复现）──

    func testPermissionDeniedThrowsRetryableAppError() async {
        let subject = FakeAlarmPlanCommanding(
            clock: FixedClock(Self.scheduleInstant), failureMode: .permissionDenied)
        do {
            _ = try await subject.confirmAndSchedule(
                DomainFixtures.makeAlarmPlan(), commandID: CommandID(rawValue: "contract-cmd-perm")!)
            XCTFail("权限被拒必须抛错，不得返回假成功")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmPermissionDenied)
            XCTAssertTrue(error.isRetryableWithSameCommand)
        } catch {
            XCTFail("必须抛 AppError，实际：\(error)")
        }
    }

    func testSchedulingAndPersistenceFailuresThrowAppError() async throws {
        for (mode, expected) in [
            (FakeAlarmPlanCommanding.FailureMode.schedulingFailed, AppError.alarmSchedulingFailed),
            (.persistenceFailed, AppError.alarmPersistenceFailed),
            (.unsupportedSystem, AppError.alarmUnsupportedSystem),
        ] {
            let subject = FakeAlarmPlanCommanding(
                clock: FixedClock(Self.scheduleInstant), failureMode: mode)
            do {
                _ = try await subject.confirmAndSchedule(
                    DomainFixtures.makeAlarmPlan(),
                    commandID: CommandID(rawValue: "contract-cmd-fail-\(mode)")!)
                XCTFail("\(mode) 必须抛错")
            } catch let error as AppError {
                XCTAssertEqual(error, expected)
            }
        }
    }

    /// 合同 4b：失败不得留下半成品“已排程”痕迹（同 commandID 可安全重试）。
    func testFailureLeavesNoScheduledTraceSoRetryCanSucceed() async throws {
        let subject = FakeAlarmPlanCommanding(
            clock: FixedClock(Self.scheduleInstant), failureMode: .schedulingFailed)
        let plan = DomainFixtures.makeAlarmPlan()
        let commandID = CommandID(rawValue: "contract-cmd-retry-after-fail")!

        _ = try? await subject.confirmAndSchedule(plan, commandID: commandID)
        await subject.setFailureMode(.none) // 具体类型：故障解除后同 commandID 可重试

        let receipt = try await subject.confirmAndSchedule(plan, commandID: commandID)
        XCTAssertEqual(receipt.state, .scheduled, "可重试失败后，同 commandID 重试必须成功")
    }

    // ── 合同 6：声音回退——排程仍成功，但必须如实标记 ──────────

    func testUnavailableSoundFallsBackToSystemDefaultWithoutFailing() async throws {
        let subject = FakeAlarmPlanCommanding(
            clock: FixedClock(Self.scheduleInstant), soundPresetUnavailable: true)
        let plan = DomainFixtures.makeAlarmPlan(soundPreset: .importantDay)

        let receipt = try await subject.confirmAndSchedule(plan, commandID: CommandID(rawValue: "contract-cmd-sound")!)
        XCTAssertEqual(receipt.state, .scheduled, "声音回退不得导致排程失败")
        XCTAssertTrue(receipt.didFallBackToSystemDefaultSound, "必须如实标记已回退系统默认声音")
    }

    func testSystemDefaultPresetNeverMarksFallback() async throws {
        let subject = FakeAlarmPlanCommanding(
            clock: FixedClock(Self.scheduleInstant), soundPresetUnavailable: true)
        let plan = DomainFixtures.makeAlarmPlan(soundPreset: .systemDefault)

        let receipt = try await subject.confirmAndSchedule(plan, commandID: CommandID(rawValue: "contract-cmd-sound-sys")!)
        XCTAssertFalse(receipt.didFallBackToSystemDefaultSound)
    }

    // ── 幂等核验：重试不产生重复闹钟 ─────────────────────────

    func testRetryDoesNotCreateDuplicateAlarms() async throws {
        let subject = FakeAlarmPlanCommanding(clock: FixedClock(Self.scheduleInstant))
        let plan = DomainFixtures.makeAlarmPlan()
        let commandID = CommandID(rawValue: "contract-cmd-dup")!

        _ = try await subject.confirmAndSchedule(plan, commandID: commandID)
        _ = try await subject.confirmAndSchedule(plan, commandID: commandID)
        _ = try await subject.confirmAndSchedule(plan, commandID: commandID)

        let distinct = await subject.distinctScheduledPlanCount
        XCTAssertEqual(distinct, 1, "同 commandID 重试不得创建重复闹钟")
    }
}
