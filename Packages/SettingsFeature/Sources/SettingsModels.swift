import AnalyticsCore
import AudioCore
import CoreDomain
import Foundation
import LifecycleCore

public enum SettingsRoute: Hashable, Sendable {
    case planning(PlanningSettingsRoute)
    case sound
    case wakeCheck
    case alarmPermission
    case analyticsConsent
    case privacyAndDeletion
}

public struct ProtectionSettingsViewState: Hashable, Sendable {
    public let localProtectionDefaultEnabled: Bool
    public let remoteCompanionStatus: RemoteCompanionStatus

    public init(
        localProtectionDefaultEnabled: Bool,
        remoteCompanionStatus: RemoteCompanionStatus = .notImplementedInMVP
    ) {
        self.localProtectionDefaultEnabled = localProtectionDefaultEnabled
        self.remoteCompanionStatus = remoteCompanionStatus
    }

    public var remoteProtectionIsActive: Bool { false }
}

public struct SettingsScreenState: Hashable, Sendable {
    public let soundPreferences: SoundPreferences
    public let wakeCheckEnabledByDefault: Bool
    public let analyticsConsent: AnalyticsConsent
    public let protection: ProtectionSettingsViewState

    public init(
        soundPreferences: SoundPreferences,
        wakeCheckEnabledByDefault: Bool,
        analyticsConsent: AnalyticsConsent,
        protection: ProtectionSettingsViewState
    ) {
        self.soundPreferences = soundPreferences
        self.wakeCheckEnabledByDefault = wakeCheckEnabledByDefault
        self.analyticsConsent = analyticsConsent
        self.protection = protection
    }
}

public actor SoundSettingsModel {
    private let store: any SoundPreferenceStoring
    private let preview: AudioPreviewCoordinator

    public init(store: any SoundPreferenceStoring, preview: AudioPreviewCoordinator) {
        self.store = store
        self.preview = preview
    }

    public func load() async throws -> SoundPreferences { try await store.load() }

    public func selectMain(_ preset: AlarmSoundPreset) async throws -> SoundPreferences {
        var preferences = try await store.load()
        preferences.mainAlarm = preset
        try await store.save(preferences)
        return preferences
    }

    public func selectWakeCheck(_ preset: AlarmSoundPreset) async throws -> SoundPreferences {
        var preferences = try await store.load()
        preferences.wakeCheck = preset
        try await store.save(preferences)
        return preferences
    }

    /// 试听只经过 AudioPreviewCoordinator，不会触发 AlarmKit 权限。
    public func preview(_ preset: AlarmSoundPreset) async -> AudioPreviewOutcome {
        await preview.preview(preset)
    }
}

public actor AnalyticsConsentSettingsModel {
    private let consent: any AnalyticsConsentProviding
    public init(consent: any AnalyticsConsentProviding) { self.consent = consent }
    public func state() async -> AnalyticsConsent { await consent.currentConsent() }
    public func setEnabled(_ enabled: Bool) async {
        await consent.setConsent(enabled ? .granted : .denied)
    }
}
