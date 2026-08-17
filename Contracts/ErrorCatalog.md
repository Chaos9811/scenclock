# Contracts/ErrorCatalog.md

状态：**Frozen v0.1（A0）**｜Owner：开发者 A｜变更需走 CR

代码事实源：`Packages/CoreDomain/Sources/AppError.swift`。

## 总则

1. 系统框架原始错误必须转换为 `AppError`；**不把原始错误字符串当作 UI 文案**（AGENTS.md §6）。
2. `AppError` 不携带系统错误原文、敏感日历内容或精确位置。
3. 排程失败不得展示成功；UI 失败状态必须可理解、可操作（B3）。
4. 每个错误有独立的 UI 状态与恢复路径；不得合并成“出错了”一个文案。

## 闹钟排程域（B1/B3 消费）

| 错误 | 触发场景 | UI 语义 | 恢复路径 | 同 commandID 可重试 |
|---|---|---|---|---|
| `alarmPermissionDenied` | AlarmKit 授权被拒 / 未授权 | 权限未开启 | 打开系统设置 → 返回 → reconcile → 重试 | 是 |
| `alarmUnsupportedSystem` | 系统版本/能力不支持 | 当前设备不支持 | 手动解决说明；不伪造已创建 | 否 |
| `alarmSchedulingFailed` | 系统排程失败 | 设置失败 | 直接重试 | 是 |
| `alarmPersistenceFailed` | 系统成功但本地持久化失败 | 设置失败（后台已补偿） | 同 commandID 重试 | 是 |
| `alarmSystemMismatch` | 本地记录与系统状态不一致 | 需要检查 | App 重启/回前台 reconcile | 否（先 reconcile） |
| `alarmOrphanNeedsAttention` | 补偿失败 / 无法证明系统状态 | 需要处理（阻断） | 手动核对入口；阻止盲目重试 | 否 |
| `alarmPlanAlreadyScheduled(planID)` | 已排程计划收到新 commandID | 计划已设置 | 展示既有 Receipt / 走更新流程 | 否 |

## 日历域（A1/A6 消费）

| 错误 | 触发场景 | 处理约束 |
|---|---|---|
| `calendarAccessDenied` | 未授权 / 拒绝 | 手动重要日仍须完成闭环；提供稍后连接入口 |
| `calendarSourceVanished(id)` | 用户选择的来源消失 | 进入可预测状态；**不删除闹钟** |
| `calendarReadFailed` | Event Store 错误 / 读取失败 | 保留最近可显示状态 + stale；**不产生取消闹钟命令** |

## 天气域（A3 消费）

| 错误 | 触发场景 | 处理约束 |
|---|---|---|
| `weatherUnavailable` | 过期 / 无位置 / 网络失败 / WeatherKit 错误 | 隐藏建议，场景退化为 neutralDawn；不影响 AlarmPlan |
| `locationDenied` | 用户拒绝定位 | 引导固定城市；闹钟正常工作 |

## 通用

| 错误 | 语义 |
|---|---|
| `invalidInput(fieldName:)` | 非法输入；只携带字段名 |
| `notFound(entity:)` | 实体缺失 |
| `conflict(reason:)` | 状态冲突；reason 为不敏感机器码 |
| `deletionPartialFailure` | 统一删除部分失败；以 `DeletionReport` 为准，允许安全重试 |

## 不变量（测试必须覆盖）

- `mustNotCancelScheduledAlarm == true` 的错误（日历/天气域）**绝不**产生取消闹钟命令；
- 可重试错误（`isRetryableWithSameCommand`）的重试复用原 commandID，不得创建重复闹钟；
- 任何错误路径不得删除已有保障或显示假成功。
