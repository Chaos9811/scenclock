# ADR-0008：LifecycleCore 模块、设置持久化边界与后台刷新定级

- 状态：**Draft**（SwiftData 适配器与后台能力待 macOS 证据；OD-05/OD-15 关联）
- 日期：2026-08-17
- Owner：开发者 A（A6）

## 背景

A6 需要承载“计划生命周期 + 设置服务 + 偏好持久化 + A 侧删除参与者”。
AGENTS.md §7 的 16 个目录中没有应用层协调模块；`PlanRefreshCoordinator`
被 AGENTS.md §6 指定为全部明早计划刷新的唯一入口，Feature/App 不得复制
候选选择、变化策略或天气刷新逻辑。CoreDomain 已冻结三类设置存取协议
（MorningTemplateStoring / CalendarSelectionStoring / WeatherLocationStoring）
与删除契约（AppDataDeletionParticipant）。

## 决策

1. **新增 A 属模块 `Packages/LifecycleCore`**（纯 Swift，依赖
   CoreDomain/CalendarCore/PlanningCore/WeatherCore；不被任何 B 属模块依赖）。
   承载 PlanRefreshCoordinator、设置 Store、删除参与者与给 B 的设置
   View State/Action/Route。根 `Package.swift` 相应新增 target/product
   （公共配置变更，沿用 A1–A3 追加 testTarget 的协调先例，注释说明）。
   AGENTS.md §7 为“建议目录”，本 ADR 记录该新增，不改写 AGENTS.md。
2. **持久化端口隔离**：领域 Store 只依赖 `SettingsBacking` 端口
   （loadData/saveData/remove）。A6 交付两个纯 Swift 适配器：
   `InMemorySettingsBacking`（测试/默认）与 `JSONFileSettingsBacking`
   （本地文件，原子写入）。SwiftData 适配器缓行（OD-15）：若未来采用
   SwiftData 或共享 Schema，必须先提 CR 与迁移说明，不跨边界自行修改。
3. **后台刷新定级（A6 Stop rules 要求）**：
   - 启动 / 回前台 / 用户手动 / 日历变化 / 设置变化刷新：**Verified**（确定性管线）。
   - “前一晚固定时刻自动准备”：**Unsupported（当前不承诺）**——无 BGTask/
     通知 SDK 证据前不发明后台保证（OD-05 维持）；可靠基线是激活时立即刷新
     并展示计划最后更新时间，旧建议必须标记 stale，不得伪装已更新。
4. **变更与失败语义**：日历变化先经 A2 `PlanChangePolicy` 产生差异结果；
   读取失败保留最近可显示状态并标记 stale；两条路径都绝不产生 AlarmPlan
   取消/更新命令（排程副作用只属于 B 的 AlarmPlanCommanding 消费域命令之后）。
5. **删除边界**：A 侧 participant（`dev-a-plan-settings`）只清模板、日历选择、
   天气位置、手动重要日与计划缓存；不得触碰 B 的 AlarmPlan/WakeSession；
   部分失败返回 `failed`，由 B6 的 DeletionReport 汇总，绝不显示全部成功。

## 备选与否决理由

- 把协调器放入 PlanningCore：会引入对 CalendarCore/WeatherCore 的依赖，
  破坏 A2 “纯确定性引擎”定位，否决。
- 直接在 SettingsFeature 实现 Store：违反“业务逻辑不进 Feature”（A6 Constraints），否决。

## 影响

- B 的 SettingsFeature 只凭 LifecycleCore 公开的 View State/Action/Route 组合；
  AppContainer（macOS 侧装配）注入 PlanRefreshCoordinator 并在生命周期事件调用统一入口。
- B6 装配 `ADataDeletionParticipant` 进 AppDataDeletionCoordinator。
