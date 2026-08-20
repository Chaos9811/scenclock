# SettingsFeature

- Owner: 开发者 B
- Status: B3 state-driven settings complete
- Public API: `SettingsScreenState`、`SoundSettingsModel`、`DataDeletionFlowModel`

通过 A 提供的公开 View State/Action/Route 组合 A 侧设置，不复制 Calendar/Planning/Weather 业务逻辑；本地与远程保障状态分开显示。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
