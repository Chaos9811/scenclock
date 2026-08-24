import AlarmCore
import CalendarCore
import Combine
import CoreDomain
import Foundation
import LifecycleCore
import WakeFeature
import WeatherCore

private struct AppSystemClock: ClockProviding {
    func now() -> Date { Date() }
}

enum AppPermissionActionState: Equatable {
    case idle
    case requesting
    case granted
    case denied
    case unavailable
}

/// Framework-neutral seams used by the iOS integration target. The live factory below is the only
/// production composition path; tests inject closures without importing Apple frameworks in UI code.
struct AppContainerDependencies: Sendable {
    let calendarProvider: any CalendarProviding
    let refreshPlan: @Sendable (CoreDomain.PlanRefreshTrigger) async -> Void
    let startObservingCalendarChanges: @Sendable () async -> Void
    let reconcileAlarms: @Sendable () async throws -> AlarmReconciliationReport
    let drainAlarmStopInbox: @Sendable (AlarmReconciliationReport) async -> AlarmStopDrainReport
    let requestCurrentLocationAuthorization: @Sendable () async throws -> Void
    let saveWeatherLocationPreference: @Sendable (WeatherLocationPreference) async throws -> Void

    static func lifecycleTrigger(
        for trigger: CoreDomain.PlanRefreshTrigger
    ) -> LifecycleCore.PlanRefreshTrigger {
        switch trigger {
        case .onboardingCompleted:
            return .onboardingCompleted
        case .appLaunch:
            return .appLaunch
        case .foregroundReturn:
            return .didBecomeActive
        case .userInitiated:
            return .userInitiated
        case .calendarChanged:
            return .calendarChanged(.storeDidChange)
        case .preferencesChanged:
            return .settingsChanged
        }
    }

    @MainActor
    static func live() -> AppContainerDependencies {
        let clock = AppSystemClock()
        let supportDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let appSupportDirectory = supportDirectory.appendingPathComponent("ScenClock", isDirectory: true)

        let alarmStore = JSONFileAlarmRuntimeStore(
            fileURL: appSupportDirectory.appendingPathComponent("alarm-runtime.json")
        )
        #if os(iOS) && canImport(AlarmKit)
        let scheduler: any AlarmSystemScheduling = AlarmKitSystemScheduler()
        #else
        let scheduler: any AlarmSystemScheduling = UnsupportedAlarmSystemScheduler()
        #endif
        let alarmCoordinator = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: alarmStore,
            recoveryStore: alarmStore,
            clock: clock
        )
        let alarmStopRuntime = AlarmStopRuntime.jsonBacked(
            directoryURL: appSupportDirectory,
            alarmStore: alarmStore,
            clock: clock
        )

        let settingsBacking = JSONFileSettingsBacking(
            directoryURL: appSupportDirectory.appendingPathComponent("planning-settings", isDirectory: true)
        )
        let calendarProvider = EventKitCalendarProvider()
        let weatherProvider = WeatherKitProvider(clock: clock)
        let weatherLocations = WeatherLocationStore(backing: settingsBacking)
        let planRefreshCoordinator = PlanRefreshCoordinator(dependencies: PlanRefreshDependencies(
            clock: clock,
            calendarProvider: calendarProvider,
            weatherProvider: weatherProvider,
            templates: MorningTemplateStore(backing: settingsBacking),
            selections: CalendarSelectionStore(backing: settingsBacking),
            weatherLocations: weatherLocations,
            manualDays: ManualImportantDayStore(backing: settingsBacking),
            planCache: PlanCacheStore(backing: settingsBacking),
            weatherCache: WeatherCache()
        ))

        return AppContainerDependencies(
            calendarProvider: calendarProvider,
            refreshPlan: { trigger in
                _ = await planRefreshCoordinator.refresh(
                    trigger: AppContainerDependencies.lifecycleTrigger(for: trigger)
                )
            },
            startObservingCalendarChanges: {
                await planRefreshCoordinator.startObservingCalendarChanges()
            },
            reconcileAlarms: {
                try await alarmCoordinator.reconcile()
            },
            drainAlarmStopInbox: { reconciliation in
                await alarmStopRuntime.coordinator.drain(after: reconciliation)
            },
            requestCurrentLocationAuthorization: {
                try await weatherProvider.requestCurrentLocationAuthorization()
            },
            saveWeatherLocationPreference: { preference in
                try await weatherLocations.save(preference)
            }
        )
    }
}

