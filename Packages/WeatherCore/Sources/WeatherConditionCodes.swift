// WeatherCore/WeatherConditionCodes.swift
// A3 交付：项目内部不透明天气条件码词汇与可配置阈值。
// 契约：CoreDomain/Weather.swift、Protocols_Settings.swift、ADR-0004、OD-08。
// conditionCode 由 Adapter（A3 WeatherKit 适配器，见 OPEN_DECISIONS.md OD-14）
// 从 WeatherKit 符号映射生成；域层只消费这些不透明字符串，绝不反向解析 WeatherKit 类型。

import CoreDomain
import Foundation

/// 项目内部条件码词汇（不透明字符串；Adapter 与引擎共用，禁止散落字面量）。
public enum WeatherConditionCode {
    public static let clear = "clear"
    public static let mostlyClear = "mostlyClear"
    public static let partlyCloudy = "partlyCloudy"
    public static let cloudy = "cloudy"
    public static let fog = "fog"
    public static let drizzle = "drizzle"
    public static let rain = "rain"
    public static let heavyRain = "heavyRain"
    public static let freezingRain = "freezingRain"
    public static let flurries = "flurries"
    public static let snow = "snow"
    public static let heavySnow = "heavySnow"
    public static let ice = "ice"
    public static let thunderstorm = "thunderstorm"
    /// Adapter 观察到 WeatherKit severe alert（或等价官方预警）时写入。
    public static let severeAlert = "severeAlert"

    public static let isRainy: Set<String> = [drizzle, rain, heavyRain, freezingRain]
    public static let isSnowIce: Set<String> = [freezingRain, flurries, snow, heavySnow, ice]
}

/// 严重天气类别（A3 Prompt：至少区分六类，禁止全部映射成同一动作）。
public enum SevereWeatherCategory: String, Codable, Sendable, CaseIterable {
    case snowIce
    case heavyRain
    case strongWind
    case extremeHeat
    case thunderstorm
    case unknownSevere

    /// 各类别独立的安全动作（2–8 汉字，由 WeatherAdviceEngine 校验）。
    public var safetyActionText: String {
        switch self {
        case .snowIce: return "路面结冰穿防滑鞋"
        case .heavyRain: return "暴雨提前出门"
        case .strongWind: return "强风注意高空坠物"
        case .extremeHeat: return "防暑补水"
        case .thunderstorm: return "雷雨避免户外逗留"
        case .unknownSevere: return "恶劣天气注意安全"
        }
    }
}

/// 天气判断阈值（ADR-0004 §3；全部可配置，初值待产品批准，见 OD-08）。
public struct WeatherThresholds: Hashable, Sendable {
    /// 出门窗口内任一小时降水概率达到此值 → 带伞动作。
    public var precipitationChance: Double
    /// 风速达到此值（km/h）→ wind 级防风动作。
    public var windKilometersPerHour: Double
    /// 风速达到此值（km/h）→ 升级为 strongWind 安全动作。
    public var strongWindKilometersPerHour: Double
    /// 紫外线指数达到此值 → 防晒动作。
    public var uvIndex: Int
    /// 体感温度低于此值（°C）→ 保暖动作。
    public var coldCelsius: Double
    /// 体感温度达到此值（°C）→ extremeHeat 安全动作。
    public var hotCelsius: Double
    /// 缓存最长有效期。
    public var cacheMaxAge: TimeInterval

    public init(
        precipitationChance: Double = 0.5,
        windKilometersPerHour: Double = 40,
        strongWindKilometersPerHour: Double = 62,
        uvIndex: Int = 6,
        coldCelsius: Double = 0,
        hotCelsius: Double = 35,
        cacheMaxAge: TimeInterval = 60 * 60
    ) {
        self.precipitationChance = precipitationChance
        self.windKilometersPerHour = windKilometersPerHour
        self.strongWindKilometersPerHour = strongWindKilometersPerHour
        self.uvIndex = uvIndex
        self.coldCelsius = coldCelsius
        self.hotCelsius = hotCelsius
        self.cacheMaxAge = cacheMaxAge
    }
}
