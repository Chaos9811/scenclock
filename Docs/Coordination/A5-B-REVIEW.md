# A5 Review of Developer B Delivery（feature/B-runtime-experience）

日期：2026-08-21
审查方：开发者 A ｜ 范围：`main` (9ef466e) → B 交付 commit `e780051`（52 文件，+3374/−27）。
审查环境：Windows + Swift 6.3.3，`swift test` 全量真实执行。

## Result

**通过（可 ff-only 合并 main）**。B 的闹钟运行时、起床会话、音频/场景/设置/分析模块满足冻结合同与所有权边界；所有结论来自真实构建与测试，未执行项如实标注。

- 全量测试：**249 用例：244 passed / 0 failures / 5 skipped**（skipped 为抽象合同基类自身，契约用例已由 B 的子类 `AlarmPlanCoordinatorContractTests` 覆写 `makeSubject()` 后对真实 `AlarmPlanCoordinator` 执行并通过——Gate 2 消费成立）。
- 所有权边界：CoreDomain diff = 0 行；A 属模块（CalendarCore/PlanningCore/WeatherCore/LifecycleCore/三个 A Feature）与 Contracts/ 零改动。
- 系统框架越界：全仓库无 AlarmKit/EventKit/WeatherKit/SwiftData/UserNotifications 直接 import；B 模块源码无 `Date.now`、`Timer.`、`UNUserNotification`（rg 复核通过）。

## 逐项核查（对照合同与铁律）

| 项 | 证据 | 结论 |
|---|---|---|
| AlarmPlanCommanding 8 条合同 | `AlarmPlanCoordinator`：幂等返回已有 receipt、新 commandID 拒绝 `alarmPlanAlreadyScheduled`、补偿失败 → orphan + volatileOrphans 双保险、`didFallBackToSystemDefaultSound`、Wake Check 恒 `behindFeatureFlagDisabled`、远程伴侣恒 `notImplementedInMVP`；契约测试子类全过 | ✅ |
| 系统边界唯一 | `AlarmSystemScheduling` 是 AlarmKit 唯一适配口；`UnsupportedAlarmSystemScheduler` 永不伪造系统 ID/成功回执 | ✅ |
| 时间源 | 全部经注入 `ClockProviding`（合同测试用 FixedClock） | ✅ |
| 删除协议 | `AppDataDeletionCoordinator`：未确认且有未来闹钟 → 抛 conflict；系统取消未核对成功 → 保留全部本地引用；部分失败 → `DeletionReport` 如实报告（`DataDeletionFlowModel` 映射 `.needsAttention`，绝不显示全部成功）；A 的 participant 可直接注入 participants 数组（B5 已确认） | ✅ |
| 隐私 | `ConsentGatedAnalyticsRecorder` 仅 consent == .granted 发送，sink 失败静默降级；事件面不含计划标题内容 | ✅ |
| Wake Check 铁律 | flag 默认关闭；`handleWakeCheckTimeout` 在 flag 关闭/无备份闹钟 ID 时不伪造 BackupRinging | ✅ |
| 降级铁律 | 声音素材缺失回退系统默认（合同 ⑥）；天气/日历 unavailable 不触及已排程闹钟 | ✅ |

## P0（阻塞）

无。

## P1（合并后须跟进）

1. **OD-17 CR（B5 明确要求，A 发起）**：`CoreDomain.PlanRefreshOutcome` 与 `LifecycleCore.PlanRefreshOutcome` 同名并存，且 `PlanRefreshCoordinator` 未实现冻结协议 `PlanRefreshCoordinating`。App 装配前 A 须发起 CR（废弃/重命名旧版或让协调器重新实现冻结协议）；CR 前装配使用模块限定名/显式闭包（B3 已如此处理）。
2. **正式 `swift test` 在 macOS 仍未执行**：B 本机为 CommandLineTools（无 XCTest 模块，且 SDK 6.3.2 与 Swift 6.3.3 mismatch），Docker 拉取失败。本次 249 用例全绿是 **A 在 Windows 对 B 分支的真实执行结果**。macOS 侧正式执行与 B4 发布闸门同因阻塞（需完整 Xcode）。
3. **OD-11 不能标记完全解除**：B 已消费 Gate 1（拉取、构建、类型检查、15 项手动运行时验证），但"macOS 复跑 swift test"这一解除条件受上一条阻塞；维持 OD-11 开放并更新现状。

## P2（记录）

1. B 未改动 `OPEN_DECISIONS.md`/`HANDOFFS.md`；Gate 消费状态由 A 在本报告与 OD 表中补录（本提交完成）。
2. `AlarmPlanCoordinator.hasScheduledFutureAlarms()` 在存在 recovery 记录时保守返回 true——语义正确（删除前多一次确认优于静默删除），装配 UI 文案时注意该场景。
3. B 交付的 `Docs/Spike/AlarmKitCapability.md` 与 `Docs/TestMatrix.md` 诚实标注 Blocked/Not run，符合"没执行过的测试不能写成通过"。

## 后续动作

- A：发起 OD-17 CR（见 P1-1）；补录 OPEN_DECISIONS（本提交）。
- 双方：安装匹配 Xcode 后复跑正式 `swift test`（解除 OD-11）→ B4 真机矩阵 → App 装配（OD-01）。
