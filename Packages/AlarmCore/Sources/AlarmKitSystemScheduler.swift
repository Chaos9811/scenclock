#if os(iOS) && canImport(AlarmKit) && canImport(AppIntents)
import ActivityKit
import AlarmKit
import AppIntents
import AudioCore
import CoreDomain
import Foundation
import SwiftUI

/// Framework-neutral authorization values used by the injectable AlarmKit client boundary.
enum AlarmKitClientAuthorizationState: Equatable, Sendable {
    case notDetermined
    case denied
    case authorized
    case unknown
}

/// Framework-neutral sound request. AlarmKit's AlertSound never crosses this file.
enum AlarmKitClientSound: Equatable, Sendable {
    case systemDefault
    case named(String)
}

/// Everything the live AlarmKit client needs to create one fixed-date main alarm.
struct AlarmKitClientScheduleRequest: Equatable, Sendable {
    let requestedID: UUID
    let alarmPlanID: String
    let ringMode: RingMode
    let wakeAt: Date
    let reasonSummary: String
    let secondaryAction: AlarmKitSecondaryActionPolicy
    let sound: AlarmKitClientSound
}

/// Injectable system boundary. Tests exercise the real Adapter against a recording client without
/// importing or leaking AlarmKit/AppIntents types.
protocol AlarmKitClient: Sendable {
    func authorizationState() async -> AlarmKitClientAuthorizationState
    func requestAuthorization() async throws -> AlarmKitClientAuthorizationState
    func schedule(_ request: AlarmKitClientScheduleRequest) async throws -> UUID
    func cancel(id: UUID) async throws
    func scheduledIDs() async throws -> Set<UUID>
}

@available(iOS 26.0, *)
private struct SituationAlarmMetadata: AlarmMetadata {
    let alarmPlanID: String
    let ringMode: String
}

/// AlarmKit's custom secondary action for important-day alarms. It only opens the app; routing to
/// A's wake screen remains an App composition responsibility once that route is delivered.
@available(iOS 26.0, *)
private struct OpenSituationAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "打开情境闹钟"
    static let description = IntentDescription("打开情境闹钟的起床页面。")
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let isDiscoverable = false

    @Parameter(title: "闹钟计划")
    var alarmPlanID: String

    init() {
        alarmPlanID = ""
    }

    init(alarmPlanID: String) {
        self.alarmPlanID = alarmPlanID
    }

    func perform() async throws -> some IntentResult {
        .result()
    }
}

/// The only production boundary that imports or calls AlarmKit/AppIntents.
/// AlarmKit values are converted to frozen domain values before returning.
@available(iOS 26.0, *)
public actor AlarmKitSystemScheduler: AlarmSystemScheduling {
    private let client: any AlarmKitClient
    private let soundCatalog: AlarmSoundCatalog

    /// No custom sound resources are declared until their file format and device behavior are
    /// verified. Custom presets therefore safely resolve to AlarmKit's system default today.
    public init() {
        client = LiveAlarmKitClient()
        soundCatalog = AlarmSoundCatalog(
            inspector: SetBasedSoundResourceInspector(availableIdentifiers: [])
        )
    }

    /// iOS contract-test entry. It remains internal so App code cannot replace the live boundary.
    init(
        client: any AlarmKitClient,
        availableSoundIdentifiers: Set<String> = []
    ) {
        self.client = client
        soundCatalog = AlarmSoundCatalog(
            inspector: SetBasedSoundResourceInspector(
                availableIdentifiers: availableSoundIdentifiers
            )
        )
    }

    public func authorizationState() async -> AlarmSystemAuthorizationState {
        Self.mapAuthorization(await client.authorizationState())
    }

    public func requestAuthorization() async throws -> AlarmSystemAuthorizationState {
        do {
            return Self.mapAuthorization(try await client.requestAuthorization())
        } catch {
            throw AppError.alarmPermissionDenied
        }
    }

    public func scheduleMainAlarm(for plan: AlarmPlan) async throws -> SystemScheduledAlarm {
        guard await client.authorizationState() == .authorized else {
            throw AppError.alarmPermissionDenied
        }

        let requestedID = UUID()
        let soundResolution = soundCatalog.resolve(plan.soundPreset)
        let sound: AlarmKitClientSound = soundResolution.resource.map {
            .named($0.resourceIdentifier)
        } ?? .systemDefault
        let request = AlarmKitClientScheduleRequest(
            requestedID: requestedID,
            alarmPlanID: plan.id.rawValue,
            ringMode: plan.ringMode,
            wakeAt: plan.wakeAt,
            reasonSummary: plan.reasonSummary,
            secondaryAction: AlarmKitSchedulingPolicy.secondaryAction(for: plan.ringMode),
            sound: sound
        )

        do {
            let actualID = try await client.schedule(request)
            guard actualID == requestedID,
                  let mainAlarmID = MainAlarmID(rawValue: actualID.uuidString) else {
                try? await client.cancel(id: actualID)
                throw AppError.alarmSystemMismatch
            }
            return SystemScheduledAlarm(
                mainAlarmID: mainAlarmID,
                didFallBackToSystemDefaultSound: soundResolution.didFallBackToSystemDefault
            )
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.alarmSchedulingFailed
        }
    }

    public func cancelMainAlarm(id: MainAlarmID) async throws {
        guard let systemID = UUID(uuidString: id.rawValue) else {
            throw AppError.alarmSystemMismatch
        }

        do {
            let current = try await client.scheduledIDs()
            guard current.contains(systemID) else { return }
            do {
                try await client.cancel(id: systemID)
            } catch {
                // Cancellation is idempotent: a concurrent disappearance is success.
                let remaining = try await client.scheduledIDs()
                guard remaining.contains(systemID) else { return }
                throw AppError.alarmSystemMismatch
            }
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.alarmSystemMismatch
        }
    }

    public func scheduledMainAlarmIDs() async throws -> Set<MainAlarmID> {
        do {
            return Set(try await client.scheduledIDs().compactMap {
                MainAlarmID(rawValue: $0.uuidString)
            })
        } catch {
            throw AppError.alarmSystemMismatch
        }
    }

    private static func mapAuthorization(
        _ state: AlarmKitClientAuthorizationState
    ) -> AlarmSystemAuthorizationState {
        switch state {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized:
            return .authorized
        case .unknown:
            return .unsupported
        }
    }
}

