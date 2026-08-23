# ADR-0004：严重天气映射与单动作建议

- 状态：**Draft**（Gate 5 WeatherKit Adapter 外壳已实现；阈值与真机区域覆盖仍待验证）
- 日期：2026-08-17；2026-08-23 Gate 5 更新

## 背景

PRD §8.1：天气模块最多给出**一个**可执行动作，按优先级 safety > precipitation >
apparentTemperature > uvIndex > wind；AGENTS.md §5.6 明确“不得把所有预警都映射成
‘穿防滑鞋’”。WeatherKit 类型不得离开 WeatherCore Adapter。

## 提议

1. 映射输出为 `WeatherAdvice?`（已冻结于 CoreDomain）：nil 表示无可执行动作，
   普通天气绝不输出“天气正常 / 不用带伞”之类的无效卡片。
2. 严重天气（映射到 `WeatherSceneDescriptor.severe` / `snowIce`）只允许出现在
   safety 优先级动作中，且文案必须具体（如“路面结冰，穿防滑鞋”“暴雨，提前出门”），
   禁止泛化套话。
3. 阈值初值（待产品批准，全部可配置）：
   - precipitation：出门窗口内任一小时降水概率 ≥ 50% → “带伞”类动作；
   - wind：≥ 40 km/h → 防风动作；uvIndex ≥ 6 → 防晒动作；
   - apparentTemperature ≤ 0°C 或 ≥ 35°C → 体感温度动作；
   - WeatherKit severe alert 存在 → safety 动作 + scene = severe。
4. conditionCode 为项目内部不透明字符串码，由 Adapter 从 WeatherKit 符号映射生成；
   域层不得反向解析出 WeatherKit 类型。
5. 读取失败 / 超时 / 无授权 / 过期一律映射为 unavailable，
   不影响 AlarmPlan 与响铃可靠性（AppError.weather* 标记 mustNotCancelScheduledAlarm）。
6. 固定城市使用 iOS 26 `MKGeocodingRequest`，不请求定位权限。`currentLocationOnDemand`
   的首次 When-In-Use 请求必须由用户明确选择当前位置或权限修复动作调用独立权限入口；
   App 启动、回前台和普通计划刷新不得弹首次权限框，`.notDetermined` 时按 `locationDenied`
   安全隐藏建议。已授权后才允许普通刷新调用一次性 `requestLocation()`。不启用后台定位，
   不保存坐标或轨迹。
7. `WeatherKitProvider` 注入 `ClockProviding` 写入 fetchedAt；Live client 使用带起止时间的
   `.hourly(startDate:endDate:)`，只输出领域 `HourWeatherSample`。

Apple 官方依据：

- [WeatherService](https://developer.apple.com/documentation/weatherkit/weatherservice)
- [WeatherQuery hourly](https://developer.apple.com/documentation/weatherkit/weatherquery)
- [HourWeather](https://developer.apple.com/documentation/weatherkit/hourweather)
- [MKGeocodingRequest](https://developer.apple.com/documentation/mapkit/mkgeocodingrequest)
- [Core Location 一次性位置](https://developer.apple.com/documentation/corelocation/cllocationmanager/requestlocation())

## 待验证

- WeatherKit 可用性（中国区数据、配额）在 A3 真机验证后再冻结阈值；
- severe alert 在各地区的覆盖差异 → 若缺失，退化为阈值判断而非声称等价。
