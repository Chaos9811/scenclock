import AlarmCore
import CoreDomain
import TestSupport

private actor ContractAlarmScheduler: AlarmSystemScheduling {
    private var ids: Set<MainAlarmID> = []
    private var counter = 0

    func authorizationState() async -> AlarmSystemAuthorizationState { .authorized }
    func requestAuthorization() async throws -> AlarmSystemAuthorizationState { .authorized }

    func scheduleMainAlarm(for plan: AlarmPlan) async throws -> SystemScheduledAlarm {
        counter += 1
        let id = MainAlarmID(rawValue: "contract-real-\(counter)-\(plan.id.rawValue)")!
        ids.insert(id)
        return SystemScheduledAlarm(mainAlarmID: id, didFallBackToSystemDefaultSound: false)
    }

    func cancelMainAlarm(id: MainAlarmID) async throws { ids.remove(id) }
    func scheduledMainAlarmIDs() async throws -> Set<MainAlarmID> { ids }
}

/// B1 的真实协调器（系统边界为可控 scheduler）复用 A0 冻结合同套件。
final class AlarmPlanCoordinatorContractTests: AlarmPlanCommandingContractTests {
    override func makeSubject() -> (any AlarmPlanCommanding)? {
        AlarmPlanCoordinator(
            scheduler: ContractAlarmScheduler(),
            store: InMemoryAlarmRuntimeStore(),
            recoveryStore: InMemoryAlarmRuntimeStore(),
            clock: FixedClock(DomainFixtures.date(
                year: 2026, month: 8, day: 17, hour: 21, minute: 30
            ))
        )
    }
}
