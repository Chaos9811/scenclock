# WakeFeature

- Owner: 开发者 B
- Status: B3 state-driven flow complete；CR-006 Stop inbox 安全子集已实施，系统 Stop Intent 仍待设备证据
- Public API: `WakeFeatureModel`、`AlarmConfirmationRecoveryCoordinator`、`ApplicationLifecycleCoordinator`、
  `AlarmStopInboxCoordinator`

只消费领域状态与 Coordinator；我醒了按钮幂等；AlarmKit 权限首次正式确认才请求，并提供恢复闭环。
App 启动/回前台按 alarm reconcile → Stop inbox drain → plan refresh 执行；解析失败保留
`needsAttention`，不会创建假会话或触发 Alarm schedule/cancel。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
