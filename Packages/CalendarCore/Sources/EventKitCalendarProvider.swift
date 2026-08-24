// CalendarCore/EventKitCalendarProvider.swift | Owner: 开发者 A（Gate 5）
//
// 跨平台 Provider 只依赖框架中性 client；真实 EventKit client 放在文件末尾并仅在 iOS 编译。
// EKEvent / EKCalendar / EKEventStore 不得离开本文件。

import CoreDomain
import Foundation

/// EventKit 的框架中性端口。保持 internal，App 与其他模块只看到 CalendarProviding。
protocol EventKitCalendarClient: Sendable {
    func authorizationStatus() async -> CalendarAuthorizationStatus
    func requestFullAccess() async throws -> CalendarAuthorizationStatus
    func visibleSources() async throws -> [CalendarSource]
    func normalizedEvents(from start: Date, to end: Date) async throws -> [NormalizedCalendarEvent]
    var changes: AsyncStream<CalendarChangeEvent> { get }
}

/// CalendarProviding 的真实适配器外壳。
///
/// client 注入点让 Fake 与真实 EventKit 路径复用同一合同；系统框架错误在此收敛为 AppError。
public actor EventKitCalendarProvider: CalendarProviding {
    private let client: any EventKitCalendarClient
    public nonisolated let changes: AsyncStream<CalendarChangeEvent>

    init(client: any EventKitCalendarClient) {
        self.client = client
        self.changes = client.changes
    }

    public func authorizationStatus() async -> CalendarAuthorizationStatus {
        await client.authorizationStatus()
    }

    public func requestAuthorization() async throws -> CalendarAuthorizationStatus {
        do {
            let status = try await client.requestFullAccess()
            guard status == .fullAccess else {
                throw AppError.calendarAccessDenied
            }
            return status
        } catch let error as AppError {
            throw Self.normalized(error)
        } catch {
            throw AppError.calendarReadFailed
        }
    }

    public func visibleSources() async throws -> [CalendarSource] {
        guard await client.authorizationStatus() == .fullAccess else {
            throw AppError.calendarAccessDenied
        }
        do {
            let sources = try await client.visibleSources()
            var seen = Set<CalendarSourceID>()
            return sources
                .filter { seen.insert($0.id).inserted }
                .sorted {
                    if $0.displayName == $1.displayName {
                        return $0.id.rawValue < $1.id.rawValue
                    }
                    return $0.displayName < $1.displayName
                }
        } catch let error as AppError {
            throw Self.normalized(error)
        } catch {
            throw AppError.calendarReadFailed
        }
    }

    public func commitmentCandidates(from start: Date, to end: Date) async throws -> [Commitment] {
        guard start < end else { throw AppError.calendarReadFailed }
        guard await client.authorizationStatus() == .fullAccess else {
            throw AppError.calendarAccessDenied
        }
        do {
            let events = try await client.normalizedEvents(from: start, to: end)
                .filter { $0.occurrenceStart >= start && $0.occurrenceStart < end }
            return CommitmentNormalization.normalizeAll(events)
        } catch let error as AppError {
            throw Self.normalized(error)
        } catch {
            throw AppError.calendarReadFailed
        }
    }

    private static func normalized(_ error: AppError) -> AppError {
        switch error {
        case .calendarAccessDenied, .calendarReadFailed, .calendarSourceVanished:
            return error
        default:
            return .calendarReadFailed
        }
    }
}

#if os(iOS) && canImport(EventKit)
import EventKit

@available(iOS 26.0, *)
extension EventKitCalendarProvider {
    /// 生产装配入口。构造本身不请求权限；只有 requestAuthorization() 会显示系统弹窗。
    @MainActor public init() {
        self.init(client: LiveEventKitCalendarClient())
    }
}

@available(iOS 26.0, *)
@MainActor
private final class LiveEventKitCalendarClient: EventKitCalendarClient {
    private let eventStore: EKEventStore
    nonisolated let changes: AsyncStream<CalendarChangeEvent>
    private nonisolated let changeContinuation: AsyncStream<CalendarChangeEvent>.Continuation
    private var changeObservationTask: Task<Void, Never>?
    private var knownCalendarIDs: Set<String>?

    init(eventStore: EKEventStore = EKEventStore()) {
        self.eventStore = eventStore
        let pair = AsyncStream.makeStream(
            of: CalendarChangeEvent.self,
            bufferingPolicy: .bufferingNewest(16)
        )
        self.changes = pair.stream
        self.changeContinuation = pair.continuation
        self.changeObservationTask = nil

        let storeChanges = NotificationCenter.default.notifications(
            named: .EKEventStoreChanged,
            object: eventStore
        )
        self.changeObservationTask = Task { @MainActor [weak self] in
            for await _ in storeChanges {
                guard !Task.isCancelled else { return }
                self?.publishStoreChange()
            }
        }
    }

