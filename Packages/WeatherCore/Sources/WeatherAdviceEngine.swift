// WeatherCore/WeatherAdviceEngine.swift
// A3 交付：确定性单动作天气建议引擎。
// 契约：CoreDomain/Weather.swift（WeatherAdvice/WeatherAdviceKind/WeatherSceneDescriptor）、
// ADR-0004（优先级与阈值）、Prompt A3（窗口规则与文案约束）。
//
// 规则摘要：
// - 出门型（inPerson）：latestActionAt 附近约 2 小时（±60 分钟）；
//   线上/居家（online）：wakeAt 附近约 3 小时（±90 分钟），且只提示明显风险。
// - 最多返回一个动作或 nil；优先级 safety > precipitation > apparentTemperature
//   > uvIndex > wind（WeatherAdviceKind 已冻结）。
// - 普通天气不返回“天气正常 / 不用带伞”（无动作即 nil）。
// - 严重天气按 SevereWeatherCategory 区分六类，各有独立安全动作。
// - 快照过期 / 窗口内无样本 → insight 为 nil（调用方映射 unavailable，不影响 AlarmPlan）。

import CoreDomain
import Foundation

/// 一次可用的天气解读：最多一个动作 + 场景描述符。
public struct WeatherInsight: Hashable, Sendable {
    public let advice: WeatherAdvice?
    public let scene: WeatherSceneDescriptor

    public init(advice: WeatherAdvice?, scene: WeatherSceneDescriptor) {
        self.advice = advice
        self.scene = scene
    }
}

public enum WeatherAdviceEngine {
    /// 出门型计划的建议窗口：latestActionAt ± 60 分钟（约 2 小时）。
    public static let inPersonWindowRadius: TimeInterval = 60 * 60
    /// 线上/居家计划的建议窗口：wakeAt ± 90 分钟（约 3 小时）。
    public static let onlineWindowRadius: TimeInterval = 90 * 60

    /// 依据承诺的到场形态选择建议窗口中心与半径。
    /// 窗口中心：出门型 = latestActionAt；线上/居家 = wakeAt。
    public static func adviceWindow(
        format: CommitmentFormat,
        plan: MorningPlan
    ) -> (center: Date, radius: TimeInterval) {
        switch format {
        case .inPerson:
            return (plan.latestActionAt, inPersonWindowRadius)
        case .online:
            return (plan.wakeAt, onlineWindowRadius)
        }
    }

    /// 计算天气解读（形态取自 plan.breakdown.format，调用方无需重复传入）。
    /// 返回 nil（= 调用方按 unavailable 处理，UI 隐藏天气区）的条件：
    /// 快照超过阈值有效期、快照无样本、或窗口内没有任何样本。
    /// 引擎绝不修改计划时间、绝不触碰 AlarmPlan。
    public static func insight(
        snapshot: WeatherSnapshot,
        plan: MorningPlan,
        now: Date,
        thresholds: WeatherThresholds = WeatherThresholds()
    ) -> WeatherInsight? {
        guard now.timeIntervalSince(snapshot.fetchedAt) <= thresholds.cacheMaxAge,
              !snapshot.hourlySamples.isEmpty else {
            return nil
        }
        let window = adviceWindow(format: plan.breakdown.format, plan: plan)
        let samples = snapshot.hourlySamples.filter {
            abs($0.startsAt.timeIntervalSince(window.center)) <= window.radius
        }
        guard !samples.isEmpty else { return nil }
        return WeatherInsight(
            advice: advice(in: samples, thresholds: thresholds),
            scene: scene(in: samples, thresholds: thresholds)
        )
    }

