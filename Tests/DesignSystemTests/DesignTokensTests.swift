import DesignSystem
import XCTest

final class DesignTokensTests: XCTestCase {
    func testMinimumHitTargetIsAtLeast44Points() {
        XCTAssertGreaterThanOrEqual(DesignMetric.minimumHitTarget, 44)
        XCTAssertGreaterThanOrEqual(DesignMetric.primaryActionHeight, DesignMetric.minimumHitTarget)
    }

    func testSemanticTokensRemainSmallAndUnique() {
        XCTAssertEqual(Set(SemanticColorToken.allCases).count, SemanticColorToken.allCases.count)
        XCTAssertEqual(Set(TypographyToken.allCases).count, TypographyToken.allCases.count)
    }
}
