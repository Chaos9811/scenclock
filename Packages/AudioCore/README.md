# AudioCore

- Owner: 开发者 B
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: B2 声音预设与安全回退

六个类型安全预设；自定义声音失败回退 systemDefault 且不得导致排程失败；预览声音不得创建真实闹钟。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
