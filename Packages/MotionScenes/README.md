# MotionScenes

- Owner: 开发者 B
- Status: B2 accessible render planning complete
- Public API: `WeatherScenePlanner`、`WeatherSceneRenderPlan`、`WeatherSceneEnvironment`

只消费 WeatherSceneDescriptor，不导入 WeatherKit；Reduce Motion 完全静止；时间区域保持无粒子安全区。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
