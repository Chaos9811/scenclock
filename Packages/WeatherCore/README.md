# WeatherCore

- Owner: 开发者 A
- Status: **Gate 5 Adapter implemented, system evidence pending**。领域路径、
  `WeatherKitProvider` 外壳、iOS Live client 与合同测试已交付；签名 App/真机待 CR-005（OD-14）。

天气是留存增强，不是闹钟主链路依赖：读取失败 / 过期 / 无位置一律静默降级为 unavailable，
绝不修改 AlarmPlan、绝不影响响铃（AppError.weather* 标记 mustNotCancelScheduledAlarm）。

## A3 交付清单（commit 见 main 历史）

| 文件 | 职责 |
| --- | --- |
| Sources/WeatherConditionCodes.swift | 项目内部不透明条件码词汇（Adapter 从 WeatherKit 符号映射）；SevereWeatherCategory 六类各有独立安全动作；WeatherThresholds 可配置阈值（OD-08 待产品批准） |
| Sources/WeatherAdviceEngine.swift | 确定性单动作引擎：出门型窗口 = latestActionAt ±60min，线上/居家 = wakeAt ±90min；优先级 safety > precipitation > apparentTemperature > uvIndex > wind；普通天气返回 nil（禁止“天气正常/不用带伞”）；文案 2–8 汉字校验 |
| Sources/WeatherCache.swift | 最小缓存（键 = 位置偏好，不含坐标；过期/键不匹配 → miss）；WeatherAttributionRequirement 归因契约（A6 设置页消费，不进 Analytics） |
| Sources/WeatherKitProvider.swift | 注入 Clock 的真实 Provider 外壳；iOS 26 WeatherKit hourly、MKGeocodingRequest 固定城市、When-In-Use 一次性当前位置；系统类型不出文件 |

## 给 B 的消费接口（MotionScenes）

- `WeatherSceneDescriptor`（CoreDomain 冻结）：neutralDawn / clearUV / cloudy / rain / coldFog / windy / snowIce / severe，全部由引擎确定性产出，无需导入 WeatherKit。

## 给 A6 的消费接口

- `WeatherAdviceEngine.insight(snapshot:plan:now:thresholds:) -> WeatherInsight?`（nil = unavailable，UI 隐藏天气区）。
- `WeatherCache`（actor）+ `WeatherAttributionRequirement.appleWeather`。
- 位置策略：默认固定城市；只有用户主动选择当前位置时才请求 When In Use/一次性定位（FakeWeatherProvider 已覆盖拒绝降级路径）。

## 验证

`swift test`（Windows Swift 6.3.3）：WeatherCoreTests 39 用例全部真实执行通过——
优先级/多信号单动作/无动作/过期快照/六类严重映射/窗口边界/场景描述符全集/缓存过期与键隔离/定位拒绝降级/失败不取消闹钟。

## 边界与依赖方向（AGENTS.md §6）

System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI。
WeatherKit 类型不得离开 Adapter；本模块不修改 MotionScenes/WakeFeature，不调用 AlarmKit，不保存位置轨迹。
跨所有权修改需走 Contract Change Request（Docs/Coordination/CR-TEMPLATE.md）。
