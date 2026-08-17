// Tests/OnboardingFeatureTests | Owner: 开发者 A（A4）
// Onboarding 状态机测试：三页顺序、稍后连接日历、完成闸门。

import XCTest
import CoreDomain
import TestSupport
@testable import OnboardingFeature

final class OnboardingFlowTests: XCTestCase {

    func test_page_progression_and_back() {
        var state = OnboardingState()
        XCTAssertEqual(state.page, .valueProposition)

        state = OnboardingFlow.reduce(state, .next)
        XCTAssertEqual(state.page, .calendarUsage)
        state = OnboardingFlow.reduce(state, .next)
        XCTAssertEqual(state.page, .prepTime)
        // 最后一页 next 不再前进（三页以内）。
        state = OnboardingFlow.reduce(state, .next)
        XCTAssertEqual(state.page, .prepTime)

        state = OnboardingFlow.reduce(state, .back)
        XCTAssertEqual(state.page, .calendarUsage)
        state = OnboardingFlow.reduce(state, .back)
        XCTAssertEqual(state.page, .valueProposition)
        // 第一页 back 不再后退。
        state = OnboardingFlow.reduce(state, .back)
        XCTAssertEqual(state.page, .valueProposition)
    }

    func test_finish_only_from_last_page() {
        var state = OnboardingState()
        state = OnboardingFlow.reduce(state, .finish)
        XCTAssertFalse(state.isCompleted, "非最后一页不得完成 onboarding")

        state = OnboardingFlow.reduce(state, .next)
        state = OnboardingFlow.reduce(state, .next)
        state = OnboardingFlow.reduce(state, .finish)
        XCTAssertTrue(state.isCompleted)
    }

    func test_connect_calendar_later_records_intent_without_completion() {
        var state = OnboardingState()
        state = OnboardingFlow.reduce(state, .connectCalendarLater)
        XCTAssertEqual(state.calendarIntent, .later)
        XCTAssertFalse(state.isCompleted, "选择稍后连接日历不触发完成或权限")
    }

    func test_connect_calendar_after_onboarding_intent() {
        var state = OnboardingState(page: .prepTime)
        state = OnboardingFlow.reduce(state, .connectCalendarAfterOnboarding)
        XCTAssertEqual(state.calendarIntent, .connectAfterOnboarding)
        state = OnboardingFlow.reduce(state, .finish)
        XCTAssertTrue(state.isCompleted)
        XCTAssertEqual(state.calendarIntent, .connectAfterOnboarding)
    }

    func test_completed_state_ignores_actions() {
        var state = OnboardingState(page: .prepTime, isCompleted: true)
        let frozen = OnboardingFlow.reduce(state, .back)
        XCTAssertEqual(frozen, state, "完成后状态机不再变化")
        state = OnboardingFlow.reduce(state, .next)
        XCTAssertEqual(state.page, .prepTime)
    }
}
