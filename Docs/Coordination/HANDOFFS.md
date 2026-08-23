# HANDOFFS.md — 双人交接关口（v1.2 基线）

> 依据《情境闹钟App_双人Codex开发包_v1.2》AGENTS.md 的 6 个交接关口。
> 每个关口定义：**入口条件 / 交付物 / 出口验收**。关口未通过不得声称完成对应阶段。
> 验证纪律：没有执行过的测试不得写成通过；模拟器/文档不替代真实验证。

---

## Gate 1 — Foundation（工程基座）✅ 由 A0 交付

**Owner：开发者 A**

- 入口条件：开发包 v1.2 已读；所有权边界已确认。
- 交付物：
  - 根 `Package.swift` 聚合 16 模块（ADR-0000，Accepted）；
  - CoreDomain：ID、领域模型、时间语义、AppError、两个状态机、冻结协议；
  - TestSupport：FixedClock、NoOp、InMemoryStores、FakeAlarmPlanCommanding、Fixtures；
  - Contracts/ 五份契约文档（Frozen v0.1）；ADR-0001..0006（Draft）；OPEN_DECISIONS.md。
- 出口验收：
  - B 可在不修改 CoreDomain/Contracts 的前提下开始 B0/B1；
  - `FakeAlarmPlanCommanding` 满足 AlarmPlanCommanding 全部 8 条合同（合同测试基准）；
  - 已知限制如实登记（无工具链：测试仅编写未执行，见 OD-10）。
- 状态：**已交付并验证（2026-08-17）**：Windows 侧 swift build/test 全绿（41 用例 0 failures，见 OD-10）。
  消费确认进展（2026-08-21）：B 已消费 Gate 1（拉取、production 构建、类型检查、15 项手动运行时验证，
  见 Docs/TestMatrix.md）；本机 macOS 正式 swift test 受 CLT 限制未执行（OD-11 仍开放），
  A 已对 B 分支在 Windows 全量复跑 249 用例全绿（A5-B-REVIEW）；GitHub Actions
  swift-test-macos workflow（Xcode 16.4）在 main 全绿（254 用例 0 failures），**OD-11 已解除（2026-08-21）**。

## Gate 2 — Plan-to-Alarm（计划 → 闹钟）

**交出方：A（PlanningCore）→ 接收方：B（AlarmCore）**

- 入口条件：Gate 1 通过；A2 PlanningCore 能产出合法 `AlarmPlan`。
- 交付物（A 提供）：
  - `AlarmPlan`（全部交接字段，Contracts/DomainModels.md §4）；
  - `AlarmPlanCommanding.confirmAndSchedule(_:commandID:)` 合同 8 条；
  - 幂等/重复确认/失败语义的测试夹具（DomainFixtures.makeAlarmPlan）。
- 交付物（B 提供）：真实 AlarmKit 实现通过同一合同测试套件；
  `AlarmScheduleReceipt`（state == .scheduled）与恢复路径。
- 出口验收：合同测试（Tests/ContractTests）对 Fake 与真实实现**同时通过**；
  排程失败不产生半成品 Receipt；已排程计划拒绝新 commandID。
- 状态：**B 侧已交付并通过 A5 审查（2026-08-21，见 Docs/Coordination/A5-B-REVIEW.md）**：
  `AlarmPlanCoordinator`（纯 Swift 事务/幂等/补偿/orphan/reconcile）经合同测试子类对真实实现执行通过；
  AlarmKit 真实适配器未验证（B0 受工具链阻塞，OD-02），系统边界由 `UnsupportedAlarmSystemScheduler`
  安全占位；待真机证据后补真实适配器（Gate 5 范畴）。

## Gate 3 — Mock Golden Path（端到端假实现走通）

**Owner：双方**

- 入口条件：Gate 2 通过；A 的 Tomorrow/Confirmation 骨架、B 的 WakeFeature 骨架就位。
- 交付物：
  - 一条完整路径：承诺 → 明早计划 → 确认 →（Fake）排程 →（Fake）响铃 → 清醒确认，
    全程使用 TestSupport 假实现；
  - 状态机迁移序列断言（AlarmLifecycle + WakeSession，Contracts/StateMachines.md）。
