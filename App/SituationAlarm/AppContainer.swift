import AlarmCore
import Combine
import CoreDomain
import Foundation
import LifecycleCore
import WakeFeature

private struct AppSystemClock: ClockProviding {
    func now() -> Date { Date() }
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

    private let lifecycleCoordinator: ApplicationLifecycleCoordinator
    private let planRefreshAvailable: Bool

    /// A's real EventKit/WeatherKit providers are delivered independently. Until then the concrete
    /// PlanRefreshCoordinator remains an injected dependency instead of being copied or guessed here.
    init(planRefreshCoordinator: PlanRefreshCoordinator? = nil) {
        let supportDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let alarmStore = JSONFileAlarmRuntimeStore(
            fileURL: supportDirectory
                .appendingPathComponent("ScenClock", isDirectory: true)
                .appendingPathComponent("alarm-runtime.json")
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
            clock: AppSystemClock()
        )

        planRefreshAvailable = planRefreshCoordinator != nil
        lifecycleCoordinator = ApplicationLifecycleCoordinator(
            actions: ApplicationLifecycleActions(
                refreshPlan: { trigger in
                    guard let planRefreshCoordinator else { return }
                    switch trigger {
                    case .appLaunch:
                        _ = await planRefreshCoordinator.refresh(trigger: LifecycleCore.PlanRefreshTrigger.appLaunch)
                    case .foregroundReturn:
                        _ = await planRefreshCoordinator.refresh(trigger: LifecycleCore.PlanRefreshTrigger.didBecomeActive)
                    default:
                        return
                    }
                },
                reconcileAlarms: {
                    _ = try await alarmCoordinator.reconcile()
                }
            )
        )
    }

    func handle(_ event: ApplicationLifecycleEvent) async {
        integrationState = .running
        let report = await lifecycleCoordinator.handle(event)
        integrationState = .completed(
            reconcileSucceeded: report.alarmReconcileSucceeded,
            planRefreshAvailable: planRefreshAvailable
        )
    }
}
