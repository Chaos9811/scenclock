// LifecycleCore/SettingsStores.swift | Owner: 开发者 A（A6）
// 设置领域服务：实现 CoreDomain 冻结的三类存取协议 + 手动重要日 + 计划缓存。
// 契约：Protocols_Settings.swift、Protocols_Deletion 消费面、ADR-0008 §2/§5。
// 非法时长由 Minutes/MorningTemplate 模型层拒绝；Store 不复制校验逻辑。
// 隐私：只持久化模板/选择/位置偏好/手动日输入/计划快照，不含参与者或备注。

import CalendarCore
import CoreDomain
import Foundation

/// 早晨模板存取（冻结协议 MorningTemplateStoring 的 A6 实现）。
/// 同 ID 保存 = 更新；删除不存在的 ID 视为幂等成功。
public actor MorningTemplateStore: MorningTemplateStoring {
    private static let key = "a6.morningTemplates"
    private let backing: any SettingsBacking

    public init(backing: any SettingsBacking) {
        self.backing = backing
    }

    public func loadAll() async throws -> [MorningTemplate] {
        try SettingsCodec.decode([MorningTemplate].self, from: backing.loadData(key: Self.key)) ?? []
    }

    public func load(id: MorningTemplateID) async throws -> MorningTemplate? {
        try await loadAll().first { $0.id == id }
    }

    public func save(_ template: MorningTemplate) async throws {
        var all = try await loadAll()
        if let index = all.firstIndex(where: { $0.id == template.id }) {
            all[index] = template
        } else {
            all.append(template)
        }
        try backing.saveData(SettingsCodec.encode(all), key: Self.key)
    }

    public func delete(id: MorningTemplateID) async throws {
        if let target = try await loadAll().first(where: { $0.id == id }), target.isBuiltIn {
            throw AppError.conflict(reason: "builtInTemplateIsImmutable")
        }
        let all = try await loadAll().filter { $0.id != id }
        try backing.saveData(SettingsCodec.encode(all), key: Self.key)
    }

    /// deletion participant 消费：返回被清除的记录数。
    public func deleteAllOwned() async throws -> Int {
        let count = try await loadAll().count
        try backing.remove(key: Self.key)
        return count
    }
}

/// 日历选择存取（冻结协议 CalendarSelectionStoring 的 A6 实现）。
/// 来源消失时进入可预测状态由 PlanRefreshCoordinator 处理，不删除闹钟。
public actor CalendarSelectionStore: CalendarSelectionStoring {
    private static let key = "a6.calendarSelections"
    private let backing: any SettingsBacking

    public init(backing: any SettingsBacking) {
        self.backing = backing
    }

    public func loadSelections() async throws -> [CalendarSelection] {
        try SettingsCodec.decode([CalendarSelection].self, from: backing.loadData(key: Self.key)) ?? []
    }

    public func save(_ selections: [CalendarSelection]) async throws {
        try backing.saveData(SettingsCodec.encode(selections), key: Self.key)
    }

    public func deleteAllOwned() async throws -> Int {
        let count = try await loadSelections().count
        try backing.remove(key: Self.key)
        return count
    }
}

/// 天气位置偏好存取（冻结协议 WeatherLocationStoring 的 A6 实现）。
/// 不保存位置轨迹或精确坐标历史：只存偏好本身。
public actor WeatherLocationStore: WeatherLocationStoring {
    private static let key = "a6.weatherLocationPreference"
    private let backing: any SettingsBacking

    public init(backing: any SettingsBacking) {
        self.backing = backing
    }

    public func loadPreference() async throws -> WeatherLocationPreference? {
        try SettingsCodec.decode(WeatherLocationPreference.self, from: backing.loadData(key: Self.key))
    }

    public func save(_ preference: WeatherLocationPreference) async throws {
        try backing.saveData(SettingsCodec.encode(preference), key: Self.key)
    }

    public func deleteAllOwned() async throws -> Int {
        let exists = try await loadPreference() != nil
        try backing.remove(key: Self.key)
        return exists ? 1 : 0
    }
}

