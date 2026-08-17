// CoreDomain/AppError.swift
// 统一项目错误目录（A0 冻结，见 Contracts/ErrorCatalog.md）。
// 规则：
// - 系统框架原始错误必须转换为 AppError，不把原始错误字符串当作 UI 文案（AGENTS.md §6）；
// - AppError 不得携带系统错误原文或敏感日历内容；
// - 排程失败不得展示成功（AGENTS.md §3）。

import Foundation

public enum AppError: Error, Hashable, Sendable {
    // ── 闹钟排程（B1 消费）──────────────────────────────────
    /// AlarmKit 授权被拒绝 / 未授权。首次正式确认才请求权限。
    case alarmPermissionDenied
    /// 当前系统不支持所需闹钟能力（unsupportedSystem）。
    case alarmUnsupportedSystem
    /// 系统排程失败（不携带系统错误原文）。
    case alarmSchedulingFailed
    /// 系统排程成功但本地持久化失败：必须执行补偿事务（B1）。
    case alarmPersistenceFailed
    /// 本地记录与系统状态不一致，需 reconcile。
    case alarmSystemMismatch
    /// 补偿失败 / 无法证明系统状态：进入 orphan/needsAttention，阻止盲目重试。
    case alarmOrphanNeedsAttention
    /// 对已排程计划使用了新的 commandID（重复确认保护）。
    case alarmPlanAlreadyScheduled(AlarmPlanID)

    // ── 日历（A1 消费）─────────────────────────────────────
    case calendarAccessDenied
    case calendarSourceVanished(CalendarSourceID)
    /// 读取失败：必须保留已排程闹钟，不得产生取消命令。
    case calendarReadFailed

    // ── 天气（A3 消费）─────────────────────────────────────
    /// 过期 / 无位置 / 网络失败 / WeatherKit 错误：隐藏建议，不影响 AlarmPlan。
    case weatherUnavailable
    case locationDenied

    // ── 输入与删除 ─────────────────────────────────────────
    /// 非法输入。参数只允许字段名等不敏感描述。
    case invalidInput(fieldName: String)
    case notFound(entity: String)
    case conflict(reason: String)
    /// 统一删除出现部分失败：以 DeletionReport 为准，不得显示“全部删除成功”。
    case deletionPartialFailure
}

extension AppError {
    /// 失败是否允许以同一 commandID 安全重试（B1/B3 恢复闭环）。
    public var isRetryableWithSameCommand: Bool {
        switch self {
        case .alarmPermissionDenied,
             .alarmSchedulingFailed,
             .alarmPersistenceFailed:
            return true
        case .alarmUnsupportedSystem,
             .alarmSystemMismatch,
             .alarmOrphanNeedsAttention,
             .alarmPlanAlreadyScheduled,
             .calendarAccessDenied,
             .calendarSourceVanished,
             .calendarReadFailed,
             .weatherUnavailable,
             .locationDenied,
             .invalidInput,
             .notFound,
             .conflict,
             .deletionPartialFailure:
            return false
        }
    }

    /// 是否会破坏已排程闹钟（用于 A 侧防御性断言与测试）。
    public var mustNotCancelScheduledAlarm: Bool {
        switch self {
        case .calendarReadFailed, .calendarSourceVanished, .calendarAccessDenied,
             .weatherUnavailable, .locationDenied:
            return true
        default:
            return false
        }
    }
}
