# CR-002：Gate 4 持久化边界与真实 A/B 删除集成

- 发起人：A
- 日期：2026-08-22
- 关联 ADR / OPEN_DECISIONS：ADR-0008、OD-01、OD-15
- 涉及关口：Gate 4 — Settings & Data Lifecycle

## 1. 变更动机

Gate 4 要求“Schema 迁移策略有文档”以及删除后无残留。当前事实是：

- A 侧五域已通过 `SettingsBacking` 落到原子 JSON 文件，重启恢复与 A participant 删除已验证；
- ADR-0008 / OD-15 在本 CR 批准前尚未决定是否必须增加 SwiftData adapter；
- B 的统一删除协调器只使用 Stub participant 测试，尚未真实组合 A participant；
- B 的 SettingsFeature 目前只消费 A 的 Route，尚未消费 A 的 View State/Action 完成加载与保存。

如果不先决议，Gate 4 会在“已经有可用 JSON 持久化”和“仍等待 SwiftData Schema”之间产生
双重事实源；若直接引入共享 SwiftData Schema，又会越过 B 的 Alarm/Wake Schema 所有权与迁移纪律。

## 2. 变更范围

### 2.1 建议决议（MVP）

1. MVP 继续采用**分域持久化**：A 的计划/设置使用 `JSONFileSettingsBacking`，B 的
   Alarm/Wake 持久化保持其现有边界；Gate 4 不创建共享 SwiftData Schema。
2. 把现有未标版本的五个 A key 认定为逻辑 Schema v1：
   - `a6.morningTemplates`
   - `a6.calendarSelections`
   - `a6.weatherLocationPreference`
   - `a6.manualImportantDays`
   - `a6.planCache`
3. v1 迁移策略：未来破坏性变化使用新 key/version；先读取并校验旧数据，再原子写入新数据；
   只有新数据回读成功后才能推进版本并删除旧 key。任一步失败保留旧数据、报告持久化失败，
   不排程、取消或修改 AlarmKit 闹钟。删除 participant 同时覆盖仍受支持的旧/新 key。
4. 若产品坚持 SwiftData，另开实施 CR：SwiftData 仅作为 `SettingsBacking` adapter，A 数据与
   Alarm/Wake 数据不共享可变实体；必须由 macOS/Xcode 环境提供 schema、迁移与重启证据后合入。

### 2.2 批准后实施

- 将 ADR-0008 从 Draft 更新为 Accepted，记录 MVP 采用分域 JSON 与上述迁移纪律；
- 更新 OD-15：关闭“MVP adapter 未定”，保留“未来 SwiftData 需新 CR”；
- 给公共 `IntegrationTests` 增加 `AnalyticsCore` 直接依赖；
- 新增真实跨模块删除测试：B `AppDataDeletionCoordinator` + A
  `ADataDeletionParticipant` + JSON backing，覆盖无未来闹钟、未来闹钟需确认、系统取消失败、
  A participant 部分失败、重试及重启无残留；
- B 在 `SettingsFeature` 内组合 A 的 View State/Action，A 不向 B 目录复制业务逻辑。

### 2.3 文件与所有权

- A：`Packages/LifecycleCore/`、`Tests/LifecycleCoreTests/`、ADR/OD 文档；
- B：`Packages/SettingsFeature/`；
- 公共：`Package.swift`、`Tests/IntegrationTests/`、ADR 状态与 Gate 4 验收记录。
- 是否触碰对方所有权目录：**批准后由 B 自行修改 B 目录，A 不代改**。
- 是否触碰公共项：**是**（Package.swift、IntegrationTests、ADR/OD 状态）。

## 3. 契约影响（Contract impact）

- 冻结协议签名：无变化。
- `SettingsBacking` 仍是 LifecycleCore 内部持久化端口；不向 CoreDomain 暴露 SwiftData 类型。
- `AppDataDeletionParticipant` / `AppDataDeleting` 签名与 participant ID 不变。
- 对 B：新增真实消费/集成证据，不改变 Alarm/Wake Schema 或运行时语义。
- 对 A：固定 v1 数据所有权和迁移失败语义，避免静默丢偏好或误触闹钟。

## 4. 隐私与可靠性影响（Data-Privacy / Reliability impact）

- 新增权限/数据采集：无。
- A v1 只保存模板、日历来源 ID/启用优先级、固定城市或按需当前位置偏好、手动重要日、
  计划领域快照；不保存参与者、备注、位置轨迹或精确坐标历史。
- 删除系统闹钟仍由 B 协调器先取消、持久化并 reconcile；失败时不运行 A participant。
- best-effort 能力是否被描述为可靠：否。

## 5. 验证证据（Verification）

- 2026-08-22 Windows Swift 6.3.3：
  `swift test --filter LifecycleCoreTests`，45 passed / 0 failures。
- `swift test`：254 executed / 0 failures / 5 skipped（既有抽象合同基类）。
- 已覆盖五域 JSON 重启恢复、损坏 JSON 失败、A 删除全成功/部分失败/安全重试、
  JSON 删除后重启无残留。
- `swift test --filter SettingsFeatureTests`：9 passed / 0 failures。
- `swift test --filter Gate4DataLifecycleIntegrationTests`：4 passed / 0 failures；真实组合
  `AppDataDeletionCoordinator + ADataDeletionParticipant + JSONFileSettingsBacking`。
- `swift test`：264 executed / 0 failures / 5 skipped（既有抽象合同基类）。
- B 最终只读复审：`ebaa3f8`，P0/P1/P2/P3 均无，Approve；见
  `Docs/Coordination/B-GATE4-FINAL-REVIEW.md`。
- macOS CI：PR #2 最终 head 推送后核对；CI 成功并合入 main 前不关闭 Gate 4。
- 系统框架证据：本 CR 不新增系统框架 API；SwiftData adapter 若实施，必须另附 macOS SDK 证据。

## 6. 回退方案

- 批准前：只保留 A 侧测试补强与审计文档，不修改生产持久化格式。
- 批准后若集成失败：回退 Package/IntegrationTests 与 B Settings 组合；保留现有 JSON v1 文件，
  不删除用户数据，不触碰已排程 AlarmKit 闹钟。
- 禁止用清空旧 key 的方式“修复”迁移失败。

## 7. 决议

- [x] 开发者 A Approve（2026-08-22）
- [x] 开发者 B Approve（2026-08-22；PR #2 初始 head `b23b4ae` 只读复审）
- [x] ADR-0008 转 Accepted，OD-15 按决议更新
- [x] B SettingsFeature 只消费 A Store/Provider，不复制业务逻辑
- [x] 真实 A/B 删除集成覆盖授权、取消失败、部分失败、重试与重启无残留
- [x] 开发者 B 最终只读复审 Approve（`ebaa3f8`；P0/P1/P2/P3 均无）
- 结论记录：CR-002 获双方批准，可实施；B 初审见
  `Docs/Coordination/B-GATE4-CR-REVIEW.md`，最终复审见
  `Docs/Coordination/B-GATE4-FINAL-REVIEW.md`。PR #2 最终 head 的 macOS CI 全绿并合入 main 后生效。
