# WakeFeature

- Owner: 开发者 B
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: B3 天气起床页、Wake Check 与 App 生命周期

只消费领域状态与 Coordinator；我醒了按钮幂等；AlarmKit 权限首次正式确认才请求，并提供恢复闭环。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
