# Contracts/InterfaceContracts.md

状态：**Frozen v0.2（2026-08-22，CR-001）**｜Owner：开发者 A｜变更需走 CR

> v0.2 变更（CR-001，双方已 Approve）：§1 中 `PlanRefreshCoordinating` 行正名为实际入口
> `PlanRefreshCoordinator.refresh(trigger:) async -> PlanViewState`（LifecycleCore）；
> CoreDomain 旧版 `PlanRefreshOutcome`（五态）与 `PlanRefreshCoordinating` 标记 deprecated（保留不删）。

代码事实源：`Packages/CoreDomain/Sources/Protocols_*.swift`。

## 0. 命名说明

提示词中的 `Clock` 协议在本项目冻结为 **`ClockProviding`**，避免与 Swift 标准库
`_Concurrency.Clock` 冲突。其余协议名与提示词一致；`AlarmPlanCommanding 或 AlarmScheduling`
选择冻结为 `AlarmPlanCommanding`。

## 1. 冻结协议清单

| 协议 | 实现方 | 消费方 | 关键语义 |
|---|---|---|---|
| `ClockProviding` | TestSupport.FixedClock / SystemClock | 所有时间计算 | 测试禁止 SystemClock |
| `CalendarProviding` | A1 EventKitCalendarProvider（待 macOS SDK 证据，OD-12；当前 TestSupport.FakeCalendarProvider） | A2/A6 | 启动不弹权限；失败不产生取消闹钟命令；候选资格用 `isQualifiedForPlanning`（ADR-0007） |
| `WeatherProviding` | A3 WeatherKitProvider | A6 | 失败抛 `weatherUnavailable` |
| `AlarmPlanCommanding` | **B1 AlarmCore** | ConfirmationFeature(A4) | 幂等；失败抛 AppError；只有双成功才返回 Receipt |
| `AlarmPlanStoring` | B1 | B1/B6 | SwiftData 实体不出边界 |
| `WakeSessionStoring` | B1 | B1/B3 | active session 恢复 |
| `WakeEventHandling` | TestSupport.NoOp（MVP） | WakeSessionCore | 扩展失败不阻塞核心链路 |
| `WatchWakeBridging` | TestSupport.NoOp（MVP） | WakeSessionCore | 指令带 commandID，幂等 |
| `MorningTemplateStoring` | A6 | SettingsFeature(B3, 经公开接口) | 非法时长模型层拒绝 |
| `CalendarSelectionStoring` | A6 | 同上 | 来源消失可预测，不删闹钟 |
| `WeatherLocationStoring` | A6 | 同上 | 不保存位置轨迹 |
| `PlanRefreshCoordinator.refresh(trigger:) async -> PlanViewState`（LifecycleCore） | A6 PlanRefreshCoordinator | App 生命周期(B3 装配)、TomorrowFeature(A4) | 七种结果语义（A0 五态基线的超集，映射见 CR-001 §3）；不直接排程/取消闹钟 |
| `AppDataDeletionParticipant` | A6(A 侧) / B6(B 侧) | AppDataDeletionCoordinator | 不删他人数据；结构化结果 |
| `AppDataDeleting` | B6 Coordinator | SettingsFeature | 部分失败 ≠ 全部成功 |
| `AnalyticsRecording` | B6（此前 TestSupport） | 各 Feature | 冻结事件；失败 NoOp |
| `AnalyticsConsentProviding` | B6 | SettingsFeature | 远程分析默认关闭 |
| `AnalyticsDeleting` | B6 | 统一删除 | 无后端不得伪造远程删除证明 |

## 2. AlarmPlanCommanding 合同（B 必须满足）

```swift
public protocol AlarmPlanCommanding: Sendable {
    func confirmAndSchedule(_ plan: AlarmPlan, commandID: CommandID) async throws -> AlarmScheduleReceipt
}
```

合同测试基准：`Tests/ContractTests/AlarmPlanCommandingContractTests.swift`
（当前以 `FakeAlarmPlanCommanding` 验证；B1 真实实现必须通过同一测试套件）。

1. **成功语义**：仅当系统排程成功且本地持久化成功后返回 Receipt；Receipt.state == .scheduled。
2. **幂等**：同 commandID 重复调用返回同一 Receipt，不创建重复闹钟。
3. **重复确认保护**：已排程计划收到新 commandID，抛 `alarmPlanAlreadyScheduled`。
4. **失败语义**：权限拒绝 / 不支持 / 排程失败 / 持久化失败各抛对应 AppError；绝不返回假成功。
5. **补偿**：系统成功但持久化失败 → 补偿取消 → 仍失败则 orphan/needsAttention（B1 内部状态，
   对外抛 `alarmPersistenceFailed` 或 `alarmOrphanNeedsAttention`）。
6. **声音回退**：自定义声音不可用 → Receipt.didFallBackToSystemDefaultSound = true，排程仍成功。
7. **Wake Check**：MVP 默认 `behindFeatureFlagDisabled`；不得声称已可靠成立。
8. **保障状态**：远程伴侣恒为 `notImplementedInMVP`；本地保障按本次 AlarmPlan 策略值。

## 3. 边界规则（强制）

- EventKit 类型不出 `CalendarCore`；WeatherKit 类型不出 `WeatherCore`；
  只有 `AlarmCore` 调用 AlarmKit；UI 不直接调用系统框架或 ModelContext。
- 跨模块只传领域模型、ID、命令、事件。
- Feature 只依赖 `AnalyticsRecording` + 冻结事件，不依赖 Recorder 实现。
- A 的设置服务向 B 发布公开 View State/Action/Route（A6 定义），B 的 SettingsFeature 只组合。

## 4. 版本规则

- 冻结协议签名变更：必须先提 CR，双方批准，且同 PR 更新合同测试。
- 新增协议：Draft 状态放入本文 §5，不得直接进 §1。

## 5. Draft 区

（当前为空。A1/A2/A3/A6 细化过程中产生的新协议先落此处。）
