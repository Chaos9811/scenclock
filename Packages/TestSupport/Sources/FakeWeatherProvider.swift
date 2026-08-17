// TestSupport/FakeWeatherProvider.swift
// A3 交付：可注入的天气读取 Fake（实现 CoreDomain WeatherProviding）。
// 用途：WeatherCoreTests 与 A6 刷新协调的单元测试；不引入 WeatherKit。
// 行为约定：
// - 成功：返回注入的快照，并记录每次请求的时间窗与偏好；
// - 失败：抛出注入的错误（默认 .weatherUnavailable，mustNotCancelScheduledAlarm == true）；
// - 定位降级：currentLocationOnDemand 且定位未授权时抛 .locationDenied（固定城市路径不受影响）。

import CoreDomain
import Foundation

public actor FakeWeatherProvider: WeatherProviding {
    public enum Mode: Sendable {
        case success(WeatherSnapshot)
        case failure(AppError)
    }

    private var mode: Mode
    /// 按需定位是否已授权；false 时 currentLocationOnDemand 抛 .locationDenied。
    private var locationAuthorized: Bool
    private(set) public var requestLog: [(preference: WeatherLocationPreference, start: Date, end: Date)] = []

    public init(
        mode: Mode = .failure(.weatherUnavailable),
        locationAuthorized: Bool = true
    ) {
        self.mode = mode
        self.locationAuthorized = locationAuthorized
    }

    public func setMode(_ newMode: Mode) { mode = newMode }
    public func setLocationAuthorized(_ authorized: Bool) { locationAuthorized = authorized }

    public func hourlyForecast(
        for preference: WeatherLocationPreference,
        from start: Date,
        to end: Date
    ) async throws -> WeatherSnapshot {
        requestLog.append((preference, start, end))
        if case .currentLocationOnDemand = preference, !locationAuthorized {
            throw AppError.locationDenied
        }
        switch mode {
        case .success(let snapshot):
            return snapshot
        case .failure(let error):
            throw error
        }
    }
}
