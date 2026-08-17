// LifecycleCore/PlanRefreshCoordinator.swift | Owner: 开发者 A（A6）
// 明早计划刷新的唯一入口（AGENTS.md §6）：Feature / App 生命周期不得复制
// 候选选择、变化策略或天气刷新逻辑。
// 固定管线：读取候选 -> 合并手动重要日 -> 变更策略（若已确认）或计划计算
//          -> 可选天气解读 -> PlanViewState。
// 纪律：读取失败保留最近可显示状态并标记 stale；绝不产生 AlarmPlan
// 取消/更新命令；天气失败只影响可选建议；后台固定时刻刷新不承诺（ADR-0008 §3）。

import CalendarCore
import CoreDomain
import Foundation
import PlanningCore
import WeatherCore

/// 刷新触发源（A6 Prompt：首次完成 onboarding、启动、回前台、手动、日历变化、设置变化）。
public enum PlanRefreshTrigger: Hashable, Sendable {
    case onboardingCompleted
    case appLaunch
    case didBecomeActive
    case userInitiated
    case calendarChanged(CalendarChangeEvent)
    case settingsChanged

    /// 是否允许为天气发起网络读取。日历变化只更新文案（缓存优先），不额外联网。
    public var allowsWeatherNetworkFetch: Bool {
        if case .calendarChanged = self { return false }
        return true
    }
}

/// unavailable 的原因（读取失败/无权限；不含“无合格候选”——那属于 needsConfirmation）。
public enum PlanUnavailableReason: Hashable, Sendable {
    case calendarReadFailed
    case calendarAccessDenied(CalendarAuthorizationStatus)
}

/// 一次刷新的结论（UI 只消费 PlanViewState，不复制推导）。
public enum PlanRefreshOutcome: Hashable, Sendable {
    /// 新建议（未确认）。
    case suggested(MorningPlan, explanation: SelectionExplanation)
    /// 已确认计划无变化。
    case unchanged(MorningPlan)
    /// 受控提前：携带 change command（交 B 的 AlarmPlanCommanding，UI 必须先告知用户）。
    case advanceProposed(PlanAdvanceChangeCommand, newPlan: MorningPlan)
    /// 已确认计划需要用户确认的变化（延后永不静默 / 超界提前 / 换承诺 / 起床时间已过）。
    case changeNeedsConfirmation(PlanChangeNeed, newPlan: MorningPlan?)
    /// 原承诺消失/失格：只提示处理，绝不删除闹钟。
    case cancelledNeedsAttention(EventID)
    /// 候选不确定（无合格候选 / 前两名接近 / 起床时间已过）。
    case needsConfirmation(PlanConfirmationNeed, candidateIDs: [EventID])
    case unavailable(PlanUnavailableReason)
}

/// 给 UI 的计划视图状态：结论 + 可选天气 + 新鲜度（“计划最后更新时间”）。
public struct PlanViewState: Hashable, Sendable {
    public let outcome: PlanRefreshOutcome
    public let weather: WeatherInsight?
    public let lastUpdatedAt: Date
    /// 读取失败但保留了最近可显示状态：UI 必须展示 stale，不得伪装已更新。
    public let isStale: Bool
    public let lastDisplayablePlan: MorningPlan?

    public init(
        outcome: PlanRefreshOutcome,
        weather: WeatherInsight?,
        lastUpdatedAt: Date,
        isStale: Bool,
        lastDisplayablePlan: MorningPlan?
    ) {
        self.outcome = outcome
        self.weather = weather
        self.lastUpdatedAt = lastUpdatedAt
        self.isStale = isStale
        self.lastDisplayablePlan = lastDisplayablePlan
    }
}

/// 刷新管线依赖包（AppContainer 装配；全部为冻结契约类型）。
public struct PlanRefreshDependencies: Sendable {
    public let clock: any ClockProviding
    public let calendarProvider: any CalendarProviding
    /// 可选：无 WeatherKit 能力时为 nil，天气区整体隐藏。
    public let weatherProvider: (any WeatherProviding)?
    public let templates: MorningTemplateStore
    public let selections: CalendarSelectionStore
    public let weatherLocations: WeatherLocationStore
    public let manualDays: ManualImportantDayStore
    public let planCache: PlanCacheStore
    public let weatherCache: WeatherCache
    public var advancePolicy: AutoAdvancePolicy
    public var weatherThresholds: WeatherThresholds
    /// 候选读取窗口：从当前时刻起向后的小时数（覆盖次日早晨）。
    public var candidateWindowHours: Int

