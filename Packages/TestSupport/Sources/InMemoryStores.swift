// TestSupport/InMemoryStores.swift
// InMemory Store（A0 交付）：使 A/B 双方不依赖真实系统框架与 SwiftData 即可开发。
// B1/B6 的真实持久化实现必须通过同一协议与同一合同测试。

import Foundation
import CoreDomain

public actor InMemoryAlarmPlanStore: AlarmPlanStoring {
    private var plans: [AlarmPlanID: AlarmPlan] = [:]
    private var receipts: [AlarmPlanID: AlarmScheduleReceipt] = [:]

    public init() {}

    public func store(_ plan: AlarmPlan, receipt: AlarmScheduleReceipt) async throws {
        plans[plan.id] = plan
        receipts[plan.id] = receipt
    }

    public func loadPlan(alarmPlanID: AlarmPlanID) async throws -> AlarmPlan? {
        plans[alarmPlanID]
    }

    public func loadReceipt(alarmPlanID: AlarmPlanID) async throws -> AlarmScheduleReceipt? {
        receipts[alarmPlanID]
    }

    public func loadScheduledPlans() async throws -> [AlarmPlan] {
        plans.values
            .filter { receipts[$0.id] != nil }
            .sorted { $0.wakeAt < $1.wakeAt }
    }

    /// 测试辅助：移除本地记录但保留“系统侧事实”，用于模拟 systemMismatch。
    public func simulateLocalRecordLoss(alarmPlanID: AlarmPlanID) {
        plans[alarmPlanID] = nil
        receipts[alarmPlanID] = nil
    }
}

public actor InMemoryWakeSessionStore: WakeSessionStoring {
    private var sessions: [WakeSessionID: WakeSession] = [:]

    public init() {}

    public func store(_ session: WakeSession) async throws {
        sessions[session.id] = session
    }

    public func loadActiveSession() async throws -> WakeSession? {
        sessions.values.first {
            switch $0.state {
            case .active, .stoppedPendingCheck, .backupRinging:
                return true
            default:
                return false
            }
        }
    }

    public func load(wakeSessionID: WakeSessionID) async throws -> WakeSession? {
        sessions[wakeSessionID]
    }
}

public actor InMemoryMorningTemplateStore: MorningTemplateStoring {
    private var templates: [MorningTemplateID: MorningTemplate] = [:]

    public init(seed: [MorningTemplate] = []) {
        for template in seed { templates[template.id] = template }
    }

    public func loadAll() async throws -> [MorningTemplate] {
        templates.values.sorted { $0.name < $1.name }
    }

    public func load(id: MorningTemplateID) async throws -> MorningTemplate? {
        templates[id]
    }

    public func save(_ template: MorningTemplate) async throws {
        templates[template.id] = template
    }

    public func delete(id: MorningTemplateID) async throws {
        guard let template = templates[id] else { return }
        guard !template.isBuiltIn else {
            throw AppError.conflict(reason: "builtInTemplateIsImmutable")
        }
        templates[id] = nil
    }
}

public actor InMemoryCalendarSelectionStore: CalendarSelectionStoring {
    private var selections: [CalendarSourceID: CalendarSelection] = [:]

    public init() {}

    public func loadSelections() async throws -> [CalendarSelection] {
        selections.values.sorted { $0.priority < $1.priority }
    }

    public func save(_ newSelections: [CalendarSelection]) async throws {
        selections = Dictionary(uniqueKeysWithValues: newSelections.map { ($0.sourceID, $0) })
    }
}

public actor InMemoryWeatherLocationStore: WeatherLocationStoring {
    private var preference: WeatherLocationPreference?

    public init(preference: WeatherLocationPreference? = nil) {
        self.preference = preference
    }

    public func loadPreference() async throws -> WeatherLocationPreference? {
        preference
    }

    public func save(_ preference: WeatherLocationPreference) async throws {
        self.preference = preference
    }
}
