# SettingsFeature

- Owner: 开发者 B
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: B3 设置页组合

通过 A 提供的公开 View State/Action/Route 组合 A 侧设置，不复制 Calendar/Planning/Weather 业务逻辑；本地与远程保障状态分开显示。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
