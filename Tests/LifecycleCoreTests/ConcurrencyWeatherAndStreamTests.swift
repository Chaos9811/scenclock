// Tests/LifecycleCoreTests/ConcurrencyWeatherAndStreamTests.swift
// A6 测试：并发晚到丢弃（代际守卫）、天气网络与缓存纪律、日历变化流订阅、来源消失清理。
// 纪律：晚到结果只返回调用方不发布；calendarChanged 不额外联网；天气失败只影响天气区。

import CalendarCore
import CoreDomain
import Foundation
import LifecycleCore
import TestSupport
import WeatherCore
import XCTest

// MARK: - 测试局部并发夹具

/// 一次性闸门：进入者等待 release；release 后不再阻塞。
/// 锁段只出现在同步函数内，不在 async 上下文直接持锁。
private final class AsyncGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false

    func release() {
        let pending = takePendingAndMarkReleased()
        pending?.resume()
    }

    func wait() async {
        if tryRegisterPending() { return }
        await withCheckedContinuation { storePending($0) }
    }

    private func takePendingAndMarkReleased() -> CheckedContinuation<Void, Never>? {
        lock.lock()
        let pending = continuation
        continuation = nil
        released = true
        lock.unlock()
        return pending
    }

    /// 已 release 返回 true（无需等待）。
    private func tryRegisterPending() -> Bool {
        lock.lock()
        let alreadyReleased = released
        lock.unlock()
        return alreadyReleased
    }

    private func storePending(_ cont: CheckedContinuation<Void, Never>) {
        lock.lock()
        if released {
            lock.unlock()
            cont.resume()
            return
        }
        continuation = cont
        lock.unlock()
    }
}

/// 首次读取候选被闸门阻塞，之后立即返回 laterCandidates（模拟慢系统日历读取）。
private final class DelayedOnceProvider: CalendarProviding, @unchecked Sendable {
    private let gate: AsyncGate
    private let firstCandidates: [Commitment]
    private let laterCandidates: [Commitment]
    private let lock = NSLock()
    private var callCount = 0

    init(gate: AsyncGate, first: [Commitment], later: [Commitment]) {
        self.gate = gate
        self.firstCandidates = first
        self.laterCandidates = later
    }

    var observedCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return callCount
    }

    func authorizationStatus() async -> CalendarAuthorizationStatus { .fullAccess }
    func requestAuthorization() async throws -> CalendarAuthorizationStatus { .fullAccess }
    func visibleSources() async throws -> [CalendarSource] { [] }

    func commitmentCandidates(from start: Date, to end: Date) async throws -> [Commitment] {
        let isFirst = recordCallAndCheckFirst()
        if isFirst {
            await gate.wait()
            return firstCandidates
        }
        return laterCandidates
    }

    private func recordCallAndCheckFirst() -> Bool {
        lock.lock()
        callCount += 1
        let isFirst = callCount == 1
        lock.unlock()
        return isFirst
    }

    var changes: AsyncStream<CalendarChangeEvent> { AsyncStream { $0.finish() } }
}

final class ConcurrencyWeatherAndStreamTests: XCTestCase {

    // MARK: - 并发：晚到丢弃

