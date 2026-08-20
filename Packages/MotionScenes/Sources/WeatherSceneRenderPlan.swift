import CoreDomain
import Foundation

public enum WeatherSceneMotionMode: String, Codable, Sendable {
    case ambient
    case staticGradient
}

public enum WeatherScenePalette: String, Codable, Sendable {
    case dawn
    case clear
    case overcast
    case rain
    case fog
    case wind
    case snow
    case severe
}

public struct WeatherSceneEnvironment: Hashable, Codable, Sendable {
    public let reduceMotion: Bool
    public let reduceTransparency: Bool
    public let increaseContrast: Bool
    public let lowPowerMode: Bool

    public init(
        reduceMotion: Bool = false,
        reduceTransparency: Bool = false,
        increaseContrast: Bool = false,
        lowPowerMode: Bool = false
    ) {
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.increaseContrast = increaseContrast
        self.lowPowerMode = lowPowerMode
    }
}

public struct WeatherSceneRenderPlan: Hashable, Codable, Sendable {
    public let descriptor: WeatherSceneDescriptor
    public let palette: WeatherScenePalette
    public let motionMode: WeatherSceneMotionMode
    public let particleCount: Int
    /// 顶部 50% 为时间和重要信息安全区，粒子不得进入。
    public let particleSafeAreaTopFraction: Double
    public let usesOpaqueControlBacking: Bool
    public let usesIncreasedContrast: Bool
    /// 所有场景必须为 false，禁止闪电/频闪。
    public let permitsFlashing: Bool

    public init(
        descriptor: WeatherSceneDescriptor,
        palette: WeatherScenePalette,
        motionMode: WeatherSceneMotionMode,
        particleCount: Int,
        particleSafeAreaTopFraction: Double,
        usesOpaqueControlBacking: Bool,
        usesIncreasedContrast: Bool,
        permitsFlashing: Bool
    ) {
        self.descriptor = descriptor
        self.palette = palette
        self.motionMode = motionMode
        self.particleCount = particleCount
        self.particleSafeAreaTopFraction = particleSafeAreaTopFraction
        self.usesOpaqueControlBacking = usesOpaqueControlBacking
        self.usesIncreasedContrast = usesIncreasedContrast
        self.permitsFlashing = permitsFlashing
    }
}

public enum WeatherScenePlanner {
    public static func makePlan(
        descriptor: WeatherSceneDescriptor,
        environment: WeatherSceneEnvironment
    ) -> WeatherSceneRenderPlan {
        let forceStatic = environment.reduceMotion || environment.lowPowerMode
        let particles = forceStatic ? 0 : ambientParticleCount(for: descriptor)
        return WeatherSceneRenderPlan(
            descriptor: descriptor,
            palette: palette(for: descriptor),
            motionMode: forceStatic ? .staticGradient : .ambient,
            particleCount: particles,
            particleSafeAreaTopFraction: 0.5,
            usesOpaqueControlBacking: environment.reduceTransparency,
            usesIncreasedContrast: environment.increaseContrast,
            permitsFlashing: false
        )
    }

    private static func ambientParticleCount(for descriptor: WeatherSceneDescriptor) -> Int {
        switch descriptor {
        case .neutralDawn, .clearUV: return 0
        case .cloudy, .coldFog: return 6
        case .windy: return 10
        case .rain: return 18
        case .snowIce: return 14
        case .severe: return 4
        }
    }

    private static func palette(for descriptor: WeatherSceneDescriptor) -> WeatherScenePalette {
        switch descriptor {
        case .neutralDawn: return .dawn
        case .clearUV: return .clear
        case .cloudy: return .overcast
        case .rain: return .rain
        case .coldFog: return .fog
        case .windy: return .wind
        case .snowIce: return .snow
        case .severe: return .severe
        }
    }
}
