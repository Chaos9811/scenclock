import SwiftUI
import WakeFeature

@main
struct ScenClockApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var container = AppContainer()
    @State private var didHandleLaunch = false

    var body: some Scene {
        WindowGroup {
            IntegrationStatusView()
                .environmentObject(container)
                .task {
                    guard !didHandleLaunch else { return }
                    didHandleLaunch = true
                    await container.handle(.launch)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, didHandleLaunch else { return }
            Task {
                await container.handle(.foregroundReturn)
            }
        }
    }
}

private struct IntegrationStatusView: View {
    @EnvironmentObject private var container: AppContainer

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "alarm.waves.left.and.right")
                .font(.system(size: 48))
                .accessibilityHidden(true)
            Text("情境闹钟")
                .font(.title.bold())
            Text("Gate 5 安全集成模式")
                .font(.headline)
            Text(detail)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(28)
    }

    private var detail: String {
        switch container.integrationState {
        case .idle:
            return "准备核对本地与系统闹钟状态。"
        case .running:
            return "正在先执行 reconcile，再刷新计划。"
        case .completed(let reconcileSucceeded, let planRefreshAvailable):
            let alarm = reconcileSucceeded
                ? "安全调度器核对完成；当前不会创建系统闹钟。"
                : "AlarmKit Adapter 尚未接入，未报告系统闹钟成功。"
            let plan = planRefreshAvailable
                ? "计划刷新依赖已装配。"
                : "等待开发者 A 的 EventKit/WeatherKit Adapter 后装配计划刷新。"
            return alarm + "\n" + plan
        }
    }
}
