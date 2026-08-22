# LifecycleCore

- Owner: 开发者 A
- Status: **A6-delivered**（明早计划生命周期 / 设置服务 / 偏好持久化 / A 侧删除参与者）；SwiftData 适配器缓行（OPEN_DECISIONS.md OD-15）

明早计划刷新的唯一入口（AGENTS.md §6）：Feature / App 生命周期不得复制候选选择、
变更策略或天气刷新逻辑。读取失败保留最近可显示状态并标记 stale；协调器绝不产生
AlarmPlan 取消/更新命令，只产出差异结果与命令对象。

## A6 交付清单（commit 见 main 历史）

| 文件 | 职责 |
| --- | --- |
| Sources/PlanRefreshCoordinator.swift | 唯一刷新入口：六类触发器（onboarding/启动/回前台/手动/日历变化/设置变化）→ 固定管线（sourceVanished 清理选择 → 读候选 → 合并手动重要日 → 变更策略或计划计算 → 落缓存 → 可选天气）→ PlanViewState；actor 代际守卫丢弃晚到结果；calendarChanged 只走缓存不额外联网；确认回写 recordConfirmed 并预热天气缓存 |
| Sources/SettingsStores.swift | 五个 Store（冻结协议实现）：MorningTemplateStore（预置模板不可删）/ CalendarSelectionStore / WeatherLocationStore / ManualImportantDayStore（单条非法跳过不污染整体）/ PlanCacheStore（StoredPlanRecord：最近建议 + 已确认闹钟与计划）；非法输入由 Minutes/MorningTemplate 模型层拒绝，Store 不复制校验 |
| Sources/SettingsBacking.swift | 持久化端口 SettingsBacking（同步键值 Data）+ InMemorySettingsBacking（失败注入）+ JSONFileSettingsBacking（原子写入、键白名单转义）；SwiftData 适配器缓行 OD-15，若采用须先 CR |
| Sources/ADataDeletionParticipant.swift | 冻结契约 AppDataDeletionParticipant 的 A 侧实现（participantID = "dev-a-plan-settings"）：五域逐个删除（内部重试一次），部分失败上报 failed，绝不吞掉；不触碰 B 的 AlarmPlan/WakeSession |
| Sources/SettingsViewContracts.swift | 给 B 的 SettingsFeature 的 View State/Action/Route：模板列表 / 日历来源选择 / 天气位置（归因展示）/ CalendarSyncHelpState.providerAgnosticDefault（不点名 Google、不实现 OAuth） |
| Sources/LifecycleCoreModule.swift | 模块装配说明（入口类型清单） |

## 给 B 的消费接口

- `PlanRefreshCoordinator.refresh(trigger:) async -> PlanViewState`：UI 只消费 PlanViewState（outcome + weather + lastUpdatedAt + isStale + lastDisplayablePlan）。
- `startObservingCalendarChanges()`：App 生命周期调用一次；Feature 不得自行监听系统 API。
- `recordConfirmed(plan:alarm:)`：A4 确认成功（拿到 AlarmScheduleReceipt）后回写。
- `advanceProposed` 携带的 `PlanAdvanceChangeCommand` 交 B 的 AlarmPlanCommanding；UI 必须先告知用户。
- 设置界面按 SettingsViewContracts 的 State/Action/Route 组合，不复制 Calendar/Planning/Weather 逻辑。

## 后台能力定级（ADR-0008 §3）

- **Verified**：启动 / 回前台 / 手动 / 日历变化 / 设置变化触发的刷新；可靠基线 = 激活时立即刷新 + 展示最后更新时间 + stale 标记。
- **Unsupported**：“前一晚固定时刻自动准备”——不发明后台保证（OD-05 维持）。

## 验证

`swift test`（Windows Swift 6.3.3）：LifecycleCoreTests 45 用例全部真实执行通过——
黄金路径与落缓存 / 歧义确认 / 无权限手动闭环 / 读取失败 stale 保留 / 选择过滤 / 窗口边界 /
变更策略四分支（不变/受控提前命令/超界与延后需确认/取消仅提示）/ 换承诺 / 确认预热缓存 /
晚到丢弃（代际守卫）/ 天气缓存与网络纪律 / 变化流订阅 / 来源消失清理 / Store CRUD 与重启恢复 /
五域 JSON 重启恢复 / 损坏数据失败 / 删除全成功、部分失败与安全重试 /
删除后重启无残留 / View 契约（提供方无关文案、归因不进 Analytics）。

## 边界与依赖方向（AGENTS.md §6）

依赖 CoreDomain / CalendarCore / PlanningCore / WeatherCore（全部冻结契约）；
不修改 AlarmCore/WakeSessionCore/SettingsFeature 等 B 属模块；不持久化事件备注、参与者或位置轨迹。
跨所有权修改需走 Contract Change Request（Docs/Coordination/CR-TEMPLATE.md）。
