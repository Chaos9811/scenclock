// Gate 5：EventKitCalendarProvider 与 Live client 之间的框架中性合同。
// Windows/macOS CI 使用 client fake；iOS Live client 由 iOS 26 SDK 另行 typecheck/run。

@testable import CalendarCore
import CoreDomain
import Foundation
import TestSupport
import XCTest

private actor StubEventKitCalendarClient: EventKitCalendarClient {
    enum Failure: Error, Sendable { case injected }
    enum FailureMode: Sendable {
        case none
        case app(AppError)
        case native
    }

    var status: CalendarAuthorizationStatus = .notDetermined
    var requestedStatus: CalendarAuthorizationStatus = .fullAccess
    var sources: [CalendarSource] = []
    var events: [NormalizedCalendarEvent] = []
    var requestFailure: FailureMode = .none
    var readFailure: FailureMode = .none
    var readCount = 0
    nonisolated let changes: AsyncStream<CalendarChangeEvent>
    private nonisolated let continuation: AsyncStream<CalendarChangeEvent>.Continuation

    init() {
        let pair = AsyncStream.makeStream(
            of: CalendarChangeEvent.self,
            bufferingPolicy: .bufferingNewest(8)
        )
        changes = pair.stream
        continuation = pair.continuation
    }

    func authorizationStatus() async -> CalendarAuthorizationStatus { status }

    func requestFullAccess() async throws -> CalendarAuthorizationStatus {
        try Self.throwIfNeeded(requestFailure)
        status = requestedStatus
        return requestedStatus
    }

    func visibleSources() async throws -> [CalendarSource] {
        try Self.throwIfNeeded(readFailure)
        return sources
    }

    func normalizedEvents(from start: Date, to end: Date) async throws -> [NormalizedCalendarEvent] {
        readCount += 1
        try Self.throwIfNeeded(readFailure)
        return events
    }

    func configure(
        status: CalendarAuthorizationStatus? = nil,
        requestedStatus: CalendarAuthorizationStatus? = nil,
        sources: [CalendarSource]? = nil,
        events: [NormalizedCalendarEvent]? = nil,
        requestFailure: FailureMode = .none,
        readFailure: FailureMode = .none
    ) {
        if let status { self.status = status }
        if let requestedStatus { self.requestedStatus = requestedStatus }
        if let sources { self.sources = sources }
        if let events { self.events = events }
        self.requestFailure = requestFailure
        self.readFailure = readFailure
    }

    func emit(_ event: CalendarChangeEvent) {
        continuation.yield(event)
    }

    private static func throwIfNeeded(_ failure: FailureMode) throws {
        switch failure {
        case .none:
            return
        case .app(let error):
            throw error
        case .native:
            throw Failure.injected
        }
    }
}

final class EventKitCalendarProviderContractTests: XCTestCase {
    private let start = DomainFixtures.date(year: 2026, month: 8, day: 24, hour: 0, minute: 0)
    private var end: Date { start.addingTimeInterval(24 * 3600) }

