# WakeFeature

- Owner: 开发者 B
- Status: B3 state-driven flow complete；AppIntents/App target blocked by B0 environment
- Public API: `WakeFeatureModel`、`AlarmConfirmationRecoveryCoordinator`、`ApplicationLifecycleCoordinator`

只消费领域状态与 Coordinator；我醒了按钮幂等；AlarmKit 权限首次正式确认才请求，并提供恢复闭环。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
