# AlarmCore

- Owner: 开发者 B
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: B1 AlarmCore、幂等排程与状态核对

只有 AlarmCore 可调用 AlarmKit；所有排程/取消/reconcile 经 AlarmPlanCoordinator；系统成功但持久化失败必须执行补偿事务并进入可恢复状态。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