- 出口验收：Golden Path 集成测试存在且在有工具链环境执行通过；
  任何一步失败可回放到具体状态迁移。
- 状态：**双方验收通过（2026-08-22）**。
  - 集成测试：`Tests/IntegrationTests/MockGoldenPathIntegrationTests.swift`，完整跨越
    `PlanRefreshCoordinator -> TomorrowScreenModel -> ConfirmationFlowModel ->`
    `FakeAlarmPlanCommanding -> WakeSessionCoordinator -> WakeFeatureModel`；系统边界仅使用
    Fake / InMemory / NoOp，未声称 AlarmKit 或第二闹钟 Wake Check 已经真机可靠。
  - 状态证据：AlarmLifecycle 回放
    `suggested -> confirmed -> scheduled -> ringing -> dismissed -> wakeCheckPending -> awake -> completed`；
    WakeSession 回放 `active -> stoppedPendingCheck -> awakeConfirmed -> completed`。
  - 验证：Windows Swift 6.3.3 聚焦测试 1 passed / 0 failures；全量 250 executed /
    0 failures / 5 skipped（既有抽象合同基类）。
  - B 只读复审：P0/P1/P2 均无，Approve；见 `Docs/Coordination/B-GATE3-REVIEW.md`。

## Gate 4 — Settings & Data Lifecycle（设置与数据生命周期）

**交出方：双方（Schema 属公共协调项）→ 验收：双方 CR**

- 入口条件：Gate 3 通过。
- 交付物：
  - SwiftData Schema 提案（公共项：必须经 ADR + 双方 CR，任一方可发起，AGENTS.md 协调规则）；
  - 删除/重置流程走 `Protocols_Deletion.swift` 冻结协议；
  - B：SettingsFeature 完整实现；A：模板/日历选择/天气位置 store 落库。
- 出口验收：删除“我的数据”后无残留（合同测试断言）；
  Schema 迁移策略有文档；权限申请点与 PRD §17 一致。
- 状态：**双方验收通过（2026-08-22；PR #2 最终 head 的 macOS CI 全绿并合入 main 时生效）**。
  - A 侧审计与补强：五域 Store、JSON 重启恢复、损坏数据失败、A participant
    全成功/部分失败/安全重试及删除后重启无残留已验证；见
    `Docs/Coordination/A-GATE4-AUDIT.md`。
  - CR-002 已获 A/B Approve：ADR-0008 转 Accepted、OD-15 关闭；MVP 使用 A/B 分域持久化，
    A 五域固定为逻辑 Schema v1，并记录先校验旧数据、原子写新数据、回读后再清旧数据的迁移纪律。
  - B SettingsFeature 已通过薄 Model 消费 A 的模板/日历/天气 Store 与 Provider，不复制业务规则；
    聚焦测试 9 passed / 0 failures。
  - 真实删除集成已组合 B `AppDataDeletionCoordinator`、A `ADataDeletionParticipant` 与 JSON backing，
    覆盖授权门、系统取消失败不删 A 数据、部分失败、重试与重启无残留；聚焦测试 4 passed / 0 failures。
  - Windows 全量：264 executed / 0 failures / 5 skipped。B 对 `ebaa3f8` 的最终只读复审
    P0/P1/P2/P3 均无并 Approve；见 `Docs/Coordination/B-GATE4-FINAL-REVIEW.md`。
  - 最终生效条件：仅剩 PR #2 最终 head 的 macOS CI 全绿并合入 main；CI 或合并失败时本状态不生效。

## Gate 5 — Real Adapter Integration（真实适配器接入）

**Owner：各自模块（A：CalendarCore/WeatherCore；B：AlarmKit/Audio）**

- 入口条件：Gate 4 通过；系统框架证据（真机）已取得。
- 交付物：
  - EventKit 类型不出 CalendarCore、WeatherKit 类型不出 WeatherCore（AGENTS.md §6）；
  - 适配器失败映射到 AppError（不得抛出框架原生类型到域层）；
  - 每个适配器附真机/SDK 证据（不得凭记忆发明 API）。
