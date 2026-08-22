// SettingsFeature/PlanningSettingsModels.swift | Owner: 开发者 B
// B 侧薄组合层：只消费 LifecycleCore 发布的 State/Action，并把操作委托给领域协议。

import CoreDomain
import LifecycleCore

/// 早晨模板设置组合。模板校验、不可删除规则和持久化均由 A 侧 Store 负责。
public actor TemplateListSettingsModel {
    private let store: any MorningTemplateStoring

    public init(store: any MorningTemplateStoring) {
        self.store = store
    }

    public func load() async throws -> TemplateListViewState {
        let templates = try await store.loadAll()
        return TemplateListViewState(
            templates: templates,
            activeTemplateID: templates.first?.id
        )
    }

    public func perform(_ action: TemplateListAction) async throws {
        switch action {
        case .save(let template):
            try await store.save(template)
        case .delete(let id):
            try await store.delete(id: id)
        }
    }
}

/// 日历来源设置组合。只读取规范化来源并保存整组选择，不访问 EventKit 或推断提供方。
public actor CalendarSourcesSettingsModel {
    private let calendar: any CalendarProviding
    private let selections: any CalendarSelectionStoring

    public init(
        calendar: any CalendarProviding,
        selections: any CalendarSelectionStoring
    ) {
        self.calendar = calendar
        self.selections = selections
    }

    public func load() async throws -> CalendarSourcesViewState {
        let visibleSources = try await calendar.visibleSources()
        let savedSelections = try await selections.loadSelections()
        return CalendarSourcesViewState(
            sources: visibleSources,
            selections: savedSelections,
            syncHelp: .providerAgnosticDefault
        )
    }

    public func perform(_ action: CalendarSourcesAction) async throws {
        switch action {
        case .save(let updatedSelections):
            try await selections.save(updatedSelections)
        }
    }
}

/// 天气位置设置组合。此层只保存用户选择，不请求定位或调用 WeatherKit。
public actor WeatherLocationSettingsModel {
    private let store: any WeatherLocationStoring

    public init(store: any WeatherLocationStoring) {
        self.store = store
    }

    public func load() async throws -> WeatherLocationViewState {
        WeatherLocationViewState(
            preference: try await store.loadPreference(),
            attribution: .init()
        )
    }

    public func perform(_ action: WeatherLocationAction) async throws {
        switch action {
        case .chooseFixedCity(let city):
            try await store.save(.fixedCity(city))
        case .chooseCurrentLocation:
            try await store.save(.currentLocationOnDemand)
        }
    }
}
