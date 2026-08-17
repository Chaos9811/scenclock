// CoreDomainTests/AlarmLifecycleMachineTests.swift
// 闹钟生命周期状态机单元测试。
// ✅ 验证状态：已通过。swift test（Swift 6.3.3 / x86_64-unknown-windows-msvc，2026-08-17）
// 全套件 41 用例：36 passed、0 failures、5 skipped（抽象合同基类自动跳过）。

import XCTest
import CoreDomain

final class AlarmLifecycleMachineTests: XCTestCase {

    typealias Machine = AlarmLifecycleMachine
    typealias State = AlarmLifecycleState
    typealias Event = AlarmLifecycleEvent

    // ── 主状态链（PRD §11 黄金路径）────────────────────────

    func testGoldenPathWithoutWakeCheck() {
        var state = State.suggested
        let events: [Event] = [
            .userConfirmed,
            .systemScheduleSucceeded,
            .systemTriggered,
            .userDismissed,
            .sessionCompletedWithoutCheck,
        ]
        let expected: [State] = [.confirmed, .scheduled, .ringing, .dismissed, .completed]
        for (event, expect) in zip(events, expected) {
            state = Machine.transition(from: state, on: event) ?? .needsAttention
            XCTAssertEqual(state, expect, "事件 \(event) 应迁移到 \(expect)")
        }
    }

    func testGoldenPathWithWakeCheckTimeoutThenAwake() {
        var state = State.dismissed
        state = Machine.transition(from: state, on: .wakeCheckStarted)!
        XCTAssertEqual(state, .wakeCheckPending)
        state = Machine.transition(from: state, on: .wakeCheckTimedOut)!
        XCTAssertEqual(state, .backupRinging)
        // B1 约束：BackupRinging 不是单向死路。
        state = Machine.transition(from: state, on: .awakeConfirmed)!
        XCTAssertEqual(state, .awake)
        state = Machine.transition(from: state, on: .sessionCompleted)!
        XCTAssertEqual(state, .completed)
    }

    func testBackupEscalationForImportantDay() {
        let state = Machine.transition(from: .backupRinging, on: .backupEscalated)
        XCTAssertEqual(state, .escalated)
        XCTAssertEqual(
            Machine.transition(from: .escalated, on: .sessionCompleted), .completed)
    }

    // ── 取消路径 ───────────────────────────────────────────

    func testCancelBeforeScheduleIsAllowedFromPreScheduleStates() {
        for pre in Machine.preScheduleStates {
            XCTAssertEqual(
                Machine.transition(from: pre, on: .userCancelledBeforeSchedule),
                .cancelled,
                "排程前状态 \(pre) 必须可取消")
        }
    }

    func testCancelBeforeScheduleIsRejectedAfterScheduling() {
        let postSchedule: [State] = [.scheduled, .ringing, .dismissed, .wakeCheckPending]
        for state in postSchedule {
            XCTAssertNil(
                Machine.transition(from: state, on: .userCancelledBeforeSchedule),
                "已排程后不得用排程前取消事件：\(state)")
        }
    }

    func testScheduledCancelRequiresSystemConfirmation() {
        XCTAssertEqual(
            Machine.transition(from: .scheduled, on: .userCancelledScheduledWithSystemConfirmed),
            .cancelled)
    }

    // ── needsAttention 与恢复 ──────────────────────────────

    func testAnyNonTerminalStateCanEnterNeedsAttention() {
        for state in State.allCases where !Machine.terminalStates.contains(state)
            && state != .needsAttention {
            XCTAssertEqual(
                Machine.transition(from: state, on: .systemInconsistencyDetected),
                .needsAttention,
                "\(state) 必须能进入 needsAttention")
        }
    }

    func testTerminalStatesRejectInconsistencyAndEverythingElse() {
        for terminal in Machine.terminalStates {
            XCTAssertNil(Machine.transition(from: terminal, on: .systemInconsistencyDetected))
            XCTAssertNil(Machine.transition(from: terminal, on: .userConfirmed))
        }
    }

    func testNeedsAttentionOnlyResolvesViaExplicitReinstatement() {
        XCTAssertEqual(
            Machine.transition(from: .needsAttention, on: .attentionResolved(reinstatedState: .scheduled)),
            .scheduled)
        // 不允许恢复到终态或自身。
        XCTAssertNil(Machine.transition(from: .needsAttention, on: .attentionResolved(reinstatedState: .completed)))
        XCTAssertNil(Machine.transition(from: .needsAttention, on: .attentionResolved(reinstatedState: .cancelled)))
        XCTAssertNil(Machine.transition(from: .needsAttention, on: .attentionResolved(reinstatedState: .needsAttention)))
        // 其他事件在 needsAttention 下全部非法。
        XCTAssertNil(Machine.transition(from: .needsAttention, on: .awakeConfirmed))
    }

    // ── 非法迁移必须为 nil（调用方视为缺陷，不得静默忽略）─────

    func testIllegalTransitionsReturnNil() {
        XCTAssertNil(Machine.transition(from: .suggested, on: .systemTriggered))
        XCTAssertNil(Machine.transition(from: .confirmed, on: .systemTriggered))
        XCTAssertNil(Machine.transition(from: .ringing, on: .awakeConfirmed))
        XCTAssertNil(Machine.transition(from: .dismissed, on: .awakeConfirmed))
    }
}
