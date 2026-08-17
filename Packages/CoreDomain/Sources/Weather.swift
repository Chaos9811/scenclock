// CoreDomain/Weather.swift
// 天气领域模型（A3 WeatherCore 的边界输出）。
// WeatherKit 类型不得离开 WeatherCore Adapter（AGENTS.md §6）：
// 这里只有规范化后的快照、单动作建议与场景描述符。

import Foundation

/// 天气场景描述符（AGENTS.md §5.6）。MotionScenes 只凭本枚举渲染，不导入 WeatherKit。
public enum WeatherSceneDescriptor: String, Codable, Sendable, CaseIterable {
    case neutralDawn
    case clearUV
    case cloudy
    case rain
    case coldFog
    case windy
    case snowIce
    case severe
}

/// 天气建议动作优先级（PRD §8.1）。引擎最多返回一个动作或 nil。
public enum WeatherAdviceKind: Int, Codable, Sendable, CaseIterable, Comparable {
    case safety = 1
    case precipitation = 2
    case apparentTemperature = 3
    case uvIndex = 4
    case wind = 5

    public static func < (lhs: WeatherAdviceKind, rhs: WeatherAdviceKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// 一个可执行的穿戴 / 随身动作（2–8 个汉字，由 A3 引擎校验）。
/// 普通天气不返回“天气正常”或“不用带伞”；无动作时直接为 nil。
public struct WeatherAdvice: Hashable, Sendable, Codable {
    public let kind: WeatherAdviceKind
    public let actionText: String

    public init(kind: WeatherAdviceKind, actionText: String) {
        self.kind = kind
        self.actionText = actionText
    }
}

/// 规范化后的小时预报样本。conditionCode 为项目内部不透明码，
/// 不得直接使用 WeatherKit 原始类型。
public struct HourWeatherSample: Hashable, Sendable, Codable {
    public let startsAt: Date
    public let conditionCode: String
    public let precipitationChance: Double?
    public let apparentTemperatureCelsius: Double?
    public let uvIndex: Int?
    public let windSpeedKilometersPerHour: Double?

    public init(
        startsAt: Date,
        conditionCode: String,
        precipitationChance: Double? = nil,
        apparentTemperatureCelsius: Double? = nil,
        uvIndex: Int? = nil,
        windSpeedKilometersPerHour: Double? = nil
    ) {
        self.startsAt = startsAt
        self.conditionCode = conditionCode
        self.precipitationChance = precipitationChance
        self.apparentTemperatureCelsius = apparentTemperatureCelsius
        self.uvIndex = uvIndex
        self.windSpeedKilometersPerHour = windSpeedKilometersPerHour
    }
}

/// 一次天气读取结果。过期 / 失败 / 无位置由调用方映射为 unavailable，不影响 AlarmPlan。
public struct WeatherSnapshot: Hashable, Sendable, Codable {
    public let fetchedAt: Date
    public let hourlySamples: [HourWeatherSample]

    public init(fetchedAt: Date, hourlySamples: [HourWeatherSample]) {
        self.fetchedAt = fetchedAt
        self.hourlySamples = hourlySamples
    }
}

/// 天气位置偏好（A6 WeatherLocationStoring）。
/// 不请求 Always 定位、不保存位置轨迹（AGENTS.md §3、PRD §17）。
public enum WeatherLocationPreference: Hashable, Sendable, Codable {
    /// 固定早晨城市（默认路径）。
    case fixedCity(FixedCity)
    /// 用户主动选择当前位置：才请求 When In Use / 一次性定位。
    case currentLocationOnDemand

    public struct FixedCity: Hashable, Sendable, Codable {
        public let name: String
        public let timeZoneIdentifier: String

        public init(name: String, timeZoneIdentifier: String) {
            self.name = name
            self.timeZoneIdentifier = timeZoneIdentifier
        }
    }
}
