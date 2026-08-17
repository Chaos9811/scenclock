# Contracts/DomainModels.md

状态：**Frozen v0.1（A0）**｜Owner：开发者 A｜变更需走 `Docs/Coordination/CR-xxx.md`

代码事实源：`Packages/CoreDomain/Sources/`。本文与代码冲突时，以代码为准并立即提 CR 修正本文。

## 1. 强类型 ID

| ID | 用途 | 稳定性约定 |
|---|---|---|
| `EventID` | 承诺候选稳定键 | 系统日历：providerID+calendarID+eventID+occurrenceStart 组合；手动重要日：`manual:` 前缀 |
| `CommandID` | 命令幂等键 | 重试必须复用；已排程计划拒绝新 CommandID |
| `AlarmPlanID` | 明早计划 / 已确认闹钟计划 | MorningPlan 与 AlarmPlan 共享同一 ID |
| `MainAlarmID` | 系统主闹钟的领域封装引用 | AlarmKit 原始标识不出 AlarmCore |
| `WakeCheckAlarmID` | Wake Check 备用闹钟引用 | feature flag 后；未启用为 nil |
| `WakeSessionID` | 响铃到清醒确认的会话 | — |
| `MorningTemplateID` | 早晨模板 | — |
| `CalendarSourceID` | 设备可见日历来源 | 不按名称猜测提供方 |

## 2. 时间字段语义（冻结）

| 字段 | 语义 |
|---|---|
| `eventStartsAt` | 事件开始时间 |
| `hardDeadlineAt` | 硬截止：必须到场 / 上线 / 登机的时间点 |
| `latestActionAt` | 最晚行动：到场=最晚出门；线上=最晚上线 |
| `wakeAt` | 建议起床时间 |
| `scheduledAt` | 系统排程成功时刻（Receipt） |
| `triggeredAt` | 主闹钟触发时刻（WakeSession） |
| `stoppedAt` | 用户停止主闹钟时刻 |
| `awakeConfirmedAt` | 清醒确认时刻 |
| `confirmedAt` | 用户确认计划时刻（AlarmPlan） |
| `computedAt` | MorningPlan 计算时刻（stale 判断与展示） |

计算公式（PRD §8，A2 实现）：

- 到场：`wakeAt = hardDeadlineAt − travel − arrivalBuffer − preparation − wakeBuffer`；`latestActionAt = hardDeadlineAt − travel`
- 线上：`wakeAt = eventStartsAt − loginBuffer − preparation − wakeBuffer`；`latestActionAt = eventStartsAt − loginBuffer`

所有时刻必须与 `timeZoneIdentifier`（IANA）一起解释。计算一律显式注入 `ClockProviding`、`Calendar`、`TimeZone`；**禁止 `Date.now`**。

## 3. 核心模型

| 模型 | 角色 | 关键约束 |
|---|---|---|
| `Commitment` | 规范化候选（A1 输出 / A2 输入） | 取消 / declined / 全天事件不进入正式候选（`isEligibleForPlanning`）；A2 最终资格用 `isQualifiedForPlanning`（ADR-0007 §2，仅 accepted）；title/location 永不进 Analytics/日志 |
| `MorningTemplate` | 早晨模板 | 可失败构造强制格式一致：inPerson 必须有 travel+arrivalBuffer；online 必须有 loginBuffer |
| `MorningPlan` | 明早计划（可解释、可重放） | 携带 `PlanBreakdown` 依据；一个早晨只有一个主要计划 |
| `AlarmPlan` | 已确认交接对象（A → B） | 含 `RingMode`、单次 `ImportantDayProtectionPolicy`、`AlarmSoundPreset`、`WakeCheckPolicy`、`confirmedAt` |
| `WakeSession` | 响铃会话 | iPhone 是清醒状态唯一事实源 |
| `WeatherSnapshot` / `HourWeatherSample` | 规范化天气 | WeatherKit 类型不出 WeatherCore |
| `WeatherAdvice` | 单动作建议 | 2–8 汉字；最多一个；无动作为 nil；不显示“天气正常” |
| `WeatherSceneDescriptor` | 场景描述符 | 8 场景：neutralDawn/clearUV/cloudy/rain/coldFog/windy/snowIce/severe |
| `AlarmSoundPreset` | 声音预设 | 6 预设；失败回退 systemDefault |
| `AutoAdvancePolicy` | 自动提前策略 | 默认关闭；只提前不延后；受控边界 |
| `ImportantDayProtectionPolicy` | 单次重要日保障 | 写入本次 AlarmPlan 的值；设置页全局值只是默认；MVP 远程伴侣恒为 `notImplementedInMVP` |
| `AlarmScheduleReceipt` | 排程成功证明 | 仅系统+本地都成功后签发；`state` 必须为 `.scheduled` |
| `Minutes` | 时长值类型 | 负数非法（可失败构造拒绝） |

## 4. Plan-to-Alarm 交接字段对照（开发者 A 提示词 §2）

```text
alarmPlanID                     -> AlarmPlan.id / Receipt.alarmPlanID
commandID                       -> confirmAndSchedule(_:commandID:) 参数（幂等键）
commitmentID                    -> AlarmPlan.commitmentID (EventID)
eventStartsAt / hardDeadlineAt
latestActionAt / wakeAt
timeZoneIdentifier / reasonSummary
响铃模式                        -> RingMode(.daily/.importantDay)
重要日保障策略标识              -> ImportantDayProtectionPolicy（本次计划值）
声音预设标识                    -> AlarmSoundPreset
Wake Check 策略标识             -> WakeCheckPolicy + Receipt.wakeCheck
confirmedAt                     -> AlarmPlan.confirmedAt
```

## 5. 禁止事项

- 不创建第二套 `ImportantEvent` / `SmartAlarm` / `WakeEventModel`；
- 公共模型不引用 SwiftUI / SwiftData / EventKit / WeatherKit / AlarmKit 类型；
- 不使用 Any、无约束字典绕过契约；
- Analytics / 日志永远不出现 title、location、参与者、备注、精确位置。
