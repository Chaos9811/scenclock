// WeatherCore/WeatherKitProvider.swift | Owner: 开发者 A（Gate 5）
//
// WeatherKit / MapKit / CoreLocation 类型只存在于本文件的 iOS Live client。
// 跨平台 Provider 使用框架中性记录，便于与 Fake 复用合同测试。

import CoreDomain
import Foundation

struct WeatherKitHourRecord: Hashable, Sendable {
    let startsAt: Date
    let rawConditionCode: String
    let precipitationChance: Double?
    let apparentTemperatureCelsius: Double?
    let uvIndex: Int?
    let windSpeedKilometersPerHour: Double?

    init(
        startsAt: Date,
        rawConditionCode: String,
        precipitationChance: Double? = nil,
        apparentTemperatureCelsius: Double? = nil,
        uvIndex: Int? = nil,
        windSpeedKilometersPerHour: Double? = nil
    ) {
        self.startsAt = startsAt
        self.rawConditionCode = rawConditionCode
        self.precipitationChance = precipitationChance
        self.apparentTemperatureCelsius = apparentTemperatureCelsius
        self.uvIndex = uvIndex
        self.windSpeedKilometersPerHour = windSpeedKilometersPerHour
    }
}

protocol WeatherKitClient: Sendable {
    /// 只能由明确的用户权限动作调用；普通天气刷新不得隐式触发系统权限弹窗。
    func requestCurrentLocationAuthorization() async throws

    func hourlyRecords(
        for preference: WeatherLocationPreference,
        from start: Date,
        to end: Date
    ) async throws -> [WeatherKitHourRecord]
}

/// WeatherProviding 的真实适配器外壳。所有框架错误在此映射为冻结的 AppError。
public struct WeatherKitProvider: WeatherProviding, Sendable {
    private let client: any WeatherKitClient
    private let clock: any ClockProviding

    init(client: any WeatherKitClient, clock: any ClockProviding) {
        self.client = client
        self.clock = clock
    }

    /// 供设置页或权限修复动作显式调用。计划刷新只调用 hourlyForecast，不会经过此入口。
    public func requestCurrentLocationAuthorization() async throws {
        do {
            try await client.requestCurrentLocationAuthorization()
        } catch let error as AppError {
            switch error {
            case .locationDenied, .weatherUnavailable:
                throw error
            default:
                throw AppError.weatherUnavailable
            }
        } catch {
            throw AppError.weatherUnavailable
        }
    }

    public func hourlyForecast(
        for preference: WeatherLocationPreference,
        from start: Date,
        to end: Date
    ) async throws -> WeatherSnapshot {
        guard start < end else { throw AppError.weatherUnavailable }
        do {
            let records = try await client.hourlyRecords(for: preference, from: start, to: end)
                .filter { $0.startsAt >= start && $0.startsAt < end }
                .sorted { $0.startsAt < $1.startsAt }
            let samples = records.map { record in
                HourWeatherSample(
                    startsAt: record.startsAt,
                    conditionCode: WeatherKitConditionMapper.map(record.rawConditionCode),
                    precipitationChance: record.precipitationChance,
                    apparentTemperatureCelsius: record.apparentTemperatureCelsius,
                    uvIndex: record.uvIndex,
                    windSpeedKilometersPerHour: record.windSpeedKilometersPerHour
                )
            }
            return WeatherSnapshot(fetchedAt: clock.now(), hourlySamples: samples)
        } catch let error as AppError {
            switch error {
            case .locationDenied, .weatherUnavailable:
                throw error
            default:
                throw AppError.weatherUnavailable
            }
        } catch {
            throw AppError.weatherUnavailable
        }
    }
}

/// WeatherKit WeatherCondition.rawValue -> 项目内部不透明码。
/// 未识别值保持为可诊断但无行为的稳定字符串；AdviceEngine 会安全退化为 neutralDawn。
enum WeatherKitConditionMapper {
    static func map(_ rawValue: String) -> String {
        switch rawValue {
        case "clear":
            return WeatherConditionCode.clear
        case "mostlyClear":
            return WeatherConditionCode.mostlyClear
        case "partlyCloudy":
            return WeatherConditionCode.partlyCloudy
        case "mostlyCloudy", "cloudy":
            return WeatherConditionCode.cloudy
        case "foggy", "haze", "smoky", "blowingDust":
            return WeatherConditionCode.fog
        case "drizzle":
            return WeatherConditionCode.drizzle
        case "rain", "sunShowers":
            return WeatherConditionCode.rain
        case "heavyRain":
            return WeatherConditionCode.heavyRain
        case "freezingDrizzle", "freezingRain":
            return WeatherConditionCode.freezingRain
        case "flurries", "sunFlurries":
            return WeatherConditionCode.flurries
        case "snow", "blowingSnow":
            return WeatherConditionCode.snow
        case "heavySnow", "blizzard":
            return WeatherConditionCode.heavySnow
        case "hail", "sleet", "wintryMix":
            return WeatherConditionCode.ice
        case "isolatedThunderstorms", "scatteredThunderstorms", "thunderstorms":
            return WeatherConditionCode.thunderstorm
        case "strongStorms", "tropicalStorm", "hurricane":
            return WeatherConditionCode.severeAlert
        default:
            return "weatherkit:\(rawValue)"
        }
    }
}

#if os(iOS) && canImport(CoreLocation) && canImport(MapKit) && canImport(WeatherKit)
import CoreLocation
import MapKit
import WeatherKit

