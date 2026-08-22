# App/

Xcode App target 装配目录（AppContainer、路由、生命周期、系统入口）。

- 状态：A0 阶段未装配。当前环境（Windows）无 Xcode；workspace / App target 在 macOS 环境经集成 PR 创建。
- 所有权：`App/` 只在集成 PR 中修改，或由双方明确指定一人处理（AGENTS.md §13）；B3/B4 由开发者 B 负责 App 生命周期装配。
- 装配规则（B3）：
  - App 启动与回前台同时触发 Alarm reconcile 与 `PlanRefreshCoordinator.refresh(trigger:) -> PlanViewState`（LifecycleCore 实际入口，CR-001 正名），二者互不阻塞；
  - App 层只做装配与路由，不复制计划算法或状态机；
  - 系统深链 / Intent 只提交领域命令；
  - WatchWakeBridge 与 WakeEventHandler 注入 NoOp（TestSupport）。
- 平台声明：iOS 26+ 由 App target 固定（根 Package.swift 不写 platforms，见 ADR-0000）。
