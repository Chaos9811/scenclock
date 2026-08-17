# Contracts/StateMachines.md

状态：**Frozen v0.1（A0）**｜Owner：开发者 A｜变更需走 CR

代码事实源：`Packages/CoreDomain/Sources/AlarmLifecycle.swift`、`WakeSessionLifecycle.swift`。

闹钟生命周期与清醒会话是**两个协作状态机**：闹钟侧承载系统事实（排程 / 响铃 / 停止），
会话侧承载停止后的清醒确认链路。两者通过 `AlarmPlanID` / `WakeSessionID` 关联，
迁移一律走纯函数（相同输入相同输出，可重放）。

## 1. 闹钟生命周期（AlarmLifecycleMachine）

### 状态与 PRD §11 文案映射

| 状态 | PRD 文案 | 关键约束 |
|---|---|---|
| `suggested` | 建议中（"建议 07:20 起床"） | 不是正式闹钟 |
| `confirmed` | （确认 Sheet 已提交） | 等待排程；尚未接触系统 |
| `scheduled` | "闹钟已在本机设置" | 必须有可核对 AlarmKit ID + 本地记录 |
| `ringing` | 原因 + 最晚行动 | 系统受控响铃界面 |
| `dismissed` | （已停止） | 分流到 Wake Check 或直接完成 |
| `wakeCheckPending` | "还醒着吗？" | 仅一次默认检查 |
| `awake` | （已确认清醒） | — |
| `backupRinging` | （备用提醒） | Wake Check 超时（feature flag 后） |
| `escalated` | "已通知可信联系人" | 仅重要日、仅预先授权；MVP 本地语义 |
| `completed` | 已起床 | 终态 |
| `cancelled` | — | 终态 |
| `needsAttention` | "闹钟未成功设置" | 必须阻断并提供手动解决入口 |

### 合法迁移

```text
suggested  --userConfirmed-->                     confirmed
confirmed  --systemScheduleSucceeded-->           scheduled
scheduled  --systemTriggered-->                  ringing
ringing    --userDismissed-->                    dismissed
dismissed  --wakeCheckStarted-->                  wakeCheckPending     # Wake Check 启用
dismissed  --sessionCompletedWithoutCheck-->      completed            # Wake Check 未启用
wakeCheckPending --awakeConfirmed-->             awake
wakeCheckPending --wakeCheckTimedOut-->          backupRinging
backupRinging    --awakeConfirmed-->             awake                # B1：不得写成单向死路
backupRinging    --backupEscalated-->            escalated
awake      --sessionCompleted-->                 completed
escalated  --sessionCompleted-->                 completed
suggested | confirmed --userCancelledBeforeSchedule--> cancelled       # 排程前任意状态可取消
scheduled  --userCancelledScheduledWithSystemConfirmed--> cancelled    # 系统闹钟已确认安全取消
任意非终态 --systemInconsistencyDetected-->      needsAttention
needsAttention --attentionResolved(s)-->         s（非终态、非 needsAttention）
```

非法迁移返回 `nil`：实现方必须将其视为缺陷或系统不一致，不得静默忽略。

### 不变量

- 排程前取消不需要触碰系统；`scheduled` 之后的取消必须先确认系统闹钟已安全取消。
- `needsAttention` 只能被显式 reconcile（`attentionResolved`）解除。
- 终态（completed / cancelled）不再接受任何迁移。

## 2. 清醒会话（WakeSessionMachine）

```text
active             --alarmStopped-->      stoppedPendingCheck
stoppedPendingCheck --awakeConfirmed-->   awakeConfirmed
stoppedPendingCheck --wakeCheckTimedOut--> backupRinging
backupRinging      --awakeConfirmed-->    awakeConfirmed    # 备用响铃后仍可确认
backupRinging      --escalated-->         escalated
awakeConfirmed     --completed-->         completed
escalated          --completed-->         completed
active | stoppedPendingCheck | backupRinging --cancelled--> cancelled
```

### 幂等重复判定（isIdempotentRepeat）

以下 (状态, 事件) 视为重复命令：实现方返回当前状态且不产生副作用（B1）：

```text
(awakeConfirmed, awakeConfirmed)
(completed, completed)
(cancelled, cancelled)
(stoppedPendingCheck, alarmStopped)
```

## 3. 协作规则

1. 主闹钟 `dismissed` 时由运行时决定是否发出 `wakeCheckStarted`（取决于本次
   AlarmPlan.wakeCheckPolicy 与 feature flag）。
2. 用户提前确认清醒时必须取消备用提醒（WakeSession.wakeCheckAlarmID 对应闹钟）。
3. 重复 Stop / Cancel / ConfirmAwake / Timeout 必须幂等。
4. App 重启后先 reconcile：active 状态的会话必须恢复展示。
5. 两个状态机的迁移都必须记录到持久化（B1），不得只存内存。

## 4. 与 PRD 的映射说明

PRD §11 主状态链 `Suggested → Confirmed → Scheduled → Ringing → Dismissed` 与
`Dismissed → WakeCheckPending → Awake → Completed` 已完整覆盖；
`WakeCheckPending → BackupRinging → Escalated → Completed` 中，Escalated 之后同样允许
清醒确认路径（经 WakeSession 侧 awakeConfirmed），保证"BackupRinging 后仍允许确认 Awake"。
