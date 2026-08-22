# SettingsFeature

- Owner: 开发者 B
- Status: B3 state-driven settings complete
- Public API: `SettingsScreenState`、`SoundSettingsModel`、`DataDeletionFlowModel`、
  `TemplateListSettingsModel`、`CalendarSourcesSettingsModel`、`WeatherLocationSettingsModel`

通过 A 提供的公开 View State/Action/Route、Store 与 Provider 组合 A 侧设置，不复制
Calendar/Planning/Weather 业务逻辑；本地与远程保障状态分开显示。三个 Planning Settings model
分别委托模板 CRUD、日历来源/选择和天气位置偏好，错误保持结构化向上抛出。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
