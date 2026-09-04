# CR-007：Wake Check 备用闹钟补偿与重启恢复

- 发起人：开发者 B
- 日期：2026-08-25
- 状态：Proposed / 未实施
- 关联：ADR-0002、OD-03、Gate 5 代码审计
- 涉及关口：Gate 5 — Real Adapter Integration
- 影响所有权：B 的 WakeSessionCore / AlarmCore 持久化；不修改 A 所有模块

## 1. 变更动机

`WakeSessionCoordinator` 在 feature flag 开启时先创建备用系统闹钟，再把
`wakeCheckAlarmID` 写入 WakeSession。若系统排程成功而会话持久化失败，现有实现会丢失系统 ID；
同一会话重试会创建第二个备用闹钟。若补偿取消也失败，必须跨进程保存 orphan 事实并在重启后先
reconcile，否则不满足 AGENTS.md 的闹钟安全 Stop Rule。

当前 feature flag 默认关闭。本 CR 获批和真机验证完成前继续关闭，不把备用闹钟描述为可靠能力。

## 2. 最小变更范围

- 新增 B-owned 独立原子 JSON：`wake-check-recovery-v1.json`；
- 不修改 `wake-session-runtime.json`、`alarm-runtime.json` 或 Stop inbox v1 字段；
- 新增 B 内部 `WakeCheckRecoveryStoring`，保存：
  - `wakeSessionID`；
  - `mainAlarmID`；
  - 在系统调用前预先确定、之后可查询的 `wakeCheckAlarmID`；
  - `createdAt`；
  - `state = schedulingIntent | systemScheduled | compensationPending | orphanNeedsAttention`；
- 为 B 的 `WakeCheckAlarmScheduling` 增加系统核对能力，AlarmKit 类型仍不得离开 Adapter；
- 不修改 CoreDomain、Contracts、App Group、capability、entitlement 或签名配置。

## 3. 事务与恢复语义

1. 调用系统创建备用闹钟前，必须先持久化 `schedulingIntent`，其中包含稳定的
   `wakeSessionID`、`mainAlarmID` 和预先确定的 `wakeCheckAlarmID`；intent 写入失败时不得调用系统；
2. 优先让系统 Adapter 使用该预定 ID 创建闹钟，并保证之后能按同一 ID 查询。若真实 SDK 不允许预定
   ID 或可靠查询，停止实施并以 SDK 证据修订本 CR，不得以进程内返回值填补崩溃窗口；
3. 系统调用成功后把 intent 推进为 `systemScheduled`，再更新 WakeSession。即使进程在“系统成功”与
   `systemScheduled`/WakeSession 写入之间崩溃，启动时仍能用已落盘 intent 与预定 ID 查询系统事实；
4. 系统成功、会话持久化失败：把记录推进为 `compensationPending` 并立即幂等取消备用闹钟；
5. 补偿取消成功：清理恢复记录并返回 `alarmPersistenceFailed`，相同会话可安全重试；
6. 补偿取消失败：保存 `orphanNeedsAttention`，阻止该会话再次排程；
7. App 启动/回前台必须先逐项核对 `schedulingIntent/systemScheduled` 与系统备用闹钟，再允许 Wake Check 操作；
8. 本地 intent 有/系统无时可清理已解决记录；本地 intent 有/系统有时恢复会话关联或继续 needsAttention；
9. 无法写入最初 intent 时不得创建系统备用闹钟；无法推进后续记录时按 Stop Rule 保持 feature flag
   关闭、保留可查询 ID 并停止盲目重试，不得返回成功。

## 4. 隐私与删除

- 只保存随机领域 ID、UTC 时间和稳定状态；
- 不保存标签、日历内容、位置、系统错误原文、账户或设备标识；
- 统一删除必须先取消并核对系统备用闹钟；任一失败报告 partialFailure/needsAttention；
- 不新增网络传输或共享容器。

## 5. 验证要求

- 系统成功 + 会话持久化失败；
- intent 成功 + 系统调用成功 + 在任何后续持久化前强杀，重启后通过预定 ID 找回系统闹钟；
- intent 写入失败时系统排程调用数为 0；
- 系统调用失败时 intent 的安全清理或 needsAttention；
- 补偿取消成功与失败；
- 恢复记录写入失败时当前进程阻止重排；
- 相同 WakeSession 重试幂等；
- App 强杀/重启后的四种本地/系统组合；
- 删除成功、取消失败和恢复记录删除失败；
- 真机 AlarmKit 备用闹钟排程、查询、取消、响铃和重启恢复。

## 6. 回退方案

保持 feature flag 关闭。回退实现时保留未知或未解决的恢复文件，不自动删除系统闹钟引用；旧版本忽略
独立文件，不影响主闹钟或既有 WakeSession Snapshot。

## 7. 决议

- [x] B 确认完整修复需要新的持久化恢复边界
- [ ] 开发者 A Approve 最小协调边界
- [ ] 实施与 Simulator/真机证据完成

结论：**Proposed。批准前不得实现 Schema、开启 Wake Check 备用闹钟或宣称该审计项已完全修复。**
