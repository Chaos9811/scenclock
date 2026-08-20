# AudioCore

- Owner: 开发者 B
- Status: B2 resource catalog/fallback complete；正式素材与 AlarmKit 格式待验证
- Public API: `AlarmSoundCatalog`、`AudioPreviewCoordinator`、`SoundPreferenceStoring`

六个类型安全预设；自定义声音失败回退 systemDefault 且不得导致排程失败；预览声音不得创建真实闹钟。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