/// 手动重要日的持久化记录（Codable DTO；转换为 A1 的 ManualImportantDayInput 时重新校验）。
public struct StoredManualImportantDay: Hashable, Sendable, Codable {
    public let localKey: String
    public let title: String
    public let startsAt: Date
    public let endsAt: Date?
    public let timeZoneIdentifier: String

    public init(input: ManualImportantDayInput) {
        self.localKey = input.localKey
        self.title = input.title
        self.startsAt = input.startsAt
        self.endsAt = input.endsAt
        self.timeZoneIdentifier = input.timeZoneIdentifier
    }

    /// 转换回领域输入；校验失败抛 AppError.invalidInput（不静默丢弃单条时由调用方决定）。
    public func toInput() throws -> ManualImportantDayInput {
        try ManualImportantDayInput(
            localKey: localKey,
            title: title,
            startsAt: startsAt,
            endsAt: endsAt,
            timeZoneIdentifier: timeZoneIdentifier
        )
    }
}

/// 手动重要日存取（A6；无日历权限闭环的数据基础，A1 Prompt）。
public actor ManualImportantDayStore {
    private static let key = "a6.manualImportantDays"
    private let backing: any SettingsBacking

    public init(backing: any SettingsBacking) {
        self.backing = backing
    }

    public func loadAll() async throws -> [ManualImportantDayInput] {
        let stored = try SettingsCodec.decode([StoredManualImportantDay].self, from: backing.loadData(key: Self.key)) ?? []
        // 单条非法不污染整体：跳过并保留其余（输入层已在录入时校验）。
        return stored.compactMap { try? $0.toInput() }
    }

    public func save(_ input: ManualImportantDayInput) async throws {
        var stored = try SettingsCodec.decode([StoredManualImportantDay].self, from: backing.loadData(key: Self.key)) ?? []
        let record = StoredManualImportantDay(input: input)
        if let index = stored.firstIndex(where: { $0.localKey == input.localKey }) {
            stored[index] = record
        } else {
            stored.append(record)
        }
        try backing.saveData(SettingsCodec.encode(stored), key: Self.key)
    }

    public func delete(localKey: String) async throws {
        let stored = (try SettingsCodec.decode([StoredManualImportantDay].self, from: backing.loadData(key: Self.key)) ?? [])
            .filter { $0.localKey != localKey }
        try backing.saveData(SettingsCodec.encode(stored), key: Self.key)
    }

    public func deleteAllOwned() async throws -> Int {
        let count = (try SettingsCodec.decode([StoredManualImportantDay].self, from: backing.loadData(key: Self.key)) ?? []).count
        try backing.remove(key: Self.key)
        return count
    }
}

/// 计划缓存记录：最近建议 + 已确认闹钟与计划（A4 确认成功后回写）。
/// 变更策略（A2 PlanChangePolicy）与重启恢复的事实源。
public struct StoredPlanRecord: Hashable, Sendable, Codable {
    public var lastSuggestedPlan: MorningPlan?
    public var confirmedAlarm: AlarmPlan?
    public var confirmedPlan: MorningPlan?
    public var storedAt: Date

    public init(
        lastSuggestedPlan: MorningPlan?,
        confirmedAlarm: AlarmPlan?,
        confirmedPlan: MorningPlan?,
        storedAt: Date
    ) {
        self.lastSuggestedPlan = lastSuggestedPlan
        self.confirmedAlarm = confirmedAlarm
        self.confirmedPlan = confirmedPlan
        self.storedAt = storedAt
    }
}

/// 计划缓存存取（A6）：读取失败/重启后“保留最近可显示状态”的数据基础。
public actor PlanCacheStore {
    private static let key = "a6.planCache"
    private let backing: any SettingsBacking

    public init(backing: any SettingsBacking) {
        self.backing = backing
    }

    public func load() async throws -> StoredPlanRecord? {
        try SettingsCodec.decode(StoredPlanRecord.self, from: backing.loadData(key: Self.key))
    }

    public func save(_ record: StoredPlanRecord) async throws {
        try backing.saveData(SettingsCodec.encode(record), key: Self.key)
    }

    public func deleteAllOwned() async throws -> Int {
        let exists = try await load() != nil
        try backing.remove(key: Self.key)
        return exists ? 1 : 0
    }
}
