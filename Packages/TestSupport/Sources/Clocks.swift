// TestSupport/Clocks.swift
// 时间源测试替身。规则：测试不得依赖 Date.now（AGENTS.md §6）。

import Foundation
import CoreDomain

/// 固定时钟：始终返回注入时刻，保证可重放。
public struct FixedClock: ClockProviding {
    private let instant: Date

    public init(_ instant: Date) {
        self.instant = instant
    }

    public func now() -> Date { instant }
}

/// 手动时钟：测试内显式推进时间（如模拟 Wake Check 超时）。
public final class ManualClock: ClockProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    public init(startingAt instant: Date) {
        self.current = instant
    }

    public func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    public func advance(by minutes: Minutes) {
        lock.lock()
        defer { lock.unlock() }
        current = current.addingTimeInterval(minutes.seconds)
    }

    public func set(_ instant: Date) {
        lock.lock()
        defer { lock.unlock() }
        current = instant
    }
}

/// 系统时钟：仅供生产 Adapter 装配使用；任何测试禁止注入本类型。
public struct SystemClock: ClockProviding {
    public init() {}
    public func now() -> Date { Date() }
}
