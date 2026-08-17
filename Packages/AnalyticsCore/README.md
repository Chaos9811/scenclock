# AnalyticsCore

- Owner: 开发者 B
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: B6 隐私安全分析与统一数据删除

只接受冻结类型安全事件；拒绝敏感字段；失败静默 NoOp 绝不阻塞闹钟链路；删除部分失败不得显示全部成功。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
