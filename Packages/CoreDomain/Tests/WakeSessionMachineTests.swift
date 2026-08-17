// CoreDomainTests/WakeSessionMachineTests.swift
// 清醒会话状态机单元测试。
// ✅ 验证状态：已通过。swift test（Swift 6.3.3 / x86_64-unknown-windows-msvc，2026-08-17），0 failures。

import XCTest
import CoreDomain

final class WakeSessionMachineTests: XCTestCase {

    typealias Machine = WakeSessionMachine
    typealias State = WakeSessionState
    typealias Event = WakeSessionEvent

    func testStopThenAwakeThenComplete() {
        var state = State.active
        state = Machine.transition(from: state, on: .alarmStopped)!
        XCTAssertEqual(state, .stoppedPendingCheck)
        state = Machine.transition(from: state, on: .awakeConfirmed)!
        XCTAssertEqual(state, .awakeConfirmed)
        state = Machine.transition(from: state, on: .completed)!
        XCTAssertEqual(state, .completed)
    }

    func testTimeoutLeadsToBackupRingingWhichIsNotADeadEnd() {
        var state = Machine.transition(from: .stoppedPendingCheck, on: .wakeCheckTimedOut)!
        XCTAssertEqual(state, .backupRinging)
        // B1 约束：备用响铃后仍允许确认清醒。
        state = Machine.transition(from: state, on: .awakeConfirmed)!
        XCTAssertEqual(state, .awakeConfirmed)
    }

    func testEscalationPathForImportantDayProtection() {
        let escalated = Machine.transition(from: .backupRinging, on: .escalated)
        XCTAssertEqual(escalated, .escalated)
        XCTAssertEqual(Machine.transition(from: .escalated, on: .completed), .completed)
    }

    func testCancellationIsOnlyAvailableBeforeAwakeConfirmation() {
        for state in [State.active, .stoppedPendingCheck, .backupRinging] {
            XCTAssertEqual(Machine.transition(from: state, on: .cancelled), .cancelled)
        }
        XCTAssertNil(Machine.transition(from: .awakeConfirmed, on: .cancelled))
        XCTAssertNil(Machine.transition(from: .completed, on: .cancelled))
    }

    func testIllegalTransitionsReturnNil() {
        XCTAssertNil(Machine.transition(from: .active, on: .awakeConfirmed))
        XCTAssertNil(Machine.transition(from: .stoppedPendingCheck, on: .completed))
        XCTAssertNil(Machine.transition(from: .completed, on: .alarmStopped))
    }

    // ── 幂等判定（B1 合同：重复命令返回当前状态且无副作用）─────

    func testIdempotentRepeatPairs() {
        XCTAssertTrue(Machine.isIdempotentRepeat(of: .awakeConfirmed, on: .awakeConfirmed))
        XCTAssertTrue(Machine.isIdempotentRepeat(of: .completed, on: .completed))
        XCTAssertTrue(Machine.isIdempotentRepeat(of: .cancelled, on: .cancelled))
        XCTAssertTrue(Machine.isIdempotentRepeat(of: .stoppedPendingCheck, on: .alarmStopped))
    }

    func testNonRepeatPairsAreNotIdempotent() {
        XCTAssertFalse(Machine.isIdempotentRepeat(of: .active, on: .alarmStopped))
        XCTAssertFalse(Machine.isIdempotentRepeat(of: .stoppedPendingCheck, on: .awakeConfirmed))
        XCTAssertFalse(Machine.isIdempotentRepeat(of: .awakeConfirmed, on: .completed))
    }
}
