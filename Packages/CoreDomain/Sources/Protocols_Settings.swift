// CoreDomain/Protocols_Settings.swift
// 计划偏好与设置服务的领域协议（A6 实现；B 的 SettingsFeature 只通过
// 公开 View State/Action/Route 组合，不复制业务逻辑）。

import Foundation

/// 早晨模板存取（A6）。非法时长在 MorningTemplate 模型层已被拒绝。
public protocol MorningTemplateStoring: Sendable {
    func loadAll() async throws -> [MorningTemplate]
    func load(id: MorningTemplateID) async throws -> MorningTemplate?
    func save(_ template: MorningTemplate) async throws
    func delete(id: MorningTemplateID) async throws
}

/// 用户对设备可见日历的选择与优先级。
public struct CalendarSelection: Hashable, Sendable, Codable {
    public let sourceID: CalendarSourceID
    public var isEnabled: Bool
    /// 数字越小优先级越高。
    public var priority: Int

    public init(sourceID: CalendarSourceID, isEnabled: Bool, priority: Int) {
        self.sourceID = sourceID
        self.isEnabled = isEnabled
        self.priority = priority
    }
}

/// 日历选择存取（A6）。来源消失时进入可预测状态，不删除闹钟。
public protocol CalendarSelectionStoring: Sendable {
    func loadSelections() async throws -> [CalendarSelection]
    func save(_ selections: [CalendarSelection]) async throws
}

/// 天气位置偏好存取（A6）。不保存位置轨迹或精确坐标历史。
public protocol WeatherLocationStoring: Sendable {
    func loadPreference() async throws -> WeatherLocationPreference?
    func save(_ preference: WeatherLocationPreference) async throws
}

/// 天气数据读取契约（A3 实现 WeatherKitProvider；失败抛 AppError.weatherUnavailable）。
public protocol WeatherProviding: Sendable {
    func hourlyForecast(
        for preference: WeatherLocationPreference,
        from start: Date,
        to end: Date
    ) async throws -> WeatherSnapshot
}
