// CoreDomainTests/DomainValueTests.swift
// 领域值类型与错误目录的语义测试（Minutes / AutoAdvancePolicy / AppError 属性）。
// ✅ 验证状态：已通过。swift test（Swift 6.3.3 / x86_64-unknown-windows-msvc，2026-08-17），0 failures。

import XCTest
import CoreDomain
import TestSupport

final class DomainValueTests: XCTestCase {

    // ── Minutes：非法时长必须拒绝（A2/A6）──────────────────

    func testMinutesRejectsNegativeAndOutOfRange() {
        XCTAssertNil(Minutes(-1))
        XCTAssertNil(Minutes(24 * 60 + 1))
        XCTAssertNotNil(Minutes(0))
        XCTAssertNotNil(Minutes(24 * 60))
    }

    func testMinutesOrderingAndSeconds() {
        XCTAssertTrue(Minutes(10)! < Minutes(30)!)
        XCTAssertEqual(Minutes(5)!.seconds, 300)
    }

    // ── AutoAdvancePolicy：默认关闭、只提前不延后 ───────────

    func testAutoAdvanceIsDisabledByDefault() {
        XCTAssertFalse(AutoAdvancePolicy().isEnabled)
        XCTAssertFalse(AutoAdvancePolicy.disabled.allowsAdvance(of: Minutes(10)!))
    }

    func testEnabledPolicyOnlyAllowsBoundedAdvance() {
        let policy = AutoAdvancePolicy(isEnabled: true, maximumAdvance: Minutes(30)!)
        XCTAssertFalse(policy.allowsAdvance(of: .zero))          // 0 不是提前
        XCTAssertTrue(policy.allowsAdvance(of: Minutes(30)!))    // 边界允许
        XCTAssertFalse(policy.allowsAdvance(of: Minutes(31)!))   // 超界拒绝
    }

    // ── AppError：重试与闹钟保护语义（Contracts/ErrorCatalog.md）

    func testRetryableWithSameCommandOnlyForTransientAlarmFailures() {
        XCTAssertTrue(AppError.alarmPermissionDenied.isRetryableWithSameCommand)
        XCTAssertTrue(AppError.alarmSchedulingFailed.isRetryableWithSameCommand)
        XCTAssertTrue(AppError.alarmPersistenceFailed.isRetryableWithSameCommand)
        XCTAssertFalse(AppError.alarmUnsupportedSystem.isRetryableWithSameCommand)
        XCTAssertFalse(AppError.alarmOrphanNeedsAttention.isRetryableWithSameCommand)
        XCTAssertFalse(
            AppError.alarmPlanAlreadyScheduled(AlarmPlanID(rawValue: "p")!)
                .isRetryableWithSameCommand)
    }

    func testCalendarAndWeatherErrorsMustNotCancelScheduledAlarm() {
        let protected: [AppError] = [
            .calendarReadFailed,
            .calendarSourceVanished(CalendarSourceID(rawValue: "s")!),
            .calendarAccessDenied,
            .weatherUnavailable,
            .locationDenied,
        ]
        for error in protected {
            XCTAssertTrue(error.mustNotCancelScheduledAlarm, "\(error) 不得破坏已排程闹钟")
        }
        XCTAssertFalse(AppError.alarmSchedulingFailed.mustNotCancelScheduledAlarm)
    }

    // ── AlarmScheduleReceipt：一致性断言 ─────────────────────

    func testReceiptConsistencyRequiresScheduledState() {
        let receipt = AlarmScheduleReceipt(
            alarmPlanID: AlarmPlanID(rawValue: "p")!,
            mainAlarmID: MainAlarmID(rawValue: "m")!,
            commandID: CommandID(rawValue: "c")!,
            scheduledAt: DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 30),
            state: .scheduled,
            didFallBackToSystemDefaultSound: false,
            wakeCheck: .notApplicable,
            protectionLocalActive: false,
            protectionRemoteCompanion: .notImplementedInMVP
        )
        XCTAssertTrue(receipt.isConsistent)
    }

    // ── Fixtures：确定性（两次构造结果相同，绝不使用 Date.now）

    func testFixturesAreDeterministic() {
        XCTAssertEqual(DomainFixtures.makeAlarmPlan(), DomainFixtures.makeAlarmPlan())
        XCTAssertEqual(DomainFixtures.makeWakeSession(), DomainFixtures.makeWakeSession())
    }
}
