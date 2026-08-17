// OnboardingFeature/OnboardingFlow.swift | Owner: 开发者 A（A4）
// Onboarding 流程的纯领域状态机（State/Action/reduce），不依赖 SwiftUI：
// - 三页以内：价值说明 -> 日历用途 -> 准备时间（Prompt A4 Screens）；
// - 允许稍后连接日历：onboarding 只记录意图，绝不提前弹任何权限请求
//   （首次正式确认才请求闹钟权限是 B1 的合同；日历权限同理按需请求）；
// - 展示层（macOS 侧补完）只绑定本文件的 State/Action，不复制流程逻辑。

import Foundation
import CoreDomain

/// Onboarding 页面（顺序即展示顺序）。
public enum OnboardingPage: Int, Hashable, Sendable, CaseIterable {
    /// 价值说明：为什么起、几点起、最晚何时行动，一个早晨一个主计划。
    case valueProposition
    /// 日历用途：日历只用于推导明早计划，不上传、不分析全天日程。
    case calendarUsage
    /// 准备时间：洗漱/通勤等时长决定起床时间，可用模板复用。
    case prepTime

    public var isLast: Bool { self == Self.allCases.last }
}

/// 用户对“连接日历”的选择。仅记录意图，不触发系统权限弹窗。
public enum CalendarConnectIntent: Hashable, Sendable {
    case connectAfterOnboarding
    case later
}

/// Onboarding 状态（View State）。
public struct OnboardingState: Hashable, Sendable {
    public var page: OnboardingPage
    public var calendarIntent: CalendarConnectIntent?
    public var isCompleted: Bool

    public init(
        page: OnboardingPage = .valueProposition,
        calendarIntent: CalendarConnectIntent? = nil,
        isCompleted: Bool = false
    ) {
        self.page = page
        self.calendarIntent = calendarIntent
        self.isCompleted = isCompleted
    }
}

/// Onboarding 动作（Action）。
public enum OnboardingAction: Hashable, Sendable {
    case next
    case back
    /// 最后一页选择“完成后连接日历”。
    case connectCalendarAfterOnboarding
    /// 允许稍后连接日历（首页/日历页均可选）。
    case connectCalendarLater
    /// 最后一页完成 onboarding。
    case finish
}

/// 纯函数状态机。UI 侧通过 reduce 驱动；任何权限请求都不在本层发生。
public enum OnboardingFlow {

    public static func reduce(_ state: OnboardingState, _ action: OnboardingAction) -> OnboardingState {
        guard !state.isCompleted else { return state }
        var next = state
        switch action {
        case .next:
            if let nextPage = OnboardingPage(rawValue: state.page.rawValue + 1) {
                next.page = nextPage
            }
        case .back:
            if let prevPage = OnboardingPage(rawValue: state.page.rawValue - 1) {
                next.page = prevPage
            }
        case .connectCalendarAfterOnboarding:
            next.calendarIntent = .connectAfterOnboarding
        case .connectCalendarLater:
            next.calendarIntent = .later
        case .finish:
            guard state.page.isLast else { return state }
            next.isCompleted = true
        }
        return next
    }
}

public enum OnboardingFeatureModuleInfo {
    public static let owner = "开发者 A"
    public static let status = "a4-presentation-layer"
}
