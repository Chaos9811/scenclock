# Gate 4 A-side Delivery Audit

- 日期：2026-08-22
- 审计方：开发者 A
- 分支：`feature/A-gate4-data-lifecycle-001`
- 范围：A 侧设置服务、偏好持久化、Settings 公开契约与
  `ADataDeletionParticipant`；以及经 CR-002 批准、由 B 实施的 Settings 消费和公共删除集成证据。
- 结论：**A 侧实现与获批的 CR-002 集成项均已交付；B 最终只读复审已 Approve，
  Gate 4 仅待 PR #2 最终 head 的 macOS CI 与合并生效。**

## A 侧交付矩阵

| 交付项 | 代码事实 | 验证状态 |
| --- | --- | --- |
| 早晨模板 | `MorningTemplateStore`；CRUD、同 ID 更新、预置模板不可删、非法时长由领域模型拒绝 | 已验证 |
| 日历来源选择 | `CalendarSelectionStore`；选择与优先级持久化；来源消失由 `PlanRefreshCoordinator` 清理选择且不产生闹钟命令 | 已验证 |
| 天气位置 | `WeatherLocationStore`；只保存固定城市或 `currentLocationOnDemand`，不保存坐标历史 | 已验证 |
| 手动重要日 | `ManualImportantDayStore`；无日历权限时仍可进入计划闭环 | 已验证 |
| 计划缓存 | `PlanCacheStore`；保存最近建议、已确认计划与 AlarmPlan 领域快照 | 已验证 |
| 重启恢复 | `JSONFileSettingsBacking` 原子写入；五个 A 域用全新 backing/Store 重建后逐项核对 | 已验证 |
| 损坏数据 | JSON 无法解码时抛持久化失败，不把损坏数据伪装为空设置 | 已验证 |
| A 侧删除 | participant ID 固定为 `dev-a-plan-settings`；覆盖五域，不触碰 Alarm/Wake | 已验证 |
| 删除失败/重试 | 单域失败上报 `.failed`，其余域继续；清除故障后重试可删除剩余记录 | 已验证 |
| 删除后重启 | 真实 JSON 文件 backing 删除后重新创建五个 Store，逐项断言无残留 | 已验证 |
| B 消费契约 | `PlanningSettingsRoute`、三组 View State/Action、提供方无关日历帮助、Apple Weather 归因 | 已冻结并有 A 侧合同测试 |
| B Settings 消费 | B 的三个 Settings model 只委托 A 的 Store/Provider，覆盖模板、日历来源与天气位置加载/保存/失败 | 已验证 |
| 真实统一删除 | `AppDataDeletionCoordinator` 组合真实 `ADataDeletionParticipant` 与 JSON backing | 已验证 |

## PRD 权限与隐私核对

- 日历：Onboarding 先解释用途，并保留手动重要日路径；A 侧 Store 本身不请求权限。
- 位置：只有 `WeatherLocationAction.chooseCurrentLocation` 可进入定位路径；固定城市不需要定位；
  A 侧不保存精确坐标或位置历史。
- AlarmKit：A 侧设置与持久化代码不请求 AlarmKit 权限；首次正式确认的权限流程仍属 B。
- 删除：A participant 只删除 A 自有数据；未来系统闹钟必须先由 B 协调器取消、持久化并 reconcile。

## Gate 4 出口收口

1. CR-002 已获 A/B Approve；ADR-0008 已转 Accepted，OD-15 已关闭。MVP 固定为 A/B 分域持久化，
   A 五域逻辑 Schema v1 与破坏性迁移纪律已入 ADR。
2. B 已在自有 `SettingsFeature` 中完成模板、日历来源和天气位置的薄消费 Model；没有复制 A 算法，
   也没有引入 EventKit、WeatherKit、AlarmKit 或 SwiftData 类型。
3. 公共 `IntegrationTests` 已用真实 `AppDataDeletionCoordinator + ADataDeletionParticipant +`
   `JSONFileSettingsBacking` 覆盖授权门、系统取消失败不删 A 数据、participant 部分失败、重试和重启无残留。
4. OD-01 的真实 App target、路由和系统 Adapter 装配仍开放，但属于 Gate 5 入口后的 macOS/Xcode 集成，
   本 Gate 不把纯 Swift 模块测试描述为真实系统能力。
5. B 已对 `ebaa3f8` 最终只读复审 Approve，P0/P1/P2/P3 均无；最终关闭条件只剩
   PR #2 收口文档 head 的 macOS CI 全绿并合入 main。

## Verification

- 基线：`swift test --filter LifecycleCoreTests`：41 passed / 0 failures。
- 补强后：`swift test --filter LifecycleCoreTests`：45 passed / 0 failures。
- Settings：`swift test --filter SettingsFeatureTests`：9 passed / 0 failures。
- 真实删除集成：`swift test --filter Gate4DataLifecycleIntegrationTests`：4 passed / 0 failures。
- 全量：`swift test`：264 executed / 0 failures / 5 skipped（既有抽象合同基类）。
- 新增覆盖：五域重启恢复、损坏 JSON、不完整删除后的安全重试、JSON 删除后重启无残留、
  B 设置消费和真实 A/B 删除协调链路。
- PRD DOCX 已做结构化读取；本机缺少 LibreOffice，未完成页面渲染视觉检查，未改动 PRD。

## Gate 判定

Gate 4 实施与双方复审均已齐。HANDOFFS 的“双方验收通过”以 PR #2 最终 head 的 macOS CI
全绿并合入 main 为生效条件；在合并发生前不提前宣称 Gate 4 已关闭。
