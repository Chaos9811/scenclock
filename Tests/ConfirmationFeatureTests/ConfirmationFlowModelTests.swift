// Tests/ConfirmationFeatureTests | Owner: 开发者 A（A4）
// 确认流程测试（Prompt A4 Mock 流程与 Handoff acceptance）：
// 手动/日历计划 -> MorningPlan -> 确认 -> Fake Receipt -> 成功状态；
// 幂等重试复用 CommandID、草稿变化换新 CommandID、重复确认保护、
// orphan/needsAttention 阻断、草稿调整重算时刻、模板保存。

import XCTest
import CoreDomain
import PlanningCore
import TestSupport
@testable import ConfirmationFeature

/// 记录收到的 AlarmPlan 供断言；可注入 AppError。
private actor RecordingCommanding: AlarmPlanCommanding {
    var receivedPlans: [AlarmPlan] = []
    var receivedCommandIDs: [CommandID] = []
    var errorToThrow: AppError?

    func setError(_ error: AppError?) { errorToThrow = error }

    func confirmAndSchedule(_ plan: AlarmPlan, commandID: CommandID) async throws -> AlarmScheduleReceipt {
        receivedPlans.append(plan)
        receivedCommandIDs.append(commandID)
        if let errorToThrow { throw errorToThrow }
        return AlarmScheduleReceipt(
            alarmPlanID: plan.id,
            mainAlarmID: MainAlarmID(rawValue: "stub-main-\(plan.id.rawValue)")!,
            commandID: commandID,
            scheduledAt: plan.confirmedAt,
            state: .scheduled,
            didFallBackToSystemDefaultSound: false,
            wakeCheck: plan.wakeCheckPolicy == .singleCheck ? .behindFeatureFlagDisabled : .notApplicable,
            protectionLocalActive: plan.importantDayProtection.localProtectionIsActive,
            protectionRemoteCompanion: .notImplementedInMVP
        )
    }
}

final class ConfirmationFlowModelTests: XCTestCase {

