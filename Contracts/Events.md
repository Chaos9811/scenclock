# Contracts/Events.md

状态：**Frozen v0.1（A0）**｜Owner：开发者 A（事件目录）｜变更需走 CR

代码事实源：`Packages/CoreDomain/Sources/Protocols_Analytics.swift`、`Protocols_AlarmWake.swift`。

## 1. AnalyticsEvent 冻结目录（v0.1）

`AnalyticsEvent` 为枚举，rawValue 即事件名。A/B Feature 记录**同一套**类型安全事件；
新增 / 重命名 / 删除事件必须先提 CR 并更新本文与 B6 的指标映射。

| 事件 | 记录时机 | 记录方 |
|---|---|---|
| `onboardingCompleted` | 首次引导完成 | A4 |
| `calendarConnectionOutcome` | 日历连接 / 授权结果 | A4/A1 |
| `manualImportantDayUsed` | 手动重要日完成闭环 | A4 |
| `planSuggested` | 刷新产出 suggested | A6 |
| `planNeedsConfirmation` | 刷新产出 needsConfirmation | A6 |
| `planConfirmed` | 用户确认计划 | A4 |
| `planAdjusted` | 用户在确认 Sheet 调整参数 | A4 |
| `alarmScheduleOutcome` | 排程成功 / 失败（分桶） | B1 |
| `alarmTriggered` | 主闹钟触发 | B1 |
| `alarmStopped` | 用户停止主闹钟 | B1 |
| `wakeCheckShown` | Wake Check 展示 | B3 |
| `awakeConfirmed` | 清醒确认 | B1/B3 |
| `backupTriggered` | 备用提醒触发 | B1 |
| `reconcileMismatch` | 本地/系统状态不一致 | B1 |
| `permissionRecoveryOutcome` | 权限恢复闭环结果 | B3 |
| `weatherAdviceShown` | 天气建议展示 | A3/A4 |
| `weatherAdviceHiddenReason` | 建议隐藏（含原因分桶） | A3 |

## 2. 上下文载荷（AnalyticsEventContext，冻结）

只允许以下类型安全字段；**不接受自由文本字典**（AGENTS.md §5.8）：

- `outcome: AnalyticsOutcomeBucket?` — success / failure / skipped / unavailable
- `durationBucket: AnalyticsDurationBucket?` — <1m / 1–3m / 3–10m / >10m
- `ringMode: RingMode?` — daily / importantDay

## 3. 敏感字段禁止目录（强制）

以下内容**永远不得**进入 Analytics、日志、诊断或任何远程通道：

- 真实事件标题、地点、参与者、备注；
- 精确位置坐标或位置轨迹；
- 完整闹钟标签 / 计划 reasonSummary 原文；
- 系统错误原文（只允许 AppError 枚举）；
- 用户身份、联系人信息。

时间与时长只使用指标所需的最小值或上述分桶。Debug 日志遵守同一目录；
发布构建不得输出个人日历内容（B6）。

## 4. NoOp 语义

- 未授权 / 记录失败 / 网络不可用 / 无后端：静默 NoOp；
- **绝不阻塞**确认、排程、停止、Snooze、Wake Check、清醒确认（AGENTS.md §3）；
- 可选远程产品分析默认关闭，不是使用核心闹钟的前提；
- 无远程后端时删除只报告本地删除，不得伪造服务器删除证明。

## 5. 产品指标映射（供 B6 建立口径）

| 指标 | 事件组合 |
|---|---|
| 首次确认耗时 | onboardingCompleted → planConfirmed（durationBucket） |
| 推荐时间直接确认率 | planSuggested → planConfirmed（无 planAdjusted） |
| 每周成功启动的重要早晨数 | alarmTriggered → awakeConfirmed（北极星，PRD §22.1） |
| Wake Check 完成率 | wakeCheckShown → awakeConfirmed |
| 严重可靠性事故计数 | reconcileMismatch + 发布门槛枚举（missedSchedule / duplicateSchedule / wrongDate / wrongTimeZone / silentDelay / falseSuccess / unrecoverableMismatch；B6 建立稳定枚举，门槛=0） |

## 6. 起床事件（WakeEvent，扩展点）

`WakeEventKind`：`alarmDidRing / alarmDidSnooze / alarmDidStop / wakeDidConfirm / wakeCheckDidTimeout`。

- 载荷最小化：只携带 `MainAlarmID`、可选 `WakeSessionID`、事件时间；
- MVP 注入 `NoOpWakeEventHandler`；扩展失败不影响核心链路（PRD §15.1）；
- Watch 桥接快照与指令见 `WakeSessionSnapshot` / `WatchWakeCommand`（指令绑定 commandID，幂等）。
