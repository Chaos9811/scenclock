@testable import AlarmCore
import CoreDomain
import XCTest

final class AlarmKitSchedulingPolicyTests: XCTestCase {
    func testDailyModeSelectsOnlySnooze() {
        XCTAssertEqual(
            AlarmKitSchedulingPolicy.secondaryAction(for: .daily),
            .snooze(duration: 9 * 60)
        )
    }

    func testImportantDayModeSelectsOnlyOpenApp() {
        XCTAssertEqual(
            AlarmKitSchedulingPolicy.secondaryAction(for: .importantDay),
            .openApp
        )
    }
}
