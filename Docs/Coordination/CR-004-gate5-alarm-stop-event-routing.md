# CR-004：Gate 5 AlarmKit Stop 事件协调边界

- 发起人：开发者 B
- 日期：2026-08-23
- 状态：Proposed；等待开发者 A 只读复审与批准
- 涉及关口：Gate 5 — Real Adapter Integration
- 影响所有权：B 的 AlarmCore / WakeSessionCore；公共 Alarm/Wake 交接语义由 A 最终批准

## 1. 问题

iOS 26.5 SDK 的 `AlarmManager.AlarmConfiguration` 接受 `stopIntent`，`AlarmManager` 也提供
`stop(id:)`。但冻结的 `AlarmSystemScheduling` 只有授权、排程、取消与查询，冻结的
`AlarmPlanCommanding` 只有确认排程；当前没有从 AlarmKit Stop Intent 把 `MainAlarmID` 交给
`WakeSessionCoordinator` 的公共领域入口。

若 Adapter 直接处理 Stop 并修改 WakeSession，将绕过协调器并违反 AGENTS.md §6；若把
AlarmKit/AppIntents 类型传出 AlarmCore，又会破坏 Adapter 边界。因此当前
`AlarmKitSystemScheduler` 不传自定义 `stopIntent`，只使用系统内建停止能力，且不声称 Stop 事件
已经进入 App 的 WakeSession 状态机。

## 2. 建议的最小变更

由 B 在 AlarmCore/WakeSessionCore 内新增一个不含系统框架类型的幂等事件入口，例如：

```swift
public protocol AlarmSystemEventHandling: Sendable {
    func alarmDidStop(mainAlarmID: MainAlarmID, occurredAt: Date) async
}
```

- AlarmKit `LiveActivityIntent` 只提交 `MainAlarmID` 和事件时间；
- App composition 将该入口装配到现有 `WakeSessionCoordinator`；
- 重复 Intent 必须幂等；找不到本地 Receipt/WakeSession 时进入可核对状态，不创建假会话；
- 事件处理失败不得重新触发、取消或推迟系统闹钟；
- 不在 Intent 或 Analytics 中记录原因全文、系统错误原文或其他敏感字段。

最终命名、所属协议以及是否需要独立 App route 由 A 批准后再更新 Contracts；本 CR 不直接修改
冻结协议。

## 3. 替代方案与风险

- 仅在 App 回前台后通过 `AlarmManager.alarms` reconcile：安全但不能证明及时进入 Wake Check。
- Adapter 内使用全局单例/通知：避免公共协议变更，但依赖隐式可变状态，不建议。
- 直接让 Intent 调用 `AlarmManager.stop(id:)`：会绕过业务协调器，禁止。

## 4. 验证要求

- Stop Intent 重复投递幂等；
- App 存活、后台、强杀后重启三种路径；
- 系统 ID 有/无本地 Receipt 与 WakeSession 的组合；
- Stop 事件失败不影响系统闹钟停止，也不生成假成功；
- 真机记录真实 AlarmKit ID、系统结果、本地 WakeSession 状态与日志位置，不记录 UDID。

## 5. 当前决议

- [x] B 提交问题与最小建议
- [ ] A Approve 公共领域入口
- [ ] 批准后更新 Contracts 与实现
- [ ] Simulator/真机证据

结论：**CR-004 未批准前不实现自定义 Stop Intent。该阻塞不影响已完成的授权、排程、取消和查询
Adapter 编译，但 Gate 5 的停止/WakeSession 真实闭环仍未完成。**
