import CoreDomain
import Foundation

/// AlarmKit 授权状态的领域化结果。系统框架类型不得离开 AlarmCore。
public enum AlarmSystemAuthorizationState: String, Codable, Sendable {
    case notDetermined
    case denied
    case authorized
    case unsupported
}

/// 系统成功创建主闹钟后返回的最小事实。
public struct SystemScheduledAlarm: Hashable, Codable, Sendable {
    public let mainAlarmID: MainAlarmID
    public let didFallBackToSystemDefaultSound: Bool

    public init(mainAlarmID: MainAlarmID, didFallBackToSystemDefaultSound: Bool) {
        self.mainAlarmID = mainAlarmID
        self.didFallBackToSystemDefaultSound = didFallBackToSystemDefaultSound
    }
}

/// AlarmKit 的唯一适配边界。具体实现必须把系统错误转换为 AppError。
public protocol AlarmSystemScheduling: Sendable {
    func authorizationState() async -> AlarmSystemAuthorizationState
    func requestAuthorization() async throws -> AlarmSystemAuthorizationState
    func scheduleMainAlarm(for plan: AlarmPlan) async throws -> SystemScheduledAlarm
    /// 取消必须幂等：目标已经不存在时也视为成功。
    func cancelMainAlarm(id: MainAlarmID) async throws
    func scheduledMainAlarmIDs() async throws -> Set<MainAlarmID>
}

/// 当前环境没有经过验证的 AlarmKit SDK 时使用的安全适配器。
/// 它永远不会伪造系统闹钟或成功回执。
public struct UnsupportedAlarmSystemScheduler: AlarmSystemScheduling {
    public init() {}

    public func authorizationState() async -> AlarmSystemAuthorizationState { .unsupported }

    public func requestAuthorization() async throws -> AlarmSystemAuthorizationState {
        throw AppError.alarmUnsupportedSystem
    }

    public func scheduleMainAlarm(for plan: AlarmPlan) async throws -> SystemScheduledAlarm {
        throw AppError.alarmUnsupportedSystem
    }

    public func cancelMainAlarm(id: MainAlarmID) async throws {
        throw AppError.alarmUnsupportedSystem
    }

    public func scheduledMainAlarmIDs() async throws -> Set<MainAlarmID> {
        throw AppError.alarmUnsupportedSystem
    }
}
