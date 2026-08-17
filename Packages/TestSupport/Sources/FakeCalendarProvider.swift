// TestSupport/FakeCalendarProvider.swift | Owner: 开发者 A（A1）
// CalendarProviding 的内存 Fake（合成数据，无系统日历访问）。
// 用途：A1/A2/A6 合同测试与 Feature 层测试；B 侧集成测试可复用。
// 行为约定（全部可注入、确定性）：
// - 权限：默认 notDetermined；requestAuthorization 结果由测试配置（成功或 calendarAccessDenied）；
// - 读取：authorization != fullAccess 或配置了 readError 时抛错；
// - 来源消失：候选引用的 calendarSourceID 不在当前来源集合 → calendarSourceVanished；
// - 变化流：emit(_:) 广播给全部订阅者（actor 内串行，无数据竞争）。
// 本文件只依赖 CoreDomain，TestSupport 目标无需新增模块依赖。

import Foundation
import CoreDomain

public actor FakeCalendarProvider: CalendarProviding {

    // MARK: 状态

    private var authorization: CalendarAuthorizationStatus = .notDetermined
    private var authorizationRequestError: AppError?
    private var sources: [CalendarSource] = []
    private var candidates: [Commitment] = []
    private var readError: AppError?
    /// 变化流广播器：非隔离存储，使 `changes` 满足协议的同步访问要求。
    private let broadcaster = CalendarChangeBroadcaster()

    public init() {}

    // MARK: 测试注入

    public func setAuthorization(_ status: CalendarAuthorizationStatus) {
        authorization = status
    }

    /// 配置 requestAuthorization 的结果；nil 表示成功并更新为给定状态。
    public func setAuthorizationRequestResult(
        _ result: Result<CalendarAuthorizationStatus, AppError>
    ) {
        switch result {
        case .success(let status):
            authorizationRequestError = nil
            authorization = status
        case .failure(let error):
            authorizationRequestError = error
        }
    }

    public func setSources(_ value: [CalendarSource]) {
        sources = value
    }

    public func setCandidates(_ value: [Commitment]) {
        candidates = value
    }

    /// 配置读取错误（如 calendarReadFailed）；nil 清除。
    public func setReadError(_ error: AppError?) {
        readError = error
    }

    /// 移除来源并向变化流广播 sourceVanished（模拟设备日历来源消失）。
    public func vanishSource(_ id: CalendarSourceID) {
        sources.removeAll { $0.id == id }
        broadcaster.broadcast(.sourceVanished(id))
    }

    /// 向全部订阅者广播变化事件。
    public func emit(_ event: CalendarChangeEvent) {
        broadcaster.broadcast(event)
    }

    // MARK: CalendarProviding

    public func authorizationStatus() async -> CalendarAuthorizationStatus {
        authorization
    }

    public func requestAuthorization() async throws -> CalendarAuthorizationStatus {
        if let authorizationRequestError { throw authorizationRequestError }
        return authorization
    }

    public func visibleSources() async throws -> [CalendarSource] {
        guard authorization == .fullAccess else { throw AppError.calendarAccessDenied }
        return sources
    }

    public func commitmentCandidates(from start: Date, to end: Date) async throws -> [Commitment] {
        guard authorization == .fullAccess else { throw AppError.calendarAccessDenied }
        if let readError { throw readError }
        let knownSourceIDs = Set(sources.map(\.id))
        for candidate in candidates {
            if let sourceID = candidate.calendarSourceID, !knownSourceIDs.contains(sourceID) {
                throw AppError.calendarSourceVanished(sourceID)
            }
        }
        return candidates
            .filter { $0.startsAt >= start && $0.startsAt < end }
            .sorted { $0.startsAt < $1.startsAt }
    }

    public nonisolated var changes: AsyncStream<CalendarChangeEvent> {
        broadcaster.makeStream()
    }
}

/// 变化流订阅注册表（测试支撑；广播由 actor 调用串行发起，
/// 订阅创建由消费方调用，onTermination 清理仅置 nil，无竞争窗口影响测试正确性）。
final class CalendarChangeBroadcaster: @unchecked Sendable {
    private var continuations: [UUID: AsyncStream<CalendarChangeEvent>.Continuation] = [:]

    func makeStream() -> AsyncStream<CalendarChangeEvent> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: CalendarChangeEvent.self)
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            self?.continuations[id] = nil
        }
        return stream
    }

    func broadcast(_ event: CalendarChangeEvent) {
        for continuation in continuations.values {
            continuation.yield(event)
        }
    }
}
