# ADR-0004：严重天气映射与单动作建议

- 状态：**Draft**（映射阈值待产品批准；WeatherKit 原始字段语义待 A3 真机验证）
- 日期：2026-08-17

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

## 待验证

- WeatherKit 可用性（中国区数据、配额）在 A3 真机验证后再冻结阈值；
- severe alert 在各地区的覆盖差异 → 若缺失，退化为阈值判断而非声称等价。
