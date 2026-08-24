# AlarmCore

- Owner: 开发者 B
- Status: Gate 5 真实 AlarmKit adapter 已通过 iOS 26.5 SDK 编译；Simulator 行为与真机矩阵待验证
- Public API: `AlarmPlanCoordinator`、`AlarmSystemScheduling`、`AlarmReconciling`、JSON/InMemory stores、
  `AlarmStopInboxStoring` / `AlarmStopInboxDeletionParticipant`

只有 AlarmCore 可调用 AlarmKit；所有排程/取消/reconcile 经 AlarmPlanCoordinator；系统成功但持久化失败必须执行补偿事务并进入可恢复状态。

`AlarmKitSystemScheduler` 是唯一导入 AlarmKit/AppIntents 的生产文件，负责授权、固定时间排程、
UUID 转换、取消幂等、系统查询以及 daily Snooze / important-day Open App 单一系统次操作。
Adapter 内新增框架中性的可注入 `AlarmKitClient` 边界；iOS `ScenClockTests` target 通过 recording
client 复用同一 `AlarmSystemScheduling` 语义，且测试代码不导入 AlarmKit/AppIntents。
daily Snooze 的 9 分钟是 A review `5001652402` / ADR-0001 已接受的产品规则，不是私有默认值；
Simulator/真机的倒计时与再次响铃行为仍为 Not run。
CR-006 的 `alarm-stop-inbox-v1.json` 是独立 B-owned Schema：只保存随机稳定 ID、UTC 时间、状态、
计数和稳定错误码，不修改既有 Alarm Snapshot。自定义 Stop Intent 在共享容器得到设备证据前关闭。
`AlarmPlanCoordinator` 在正式确认取得权限后先 reconcile，再决定返回既有 Receipt 或创建系统闹钟；
本地/系统不一致时阻止盲目排程。Simulator/真机阻塞见
`Docs/Spike/AlarmKitCapability.md`。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
