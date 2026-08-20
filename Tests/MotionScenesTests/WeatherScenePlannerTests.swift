import CoreDomain
import MotionScenes
import XCTest

final class WeatherScenePlannerTests: XCTestCase {
    func testEveryDomainDescriptorHasASafePlan() {
        for descriptor in WeatherSceneDescriptor.allCases {
            let plan = WeatherScenePlanner.makePlan(
                descriptor: descriptor,
                environment: WeatherSceneEnvironment()
            )
            XCTAssertEqual(plan.descriptor, descriptor)
            XCTAssertEqual(plan.particleSafeAreaTopFraction, 0.5)
            XCTAssertFalse(plan.permitsFlashing)
            XCTAssertLessThanOrEqual(plan.particleCount, 24)
        }
    }

    func testReduceMotionAndLowPowerAreFullyStatic() {
        for environment in [
            WeatherSceneEnvironment(reduceMotion: true),
            WeatherSceneEnvironment(lowPowerMode: true),
        ] {
            for descriptor in WeatherSceneDescriptor.allCases {
                let plan = WeatherScenePlanner.makePlan(descriptor: descriptor, environment: environment)
                XCTAssertEqual(plan.motionMode, .staticGradient)
                XCTAssertEqual(plan.particleCount, 0)
            }
        }
    }

    func testTransparencyAndContrastBecomeExplicitRenderInputs() {
        let plan = WeatherScenePlanner.makePlan(
            descriptor: .rain,
            environment: WeatherSceneEnvironment(reduceTransparency: true, increaseContrast: true)
        )
        XCTAssertTrue(plan.usesOpaqueControlBacking)
        XCTAssertTrue(plan.usesIncreasedContrast)
    }

    func testSevereSceneIsMoreRestrainedThanRain() {
        let severe = WeatherScenePlanner.makePlan(descriptor: .severe, environment: WeatherSceneEnvironment())
        let rain = WeatherScenePlanner.makePlan(descriptor: .rain, environment: WeatherSceneEnvironment())
        XCTAssertLessThan(severe.particleCount, rain.particleCount)
        XCTAssertFalse(severe.permitsFlashing)
    }
}
