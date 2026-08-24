# CR-004：Gate 5 AlarmKit Stop 事件协调边界

- 发起人：开发者 B
- 日期：2026-08-23
- 状态：Approved boundary / inbox safe subset implemented；开发者 A review `5002834075` 已批准
  最小协调边界，review `5008851756` 已批准 CR-006 独立持久化边界；自定义 Stop Intent 待设备证据
- 涉及关口：Gate 5 — Real Adapter Integration
- 影响所有权：B 的 AlarmCore / WakeSessionCore；公共 Alarm/Wake 交接语义由 A 最终批准

## 1. 问题与当前安全行为

iOS 26.5 SDK 的 `AlarmManager.AlarmConfiguration` 接受 `stopIntent`，`AlarmManager` 也提供
`stop(id:)`。但冻结的 `AlarmSystemScheduling` 只有授权、排程、取消与查询，冻结的
`AlarmPlanCommanding` 只有确认排程；当前没有从 AlarmKit Stop Intent 把已停止的
`MainAlarmID` 可靠交给 `WakeSessionCoordinator` 的公共领域入口。

只传 `MainAlarmID + occurredAt` 无法覆盖 App 未运行、后台或强杀后的可靠交付，也无法保证重试
使用同一身份。Adapter 直接修改 WakeSession 会绕过协调器；把 AlarmKit/AppIntents 类型传出
AlarmCore 又会破坏边界。因此当前 Adapter 继续使用系统内建 Stop，不配置自定义 `stopIntent`，
且不声称 Stop 已进入 WakeSession 状态机。系统停止能力不能等待本 CR。

## 2. 建议的最小事件与持久化边界

批准后由 B 在 AlarmCore/WakeSessionCore 内定义不含系统框架类型的最小模型，名称由 A 最终确认：

- `AlarmStopEventID`：一次系统 Stop 事实的稳定 ID；在排程配置 Stop Intent 时生成并随该
  MainAlarm 持久化，系统重复投递和 App 重试必须复用同一值。
- `AlarmStopCommandID`：提交给 WakeSession 协调器的稳定幂等命令 ID；由同一事件稳定映射，
  drain 重试不得重新生成。
- 事件载荷仅含 `eventID`、`commandID`、`mainAlarmID`、`occurredAt` 和处理状态；
  不含 AlarmKit/AppIntents 类型。
- B 分域增加最小原子 JSON Stop inbox；不创建共享 SwiftData Schema。状态至少区分
  `pending`、`processing`、`processed`、`needsAttention`，并保留尝试次数与最后尝试时间。
- inbox 写入必须先于业务处理。写入/处理失败保留同一记录供重试或人工核对，不删除、不伪报成功。
- 若 AppIntent 进程在 App 强杀时不能访问已验证的 App 容器，按 Stop Rule 停止实现并提交 SDK/
  签名证据；不得猜测或擅自新增 App Group entitlement。

## 3. MainAlarmID → WakeSessionID 解析

drain 只按以下顺序解析，不允许从标签或自由文本猜测：

1. 使用 `MainAlarmID` 查询 B 的持久化 `AlarmScheduleReceipt`，取得真实 `AlarmPlanID`；
2. 使用 `MainAlarmID`（优先）或 Receipt 的 `AlarmPlanID` 查询已经存在的 WakeSession；
3. 解析到唯一现有会话后，以稳定 `commandID` 调用 `WakeSessionCoordinator`；
4. Receipt 缺失、会话缺失、映射多义或状态不允许时，将 inbox 记录保留为
   `needsAttention`，不得创建假 WakeSession、假 Receipt 或假成功。

Receipt/WakeSession 的现有 Schema 在 A 批准前不修改；若稳定映射需要 Schema 扩展，另行列出迁移
与兼容策略并再次审批。

## 4. 投递、drain、失败与幂等语义