    /// 优先级单动作：safety > precipitation > apparentTemperature > uvIndex > wind。
    /// 每一级最多产生一个动作；命中即返回，不再向下。
    static func advice(in samples: [HourWeatherSample], thresholds: WeatherThresholds) -> WeatherAdvice? {
        // 1) safety：严重类别各有独立动作，禁止泛化。
        if let category = severeCategory(in: samples, thresholds: thresholds) {
            return WeatherAdvice(kind: .safety, actionText: category.safetyActionText)
        }
        // 2) precipitation：明显降水风险（ADR-0004 §3：概率达阈即提示，避免漏报）。
        if samples.contains(where: { ($0.precipitationChance ?? 0) >= thresholds.precipitationChance }) {
            return WeatherAdvice(kind: .precipitation, actionText: "出门记得带伞")
        }
        // 3) apparentTemperature：低温保暖（高温已在 safety 级处理为 extremeHeat）。
        if samples.contains(where: { ($0.apparentTemperatureCelsius ?? .infinity) <= thresholds.coldCelsius }) {
            return WeatherAdvice(kind: .apparentTemperature, actionText: "低温注意保暖")
        }
        // 4) uvIndex：防晒。
        if samples.contains(where: { ($0.uvIndex ?? 0) >= thresholds.uvIndex }) {
            return WeatherAdvice(kind: .uvIndex, actionText: "出门注意防晒")
        }
        // 5) wind：防风（强风已在 safety 级处理）。
        if samples.contains(where: { ($0.windSpeedKilometersPerHour ?? 0) >= thresholds.windKilometersPerHour }) {
            return WeatherAdvice(kind: .wind, actionText: "出门注意防风")
        }
        // 普通天气：无动作（绝不输出“天气正常 / 不用带伞”）。
        return nil
    }

    /// 严重类别判定（顺序即类别内部优先级）：
    /// thunderstorm > snowIce > heavyRain > strongWind > extremeHeat > unknownSevere。
    static func severeCategory(in samples: [HourWeatherSample], thresholds: WeatherThresholds) -> SevereWeatherCategory? {
        let codes = Set(samples.map(\.conditionCode))
        if codes.contains(WeatherConditionCode.thunderstorm) { return .thunderstorm }
        if codes.contains(where: WeatherConditionCode.isSnowIce.contains) { return .snowIce }
        if codes.contains(WeatherConditionCode.heavyRain) { return .heavyRain }
        if samples.contains(where: { ($0.windSpeedKilometersPerHour ?? 0) >= thresholds.strongWindKilometersPerHour }) {
            return .strongWind
        }
        if samples.contains(where: { ($0.apparentTemperatureCelsius ?? -.infinity) >= thresholds.hotCelsius }) {
            return .extremeHeat
        }
        if codes.contains(WeatherConditionCode.severeAlert) { return .unknownSevere }
        return nil
    }

    /// 场景描述符（AGENTS.md §5.6）：MotionScenes 只凭此渲染，不导入 WeatherKit。
    static func scene(in samples: [HourWeatherSample], thresholds: WeatherThresholds) -> WeatherSceneDescriptor {
        let codes = Set(samples.map(\.conditionCode))
        let category = severeCategory(in: samples, thresholds: thresholds)
        switch category {
        case .thunderstorm, .unknownSevere:
            return .severe
        case .snowIce:
            return .snowIce
        case .heavyRain:
            return .rain
        case .strongWind:
            return .windy
        case .extremeHeat:
            return .clearUV
        case nil:
            break
        }
        if codes.contains(where: WeatherConditionCode.isRainy.contains) { return .rain }
        let maxWind = samples.compactMap(\.windSpeedKilometersPerHour).max() ?? 0
        if maxWind >= thresholds.windKilometersPerHour { return .windy }
        if codes.contains(WeatherConditionCode.fog) {
            let apparents = samples.compactMap(\.apparentTemperatureCelsius)
            let isCold = apparents.contains(where: { $0 <= 5 })
            return isCold ? .coldFog : .cloudy
        }
        let maxUV = samples.compactMap(\.uvIndex).max() ?? 0
        let isClear = codes.contains(WeatherConditionCode.clear) || codes.contains(WeatherConditionCode.mostlyClear)
        if maxUV >= thresholds.uvIndex && isClear { return .clearUV }
        if codes.contains(WeatherConditionCode.cloudy)
            || codes.contains(WeatherConditionCode.partlyCloudy) {
            return .cloudy
        }
        return .neutralDawn
    }

    /// 动作文案校验：2–8 个汉字（CJK 统一表意文字），不含其它字符。
    /// 引擎内置文案全部满足；Adapter 或未来配置不得注入越界文案。
    public static func isValidActionText(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard (2...8).contains(scalars.count) else { return false }
        return scalars.allSatisfy {
            ($0.value >= 0x4E00 && $0.value <= 0x9FFF)
        }
    }
}