/// Gate 5 composition root. App code wires existing coordinators and never reimplements their rules.
@MainActor
final class AppContainer: ObservableObject {
    enum IntegrationState: Equatable {
        case idle
        case running
        case completed(reconcileSucceeded: Bool, planRefreshAvailable: Bool)
    }

    @Published private(set) var integrationState: IntegrationState = .idle
    @Published private(set) var calendarAuthorizationStatus: CalendarAuthorizationStatus = .notDetermined
    @Published private(set) var calendarPermissionAction: AppPermissionActionState = .idle
    @Published private(set) var locationPermissionAction: AppPermissionActionState = .idle

    private let dependencies: AppContainerDependencies
    private let lifecycleCoordinator: ApplicationLifecycleCoordinator
    private var didStartCalendarObservation = false

    init(dependencies: AppContainerDependencies? = nil) {
        let resolved = dependencies ?? .live()
        self.dependencies = resolved
        lifecycleCoordinator = ApplicationLifecycleCoordinator(
            actions: ApplicationLifecycleActions(
                refreshPlan: resolved.refreshPlan,
                reconcileAlarms: {
                    let reconciliation = try await resolved.reconcileAlarms()
                    let drainReport = await resolved.drainAlarmStopInbox(reconciliation)
                    guard drainReport.isComplete else {
                        throw AppError.alarmPersistenceFailed
                    }
                }
            )
        )
    }

    func handle(_ event: ApplicationLifecycleEvent) async {
        integrationState = .running

        // ApplicationLifecycleCoordinator guarantees reconcile first and plan refresh second.
        let report = await lifecycleCoordinator.handle(event)

        // Reading status never requests permission. Re-read after returning from Settings/foreground.
        calendarAuthorizationStatus = await dependencies.calendarProvider.authorizationStatus()

        if event == .launch, !didStartCalendarObservation {
            didStartCalendarObservation = true
            await dependencies.startObservingCalendarChanges()
        }

        integrationState = .completed(
            reconcileSucceeded: report.alarmReconcileSucceeded,
            planRefreshAvailable: true
        )
    }

    /// Explicit calendar permission/repair action. Launch and ordinary refresh never call this method.
    func requestCalendarAuthorization() async {
        calendarPermissionAction = .requesting
        do {
            let status = try await dependencies.calendarProvider.requestAuthorization()
            calendarAuthorizationStatus = status
            calendarPermissionAction = status == .fullAccess ? .granted : .denied
            if status == .fullAccess {
                await dependencies.refreshPlan(.preferencesChanged)
            }
        } catch {
            calendarAuthorizationStatus = await dependencies.calendarProvider.authorizationStatus()
            calendarPermissionAction = calendarAuthorizationStatus == .denied ? .denied : .unavailable
        }
    }

    /// Explicit current-location permission/repair action. Plan refresh only calls hourlyForecast.
    func requestCurrentLocationAuthorization() async {
        locationPermissionAction = .requesting
        do {
            try await dependencies.requestCurrentLocationAuthorization()
            locationPermissionAction = .granted
            await dependencies.refreshPlan(.preferencesChanged)
        } catch let error as AppError where error == .locationDenied {
            locationPermissionAction = .denied
        } catch {
            locationPermissionAction = .unavailable
        }
    }

    /// Fixed-city selection persists only the descriptive preference and never requests location.
    func selectFixedCity(_ city: WeatherLocationPreference.FixedCity) async throws {
        try await dependencies.saveWeatherLocationPreference(.fixedCity(city))
        await dependencies.refreshPlan(.preferencesChanged)
    }

    /// Choosing current location is an explicit settings action, so it may request When-In-Use once.
    func selectCurrentLocationAndRequestAuthorization() async {
        do {
            try await dependencies.saveWeatherLocationPreference(.currentLocationOnDemand)
        } catch {
            locationPermissionAction = .unavailable
            return
        }
        await requestCurrentLocationAuthorization()
    }

    /// Explicit non-lifecycle refresh entry for onboarding, pull-to-refresh, calendar and settings routes.
    func refreshPlan(trigger: CoreDomain.PlanRefreshTrigger) async {
        await dependencies.refreshPlan(trigger)
    }
}
