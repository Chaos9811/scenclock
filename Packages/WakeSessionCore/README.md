# WakeSessionCore

- Owner: 开发者 B
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: B1 清醒会话状态机与持久化

所有停止/清醒确认/Wake Check/升级经 WakeSessionCoordinator；重复 Stop/Confirm/Cancel 必须幂等；BackupRinging 后仍允许确认清醒。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
