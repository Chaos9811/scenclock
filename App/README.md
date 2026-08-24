# App/

Xcode App target 装配目录（AppContainer、路由、生命周期、系统入口）。

- 状态：Gate 5 独立集成分支已创建最小 iOS 26+ App target、workspace 与共享 scheme。
- iOS App 已装配 `AlarmKitSystemScheduler`；只有正式确认入口会请求权限和排程。当前最小 App 尚未
  装配 A 的确认页面，因此不会在启动时创建闹钟，也不会伪造系统 ID 或 Receipt。
- PR #5 已合入 main；`AppContainer` 现创建真实 `EventKitCalendarProvider`、
  `WeatherKitProvider(clock:)`，复用 A 的 JSON 设置 backing、五个设置/缓存 Store 与唯一
  `PlanRefreshCoordinator`，不复制 A 的候选选择、变化策略或天气业务。
- 所有权：`App/` 只在集成 PR 中修改，或由双方明确指定一人处理（AGENTS.md §13）；B3/B4 由开发者 B 负责 App 生命周期装配。
- 装配规则（B3）：
  - App 启动与回前台严格先执行 Alarm reconcile，再 drain CR-006 Stop inbox，最后调用
    `PlanRefreshCoordinator.refresh(trigger:) -> PlanViewState`（LifecycleCore 实际入口，CR-001 正名）；
  - 启动/回前台只读取日历权限状态，首次日历或位置权限只来自明确按钮/设置修复动作；
  - App 启动只注册一次 `startObservingCalendarChanges()`，日历变化仍只进入计划刷新，不产生 Alarm 命令；
  - CoreDomain 的六类刷新触发全部显式映射到唯一 `PlanRefreshCoordinator`；日历授权、固定城市和
    当前位置设置成功后各刷新一次，拒绝或保存失败不伪造刷新成功；
  - App 层只做装配与路由，不复制计划算法或状态机；
  - 系统深链 / Intent 只提交领域命令；
  - WatchWakeBridge 与 WakeEventHandler 注入 NoOp（TestSupport）。
- 平台声明：iOS 26+ 同时由 App target 与根 Package 固定，供本地 Swift Package 产品正确参与
  iOS 构建；macOS 13+ 基线保持不变。
