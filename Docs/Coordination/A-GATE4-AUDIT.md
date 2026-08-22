# Gate 4 A-side Delivery Audit

- 日期：2026-08-22
- 审计方：开发者 A
- 分支：`feature/A-gate4-data-lifecycle-001`
- 范围：A 侧设置服务、偏好持久化、Settings 公开契约与
  `ADataDeletionParticipant`；B 侧仅做只读消费面核对。
- 结论：**A 侧实现已交付，验证证据已补强；Gate 4 尚不可关闭。**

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

## PRD 权限与隐私核对

- 日历：Onboarding 先解释用途，并保留手动重要日路径；A 侧 Store 本身不请求权限。
- 位置：只有 `WeatherLocationAction.chooseCurrentLocation` 可进入定位路径；固定城市不需要定位；
  A 侧不保存精确坐标或位置历史。
- AlarmKit：A 侧设置与持久化代码不请求 AlarmKit 权限；首次正式确认的权限流程仍属 B。
- 删除：A participant 只删除 A 自有数据；未来系统闹钟必须先由 B 协调器取消、持久化并 reconcile。

## 未满足的 Gate 4 出口

1. **持久化 Schema / 迁移未获双方批准。** ADR-0008 仍为 Draft，OD-15 仍开放。
   当前可运行事实是 A 的原子 JSON adapter；是否把它确认为 MVP 持久化边界，或继续要求
   SwiftData adapter，必须先由 CR-002 决议，不能由 A 单方改变共享 Schema。
2. **B SettingsFeature 尚未完整消费 A 的 State/Action。** 当前 B 侧只路由到
   `PlanningSettingsRoute`；仓库中没有加载/保存模板、日历来源和天气位置的组合 Model/View。
   A 不在本分支修改 B 所有权目录。
3. **统一删除缺真实 A/B 组合测试。** B 的 `AppDataDeletionCoordinator` 已支持注入 participant，
   但现有测试使用 Stub；尚未用真实 `ADataDeletionParticipant` 证明协调删除后五域无残留。
   该测试需要给公共 `IntegrationTests` 增加 `AnalyticsCore` 依赖，列入 CR-002。
4. **App 装配仍未完成。** OD-01 阻塞真实 Settings 路由、持久化目录和 A/B participant 注入。

## Verification

- 基线：`swift test --filter LifecycleCoreTests`：41 passed / 0 failures。
- 补强后：`swift test --filter LifecycleCoreTests`：45 passed / 0 failures。
- 全量：`swift test`：254 executed / 0 failures / 5 skipped（既有抽象合同基类）。
- 新增覆盖：五域重启恢复、损坏 JSON、不完整删除后的安全重试、JSON 删除后重启无残留。
- PRD DOCX 已做结构化读取；本机缺少 LibreOffice，未完成页面渲染视觉检查，未改动 PRD。

## Gate 判定

Gate 4 状态应为 **进行中**，而不是通过。A 侧可交付代码与证据已齐；下一关口动作是
开发者 B 审批 CR-002，并完成 SettingsFeature 消费与真实 A/B 删除集成测试。