- Stop Intent 只做最小、可恢复的 inbox 写入；它不直接调用 WakeSession 状态机。
- App 启动与每次回前台在运行时 Store 可读且 Alarm reconcile 完成后 drain inbox；后台执行若系统
  实际允许也只能复用同一 drain，不承诺固定时间。
- 每个 `eventID` 最多产生一个业务效果；`processed` 重投直接返回既有结果，`pending`/
  `processing` 使用原 `commandID` 重试。
- 进程在 `processing` 状态被杀时，下一次 drain 按租约/时间戳恢复为可重试状态，不能永久卡住。
- 系统 Stop 与业务事件交付相互独立：系统闹钟停止后，即使 inbox 写入或业务处理失败，也不得重新
  响铃、重新排程、取消别的闹钟、推迟闹钟或让 Intent 以失败反向影响系统 Stop。
- 系统 Stop 独立成功、业务写入失败时，只记录最小本地 needs-attention 事实（若连该记录也无法
  建立，则返回安全成功并在下次 reconcile 以系统/本地差异人工核对）。
- 所有处理错误映射为 `AppError`/稳定错误码；不保存系统错误原文。

## 5. App 未运行、后台与强杀路径

- **App 存活**：Intent 原子追加/去重，现有 drain 可立即处理。
- **App 后台**：只依赖已由 iOS 26.5 SDK 和实际运行证明可用的 Intent 执行时间；超时或终止后记录
  仍为 pending，回前台重试。
- **App 未运行/强杀**：Intent 只能写入经真机证明可访问的持久化 inbox；下次启动在 reconcile 后
  drain。若系统不执行 Intent 或容器不可访问，明确标记 Not run/Blocked，不声称可靠。
- **重复投递**：相同 `eventID + commandID` 去重；相同 MainAlarmID 但不同未知 eventID 不合并成
  假成功，而进入核对以避免吞掉真实第二次 Stop 事实。

## 6. 数据与隐私

Stop inbox 只保存最小 ID、时间、状态、尝试计数和稳定错误码；不记录完整闹钟标签、原因全文、
日历标题、系统错误原文、位置、账户信息或其他敏感内容。处理完成后按经批准的最短保留策略清理；
清理失败不得把记录误认为已经删除。

## 7. 验证要求

- inbox 原子写入、App 重启恢复、processing 崩溃恢复与失败重试；
- 稳定 eventID/commandID 及重复 Intent/重复 drain 幂等；
- MainAlarmID 对 Receipt/WakeSession 的唯一解析、缺失与多义路径；
- App 存活、后台、未运行、强杀后重启；
- 系统 Stop 独立成功，inbox 写入/业务处理失败不反向影响系统闹钟；
- 找不到 Receipt/WakeSession 不创建假会话或假成功；
- 启动/回前台严格在 reconcile 后 drain；
- 真机记录真实 AlarmKit ID、系统结果、本地 inbox/WakeSession 状态与日志位置，不记录 UDID；
- 隐私测试拒绝完整标签、系统错误原文和敏感自由文本。

## 8. 当前决议

- [x] B 提交问题与最小建议
- [x] B 按 A review `5001652402` 补齐可靠 inbox、稳定 ID、解析、drain/retry 与隐私语义
- [x] A Approve 最小公共协调边界（review `5002834075`）
- [x] 按 CR-006 实施独立 Schema/查询/drain；未修改 Contracts 或既有 Alarm/Wake Snapshot
- [ ] Simulator/真机证据

结论：**CR-004/CR-006 的最小边界均已批准；Draft PR #4 已实施独立 Stop inbox v1、唯一解析、
reconcile 后 drain、重启恢复、幂等和删除/隐私安全子集，未修改 Contracts 或既有 Snapshot。
自定义 Stop Intent 仍关闭，Simulator/真机共享容器和系统 Stop 行为未验证，因此 Gate 5 的真实
Stop/WakeSession 闭环仍未完成。**
