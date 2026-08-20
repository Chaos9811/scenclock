#if canImport(SwiftUI)
import CoreDomain
import SwiftUI

public struct SettingsScreenView: View {
    public let state: SettingsScreenState
    public let onRoute: (SettingsRoute) -> Void

    public init(state: SettingsScreenState, onRoute: @escaping (SettingsRoute) -> Void) {
        self.state = state
        self.onRoute = onRoute
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("闹钟") {
                    Button("声音") { onRoute(.sound) }
                        .frame(minHeight: 44)
                    Button("Wake Check") { onRoute(.wakeCheck) }
                        .frame(minHeight: 44)
                    Button("闹钟权限") { onRoute(.alarmPermission) }
                        .frame(minHeight: 44)
                }
                Section("计划") {
                    Button("早晨模板") { onRoute(.planning(.templateList)) }
                        .frame(minHeight: 44)
                    Button("日历来源") { onRoute(.planning(.calendarSources)) }
                        .frame(minHeight: 44)
                    Button("天气位置") { onRoute(.planning(.weatherLocation)) }
                        .frame(minHeight: 44)
                }
                Section("保障") {
                    LabeledContent("本地保障", value: state.protection.localProtectionDefaultEnabled ? "默认开启" : "默认关闭")
                    LabeledContent("远程伴侣", value: "MVP 未实现")
                }
                Section("隐私") {
                    Button("可选产品分析") { onRoute(.analyticsConsent) }
                        .frame(minHeight: 44)
                    Button("删除所有数据", role: .destructive) { onRoute(.privacyAndDeletion) }
                        .frame(minHeight: 44)
                }
            }
            .navigationTitle("设置")
        }
    }
}
#endif
