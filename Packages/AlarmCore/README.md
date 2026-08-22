# AlarmCore

- Owner: 开发者 B
- Status: Gate 5 safe core hardened；真实 AlarmKit adapter 受完整 Xcode/iPhoneOS SDK 与真机阻塞
- Public API: `AlarmPlanCoordinator`、`AlarmSystemScheduling`、`AlarmReconciling`、JSON/InMemory stores

只有 AlarmCore 可调用 AlarmKit；所有排程/取消/reconcile 经 AlarmPlanCoordinator；系统成功但持久化失败必须执行补偿事务并进入可恢复状态。

没有可编译的 iPhoneOS AlarmKit SDK 时继续注入 `UnsupportedAlarmSystemScheduler`，只返回 typed error，
不签发假回执。`AlarmPlanCoordinator` 在正式确认取得权限后先 reconcile，再决定返回既有 Receipt
或创建系统闹钟；本地/系统不一致时阻止盲目排程。SDK 与真机阻塞见
`Docs/Spike/AlarmKitCapability.md`。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
