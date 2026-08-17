// LifecycleCore/SettingsViewContracts.swift | Owner: 开发者 A（A6）
// 向 B 的 SettingsFeature 发布的小型 View State/Action/Route 契约。
// B 只凭这些类型组合设置界面，不复制 Calendar/Planning/Weather 逻辑，
// 不接触 EKEvent、WeatherKit、SwiftData ModelContext 或无约束字典。

import CoreDomain
import Foundation
import WeatherCore

// MARK: - 路由

public enum PlanningSettingsRoute: Hashable, Sendable {
    case templateList
    case templateEditor(MorningTemplateID?)
    case calendarSources
    case weatherLocation
    case calendarSyncHelp
}

// MARK: - 早晨模板

public struct TemplateListViewState: Hashable, Sendable {
    public let templates: [MorningTemplate]
    /// 刷新管线当前使用的模板（列表中第一个）。
    public let activeTemplateID: MorningTemplateID?

    public init(templates: [MorningTemplate], activeTemplateID: MorningTemplateID?) {
        self.templates = templates
        self.activeTemplateID = activeTemplateID
    }
}

public enum TemplateListAction: Hashable, Sendable {
    case save(MorningTemplate)
    case delete(MorningTemplateID)
}

// MARK: - 日历来源选择

public struct CalendarSourcesViewState: Hashable, Sendable {
    public let sources: [CalendarSource]
    public let selections: [CalendarSelection]
    public let syncHelp: CalendarSyncHelpState

    public init(sources: [CalendarSource], selections: [CalendarSelection], syncHelp: CalendarSyncHelpState) {
        self.sources = sources
        self.selections = selections
        self.syncHelp = syncHelp
    }
}

public enum CalendarSourcesAction: Hashable, Sendable {
    /// 保存整组选择（含启用状态与优先级数字；越小越优先）。
    case save([CalendarSelection])
}

/// “第三方日历未出现在 iPhone 日历中”的帮助状态。
/// 纪律（A6 Prompt）：不得根据来源名称断言某个账户一定是 Google，也不实现 OAuth。
public struct CalendarSyncHelpState: Hashable, Sendable {
    public let visible: Bool
    public let guidanceText: String

    public init(visible: Bool, guidanceText: String) {
        self.visible = visible
        self.guidanceText = guidanceText
    }

    /// 提供方无关的默认文案：指向系统日历账户设置，不点名任何服务。
    public static let providerAgnosticDefault = CalendarSyncHelpState(
        visible: true,
        guidanceText: "如果某个日历账户的事件没有出现在本机日历中，请在系统设置的“日历 > 账户”中确认该账户已添加并开启日历同步。"
    )
}

// MARK: - 天气位置

public struct WeatherLocationViewState: Hashable, Sendable {
    public let preference: WeatherLocationPreference?
    /// Apple Weather 归因要求（设置页必须展示；不进 Analytics）。
    public let attribution: WeatherAttributionRequirement

    public init(preference: WeatherLocationPreference?, attribution: WeatherAttributionRequirement) {
        self.preference = preference
        self.attribution = attribution
    }
}

public enum WeatherLocationAction: Hashable, Sendable {
    case chooseFixedCity(WeatherLocationPreference.FixedCity)
    /// 只有此动作才允许触发 When In Use / 一次性定位请求。
    case chooseCurrentLocation
}