    private let clock = FixedClock(DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 30))

    private func makeDraft(protectionEnabled: Bool = false) -> ConfirmationDraft {
        ConfirmationDraft(
            source: DomainFixtures.makeMorningPlan(),
            protectionEnabled: protectionEnabled
        )
    }

    private func makeModel(
        commanding: any AlarmPlanCommanding,
        templates: any MorningTemplateStoring = InMemoryMorningTemplateStore()
    ) -> ConfirmationFlowModel {
        ConfirmationFlowModel(commanding: commanding, templates: templates, clock: clock)
    }

    // MARK: - Mock 黄金路径

    func test_golden_path_confirm_success_shows_scheduled_only_after_receipt() async throws {
        let commanding = FakeAlarmPlanCommanding(clock: clock)
        let model = makeModel(commanding: commanding)

        let initialPhase = await model.phase
        XCTAssertEqual(initialPhase, .reviewing)

        let phase = await model.confirm(makeDraft())
        guard case .scheduled(let receipt) = phase else {
            return XCTFail("黄金路径应排程成功，实际：\(phase)")
        }
        XCTAssertEqual(receipt.state, .scheduled, "只有 Receipt(state==.scheduled) 才允许显示已设置")
        XCTAssertTrue(receipt.isConsistent)
        XCTAssertEqual(receipt.alarmPlanID, DomainFixtures.makeMorningPlan().id)
        let count = await commanding.distinctScheduledPlanCount
        XCTAssertEqual(count, 1)
    }

    func test_confirmed_at_uses_injected_clock_not_date_now() async throws {
        let commanding = RecordingCommanding()
        let model = makeModel(commanding: commanding)
        _ = await model.confirm(makeDraft())
        let plans = await commanding.receivedPlans
        XCTAssertEqual(plans.first?.confirmedAt, clock.now())
    }

    // MARK: - 幂等与重试

    func test_retry_after_transient_failure_reuses_same_command_id() async throws {
        let commanding = FakeAlarmPlanCommanding(clock: clock, failureMode: .schedulingFailed)
        let model = makeModel(commanding: commanding)
        let draft = makeDraft()

        let failedPhase = await model.confirm(draft)
        XCTAssertEqual(failedPhase, .failed(.schedulingFailed))

        await commanding.setFailureMode(.none)
        let retried = await model.retry()
        guard case .scheduled(let receipt) = retried else {
            return XCTFail("重试应成功，实际：\(retried)")
        }
        let commands = await commanding.commands
        XCTAssertEqual(commands.count, 2)
        XCTAssertEqual(commands[0].commandID, commands[1].commandID, "可重试失败必须复用同一 CommandID")
        let count = await commanding.distinctScheduledPlanCount
        XCTAssertEqual(count, 1, "幂等重试不得创建重复闹钟")
        XCTAssertEqual(receipt.commandID, commands[0].commandID)
    }

    func test_permission_denied_is_retryable_until_granted() async throws {
        let commanding = FakeAlarmPlanCommanding(clock: clock, failureMode: .permissionDenied)
        let model = makeModel(commanding: commanding)
        let draft = makeDraft()

        let denied = await model.confirm(draft)
        XCTAssertEqual(denied, .failed(.permissionDenied))
        let stillDenied = await model.retry()
        XCTAssertEqual(stillDenied, .failed(.permissionDenied))

        await commanding.setFailureMode(.none)
        let granted = await model.retry()
        guard case .scheduled = granted else {
            return XCTFail("授权后重试应成功，实际：\(granted)")
        }
    }

    func test_persistence_failed_retryable_same_command() async throws {
        let commanding = FakeAlarmPlanCommanding(clock: clock, failureMode: .persistenceFailed)
        let model = makeModel(commanding: commanding)
        let draft = makeDraft()

        let failed = await model.confirm(draft)
        XCTAssertEqual(failed, .failed(.persistenceFailed))
        await commanding.setFailureMode(.none)
        let retried = await model.retry()
        guard case .scheduled = retried else { return XCTFail("实际：\(retried)") }
        let commands = await commanding.commands
        XCTAssertEqual(commands[0].commandID, commands[1].commandID)
    }

    func test_unsupported_system_blocks_retry() async throws {
        let commanding = FakeAlarmPlanCommanding(clock: clock, failureMode: .unsupportedSystem)
        let model = makeModel(commanding: commanding)

        let failed = await model.confirm(makeDraft())
        XCTAssertEqual(failed, .failed(.unsupportedSystem))
        let blocked = await model.retry()
        XCTAssertEqual(blocked, failed, "不支持的系统不得重试")
        let commands = await commanding.commands
        XCTAssertEqual(commands.count, 1)
    }

    func test_orphan_needs_attention_blocks_blind_retry() async throws {
        let commanding = RecordingCommanding()
        await commanding.setError(.alarmOrphanNeedsAttention)
        let model = makeModel(commanding: commanding)

        let phase = await model.confirm(makeDraft())
        XCTAssertEqual(phase, .needsAttention(.alarmOrphanNeedsAttention))
        let blocked = await model.retry()
        XCTAssertEqual(blocked, phase, "orphan 必须阻断盲目重试并提供手动入口")
        let count = await commanding.receivedCommandIDs.count
        XCTAssertEqual(count, 1)
    }

    // MARK: - 重复确认保护

    func test_second_flow_new_command_id_on_scheduled_plan_maps_already_scheduled() async throws {
        let commanding = FakeAlarmPlanCommanding(clock: clock)
        let first = makeModel(commanding: commanding)
        let scheduled = await first.confirm(makeDraft())
        guard case .scheduled = scheduled else { return XCTFail("实际：\(scheduled)") }

        // 新的确认流程（如重新进入 Sheet）对同一计划生成新 CommandID。
        let second = makeModel(commanding: commanding)
        let duplicate = await second.confirm(makeDraft())
        XCTAssertEqual(duplicate, .alreadyScheduled, "已排程计划收到新 CommandID 走重复确认保护")
    }

    func test_scheduled_phase_is_terminal_for_same_flow() async throws {
        let commanding = FakeAlarmPlanCommanding(clock: clock)
        let model = makeModel(commanding: commanding)
        let scheduled = await model.confirm(makeDraft())
        guard case .scheduled = scheduled else { return XCTFail("实际：\(scheduled)") }

        // 同一流程再次确认：不再发送命令。
        let again = await model.confirm(makeDraft())
        XCTAssertEqual(again, scheduled)
        let commands = await commanding.commands
        XCTAssertEqual(commands.count, 1)
    }

    func test_draft_change_after_failure_generates_new_command_id() async throws {
        let commanding = FakeAlarmPlanCommanding(clock: clock, failureMode: .schedulingFailed)
        let model = makeModel(commanding: commanding)

        _ = await model.confirm(makeDraft())
        var edited = makeDraft()
        edited.preparationOverride = Minutes(70)
        await commanding.setFailureMode(.none)
        let retried = await model.confirm(edited)
        guard case .scheduled = retried else { return XCTFail("实际：\(retried)") }

        let commands = await commanding.commands
        XCTAssertEqual(commands.count, 2)
        XCTAssertNotEqual(
            commands[0].commandID, commands[1].commandID,
            "草稿内容变化必须使用新 CommandID"
        )
    }

    // MARK: - 草稿调整与时刻重算

    func test_preparation_override_recomputes_wake_at() throws {
        var draft = makeDraft()
        draft.preparationOverride = Minutes(70)
        let times = try draft.derivedTimes()
        // 黄金参考系：latestActionAt 08:10 − 准备 70 − 缓冲 10 = 06:50。
        XCTAssertEqual(times.latestActionAt, DomainFixtures.latestActionAt)
        XCTAssertEqual(
            times.wakeAt,
            DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 6, minute: 50)
        )
    }

    func test_travel_override_recomputes_latest_action_and_wake() throws {
        var draft = makeDraft()
        draft.travelOverride = Minutes(70)
        let times = try draft.derivedTimes()
        // 硬截止 08:50 − 通勤 70 = 最晚出门 07:40；wakeAt = 07:40 − 50 − 10 = 06:40。
        XCTAssertEqual(
            times.latestActionAt,
            DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 7, minute: 40)
        )
        XCTAssertEqual(
            times.wakeAt,
            DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 6, minute: 40)
        )
    }

    func test_wake_at_override_must_be_before_latest_action() async throws {
        var draft = makeDraft()
        draft.wakeAtOverride = DomainFixtures.latestActionAt.addingTimeInterval(60)
        let commanding = RecordingCommanding()
        let model = makeModel(commanding: commanding)
        let phase = await model.confirm(draft)
        XCTAssertEqual(phase, .invalidDraft(.invalidInput(fieldName: "wakeAt")))
        let count = await commanding.receivedCommandIDs.count
        XCTAssertEqual(count, 0, "非法草稿不得发起排程命令")
    }

    func test_travel_override_rejected_for_online_plan() throws {
        let onlinePlan = MorningPlan(
            id: AlarmPlanID(rawValue: "online-plan")!,
            commitmentID: EventID(rawValue: "online-event")!,
            eventStartsAt: DomainFixtures.eventStartsAt,
            hardDeadlineAt: DomainFixtures.eventStartsAt,
            latestActionAt: DomainFixtures.eventStartsAt.addingTimeInterval(-600),
            wakeAt: DomainFixtures.wakeAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            breakdown: PlanBreakdown(
                format: .online,
                preparation: Minutes(30)!,
                loginBuffer: Minutes(10)!,
                wakeBuffer: Minutes(10)!
            ),
            reasonSummary: "线上评审",
            computedAt: DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 0)
        )
        var draft = ConfirmationDraft(source: onlinePlan, protectionEnabled: false)
        draft.travelOverride = Minutes(30)
        XCTAssertThrowsError(try draft.derivedTimes()) { error in
            XCTAssertEqual(error as? AppError, .invalidInput(fieldName: "travel"))
        }
    }

    // MARK: - 重要日保障本次值

    func test_protection_this_plan_value_written_into_alarm_plan() async throws {
        let commanding = RecordingCommanding()
        let model = makeModel(commanding: commanding)
        let phase = await model.confirm(makeDraft(protectionEnabled: true))
        guard case .scheduled(let receipt) = phase else { return XCTFail("实际：\(phase)") }

        let plans = await commanding.receivedPlans
        let plan = try XCTUnwrap(plans.first)
        XCTAssertTrue(plan.importantDayProtection.isEnabled, "本次开启必须写入 AlarmPlan")
        XCTAssertEqual(
            plan.importantDayProtection.remoteCompanion, .notImplementedInMVP,
            "远程伴侣 MVP 恒未实现"
        )
        XCTAssertTrue(receipt.protectionLocalActive)
        XCTAssertEqual(receipt.protectionRemoteCompanion, .notImplementedInMVP)
    }

    // MARK: - 模板保存

    func test_save_template_persists_overrides_via_store() async throws {
        let templates = InMemoryMorningTemplateStore()
        let commanding = RecordingCommanding()
        let model = makeModel(commanding: commanding, templates: templates)

        var draft = makeDraft()
        draft.preparationOverride = Minutes(60)
        try await model.saveTemplate(named: "我的早晨", from: draft)

        let saved = try await templates.loadAll()
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.name, "我的早晨")
        XCTAssertEqual(saved.first?.preparation, Minutes(60), "模板应保存用户调整后的准备时长")
        XCTAssertEqual(saved.first?.travel, Minutes(40), "未调整的通勤沿用来源值")
    }
}