    func test_lateRefreshResult_isReturnedButNotPublished() async throws {
        let gate = AsyncGate()
        let provider = DelayedOnceProvider(
            gate: gate,
            first: [DomainFixtures.makeCommitment()],
            later: []
        )
        let clock = FixedClock(LifecycleTestEnvironment.now)
        let backing = InMemorySettingsBacking()
        let coordinator = PlanRefreshCoordinator(dependencies: PlanRefreshDependencies(
            clock: clock,
            calendarProvider: provider,
            templates: MorningTemplateStore(backing: backing),
            selections: CalendarSelectionStore(backing: backing),
            weatherLocations: WeatherLocationStore(backing: backing),
            manualDays: ManualImportantDayStore(backing: backing),
            planCache: PlanCacheStore(backing: backing),
            weatherCache: WeatherCache()
        ))

        let slow = Task { await coordinator.refresh(trigger: .appLaunch) }
        // 等慢读取真正进入阻塞，再发起更新的刷新（代际 +1）。
        var entered = false
        for _ in 0..<200 {
            if provider.observedCallCount >= 1 { entered = true; break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(entered, "首次读取必须先进入阻塞")

        let laterState = await coordinator.refresh(trigger: .userInitiated)
        guard case .needsConfirmation = laterState.outcome else {
            return XCTFail("无候选的最新刷新应进入确认，实际：\(laterState.outcome)")
        }

        gate.release()
        let lateState = await slow.value
        guard case .suggested = lateState.outcome else {
            return XCTFail("晚到刷新自身应算出建议，实际：\(lateState.outcome)")
        }

        let current = await coordinator.currentState
        XCTAssertEqual(current, laterState, "currentState 必须只由最新代际覆盖")
        XCTAssertNotEqual(current, lateState, "晚到结果不得发布")
    }

    // MARK: - 天气网络与缓存纪律

    func test_rainAdviceDisplayed_andCachedRefreshDoesNotFetchAgain() async throws {
        let env = await LifecycleTestEnvironment.make(weatherMode: .success(LifecycleTestEnvironment.rainySnapshot()))
        try await env.weatherLocations.save(LifecycleTestEnvironment.beijingPreference)

        let first = await env.coordinator.refresh(trigger: .appLaunch)
        XCTAssertEqual(first.weather?.advice?.actionText, "出门记得带伞")
        var log = await env.weatherProvider.requestLog
        XCTAssertEqual(log.count, 1, "首次刷新只允许一次天气请求")

        let second = await env.coordinator.refresh(trigger: .didBecomeActive)
        XCTAssertNotNil(second.weather?.advice, "缓存有效期内仍应展示天气建议")
        log = await env.weatherProvider.requestLog
        XCTAssertEqual(log.count, 1, "回前台命中缓存不得再次联网")
    }

    func test_calendarChanged_doesNotFetchWeatherButUsesCache() async throws {
        let env = await LifecycleTestEnvironment.make(weatherMode: .success(LifecycleTestEnvironment.rainySnapshot()))
        try await env.weatherLocations.save(LifecycleTestEnvironment.beijingPreference)

        _ = await env.coordinator.refresh(trigger: .appLaunch)
        let state = await env.coordinator.refresh(trigger: .calendarChanged(.storeDidChange))
        XCTAssertNotNil(state.weather?.advice, "日历变化应基于缓存继续展示天气")
        let log = await env.weatherProvider.requestLog
        XCTAssertEqual(log.count, 1, "calendarChanged 绝不额外发起天气网络请求")
    }

    func test_weatherFailure_neverAffectsPlanOutcome() async throws {
        let env = await LifecycleTestEnvironment.make(weatherMode: .failure(.weatherUnavailable))
        try await env.weatherLocations.save(LifecycleTestEnvironment.beijingPreference)

        let state = await env.coordinator.refresh(trigger: .appLaunch)
        guard case .suggested = state.outcome else {
            return XCTFail("天气失败不得影响计划结论，实际：\(state.outcome)")
        }
        XCTAssertNil(state.weather, "天气失败必须隐藏天气区")
        let log = await env.weatherProvider.requestLog
        XCTAssertEqual(log.count, 1)
    }

    func test_noLocationPreference_neverRequestsWeather() async throws {
        let env = await LifecycleTestEnvironment.make(weatherMode: .success(LifecycleTestEnvironment.rainySnapshot()))
        let state = await env.coordinator.refresh(trigger: .appLaunch)
        guard case .suggested = state.outcome else {
            return XCTFail("黄金路径失败：\(state.outcome)")
        }
        XCTAssertNil(state.weather, "无位置偏好必须整体隐藏天气区")
        let log = await env.weatherProvider.requestLog
        XCTAssertEqual(log.count, 0, "无位置偏好不得发起任何天气请求")
    }

    // MARK: - 日历变化流订阅 / 来源消失

    func test_startObserving_reactsToEmittedCalendarChange() async throws {
        let env = await LifecycleTestEnvironment.make()
        await env.coordinator.startObservingCalendarChanges()
        defer { Task { await env.coordinator.stopObservingCalendarChanges() } }

        let first = await env.coordinator.refresh(trigger: .appLaunch)
        guard case .suggested = first.outcome else { return XCTFail("前置黄金路径失败") }

        await env.calendarProvider.setCandidates([])
        await env.calendarProvider.emit(.storeDidChange)

        // 异步订阅：轮询等待协调器响应变化流（确定性超时）。
        var reacted = false
        for _ in 0..<300 {
            let current = await env.coordinator.currentState
            if case .needsConfirmation(let need, _) = current?.outcome, need == .noQualifiedCandidates {
                reacted = true
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(reacted, "订阅变化流后必须自动刷新并进入确认态")
    }

    func test_sourceVanished_removesItsSelectionAndKeepsLoopPredictable() async throws {
        let env = await LifecycleTestEnvironment.make()
        try await env.selections.save([
            CalendarSelection(sourceID: LifecycleTestEnvironment.fixtureSourceID, isEnabled: true, priority: 1),
        ])
        _ = await env.coordinator.refresh(trigger: .calendarChanged(.sourceVanished(LifecycleTestEnvironment.fixtureSourceID)))
        let remaining = try await env.selections.loadSelections()
        XCTAssertTrue(remaining.isEmpty, "来源消失必须清理对应选择")
        let state = await env.coordinator.currentState
        XCTAssertFalse(state?.isStale ?? true, "清理选择后管线仍应产出可预测状态")
    }
}
