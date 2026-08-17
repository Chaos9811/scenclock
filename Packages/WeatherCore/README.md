# WeatherCore

- Owner: 开发者 A
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: A3 WeatherCore、天气动作与场景描述符

WeatherKit 类型不得离开 Adapter 边界；最多输出一个 2-8 汉字动作与 WeatherSceneDescriptor；失败无声降级为 unavailable，不影响 AlarmPlan。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
