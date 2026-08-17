# OnboardingFeature

- Owner: 开发者 A
- Status: A4 展示层已交付（纯 Swift State/Action 状态机与测试）；SwiftUI 视图层缓行至 macOS（OD-16）
- Follow-up task: OD-16 视图层薄绑定 + Preview/无障碍证据

三页以内：价值说明 -> 日历用途 -> 准备时间；允许稍后连接日历；不提前弹任何权限请求。

## 交付内容（A4）

- `OnboardingFlow.reduce(_:_)`：纯函数状态机（`OnboardingState` + `OnboardingAction`）。
- `CalendarConnectIntent`：只记录用户意图（connectAfterOnboarding / later），权限请求按需发生在对应功能内。
- 完成后状态机冻结（忽略后续动作）。

## 约束

- 只消费领域 View State，不直接依赖 EventKit/WeatherKit/AlarmKit/ModelContext。
- Onboarding 不触发权限弹窗、不请求网络。
- 手动重要日路径保证无日历权限也能完成同一闭环（入口在 TomorrowFeature 的 unavailable 状态）。

Tests: Tests/OnboardingFeatureTests（页面顺序/稍后连接/完成闸门；双端可跑）。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