- 出口验收：适配器合同测试与 Fake 版本同套件通过；
  unavailable 路径不影响已排程闹钟（mustNotCancelScheduledAlarm 断言）。
- 状态：**B 侧进行中且受阻（2026-08-22）**。
  - PR #3 已获 A 最终 Approve、CI run #17 全绿并合入 main `10215c2f…`；该合并只交付
    纯 Swift 安全子集，不代表 Gate 5 通过。
  - 已安装 Xcode 26.6 并从真实 iPhoneOS26.5 SDK 读取 AlarmKit 声明，确认授权、排程、取消、
    停止、系统 ID/状态查询、单一 secondary action 与声音类型；见 `Docs/Spike/AlarmKitCapability.md`。
  - `AlarmPlanCoordinator` 已强化为正式确认取得权限后先 reconcile；stale Receipt、local/system
    mismatch、持久化 orphan 与重启恢复测试已新增。
  - CR-003 最小公共集成边界已由 A review `5000111385` 正式批准；独立分支已创建最小 iOS 26+
    App target/project/workspace/shared scheme，并完成 iPhoneSimulator 26.5 Debug/Release SDK-only build。
  - Apple 官方资料确认非空 `NSAlarmKitUsageDescription`；未列出额外 AlarmKit entitlement，
    仓库不猜测。当前没有签名 identity 或受信任真机。
  - iOS 26.5 runtime 已安装，用户手动启动 iPhone 17 Pro；真实 `AlarmKitSystemScheduler` 已完成
    iPhoneSimulator/iPhoneOS SDK 编译并接入 App，只有该文件导入 AlarmKit/AppIntents。
  - A review `5001652402` 正式批准 daily Snooze 固定 9 分钟；B 已引用 ADR-0001 并增加纯 Swift
    配置测试。iOS Adapter 现通过框架中性 client 注入测试，`ScenClockTests` target 已加入 shared
    scheme（11 个 Adapter contract cases 已在 iPhoneSimulator/iPhoneOS 26.5 SDK typecheck）。
  - A 同一 review 对 PR #4 Request changes；CR-004 已补 Stop inbox、稳定 event/command ID、
    MainAlarmID→WakeSessionID、启动/前台 drain/retry、幂等和系统 Stop 独立语义，但仍为 Proposed，
    A 再次批准前不修改 Contracts/Schema、不实现自定义 Stop Intent。
  - Codex 会话仍无法附着 CoreSimulator/CoreDevice XPC，本次 xcodebuild 又被本地 Package manifest
    sandbox 阻塞；Simulator App/test 实际运行、当前 head 完整 App build 与真机证据均未完成。
  - A 的 Draft PR #5 尚未合入且当前处于 Request changes；CR-005 未获 B Approve。Gate 5 未通过。

## Gate 6 — Release Reliability（发布可靠性）

**Owner：双方，B 主导闹钟侧**

- 入口条件：Gate 5 通过。
- 交付物：
  - 强杀/重启/静音/专注/低电量下的响铃与 WakeSession 恢复证据（真机）；
  - needsAttention 孤儿闹钟处理流程可复现；
  - 指标埋点按 Contracts/Events.md（北极星：alarmTriggered → awakeConfirmed）。
- 出口验收：PRD §13 可靠性清单逐条有证据；凡 best-effort 能力均在文案中标注，
  不得描述为可靠（AGENTS.md §5.2）。
- 状态：未开始。

---

## 通用交接规则

1. 交接物 = 代码 + 契约文档 + 测试 +（如涉系统框架）证据记录；四者缺一不交接。
2. 接收方发现问题：在 OPEN_DECISIONS.md 登记或发起 CR，不得私自修改对方目录。
3. 契约变更：Contracts/ 版本号升级 + 双方 CR；Draft ADR 未批准前不得在代码中描述为已决策。
4. B 的起始点：Gate 1 交付 commit（见 A0 最终报告）起即可消费 CoreDomain / TestSupport / Contracts。
