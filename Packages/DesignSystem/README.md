# DesignSystem

- Owner: 开发者 B
- Status: B2 semantic tokens + explicit compatibility surface complete；native Liquid Glass blocked by B0 environment
- Public API: `DesignSpacing`、`DesignMetric`、`CompatibleTranslucentActionStyle`

只包装当前 SDK 真实存在的 Liquid Glass API 并清楚命名兼容封装；交互区域不小于 44pt；向开发者 A 发布稳定的小型公共 API。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
