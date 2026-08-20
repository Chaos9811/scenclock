import CoreDomain
import Foundation

public struct AlarmSoundResource: Hashable, Codable, Sendable {
    /// 不含扩展名的稳定资源标识；真实格式由 AlarmKit Spike 决定。
    public let resourceIdentifier: String

    public init(resourceIdentifier: String) {
        self.resourceIdentifier = resourceIdentifier
    }
}

public struct AlarmSoundResolution: Hashable, Codable, Sendable {
    public let requestedPreset: AlarmSoundPreset
    public let effectivePreset: AlarmSoundPreset
    public let resource: AlarmSoundResource?
    public let didFallBackToSystemDefault: Bool

    public init(
        requestedPreset: AlarmSoundPreset,
        effectivePreset: AlarmSoundPreset,
        resource: AlarmSoundResource?,
        didFallBackToSystemDefault: Bool
    ) {
        self.requestedPreset = requestedPreset
        self.effectivePreset = effectivePreset
        self.resource = resource
        self.didFallBackToSystemDefault = didFallBackToSystemDefault
    }
}

public protocol AlarmSoundResourceInspecting: Sendable {
    func resourceExists(identifier: String) -> Bool
}

public struct SetBasedSoundResourceInspector: AlarmSoundResourceInspecting {
    private let availableIdentifiers: Set<String>

    public init(availableIdentifiers: Set<String>) {
        self.availableIdentifiers = availableIdentifiers
    }

    public func resourceExists(identifier: String) -> Bool {
        availableIdentifiers.contains(identifier)
    }
}

/// 六个冻结预设的唯一资源目录。未交付素材时自然回退系统默认。
public struct AlarmSoundCatalog: Sendable {
    public static let stableResources: [AlarmSoundPreset: AlarmSoundResource] = [
        .departure: AlarmSoundResource(resourceIdentifier: "alarm_departure"),
        .morningMist: AlarmSoundResource(resourceIdentifier: "alarm_morning_mist"),
        .clearSignal: AlarmSoundResource(resourceIdentifier: "alarm_clear_signal"),
        .importantDay: AlarmSoundResource(resourceIdentifier: "alarm_important_day"),
        .wakeCheck: AlarmSoundResource(resourceIdentifier: "alarm_wake_check"),
    ]

    private let inspector: any AlarmSoundResourceInspecting

    public init(inspector: any AlarmSoundResourceInspecting) {
        self.inspector = inspector
    }

    public func resolve(_ preset: AlarmSoundPreset) -> AlarmSoundResolution {
        guard preset != .systemDefault,
              let resource = Self.stableResources[preset],
              inspector.resourceExists(identifier: resource.resourceIdentifier) else {
            return AlarmSoundResolution(
                requestedPreset: preset,
                effectivePreset: .systemDefault,
                resource: nil,
                didFallBackToSystemDefault: preset != .systemDefault
            )
        }
        return AlarmSoundResolution(
            requestedPreset: preset,
            effectivePreset: preset,
            resource: resource,
            didFallBackToSystemDefault: false
        )
    }
}