    func test_authorizationDoesNotPrompt_andDeniedRequestThrowsFrozenError() async throws {
        let client = StubEventKitCalendarClient()
        let provider = EventKitCalendarProvider(client: client)

        let initialStatus = await provider.authorizationStatus()
        XCTAssertEqual(initialStatus, .notDetermined)
        await client.configure(requestedStatus: .denied)

        do {
            _ = try await provider.requestAuthorization()
            XCTFail("拒绝 Full Access 必须抛 calendarAccessDenied")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarAccessDenied)
        }
    }

    func test_nativeAuthorizationErrorNeverEscapesAdapter() async {
        let client = StubEventKitCalendarClient()
        await client.configure(requestFailure: .native)
        let provider = EventKitCalendarProvider(client: client)
        do {
            _ = try await provider.requestAuthorization()
            XCTFail("系统错误必须被规范化")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarReadFailed)
        }
    }

    func test_visibleSourcesRequireFullAccess_deduplicateAndSort() async throws {
        let client = StubEventKitCalendarClient()
        let provider = EventKitCalendarProvider(client: client)
        do {
            _ = try await provider.visibleSources()
            XCTFail("未授权不得读取来源")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarAccessDenied)
        }

        let alpha = CalendarSource(id: CalendarSourceID(rawValue: "alpha")!, displayName: "Alpha")
        let beta = CalendarSource(id: CalendarSourceID(rawValue: "beta")!, displayName: "Beta")
        await client.configure(status: .fullAccess, sources: [beta, alpha, beta])
        let result = try await provider.visibleSources()
        XCTAssertEqual(result.map(\.id), [alpha.id, beta.id])
    }

    func test_occurrencesNormalizeToDistinctStableCommitments_andFilterWindow() async throws {
        let client = StubEventKitCalendarClient()
        let inside1 = makeEvent(id: "series", startsAt: start.addingTimeInterval(9 * 3600))
        let inside2 = makeEvent(id: "series", startsAt: start.addingTimeInterval(10 * 3600))
        let outside = makeEvent(id: "outside", startsAt: end)
        await client.configure(status: .fullAccess, events: [inside2, outside, inside1])
        let provider = EventKitCalendarProvider(client: client)

        let result = try await provider.commitmentCandidates(from: start, to: end)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.map(\.startsAt), [inside1.occurrenceStart, inside2.occurrenceStart])
        XCTAssertNotEqual(result[0].id, result[1].id, "重复事件 occurrence 必须具有不同稳定键")
        XCTAssertTrue(result.allSatisfy(\.isQualifiedForPlanning))
    }

    func test_readErrorsPreserveOnlyCalendarErrors_andNeverCancelAlarm() async {
        let sourceID = CalendarSourceID(rawValue: "vanished")!
        for expected in [AppError.calendarReadFailed, .calendarSourceVanished(sourceID)] {
            let client = StubEventKitCalendarClient()
            await client.configure(status: .fullAccess, readFailure: .app(expected))
            let provider = EventKitCalendarProvider(client: client)
            do {
                _ = try await provider.commitmentCandidates(from: start, to: end)
                XCTFail("读取失败必须抛错")
            } catch {
                XCTAssertEqual(error as? AppError, expected)
                XCTAssertEqual((error as? AppError)?.mustNotCancelScheduledAlarm, true)
            }
        }

        let nativeClient = StubEventKitCalendarClient()
        await nativeClient.configure(
            status: .fullAccess,
            readFailure: .native
        )
        let nativeProvider = EventKitCalendarProvider(client: nativeClient)
        do {
            _ = try await nativeProvider.commitmentCandidates(from: start, to: end)
            XCTFail("原生错误不得越界")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarReadFailed)
        }
    }

    func test_invalidWindowNeverTouchesSystemClient() async {
        let client = StubEventKitCalendarClient()
        await client.configure(status: .fullAccess)
        let provider = EventKitCalendarProvider(client: client)
        do {
            _ = try await provider.commitmentCandidates(from: end, to: start)
            XCTFail("非法时间窗必须失败")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarReadFailed)
        }
        let readCount = await client.readCount
        XCTAssertEqual(readCount, 0)
    }

    func test_changeStreamIsForwardedWithoutFrameworkTypes() async {
        let client = StubEventKitCalendarClient()
        let provider = EventKitCalendarProvider(client: client)
        var iterator = provider.changes.makeAsyncIterator()
        await client.emit(.storeDidChange)
        let event = await iterator.next()
        XCTAssertEqual(event, .storeDidChange)
    }

    private func makeEvent(id: String, startsAt: Date) -> NormalizedCalendarEvent {
        NormalizedCalendarEvent(
            providerID: "eventkit",
            calendarID: "calendar-1",
            eventID: id,
            occurrenceStart: startsAt,
            title: "合同测试事件",
            endsAt: startsAt.addingTimeInterval(3600),
            timeZoneIdentifier: "Asia/Shanghai",
            acceptance: .accepted
        )
    }
}