    deinit {
        // Task is Sendable, so Swift 6's nonisolated deinit can cancel it without touching
        // a non-Sendable NSObjectProtocol token. The task captures self weakly and stays on MainActor.
        changeObservationTask?.cancel()
        changeContinuation.finish()
    }

    func authorizationStatus() async -> CalendarAuthorizationStatus {
        Self.mapAuthorization(EKEventStore.authorizationStatus(for: .event))
    }

    func requestFullAccess() async throws -> CalendarAuthorizationStatus {
        let granted = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Bool, Error>) in
            eventStore.requestFullAccessToEvents { granted, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: granted)
                }
            }
        }
        guard granted else { throw AppError.calendarAccessDenied }
        let status = Self.mapAuthorization(EKEventStore.authorizationStatus(for: .event))
        guard status == .fullAccess else { throw AppError.calendarAccessDenied }
        return status
    }

    func visibleSources() async throws -> [CalendarSource] {
        try requireFullAccess()
        let calendars = eventStore.calendars(for: .event)
        publishVanishedSources(using: calendars)
        return calendars.compactMap { calendar in
            guard let id = CalendarSourceID(rawValue: calendar.calendarIdentifier) else { return nil }
            let title = calendar.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return CalendarSource(id: id, displayName: title.isEmpty ? "日历" : title)
        }
    }

    func normalizedEvents(from start: Date, to end: Date) async throws -> [NormalizedCalendarEvent] {
        try requireFullAccess()
        let calendars = eventStore.calendars(for: .event)
        publishVanishedSources(using: calendars)
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: calendars)
        // EventKit 的 events(matching:) 会把匹配时间窗的重复事件展开为 occurrence。
        return eventStore.events(matching: predicate).compactMap(Self.normalize)
    }

    private func requireFullAccess() throws {
        guard Self.mapAuthorization(EKEventStore.authorizationStatus(for: .event)) == .fullAccess else {
            throw AppError.calendarAccessDenied
        }
    }

    private func publishStoreChange() {
        let calendars = eventStore.calendars(for: .event)
        publishVanishedSources(using: calendars)
        changeContinuation.yield(.storeDidChange)
    }

    private func publishVanishedSources(using calendars: [EKCalendar]) {
        let current = Set(calendars.map(\.calendarIdentifier))
        if let knownCalendarIDs {
            for vanished in knownCalendarIDs.subtracting(current).sorted() {
                if let id = CalendarSourceID(rawValue: vanished) {
                    changeContinuation.yield(.sourceVanished(id))
                }
            }
        }
        knownCalendarIDs = current
    }

    private static func mapAuthorization(_ status: EKAuthorizationStatus) -> CalendarAuthorizationStatus {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .denied, .writeOnly:
            // writeOnly 不能满足读取候选的产品承诺，按 denied 处理。
            return .denied
        case .restricted:
            return .restricted
        case .fullAccess:
            return .fullAccess
        @unknown default:
            return .restricted
        }
    }

    private static func normalize(_ event: EKEvent) -> NormalizedCalendarEvent? {
        let calendarID = event.calendar.calendarIdentifier
        let eventID = event.calendarItemIdentifier
        guard !calendarID.isEmpty, !eventID.isEmpty else { return nil }

        let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = (title?.isEmpty == false ? title : nil) ?? "日历事件"
        return NormalizedCalendarEvent(
            providerID: "eventkit",
            calendarID: calendarID,
            eventID: eventID,
            occurrenceStart: event.startDate,
            title: displayTitle,
            endsAt: event.endDate,
            timeZoneIdentifier: event.timeZone?.identifier ?? TimeZone.autoupdatingCurrent.identifier,
            location: event.location,
            hasMeetingLink: event.url != nil,
            acceptance: acceptance(for: event.status),
            isFree: event.availability == .free,
            isAllDay: event.isAllDay,
            isCancelled: event.status == .canceled,
            kind: event.calendar.type == .birthday ? .birthday : .regular
        )
    }

    private static func acceptance(for status: EKEventStatus) -> CommitmentAcceptance {
        switch status {
        case .none, .confirmed:
            return .accepted
        case .tentative:
            return .tentative
        case .canceled:
            return .declined
        @unknown default:
            return .unknown
        }
    }
}
#endif