    public init(
        clock: any ClockProviding,
        calendarProvider: any CalendarProviding,
        weatherProvider: (any WeatherProviding)? = nil,
        templates: MorningTemplateStore,
        selections: CalendarSelectionStore,
        weatherLocations: WeatherLocationStore,
        manualDays: ManualImportantDayStore,
        planCache: PlanCacheStore,
        weatherCache: WeatherCache,
        advancePolicy: AutoAdvancePolicy = AutoAdvancePolicy(),
        weatherThresholds: WeatherThresholds = WeatherThresholds(),
        candidateWindowHours: Int = 36
    ) {
        self.clock = clock
        self.calendarProvider = calendarProvider
        self.weatherProvider = weatherProvider
        self.templates = templates
        self.selections = selections
        self.weatherLocations = weatherLocations
        self.manualDays = manualDays
        self.planCache = planCache
        self.weatherCache = weatherCache
        self.advancePolicy = advancePolicy
        self.weatherThresholds = weatherThresholds
        self.candidateWindowHours = candidateWindowHours
    }
}

public actor PlanRefreshCoordinator {
    private let deps: PlanRefreshDependencies
    private var generation = 0
    private var changeTask: Task<Void, Never>?
    public private(set) var currentState: PlanViewState?

    public init(dependencies: PlanRefreshDependencies) {
        self.deps = dependencies
    }

    /// 自动提前策略来自设置（A6 提供给 B SettingsFeature 的入口；默认关闭 OD-06）。
    public func setAdvancePolicy(_ policy: AutoAdvancePolicy) {
        advancePolicyOverride = policy
    }
    private var advancePolicyOverride: AutoAdvancePolicy?
    private var effectiveAdvancePolicy: AutoAdvancePolicy {
        advancePolicyOverride ?? deps.advancePolicy
    }

    // MARK: - 统一刷新入口

    /// 并发语义：多轮刷新交错时以最新代际为准，晚到结果丢弃（不发布、不落缓存）。
    @discardableResult
    public func refresh(trigger: PlanRefreshTrigger) async -> PlanViewState {
        generation += 1
        let myGeneration = generation
        let state = await runPipeline(trigger: trigger)
        guard myGeneration == generation else {
            // 晚到：更新的状态已发布；本结果仅返回给调用方，不覆盖 currentState。
            return state
        }
        currentState = state
        return state
    }

    /// A4 确认成功（拿到 AlarmScheduleReceipt）后回写：
    /// 变更策略与重启恢复的事实源；同时按“确认时缓存”预热天气。
    public func recordConfirmed(plan: MorningPlan, alarm: AlarmPlan) async throws {
        var record = (try? await deps.planCache.load())
            ?? StoredPlanRecord(lastSuggestedPlan: nil, confirmedAlarm: nil, confirmedPlan: nil, storedAt: deps.clock.now())
        record.confirmedAlarm = alarm
        record.confirmedPlan = plan
        record.lastSuggestedPlan = plan
        record.storedAt = deps.clock.now()
        try await deps.planCache.save(record)
        _ = await refreshWeather(for: plan, allowNetwork: true)
    }

    /// 订阅日历变化流（App 生命周期调用一次；Feature 不得自行监听系统 API）。
    public func startObservingCalendarChanges() {
        guard changeTask == nil else { return }
        let stream = deps.calendarProvider.changes
        changeTask = Task { [weak self] in
            for await event in stream {
                await self?.refresh(trigger: .calendarChanged(event))
            }
        }
    }

    public func stopObservingCalendarChanges() {
        changeTask?.cancel()
        changeTask = nil
    }

    // MARK: - 固定管线

    private func runPipeline(trigger: PlanRefreshTrigger) async -> PlanViewState {
        let now = deps.clock.now()

        // 0) 来源消失：从选择中移除（可预测状态，不删除闹钟）。
        if case .calendarChanged(.sourceVanished(let vanishedID)) = trigger {
            if var selections = try? await deps.selections.loadSelections() {
                let before = selections.count
                selections.removeAll { $0.sourceID == vanishedID }
                if selections.count != before {
                    try? await deps.selections.save(selections)
                }
            }
        }

        // 1) 读取候选（失败语义：保留最近可显示状态，绝不产生取消命令）。
        let record = try? await deps.planCache.load()
        let manualCommitments = await manualCommitmentsInWindow(now: now)
        let systemResult = await readSystemCandidates(now: now)

        let candidates: [Commitment]
        switch systemResult {
        case .failure(.accessDenied(let status)):
            if manualCommitments.isEmpty {
                return unavailableState(.calendarAccessDenied(status), record: record, now: now)
            }
            candidates = CommitmentNormalization.merge(system: [], manual: manualCommitments)
        case .failure(.readFailed):
            return unavailableState(.calendarReadFailed, record: record, now: now)
        case .success(let system):
            let filtered = await applySelectionFilter(to: system)
            candidates = CommitmentNormalization.merge(system: filtered, manual: manualCommitments)
        }

        // 2) 模板：取第一个已保存模板；缺省由 PlanningEngine 内置默认兜底。
        let template = (try? await deps.templates.loadAll())?.first

        // 3) 变更策略（已确认）或计划计算（未确认）。
        let outcome: PlanRefreshOutcome
        if let confirmedAlarm = record?.confirmedAlarm, let confirmedPlan = record?.confirmedPlan {
            outcome = await evaluateConfirmedChange(
                current: confirmedAlarm,
                confirmedPlan: confirmedPlan,
                candidates: candidates,
                template: template
            )
        } else {
            outcome = computeNewPlan(candidates: candidates, template: template)
        }

        // 4) 建议类结果落缓存（重启恢复；confirmed 记录不被覆盖）。
        if case .suggested(let plan, _) = outcome {
            var updated = record
                ?? StoredPlanRecord(lastSuggestedPlan: nil, confirmedAlarm: nil, confirmedPlan: nil, storedAt: now)
            updated.lastSuggestedPlan = plan
            updated.storedAt = now
            try? await deps.planCache.save(updated)
        }

        // 5) 天气（可选；任何失败只影响建议与场景，不影响计划结论）。
        let planForWeather = weatherAnchorPlan(for: outcome, record: record)
        let weather: WeatherInsight?
        if let planForWeather {
            weather = await refreshWeather(for: planForWeather, allowNetwork: trigger.allowsWeatherNetworkFetch)
        } else {
            weather = nil
        }

        return PlanViewState(
            outcome: outcome,
            weather: weather,
            lastUpdatedAt: now,
            isStale: false,
            lastDisplayablePlan: planForWeather
        )
    }

    private enum SystemCandidateResult {
        case success([Commitment])
        case failure(SystemFailure)

        enum SystemFailure {
            case accessDenied(CalendarAuthorizationStatus)
            case readFailed
        }
    }

    private func readSystemCandidates(now: Date) async -> SystemCandidateResult {
        let status = await deps.calendarProvider.authorizationStatus()
        guard status == .fullAccess else {
            return .failure(.accessDenied(status))
        }
        let end = now.addingTimeInterval(TimeInterval(deps.candidateWindowHours) * 3600)
        do {
            return .success(try await deps.calendarProvider.commitmentCandidates(from: now, to: end))
        } catch {
            return .failure(.readFailed)
        }
    }

    /// 日历选择过滤：存在选择记录时只保留启用来源（手动重要日不受过滤）。
    private func applySelectionFilter(to system: [Commitment]) async -> [Commitment] {
        guard let selections = try? await deps.selections.loadSelections(), !selections.isEmpty else {
            return system
        }
        let enabled = Set(selections.filter { $0.isEnabled }.map(\.sourceID))
        return system.filter { commitment in
            guard let sourceID = commitment.calendarSourceID else { return true }
            return enabled.contains(sourceID)
        }
    }

    private func manualCommitmentsInWindow(now: Date) async -> [Commitment] {
        guard let inputs = try? await deps.manualDays.loadAll() else { return [] }
        let end = now.addingTimeInterval(TimeInterval(deps.candidateWindowHours) * 3600)
        return inputs
            .filter { $0.startsAt >= now && $0.startsAt < end }
            .map { Commitment(manual: $0) }
    }

    private func evaluateConfirmedChange(
        current: AlarmPlan,
        confirmedPlan: MorningPlan,
        candidates: [Commitment],
        template: MorningTemplate?
    ) async -> PlanRefreshOutcome {
        let policy = PlanChangePolicy(clock: deps.clock)
        do {
            let changeOutcome = try policy.evaluateChange(
                current: current,
                candidates: candidates,
                template: template,
                advancePolicy: effectiveAdvancePolicy
            )
            switch changeOutcome {
            case .unchanged:
                return .unchanged(confirmedPlan)
            case .advanceCommand(let command, let newPlan):
                return .advanceProposed(command, newPlan: newPlan)
            case .needsConfirmation(let need, let newPlan):
                return .changeNeedsConfirmation(need, newPlan: newPlan)
            case .cancelledNeedsAttention(let eventID):
                return .cancelledNeedsAttention(eventID)
            }
        } catch {
            // 推导异常视同读取失败语义：保留现状，不产生取消命令。
            return .unchanged(confirmedPlan)
        }
    }

    private func computeNewPlan(candidates: [Commitment], template: MorningTemplate?) -> PlanRefreshOutcome {
        let engine = PlanningEngine(clock: deps.clock)
        do {
            let outcome = try engine.plan(PlanComputationRequest(candidates: candidates, template: template))
            switch outcome {
            case .planned(let plan, let explanation):
                return .suggested(plan, explanation: explanation)
            case .needsConfirmation(let need, let candidateIDs, _):
                return .needsConfirmation(need, candidateIDs: candidateIDs)
            case .unavailable:
                return .unavailable(.calendarReadFailed)
            }
        } catch {
            return .unavailable(.calendarReadFailed)
        }
    }

    private func weatherAnchorPlan(for outcome: PlanRefreshOutcome, record: StoredPlanRecord?) -> MorningPlan? {
        switch outcome {
        case .suggested(let plan, _), .unchanged(let plan):
            return plan
        case .advanceProposed(_, let newPlan):
            return newPlan
        case .changeNeedsConfirmation(_, let newPlan):
            return newPlan ?? record?.confirmedPlan
        case .cancelledNeedsAttention:
            return record?.lastSuggestedPlan ?? record?.confirmedPlan
        case .needsConfirmation:
            return record?.lastSuggestedPlan ?? record?.confirmedPlan
        case .unavailable:
            return nil
        }
    }

    /// 天气刷新：确认时缓存 / 回前台按过期策略刷新 / 无数据隐藏建议。
    /// 任何失败返回 nil（隐藏天气区），绝不影响计划结论。
    private func refreshWeather(for plan: MorningPlan, allowNetwork: Bool) async -> WeatherInsight? {
        guard let provider = deps.weatherProvider,
              let preference = try? await deps.weatherLocations.loadPreference() else {
            return nil
        }
        let now = deps.clock.now()
        var snapshot = await deps.weatherCache.snapshot(for: preference, now: now)
        if snapshot == nil && allowNetwork {
            let window = WeatherAdviceEngine.adviceWindow(format: plan.breakdown.format, plan: plan)
            let start = window.center.addingTimeInterval(-window.radius - 3600)
            let end = window.center.addingTimeInterval(window.radius + 3600)
            if let fetched = try? await provider.hourlyForecast(for: preference, from: start, to: end) {
                await deps.weatherCache.store(fetched, for: preference)
                snapshot = fetched
            }
        }
        guard let validSnapshot = snapshot else { return nil }
        return WeatherAdviceEngine.insight(
            snapshot: validSnapshot,
            plan: plan,
            now: now,
            thresholds: deps.weatherThresholds
        )
    }

    private func unavailableState(
        _ reason: PlanUnavailableReason,
        record: StoredPlanRecord?,
        now: Date
    ) -> PlanViewState {
        let lastDisplayable = record?.lastSuggestedPlan ?? record?.confirmedPlan
        return PlanViewState(
            outcome: .unavailable(reason),
            weather: nil,
            lastUpdatedAt: now,
            isStale: lastDisplayable != nil,
            lastDisplayablePlan: lastDisplayable
        )
    }
}
