# AlarmCore

- Owner: 开发者 B
- Status: B1 safe core complete；AlarmKit adapter blocked by B0 environment
- Public API: `AlarmPlanCoordinator`、`AlarmSystemScheduling`、`AlarmReconciling`、JSON/InMemory stores

只有 AlarmCore 可调用 AlarmKit；所有排程/取消/reconcile 经 AlarmPlanCoordinator；系统成功但持久化失败必须执行补偿事务并进入可恢复状态。

没有已验证 AlarmKit SDK 时注入 `UnsupportedAlarmSystemScheduler`，只返回 typed error，不签发假回执。真机阻塞见 `Docs/Spike/AlarmKitCapability.md`。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