@available(iOS 26.0, *)
extension WeatherKitProvider {
    /// 生产装配入口。固定城市不请求定位权限；当前位置首次授权只走显式权限入口。
    public init(clock: any ClockProviding) {
        self.init(client: LiveWeatherKitClient(), clock: clock)
    }
}

@available(iOS 26.0, *)
private struct LiveWeatherKitClient: WeatherKitClient {
    func requestCurrentLocationAuthorization() async throws {
        _ = try await OneShotCurrentLocationResolver.location(requestAuthorizationIfNeeded: true)
    }

    func hourlyRecords(
        for preference: WeatherLocationPreference,
        from start: Date,
        to end: Date
    ) async throws -> [WeatherKitHourRecord] {
        let location = try await resolveLocation(for: preference)
        let forecast = try await WeatherService.shared.weather(
            for: location,
            including: .hourly(startDate: start, endDate: end)
        )
        return forecast.forecast.map { hour in
            WeatherKitHourRecord(
                startsAt: hour.date,
                rawConditionCode: hour.condition.rawValue,
                precipitationChance: hour.precipitationChance,
                apparentTemperatureCelsius: hour.apparentTemperature.converted(to: .celsius).value,
                uvIndex: hour.uvIndex.value,
                windSpeedKilometersPerHour: hour.wind.speed.converted(to: .kilometersPerHour).value
            )
        }
    }

    private func resolveLocation(for preference: WeatherLocationPreference) async throws -> CLLocation {
        switch preference {
        case .fixedCity(let city):
            return try await FixedCityGeocoder.location(for: city)
        case .currentLocationOnDemand:
            return try await OneShotCurrentLocationResolver.location(requestAuthorizationIfNeeded: false)
        }
    }
}

@available(iOS 26.0, *)
@MainActor
private enum FixedCityGeocoder {
    static func location(for city: WeatherLocationPreference.FixedCity) async throws -> CLLocation {
        guard let request = MKGeocodingRequest(addressString: city.name) else {
            throw AppError.weatherUnavailable
        }
        request.preferredLocale = Locale(identifier: "zh-Hans")
        let items = try await request.mapItems
        guard let location = items.first?.location else {
            throw AppError.weatherUnavailable
        }
        return location
    }
}

@available(iOS 26.0, *)
@MainActor
private final class OneShotCurrentLocationResolver: NSObject {
    private let manager: CLLocationManager
    private let delegateProxy: CurrentLocationDelegateProxy
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var requestAuthorizationIfNeeded = false
    private var authorizationRequestInFlight = false

    override init() {
        self.manager = CLLocationManager()
        self.delegateProxy = CurrentLocationDelegateProxy()
        super.init()
        delegateProxy.owner = self
        manager.delegate = delegateProxy
        // 城市级天气不需要持续或导航级精度；不启用后台定位。
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.allowsBackgroundLocationUpdates = false
    }

    static func location(requestAuthorizationIfNeeded: Bool) async throws -> CLLocation {
        let resolver = OneShotCurrentLocationResolver()
        return try await resolver.resolve(requestAuthorizationIfNeeded: requestAuthorizationIfNeeded)
    }

    private func resolve(requestAuthorizationIfNeeded: Bool) async throws -> CLLocation {
        guard continuation == nil else { throw AppError.weatherUnavailable }
        self.requestAuthorizationIfNeeded = requestAuthorizationIfNeeded
        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<CLLocation, Error>) in
            self.continuation = continuation
            continueAfterAuthorization(manager.authorizationStatus)
        }
    }

    fileprivate func authorizationDidChange() {
        guard continuation != nil else { return }
        continueAfterAuthorization(manager.authorizationStatus)
    }

    fileprivate func didUpdateLocation(_ location: CLLocation?) {
        guard let location else {
            finish(throwing: AppError.weatherUnavailable)
            return
        }
        finish(returning: location)
    }

    fileprivate func didFailToLocate() {
        finish(throwing: AppError.weatherUnavailable)
    }

    private func continueAfterAuthorization(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.requestLocation()
        case .notDetermined:
            if requestAuthorizationIfNeeded {
                guard !authorizationRequestInFlight else { return }
                authorizationRequestInFlight = true
                manager.requestWhenInUseAuthorization()
            } else {
                finish(throwing: AppError.locationDenied)
            }
        case .denied, .restricted:
            finish(throwing: AppError.locationDenied)
        @unknown default:
            finish(throwing: AppError.locationDenied)
        }
    }

    private func finish(returning location: CLLocation) {
        let pending = continuation
        continuation = nil
        authorizationRequestInFlight = false
        manager.stopUpdatingLocation()
        pending?.resume(returning: location)
    }

    private func finish(throwing error: Error) {
        let pending = continuation
        continuation = nil
        authorizationRequestInFlight = false
        manager.stopUpdatingLocation()
        pending?.resume(throwing: error)
    }
}

/// Core Location 的 delegate 回调不是 actor-isolated；代理只把值转交到 MainActor。
/// CLLocationManager 和 continuation 始终由 OneShotCurrentLocationResolver 在主 actor 操作。
@available(iOS 26.0, *)
private final class CurrentLocationDelegateProxy: NSObject, CLLocationManagerDelegate {
    weak var owner: OneShotCurrentLocationResolver?

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak owner] in
            owner?.authorizationDidChange()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor [weak owner] in
            owner?.didUpdateLocation(location)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak owner] in
            owner?.didFailToLocate()
        }
    }
}
#endif
