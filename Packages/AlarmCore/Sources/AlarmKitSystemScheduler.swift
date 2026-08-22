#if os(iOS) && canImport(AlarmKit) && canImport(AppIntents)
import ActivityKit
import AlarmKit
import AppIntents
import AudioCore
import CoreDomain
import Foundation
import SwiftUI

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
    private let manager: AlarmManager
    private let soundCatalog: AlarmSoundCatalog

    /// No custom sound resources are declared until their file format and device behavior are
    /// verified. Custom presets therefore safely resolve to AlarmKit's system default today.
    public init() {
        manager = .shared
        soundCatalog = AlarmSoundCatalog(
            inspector: SetBasedSoundResourceInspector(availableIdentifiers: [])
        )
    }

    public func authorizationState() async -> AlarmSystemAuthorizationState {
        Self.mapAuthorization(manager.authorizationState)
    }

    public func requestAuthorization() async throws -> AlarmSystemAuthorizationState {
        do {
            return Self.mapAuthorization(try await manager.requestAuthorization())
        } catch {
            throw AppError.alarmPermissionDenied
        }
    }

    public func scheduleMainAlarm(for plan: AlarmPlan) async throws -> SystemScheduledAlarm {
        guard manager.authorizationState == .authorized else {
            throw AppError.alarmPermissionDenied
        }

        let requestedID = UUID()
        let soundResolution = soundCatalog.resolve(plan.soundPreset)
        let sound: AlertConfiguration.AlertSound = soundResolution.resource.map {
            .named($0.resourceIdentifier)
        } ?? .default

        let metadata = SituationAlarmMetadata(
            alarmPlanID: plan.id.rawValue,
            ringMode: plan.ringMode.rawValue
        )
        let presentation = makePresentation(for: plan)
        let attributes = AlarmAttributes(
            presentation: presentation,
            metadata: metadata,
            tintColor: .orange
        )
        let configuration = makeConfiguration(
            for: plan,
            attributes: attributes,
            sound: sound
        )

        do {
            let alarm = try await manager.schedule(id: requestedID, configuration: configuration)
            guard alarm.id == requestedID,
                  let mainAlarmID = MainAlarmID(rawValue: alarm.id.uuidString) else {
                try? manager.cancel(id: alarm.id)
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
            let current = try manager.alarms
            guard current.contains(where: { $0.id == systemID }) else { return }
            do {
                try manager.cancel(id: systemID)
            } catch {
                // Cancellation is idempotent: a concurrent disappearance is success.
                let remaining = try manager.alarms
                guard remaining.contains(where: { $0.id == systemID }) else { return }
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
            return Set(try manager.alarms.compactMap { MainAlarmID(rawValue: $0.id.uuidString) })
        } catch {
            throw AppError.alarmSystemMismatch
        }
    }

    private func makePresentation(for plan: AlarmPlan) -> AlarmPresentation {
        let title = LocalizedStringResource(stringLiteral: plan.reasonSummary)
        let secondary: AlarmButton
        let behavior: AlarmPresentation.Alert.SecondaryButtonBehavior

        switch AlarmKitSchedulingPolicy.secondaryAction(for: plan.ringMode) {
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

    private func makeConfiguration(
        for plan: AlarmPlan,
        attributes: AlarmAttributes<SituationAlarmMetadata>,
        sound: AlertConfiguration.AlertSound
    ) -> AlarmManager.AlarmConfiguration<SituationAlarmMetadata> {
        switch AlarmKitSchedulingPolicy.secondaryAction(for: plan.ringMode) {
        case .snooze(let duration):
            return AlarmManager.AlarmConfiguration(
                countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: duration),
                schedule: .fixed(plan.wakeAt),
                attributes: attributes,
                sound: sound
            )
        case .openApp:
            return AlarmManager.AlarmConfiguration(
                schedule: .fixed(plan.wakeAt),
                attributes: attributes,
                secondaryIntent: OpenSituationAlarmIntent(alarmPlanID: plan.id.rawValue),
                sound: sound
            )
        }
    }

    private static func mapAuthorization(
        _ state: AlarmManager.AuthorizationState
    ) -> AlarmSystemAuthorizationState {
        switch state {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized:
            return .authorized
        @unknown default:
            return .unsupported
        }
    }
}
#endif
