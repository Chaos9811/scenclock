import AnalyticsCore
import CoreDomain
import Foundation
import MotionScenes
import WakeSessionCore

public enum WakeFeatureRoute: Hashable, Sendable {
    case viewSchedule
    case systemSettings
    case manualAlarmResolution
}

public enum WakeFeatureFailure: String, Hashable, Sendable {
    case sessionUnavailable
    case systemMismatch
    case operationFailed
}

public struct WakeScreenViewState: Hashable, Sendable {
    public let wakeSessionID: WakeSessionID
    public let sessionState: WakeSessionState
    public let displayedTime: Date
    public let reasonSummary: String
    public let latestActionAt: Date
    public let weatherActionText: String?
    public let scene: WeatherSceneRenderPlan
    public let localProtectionIsActive: Bool
    public let remoteCompanionStatus: RemoteCompanionStatus
    public let failure: WakeFeatureFailure?

    public init(
        wakeSessionID: WakeSessionID,
        sessionState: WakeSessionState,
        displayedTime: Date,
        reasonSummary: String,
        latestActionAt: Date,
        weatherActionText: String?,
        scene: WeatherSceneRenderPlan,
        localProtectionIsActive: Bool,
        remoteCompanionStatus: RemoteCompanionStatus,
        failure: WakeFeatureFailure? = nil
    ) {
        self.wakeSessionID = wakeSessionID
        self.sessionState = sessionState
        self.displayedTime = displayedTime
        self.reasonSummary = reasonSummary
        self.latestActionAt = latestActionAt
        self.weatherActionText = weatherActionText
        self.scene = scene
        self.localProtectionIsActive = localProtectionIsActive
        self.remoteCompanionStatus = remoteCompanionStatus
        self.failure = failure
    }

    public var primaryActionIsEnabled: Bool {
        [.active, .stoppedPendingCheck, .backupRinging].contains(sessionState)
    }

    public var remoteProtectionIsActive: Bool { false }
}

public actor WakeFeatureModel {
    private let coordinator: any WakeSessionCoordinating
    private let analytics: any AnalyticsRecording
    private var current: WakeScreenViewState

    public init(
        initialState: WakeScreenViewState,
        coordinator: any WakeSessionCoordinating,
        analytics: any AnalyticsRecording
    ) {
        current = initialState
        self.coordinator = coordinator
        self.analytics = analytics
    }

    public func state() -> WakeScreenViewState { current }

    public func restore() async -> WakeScreenViewState {
        do {
            guard let session = try await coordinator.restoreActiveSession() else {
                current = replacingSession(current, state: current.sessionState, failure: .sessionUnavailable)
                return current
            }
            current = replacingSession(current, state: session.state, failure: nil)
        } catch {
            current = replacingSession(current, state: current.sessionState, failure: .operationFailed)
        }
        return current
    }

    public func confirmAwake() async -> WakeScreenViewState {
        guard current.primaryActionIsEnabled else { return current }
        do {
            let session = try await coordinator.confirmAwake(wakeSessionID: current.wakeSessionID)
            current = replacingSession(current, state: session.state, failure: nil)
            await analytics.record(.awakeConfirmed, context: .empty)
        } catch let error as AppError where error == .alarmSystemMismatch {
            current = replacingSession(current, state: .awakeConfirmed, failure: .systemMismatch)
        } catch {
            current = replacingSession(current, state: current.sessionState, failure: .operationFailed)
        }
        return current
    }

    public func handleTimeout() async -> WakeScreenViewState {
        do {
            let session = try await coordinator.handleWakeCheckTimeout(wakeSessionID: current.wakeSessionID)
            current = replacingSession(current, state: session.state, failure: nil)
            if session.state == .backupRinging {
                await analytics.record(.backupTriggered, context: .empty)
            }
        } catch {
            current = replacingSession(current, state: current.sessionState, failure: .operationFailed)
        }
        return current
    }

    private func replacingSession(
        _ value: WakeScreenViewState,
        state: WakeSessionState,
        failure: WakeFeatureFailure?
    ) -> WakeScreenViewState {
        WakeScreenViewState(
            wakeSessionID: value.wakeSessionID,
            sessionState: state,
            displayedTime: value.displayedTime,
            reasonSummary: value.reasonSummary,
            latestActionAt: value.latestActionAt,
            weatherActionText: value.weatherActionText,
            scene: value.scene,
            localProtectionIsActive: value.localProtectionIsActive,
            remoteCompanionStatus: value.remoteCompanionStatus,
            failure: failure
        )
    }
}
