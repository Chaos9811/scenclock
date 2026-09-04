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
            VStack(spacing: 10) {
                Button("授权读取日历") {
                    Task { await container.requestCalendarAuthorization() }
                }
                .buttonStyle(.borderedProminent)

                Button("授权使用当前位置") {
                    Task { await container.selectCurrentLocationAndRequestAuthorization() }
                }
                .buttonStyle(.bordered)
            }
            .accessibilityElement(children: .contain)
            Text("天气数据由 Apple Weather 提供")
                .font(.footnote)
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
                ? "AlarmKit 系统状态核对完成。"
                : "AlarmKit 系统状态核对失败；未报告闹钟成功。"
            let plan = planRefreshAvailable
                ? "EventKit、WeatherKit 与计划刷新已装配。"
                : "计划刷新依赖不可用。"
            return alarm + "\n" + plan + "\n" + permissionDetail
        }
    }

    private var permissionDetail: String {
        let calendar = switch container.calendarPermissionAction {
        case .idle: "日历权限仅在点按授权按钮后请求。"
        case .requesting: "正在请求日历权限。"
        case .granted: "日历权限已允许。"
        case .denied: "日历权限被拒绝，可前往系统设置修复。"
        case .unavailable: "日历权限状态暂不可用。"
        }
        let location = switch container.locationPermissionAction {
        case .idle: "位置权限仅在明确选择当前位置后请求。"
        case .requesting: "正在请求位置权限。"
        case .granted: "当前位置权限已允许。"
        case .denied: "当前位置权限被拒绝，可前往系统设置修复。"
        case .unavailable: "当前位置暂不可用。"
        }
        return calendar + "\n" + location
    }
}
