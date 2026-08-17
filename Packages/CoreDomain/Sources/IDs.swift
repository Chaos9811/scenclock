// CoreDomain/IDs.swift
// 强类型领域 ID（A0 冻结）。
// 所有 ID 为不可变 String 封装：Hashable、Sendable、Codable（RawRepresentable<String> 自动合成）。
// 跨模块只传 ID / 领域模型 / 命令 / 事件，不传可变对象引用（AGENTS.md §6）。

import Foundation

/// 领域 ID 的共同约束。RawRepresentable + String 自动获得 Codable 合成。
public protocol DomainID: RawRepresentable, Hashable, Sendable, CustomStringConvertible
where RawValue == String {}

extension DomainID {
    public var description: String { rawValue }

    /// 生产环境生成随机 ID；测试必须使用显式 rawValue 构造，保证可重放。
    public static func generate() -> Self {
        Self(rawValue: UUID().uuidString)!
    }
}

/// 承诺候选的稳定键。
/// A1 约定：providerID + calendarID + eventID + occurrenceStart 组合哈希，
/// 手动重要日使用 `manual:<本地生成 UUID>` 前缀形式，保证与系统日历键空间不冲突。
public struct EventID: DomainID, Codable {
    public let rawValue: String
    /// 可失败构造：空字符串非法（显式声明，避免 RawRepresentable 自动合成不可失败版本）。
    public init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

/// 命令幂等键。同一次“确认并排程”的重试必须复用同一 CommandID（B1 幂等语义）。
public struct CommandID: DomainID, Codable {
    public let rawValue: String
    /// 可失败构造：空字符串非法（显式声明，避免 RawRepresentable 自动合成不可失败版本）。
    public init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

/// 明早计划 / 已确认闹钟计划的同一性 ID（计划与其闹钟共享一个 ID）。
public struct AlarmPlanID: DomainID, Codable {
    public let rawValue: String
    /// 可失败构造：空字符串非法（显式声明，避免 RawRepresentable 自动合成不可失败版本）。
    public init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

/// 领域封装后的系统主闹钟引用（AlarmKit 原始标识不得越过 AlarmCore 边界）。
public struct MainAlarmID: DomainID, Codable {
    public let rawValue: String
    /// 可失败构造：空字符串非法（显式声明，避免 RawRepresentable 自动合成不可失败版本）。
    public init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

/// Wake Check 备用闹钟（feature flag 后）的领域引用。
public struct WakeCheckAlarmID: DomainID, Codable {
    public let rawValue: String
    /// 可失败构造：空字符串非法（显式声明，避免 RawRepresentable 自动合成不可失败版本）。
    public init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

/// 一次响铃到清醒确认的会话 ID。
public struct WakeSessionID: DomainID, Codable {
    public let rawValue: String
    /// 可失败构造：空字符串非法（显式声明，避免 RawRepresentable 自动合成不可失败版本）。
    public init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

/// 早晨模板 ID（A6 MorningTemplateStoring）。
public struct MorningTemplateID: DomainID, Codable {
    public let rawValue: String
    /// 可失败构造：空字符串非法（显式声明，避免 RawRepresentable 自动合成不可失败版本）。
    public init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

/// 设备可见日历来源 ID（A1 CalendarCore）。不得按名称猜测提供方（如 Google）。
public struct CalendarSourceID: DomainID, Codable {
    public let rawValue: String
    /// 可失败构造：空字符串非法（显式声明，避免 RawRepresentable 自动合成不可失败版本）。
    public init?(rawValue: String) {
        guard !rawValue.isEmpty else { return nil }
        self.rawValue = rawValue
    }
}

/// 分钟数时长值类型。
/// - 负数非法：可失败构造强制“非法时长必须拒绝”（A2/A6）；
/// - 时间计算只允许通过 Minutes 表达通勤、准备、缓冲等时长。
public struct Minutes: Hashable, Sendable, Codable, Comparable {
    public let value: Int

    public init?(_ value: Int) {
        guard value >= 0, value <= 24 * 60 else { return nil }
        self.value = value
    }

    public static let zero = Minutes(0)!

    public static func < (lhs: Minutes, rhs: Minutes) -> Bool {
        lhs.value < rhs.value
    }

    public var seconds: TimeInterval { TimeInterval(value * 60) }
}
