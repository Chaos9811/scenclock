# App/

Xcode App target 装配目录（AppContainer、路由、生命周期、系统入口）。

- 状态：Gate 5 独立集成分支已创建最小 iOS 26+ App target、workspace 与共享 scheme。
- iOS App 已装配 `AlarmKitSystemScheduler`；只有正式确认入口会请求权限和排程。当前最小 App 尚未
  装配 A 的确认页面，因此不会在启动时创建闹钟，也不会伪造系统 ID 或 Receipt。
- A 的 EventKit/WeatherKit Adapter 尚未交付，因此 `PlanRefreshCoordinator` 保留显式依赖注入入口；
  当前安全装配不复制 A 的 Provider 或计划业务。
- 所有权：`App/` 只在集成 PR 中修改，或由双方明确指定一人处理（AGENTS.md §13）；B3/B4 由开发者 B 负责 App 生命周期装配。
- 装配规则（B3）：
  - App 启动与回前台同时触发 Alarm reconcile 与 `PlanRefreshCoordinator.refresh(trigger:) -> PlanViewState`（LifecycleCore 实际入口，CR-001 正名），二者互不阻塞；
  - App 层只做装配与路由，不复制计划算法或状态机；
  - 系统深链 / Intent 只提交领域命令；
  - WatchWakeBridge 与 WakeEventHandler 注入 NoOp（TestSupport）。
- 平台声明：iOS 26+ 同时由 App target 与根 Package 固定，供本地 Swift Package 产品正确参与
  iOS 构建；macOS 13+ 基线保持不变。
