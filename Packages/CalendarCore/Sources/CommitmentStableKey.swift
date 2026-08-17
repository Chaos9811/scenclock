// CalendarCore/CommitmentStableKey.swift | Owner: 开发者 A（A1）
// 承诺候选稳定键生成。
// 契约（CoreDomain/IDs.swift EventID 注释、Contracts/InterfaceContracts.md）：
// - 系统日历候选：providerID + calendarID + eventID + occurrenceStart 的组合哈希；
// - 手动重要日：`manual:<本地键>`，与系统键空间不冲突；
// - 必须确定性：同一输入在任意平台/任意次调用产生同一 EventID（纯 Swift，不依赖 CryptoKit）。

import Foundation
import CoreDomain

public enum CommitmentStableKey {

    /// 系统日历候选的稳定键。
    /// - Parameters:
    ///   - providerID: 提供方标识（如 "eventkit"；不得按日历名称猜测提供方，PRD §15.3）。
    ///   - calendarID: 日历（来源内日历）标识。
    ///   - eventID: 事件标识（重复事件为同一值）。
    ///   - occurrenceStart: 本次 occurrence 的开始时刻（重复事件展开后各不相同）。
    /// 时间使用 epoch 毫秒编码，避免日期格式化的 locale 差异破坏确定性。
    public static func systemEventID(
        providerID: String,
        calendarID: String,
        eventID: String,
        occurrenceStart: Date
    ) -> EventID {
        let epochMillis = Int64((occurrenceStart.timeIntervalSince1970 * 1000).rounded())
        let material = "\(providerID)|\(calendarID)|\(eventID)|\(epochMillis)"
        return EventID(rawValue: "cal:\(fnv1a64Hex(material))")!
    }

    /// 手动重要日的稳定键（无系统来源；`manual:` 前缀，见 IDs.swift 约定）。
    /// - Parameter localKey: 创建时本地生成的唯一键（UUID 字符串），非空。
    /// - Returns: nil 当 localKey 为空。
    public static func manualEventID(localKey: String) -> EventID? {
        guard !localKey.isEmpty else { return nil }
        return EventID(rawValue: "manual:\(localKey)")
    }

    // MARK: - 内部

    /// FNV-1a 64 位哈希（确定性、零依赖；只用于键生成，不用于安全用途）。
    private static func fnv1a64Hex(_ string: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        // 纯 Swift 十六进制编码 + 左补零，避免 String(format:) 的平台差异。
        var hex = String(hash, radix: 16)
        while hex.count < 16 { hex = "0" + hex }
        return hex
    }
}
