# CR-006：Gate 5 Alarm Stop inbox v1 与 WakeSession 唯一解析

- 发起人：开发者 B
- 日期：2026-08-24
- 状态：Approved / Implemented in Draft PR #4；开发者 A review `5008851756` 已批准最小
  Schema/查询边界；自定义 Stop Intent 仍 feature-disabled，Simulator/真机证据待补
- 关联：CR-004、ADR-0008、OD-18
- 涉及关口：Gate 5 — Real Adapter Integration
- 影响所有权：B 的 AlarmCore / WakeSessionCore / App 生命周期；不修改 A 所有模块

## 1. 变更动机

CR-004 已批准 Stop 事件的最小协调边界，但可靠实现必须在 App 未运行、后台或强杀后保存事件，
并在下次启动的 alarm reconcile 之后恢复处理。现有 Alarm/Wake JSON Snapshot 不包含 Stop inbox，
`WakeSessionRuntimeStoring` 也没有按 `MainAlarmID` 查询所有既有会话的入口。直接复用 recovery record、
标签或 active session 猜测会混淆排程补偿与用户 Stop 事实，可能吞掉或误投递事件。

因此实施必然新增 B 侧逻辑 Schema。依据 CR-004 与 Stop Rule，本 CR 获批前不新增文件、不修改
现有 Snapshot、不配置自定义 Stop Intent，也不新增 App Group/capability/entitlement。

## 2. 最小 Schema v1

建议新增独立原子 JSON 文件 `alarm-stop-inbox-v1.json`，不修改现有 `alarm-runtime.json` 或
`wake-session-runtime.json`：

```text
StopInboxSnapshotV1
  schemaVersion = 1
  records[eventID.rawValue] = StopInboxRecordV1

StopInboxRecordV1
  eventID: String
  commandID: String
  mainAlarmID: String
  occurredAt: Date
  state: pending | processing | processed | needsAttention
  attemptCount: Int
  lastAttemptAt: Date?
  stableErrorCode: String?
```

- `eventID` 在排程 Stop Intent 配置时创建；重复系统投递和重试复用同一 ID。
- `commandID` 由 `eventID` 稳定映射并持久化，不在 drain 时重新生成。
- 不保存 AlarmKit/AppIntents 类型、完整标签、日历字段、坐标或系统错误原文。
- `processing` 只表示已取得短租约；进程终止后按 `lastAttemptAt` 恢复为同 ID 的可重试处理。
- 未知 schemaVersion、重复 ID 内容不一致或非法状态必须 fail closed 为 `needsAttention`，不得
  自动创建 WakeSession 或报告成功。

## 3. 解析、协议与处理边界

仅在 B 模块新增框架中性边界：

- `AlarmStopInboxStoring`：原子 upsert/load/mark/deleteAll；
- Alarm Receipt lookup：以现有 `loadAllReceipts()` 对 `MainAlarmID` 做唯一匹配；
- WakeSession lookup：新增 B 侧只读查询能力，以 `MainAlarmID` 返回唯一既有 WakeSession；
- `AlarmStopInboxCoordinator`：在 alarm reconcile 成功或已形成可核对 needs-attention 报告后 drain，
  使用稳定 commandID 调用现有 `WakeSessionCoordinator.stop(wakeSessionID:)`。

解析顺序固定为 `MainAlarmID -> 唯一 Receipt -> 唯一既有 WakeSession`。任一步缺失或多义都保留
记录为 `needsAttention`；不得创建假 Receipt、假会话或假成功。系统 Stop 已独立完成，inbox 写入、
查询或业务处理失败不得重新响铃、重新排程、取消或推迟任何闹钟。

本 CR 不修改 CoreDomain、Contracts、A/B 已有 Snapshot 字段，也不修改冻结 AlarmPlan/Receipt/
AppError。若实现证明必须改变上述公共项，停止并另提 CR。

## 4. 迁移、重启恢复与并发

- v0 不存在 Stop inbox：首次读取视为空集合，不扫描或改写既有 Alarm/Wake 文件。
- 写入使用临时文件 + 原子替换；仅完整编码和回读成功后更新内存快照。
- App 启动/回前台顺序：alarm reconcile -> recovery 状态核对 -> Stop inbox drain -> plan refresh。
- `pending` 重试复用原 commandID；过期 `processing` 恢复 pending 并增加 attemptCount。
- 相同 eventID/commandID 重投幂等；相同 eventID 但载荷不一致进入 needsAttention。
- `processed` 可按获批的最短保留期清理；清理失败仍保留 processed，不重复业务效果。

## 5. 删除协调与隐私

- Stop inbox 是 B-owned deletion participant 的一部分，只在未来系统闹钟安全取消并核对后删除。
- 删除失败返回结构化 partialFailure/needsAttention，可用同一删除命令重试；不得显示全部成功。
- 只保存最小 ID、UTC 时间、状态、计数和稳定错误码；不记录自由文本、系统错误原文、账户、UDID、
  日历内容、天气数据、位置或坐标轨迹。
- 不新增网络传输、Analytics 字段、App Group 或后台定位。

## 6. 回滚

- 自定义 Stop Intent 保持 feature-disabled，直到 Schema、Simulator 和真机证据通过。
- 回滚代码时保留 `alarm-stop-inbox-v1.json`，不删除未处理记录；旧版本忽略独立文件，不影响现有
  Alarm/Wake Snapshot 或已排程系统闹钟。
- 再升级时按 schemaVersion 重新读取；不把旧记录默认为 processed。

## 7. 验证要求

- v0 空启动、v1 编解码、未知版本 fail closed、原子写入失败和回读失败；
- 重复投递、稳定 eventID/commandID、processing 崩溃恢复、processed 清理失败；
- Receipt/WakeSession 唯一、缺失、多义与状态冲突组合；
- App 启动/回前台严格 reconcile 后 drain；
- inbox/store/handler 失败不调用任何 Alarm schedule/cancel；
- App 重启与强杀恢复；统一删除成功、部分失败和安全重试；
- 真机证明 Stop Intent 进程可访问同一容器；否则不得启用自定义 Intent。

## 8. 决议

- [x] B 确认 CR-004 完整实施必然新增持久化 Schema
- [x] B 提交 v1、迁移、回滚、重启、删除与隐私建议
- [x] A Approve 最小 Schema/查询边界（review `5008851756`）
- [x] 在 PR #4 实施独立 inbox v1、稳定 ID、唯一解析、reconcile 后 drain、重启恢复、幂等、
  deletion participant 与隐私测试
- [ ] 实际执行 iOS XCTest，并提交 Simulator/真机 Stop Intent 共享容器与系统行为证据

结论：**CR-006 最小边界已批准并在 Draft PR #4 实施。实现未修改 CoreDomain、Contracts、既有
Alarm/Wake Snapshot、App Group、capability 或 entitlement。系统内建 Stop 保持独立安全；在
Simulator/真机证明 Intent 进程能访问同一容器前，自定义 Stop Intent 继续关闭，Gate 5 仍未通过。**
