// Tests/CalendarCoreTests/CalendarProvidingFakeTests.swift | Owner: 开发者 A（A1）
// CalendarProviding 契约在 Fake 上的行为验证：权限状态、多来源、来源消失、
// 空结果、读取失败（mustNotCancelScheduledAlarm）、手动重要日等价性、并发刷新与变化流。

import XCTest
import Foundation
import CoreDomain
import CalendarCore
import TestSupport

final class CalendarProvidingFakeTests: XCTestCase {

    /// 明天全天窗口（参考日 2026-08-18，Asia/Shanghai）。
    private let windowStart = DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 0, minute: 0)
    private let windowEnd = DomainFixtures.date(year: 2026, month: 8, day: 19, hour: 0, minute: 0)

    private func makeGrantedProvider(
        sources: [CalendarSource],
        candidates: [Commitment]
    ) async -> FakeCalendarProvider {
        let provider = FakeCalendarProvider()
        await provider.setAuthorization(.fullAccess)
        await provider.setSources(sources)
        await provider.setCandidates(candidates)
        return provider
    }

    // MARK: 权限状态

    func test_authorization_defaultsToNotDetermined() async {
        let provider = FakeCalendarProvider()
        let status = await provider.authorizationStatus()
        XCTAssertEqual(status, .notDetermined)
    }

    func test_requestAuthorization_successPath() async throws {
        let provider = FakeCalendarProvider()
        await provider.setAuthorizationRequestResult(.success(.fullAccess))
        let status = try await provider.requestAuthorization()
        XCTAssertEqual(status, .fullAccess)
    }

    func test_requestAuthorization_denied_throwsCalendarAccessDenied() async {
        let provider = FakeCalendarProvider()
        await provider.setAuthorizationRequestResult(.failure(.calendarAccessDenied))
        do {
            _ = try await provider.requestAuthorization()
            XCTFail("应抛出 calendarAccessDenied")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarAccessDenied)
        }
    }

    func test_reads_withoutFullAccess_throwCalendarAccessDenied() async {
        let provider = FakeCalendarProvider() // notDetermined
        do {
            _ = try await provider.visibleSources()
            XCTFail("应抛出 calendarAccessDenied")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarAccessDenied)
        }
        do {
            _ = try await provider.commitmentCandidates(from: windowStart, to: windowEnd)
            XCTFail("应抛出 calendarAccessDenied")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarAccessDenied)
        }
    }

    // MARK: 多来源与时间窗

    func test_visibleSources_returnsMultipleSources() async throws {
        let sources = [
            CalendarSource(id: CalendarSourceID(rawValue: "src-1")!, displayName: "合成来源 1"),
            CalendarSource(id: CalendarSourceID(rawValue: "src-2")!, displayName: "合成来源 2"),
        ]
        let provider = await makeGrantedProvider(sources: sources, candidates: [])
        let visible = try await provider.visibleSources()
        XCTAssertEqual(visible.map(\.id), sources.map(\.id))
    }

    func test_candidates_areFilteredByTimeWindowAndSorted() async throws {
        let source = CalendarSource(id: CalendarSourceID(rawValue: "fixture-source-icloud")!, displayName: "合成来源")
        let inWindow = DomainFixtures.makeCommitment() // 2026-08-18 09:00
        let outOfWindow = Commitment(
            id: EventID(rawValue: "fixture-event-later")!,
            sourceKind: .systemCalendar,
            calendarSourceID: source.id,
            title: "后天事件",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 20, hour: 9, minute: 0),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier
        )
        let provider = await makeGrantedProvider(sources: [source], candidates: [outOfWindow, inWindow])
        let result = try await provider.commitmentCandidates(from: windowStart, to: windowEnd)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].id, inWindow.id)
    }

    func test_emptyResult_isPredictableEmptyArray() async throws {
        let provider = await makeGrantedProvider(sources: [], candidates: [])
        let result = try await provider.commitmentCandidates(from: windowStart, to: windowEnd)
        XCTAssertEqual(result, [])
    }

    // MARK: 来源消失

    func test_sourceVanished_throwsAndEmitsChangeEvent() async throws {
        let sourceID = CalendarSourceID(rawValue: "fixture-source-icloud")!
        let provider = await makeGrantedProvider(
            sources: [CalendarSource(id: sourceID, displayName: "即将消失的来源")],
            candidates: [DomainFixtures.makeCommitment()]
        )
        // 消失前读取正常。
        let before = try await provider.commitmentCandidates(from: windowStart, to: windowEnd)
        XCTAssertEqual(before.count, 1)

        let stream = provider.changes
        await provider.vanishSource(sourceID)

        do {
            _ = try await provider.commitmentCandidates(from: windowStart, to: windowEnd)
            XCTFail("应抛出 calendarSourceVanished")
        } catch {
            let appError = error as? AppError
            XCTAssertEqual(appError, .calendarSourceVanished(sourceID))
            XCTAssertEqual(appError?.mustNotCancelScheduledAlarm, true, "来源消失不得破坏已排程闹钟")
        }

        var iterator = stream.makeAsyncIterator()
        let event = await iterator.next()
        XCTAssertEqual(event, .sourceVanished(sourceID))
    }

    // MARK: 读取失败

    func test_readFailure_throwsAndMustNotCancelScheduledAlarm() async {
        let provider = await makeGrantedProvider(sources: [], candidates: [])
        await provider.setReadError(.calendarReadFailed)
        do {
            _ = try await provider.commitmentCandidates(from: windowStart, to: windowEnd)
            XCTFail("应抛出 calendarReadFailed")
        } catch {
            let appError = error as? AppError
            XCTAssertEqual(appError, .calendarReadFailed)
            XCTAssertEqual(appError?.mustNotCancelScheduledAlarm, true, "读取失败不得产生取消已排程闹钟的命令")
        }
    }

    // MARK: 无权限时手动重要日的等价性

    func test_withoutAuthorization_manualImportantDayStillYieldsQualifiedCandidate() async throws {
        let provider = FakeCalendarProvider()
        await provider.setAuthorization(.denied)
        do {
            _ = try await provider.commitmentCandidates(from: windowStart, to: windowEnd)
            XCTFail("应抛出 calendarAccessDenied")
        } catch {
            XCTAssertEqual(error as? AppError, .calendarAccessDenied)
        }
        // 手动重要日领域路径不依赖日历权限，产生等价候选。
        let input = try ManualImportantDayInput(
            localKey: "m-no-auth",
            title: "面试",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier
        )
        let commitment = Commitment(manual: input)
        XCTAssertEqual(commitment.acceptance, .accepted)
        XCTAssertTrue(commitment.isQualifiedForPlanning)
    }

    // MARK: 并发刷新与变化流

    func test_concurrentRefreshes_areConsistentAndChangeStreamDelivers() async throws {
        let source = CalendarSource(id: CalendarSourceID(rawValue: "fixture-source-icloud")!, displayName: "合成来源")
        let provider = await makeGrantedProvider(sources: [source], candidates: [DomainFixtures.makeCommitment()])

        let stream = provider.changes
        await provider.emit(.storeDidChange)

        await withTaskGroup(of: Int.self) { group in
            for _ in 0..<10 {
                group.addTask {
                    let result = try? await provider.commitmentCandidates(
                        from: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 0, minute: 0),
                        to: DomainFixtures.date(year: 2026, month: 8, day: 19, hour: 0, minute: 0)
                    )
                    return result?.count ?? -1
                }
            }
            for await count in group {
                XCTAssertEqual(count, 1, "并发读取必须一致")
            }
        }

        var iterator = stream.makeAsyncIterator()
        let event = await iterator.next()
        XCTAssertEqual(event, .storeDidChange)
    }
}