@available(iOS 26.0, *)
private actor LiveAlarmKitClient: AlarmKitClient {
    private let manager: AlarmManager

    init(manager: AlarmManager = .shared) {
        self.manager = manager
    }

    func authorizationState() async -> AlarmKitClientAuthorizationState {
        Self.mapAuthorization(manager.authorizationState)
    }

    func requestAuthorization() async throws -> AlarmKitClientAuthorizationState {
        Self.mapAuthorization(try await manager.requestAuthorization())
    }

    func schedule(_ request: AlarmKitClientScheduleRequest) async throws -> UUID {
        let metadata = SituationAlarmMetadata(
            alarmPlanID: request.alarmPlanID,
            ringMode: request.ringMode.rawValue
        )
        let attributes = AlarmAttributes(
            presentation: Self.makePresentation(for: request),
            metadata: metadata,
            tintColor: .orange
        )
        let sound: AlertConfiguration.AlertSound
        switch request.sound {
        case .systemDefault:
            sound = .default
        case .named(let identifier):
            sound = .named(identifier)
        }

        let configuration = Self.makeConfiguration(
            for: request,
            attributes: attributes,
            sound: sound
        )
        let alarm = try await manager.schedule(
            id: request.requestedID,
            configuration: configuration
        )
        return alarm.id
    }

    func cancel(id: UUID) async throws {
        try manager.cancel(id: id)
    }

    func scheduledIDs() async throws -> Set<UUID> {
        Set(try manager.alarms.map(\.id))
    }

    private static func makePresentation(
        for request: AlarmKitClientScheduleRequest
    ) -> AlarmPresentation {
        let title = LocalizedStringResource(stringLiteral: request.reasonSummary)
        let secondary: AlarmButton
        let behavior: AlarmPresentation.Alert.SecondaryButtonBehavior

        switch request.secondaryAction {
        case .snooze:
            secondary = AlarmButton(
                text: "稍后提醒",
                textColor: .white,
                systemImageName: "zzz"
            )
            behavior = .countdown
        case .openApp:
            secondary = AlarmButton(
                text: "打开 App",
                textColor: .white,
                systemImageName: "arrow.up.forward.app"
            )
            behavior = .custom
        }

        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(
                title: title,
                secondaryButton: secondary,
                secondaryButtonBehavior: behavior
            )
        } else {
            alert = AlarmPresentation.Alert(
                title: title,
                stopButton: AlarmButton(
                    text: "停止",
                    textColor: .white,
                    systemImageName: "stop.circle"
                ),
                secondaryButton: secondary,
                secondaryButtonBehavior: behavior
            )
        }
        return AlarmPresentation(alert: alert)
    }

    private static func makeConfiguration(
        for request: AlarmKitClientScheduleRequest,
        attributes: AlarmAttributes<SituationAlarmMetadata>,
        sound: AlertConfiguration.AlertSound
    ) -> AlarmManager.AlarmConfiguration<SituationAlarmMetadata> {
        switch request.secondaryAction {
        case .snooze(let duration):
            return AlarmManager.AlarmConfiguration(
                countdownDuration: Alarm.CountdownDuration(
                    preAlert: nil,
                    postAlert: duration
                ),
                schedule: .fixed(request.wakeAt),
                attributes: attributes,
                sound: sound
            )
        case .openApp:
            return AlarmManager.AlarmConfiguration(
                schedule: .fixed(request.wakeAt),
                attributes: attributes,
                secondaryIntent: OpenSituationAlarmIntent(
                    alarmPlanID: request.alarmPlanID
                ),
                sound: sound
            )
        }
    }

    private static func mapAuthorization(
        _ state: AlarmManager.AuthorizationState
    ) -> AlarmKitClientAuthorizationState {
        switch state {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized:
            return .authorized
        @unknown default:
            return .unknown
        }
    }
}
#endif
