// WeatherCore/WeatherCache.swift
// A3 交付：最小天气缓存与归因要求。
// 契约：Prompt A3（缓存过期 → unavailable，不影响 AlarmPlan）、PRD §10 Apple Weather 归因。
// 不保存位置轨迹：缓存键只含位置偏好的描述性标识，不含坐标历史。

import CoreDomain
import Foundation

/// 最小天气缓存：键 = 位置偏好；快照超过阈值有效期或键不匹配即为 miss。
/// miss 由调用方映射为 unavailable（静默降级，不影响 AlarmPlan）。
public actor WeatherCache {
    private var storedKey: String?
    private var storedSnapshot: WeatherSnapshot?
    private let maxAge: TimeInterval

    public init(maxAge: TimeInterval = 60 * 60) {
        self.maxAge = maxAge
    }

    /// 命中条件：键一致且 fetchedAt 距 now 不超过 maxAge。
    public func snapshot(for preference: WeatherLocationPreference, now: Date) -> WeatherSnapshot? {
        guard Self.cacheKey(for: preference) == storedKey,
              let snapshot = storedSnapshot,
              now.timeIntervalSince(snapshot.fetchedAt) <= maxAge else {
            return nil
        }
        return snapshot
    }

    public func store(_ snapshot: WeatherSnapshot, for preference: WeatherLocationPreference) {
        storedKey = Self.cacheKey(for: preference)
        storedSnapshot = snapshot
    }

    public func clear() {
        storedKey = nil
        storedSnapshot = nil
    }

    /// 缓存键：固定城市用名称 + 时区；按需定位只用标识符（不保存坐标）。
    public static func cacheKey(for preference: WeatherLocationPreference) -> String {
        switch preference {
        case .fixedCity(let city):
            return "fixed:\(city.name)|\(city.timeZoneIdentifier)"
        case .currentLocationOnDemand:
            return "current-location"
        }
    }
}

/// Apple Weather 归因要求（Prompt A3：为设置页提供归因 contract，不做完整天气页）。
/// A6 SettingsFeature 在天气偏好页展示归因；归因状态不得进入 AnalyticsCore。
public struct WeatherAttributionRequirement: Hashable, Sendable {
    /// 使用 Apple Weather 数据时必须展示归因（App Store Guideline / WeatherKit 条款）。
    public let mustShowAttribution: Bool
    /// 归因指向的服务展示名。
    public let serviceName: String
    /// 归因是否允许进入 Analytics（隐私边界：否）。
    public let mayAppearInAnalytics: Bool

    public init(
        mustShowAttribution: Bool = true,
        serviceName: String = "Apple Weather",
        mayAppearInAnalytics: Bool = false
    ) {
        self.mustShowAttribution = mustShowAttribution
        self.serviceName = serviceName
        self.mayAppearInAnalytics = mayAppearInAnalytics
    }

    public static let appleWeather = WeatherAttributionRequirement()
}
