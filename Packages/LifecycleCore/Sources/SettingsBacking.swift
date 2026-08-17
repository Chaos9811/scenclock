// LifecycleCore/SettingsBacking.swift | Owner: 开发者 A（A6）
// 设置持久化端口与纯 Swift 适配器（ADR-0008 §2）。
// 领域 Store 只依赖 SettingsBacking 端口；SwiftData 适配器缓行（OD-15），
// 若未来采用 SwiftData 或共享 Schema 必须先提 CR 与迁移说明。
// 只保存最小必要数据；不持久化事件备注、参与者或位置轨迹（AGENTS.md §5.8）。

import CoreDomain
import Foundation

/// 持久化端口：键值 Data 存取。实现必须原子写入，失败抛错不得吞掉。
public protocol SettingsBacking: Sendable {
    func loadData(key: String) throws -> Data?
    func saveData(_ data: Data, key: String) throws
    func remove(key: String) throws
    /// 删除本 backing 下全部数据（A 侧 deletion participant 消费）；返回被删除的键数量。
    @discardableResult
    func removeAll() throws -> Int
}

/// 内存适配器：测试与无磁盘需求场景的默认实现。支持注入失败（删除部分失败测试）。
/// SettingsBacking 是同步端口，actor 无法满足非隔离要求：用锁保护内部状态（同 ManualClock 模式）。
public final class InMemorySettingsBacking: SettingsBacking, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]
    /// 命中这些键的操作抛出注入错误（模拟磁盘/数据库失败，不得吞掉）。
    private var failingKeys: Set<String> = []
    private var injectedError: Error = AppError.alarmPersistenceFailed

    public init() {}

    public func setFailingKeys(_ keys: Set<String>, error: Error? = nil) {
        lock.lock()
        failingKeys = keys
        if let error { injectedError = error }
        lock.unlock()
    }

    private func check(_ key: String) throws {
        if failingKeys.contains(key) { throw injectedError }
    }

    public func loadData(key: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        try check(key)
        return storage[key]
    }

    public func saveData(_ data: Data, key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try check(key)
        storage[key] = data
    }

    public func remove(key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try check(key)
        storage.removeValue(forKey: key)
    }

    public func removeAll() throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        if !failingKeys.isEmpty { throw injectedError }
        let count = storage.count
        storage.removeAll()
        return count
    }

    public var storedKeyCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.count
    }
}

/// JSON 文件适配器：每键一个 .json 文件，原子写入（Foundation 跨平台可用）。
/// 文件名对键做白名单转义，避免路径注入与跨平台非法字符。
public struct JSONFileSettingsBacking: SettingsBacking {
    public let directoryURL: URL

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    private func fileURL(for key: String) -> URL {
        let safe = key.map { character -> String in
            let isAllowed = character.isLetter || character.isNumber || character == "-" || character == "_"
            return isAllowed ? String(character) : "_x\(String(format: "%02x", character.asciiValue ?? 0))_"
        }.joined()
        return directoryURL.appendingPathComponent(safe + ".json")
    }

    public func loadData(key: String) throws -> Data? {
        let url = fileURL(for: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    public func saveData(_ data: Data, key: String) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        // 原子写入：写入失败不得留下半截文件。
        try data.write(to: fileURL(for: key), options: .atomic)
    }

    public func remove(key: String) throws {
        let url = fileURL(for: key)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    public func removeAll() throws -> Int {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directoryURL, includingPropertiesForKeys: nil
        ) else {
            return 0
        }
        var count = 0
        var firstError: Error?
        for entry in entries where entry.pathExtension == "json" {
            do {
                try FileManager.default.removeItem(at: entry)
                count += 1
            } catch where firstError == nil {
                firstError = error
            }
        }
        if let firstError { throw firstError }
        return count
    }
}

/// Store 层编解码帮助：失败统一映射为 AppError.alarmPersistenceFailed（不得吞掉）。
enum SettingsCodec {
    static func decode<T: Decodable>(_ type: T.Type, from data: Data?) throws -> T? {
        guard let data else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AppError.alarmPersistenceFailed
        }
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            throw AppError.alarmPersistenceFailed
        }
    }
}
