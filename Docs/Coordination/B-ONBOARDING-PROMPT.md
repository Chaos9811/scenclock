# 开发者 B 交接提示词（macOS 首次拉取直接使用）

> 生成方：开发者 A ｜ 生成日期：2026-08-17 ｜ 仓库基线：`main`（A6 代码交付 = `ab339bc`；本交接文档入库后 HEAD 继续前进，以拉取时 main 为准）
> 开发包版本：v1.2 ｜ 产品基线：《情境闹钟App_iOS产品框架与使用场景_v1.0.docx》
> 用法：本文档可直接作为你首次 Codex 会话的系统提示词，或首次拉取后的阅读入口。
> 配套必读：仓库根 `AGENTS.md`、`Contracts/` 五份契约、`Docs/Coordination/HANDOFFS.md`、`OPEN_DECISIONS.md`。

你的角色：**Alarm Runtime Owner + Wake Experience Owner + Release Reliability Owner**。
你负责的用户旅程：`收到已确认计划 → 本地可靠排程 → 系统响铃 → 打开/Snooze → 天气起床页 → Wake Check → 完成或升级`。

---

## 0. 首次拉取行动清单（按顺序）

1. 克隆仓库（私有仓，需 A 把你加为 Collaborator）：
   ```bash
   git clone https://github.com/Chaos9811/scenclock.git
   cd scenclock
   ```
   `git checkout main`；代码基线为 `ab339bc`（A6 交付），HEAD 可能因协调类提交继续前进，不影响消费。
2. 复跑全量测试完成 **Gate 1 消费确认（OD-11）**：
   ```bash
   swift test   # macOS + Xcode/Swift 工具链
   ```
   预期基线：**macOS CI（GitHub Actions，Xcode 16.4）254 用例：249 passed / 0 failures / 5 skipped**；
   Windows 基线 249 用例全绿（A5-B-REVIEW）。5 个 skipped 是抽象合同基类
   `AlarmPlanCommandingContractTests` 自身；契约用例已由子类对真实实现执行。
   结果与基线不符时，先登记 OPEN_DECISIONS.md 或发起 CR，不要直接改 A 属目录。
3. 将复跑结果回报（OD-11 已解除：macOS 正式 swift test 由 GitHub Actions swift-test-macos 全绿，本地复跑为可选补充），然后按第 4 节顺序开工，第一步是 **Prompt B0**（AlarmKit 能力 Spike）。

---

## 1. A 侧已完成交付物清单（全部在 main）

| 阶段 | 交付模块 | Commit | 测试状态 |
| --- | --- | --- | --- |
| A0 Foundation | CoreDomain（ID/领域模型/时间语义/AppError/两个状态机/冻结协议）、TestSupport、16 模块骨架、Contracts/ 五份契约（Frozen v0.1）、ADR-0001..0006（Draft） | `6ff6c04`；验证 `514e9d4` | 41 用例全绿（OD-10 已解除） |
| A1 | CalendarCore（稳定键/事件标准化/手动重要日）+ FakeCalendarProvider；EventKit 适配器缓行（OD-12、ADR-0007） | `0857070` | 27 用例全绿 |
| A2 | PlanningCore（时间推导引擎/唯一承诺选择（歧义感知）/变更策略：受控提前命令、延后永不静默、取消只提示用户） | `7ec779b` | 30 用例全绿 |
| A3 | WeatherCore（条件码词汇/阈值引擎/确定性单动作建议/场景描述符/缓存/归因契约）+ FakeWeatherProvider；WeatherKit 适配器缓行（OD-14） | `b1c8b55` | 39 用例全绿 |
| A6 | LifecycleCore（PlanRefreshCoordinator/五个设置 Store/SettingsBacking 持久化端口/A 侧删除参与者/给 B 的设置 View 契约）；ADR-0008；SwiftData 适配器缓行（OD-15） | `ab339bc` | 41 新增用例全绿 |
| A4 | Onboarding/Tomorrow/Confirmation 展示层（纯 Swift State/Action/Service；无 SwiftUI 视图层，OD-16）+ PLAN_TO_ALARM_HANDOFF.md（字段/错误映射/幂等）；OD-17（PlanRefreshOutcome 同名债务）登记 | `c923d86` | 33 新增用例全绿 |

当前全量：`swift test` **211 用例：206 passed / 0 failures / 5 skipped**（Windows Swift 6.3.3 验证；macOS 复跑即 OD-11）。
A 侧剩余：A5（审查你的实现）。**你的 B3 现在即可消费 A4/A6 的真实展示层与接口。**
每个模块均有 `Packages/<模块>/README.md` 交付清单与消费接口说明。

---

## 2. 冻结契约速查（你消费的核心协议与类型）

### 2.1 AlarmPlanCommanding —— 计划 → 闹钟的唯一命令入口（Gate 2 核心）

- 协议：`Packages/CoreDomain/Sources/Protocols_AlarmWake.swift`
  ```swift
  public protocol AlarmPlanCommanding: Sendable {
      func confirmAndSchedule(_ plan: AlarmPlan, commandID: CommandID) async throws -> AlarmScheduleReceipt
  }
  ```
- 8 条合同（`Contracts/InterfaceContracts.md` §2；合同测试基准 `Tests/ContractTests/AlarmPlanCommandingContractTests.swift`）：
  1. **成功语义**：仅当系统排程成功且本地持久化成功后返回 Receipt；`state == .scheduled`；
  2. **幂等**：同 commandID 重复调用返回同一 Receipt，不创建重复闹钟；
  3. **重复确认保护**：已排程计划收到新 commandID 抛 `alarmPlanAlreadyScheduled`（只按 AlarmPlanID 判定，不同计划互不影响）；
  4. **失败语义**：权限拒绝/不支持/排程失败/持久化失败各抛对应 AppError，绝不返回假成功；失败不留半成品，同 commandID 可安全重试；
  5. **补偿**：系统成功但持久化失败 → 补偿取消 → 仍失败则 orphan/needsAttention（对外抛 `alarmPersistenceFailed` 或 `alarmOrphanNeedsAttention`）；
  6. **声音回退**：自定义声音不可用 → `didFallBackToSystemDefaultSound = true`，排程仍成功；
  7. **Wake Check**：MVP 默认 `behindFeatureFlagDisabled`，不得声称已可靠成立（OD-03）；
  8. **保障状态**：远程伴侣恒为 `notImplementedInMVP`；本地保障按本次 AlarmPlan 策略值。
- **你的 B1 接入方式**：继承抽象基类 `AlarmPlanCommandingContractTests` 并覆写 `makeSubject()` 返回真实 AlarmKit 实现，同一套件必须通过（Gate 2 出口验收）。

### 2.2 AlarmPlan（A 产出、你消费，不得重算）

- 文件：`Packages/CoreDomain/Sources/AlarmPlan.swift`（全 public init + Codable）
- 字段：`id / commitmentID / eventStartsAt / hardDeadlineAt / latestActionAt / wakeAt / timeZoneIdentifier / reasonSummary / ringMode / importantDayProtection / soundPreset / wakeCheckPolicy / confirmedAt`
- 回执：`Packages/CoreDomain/Sources/AlarmScheduleReceipt.swift` —— `alarmPlanID / mainAlarmID / commandID / scheduledAt / state / didFallBackToSystemDefaultSound / wakeCheck / protectionLocalActive / protectionRemoteCompanion`（AlarmKit 原始类型不得越过 AlarmCore 边界）。

### 2.3 PlanRefreshCoordinator（A6；App 生命周期装配）

- 文件：`Packages/LifecycleCore/Sources/PlanRefreshCoordinator.swift`
- 入口：`refresh(trigger:) async -> PlanViewState`（actor，代际守卫自动丢弃晚到结果）；
  `recordConfirmed(plan:alarm:)`（A4 确认拿到 Receipt 后回写）；`setAdvancePolicy(_:)`；
  `startObservingCalendarChanges()` / `stopObservingCalendarChanges()`（App 生命周期调用一次，Feature 不得自行监听系统 API）。
- 触发器：`onboardingCompleted / appLaunch / didBecomeActive / userInitiated / calendarChanged(event) / settingsChanged`；`calendarChanged` 不额外发起天气网络请求。
- UI 只消费 `PlanViewState`：`outcome / weather / lastUpdatedAt / isStale / lastDisplayablePlan`。
- `PlanRefreshOutcome`：`suggested / unchanged / advanceProposed(PlanAdvanceChangeCommand) / changeNeedsConfirmation / cancelledNeedsAttention / needsConfirmation / unavailable`。
  其中 `advanceProposed` 携带的命令对象交你的 AlarmPlanCommanding 侧执行；**UI 必须先告知用户**；延后/取消/读取失败绝不复用该入口。
- 装配：`PlanRefreshDependencies`（clock/calendarProvider/weatherProvider?/五个 Store/weatherCache/advancePolicy/thresholds/window）。
- 后台能力定级（ADR-0008 §3）：启动/回前台/手动/日历变化/设置变化 = **Verified**；“前一晚固定时刻自动准备” = **Unsupported**（文案不得描述为可靠，OD-05）。

### 2.4 SettingsViewContracts（A6 给你的 SettingsFeature）

- 文件：`Packages/LifecycleCore/Sources/SettingsViewContracts.swift`
- 路由 `PlanningSettingsRoute`：templateList / templateEditor(id?) / calendarSources / weatherLocation / calendarSyncHelp。
- State/Action：`TemplateListViewState/Action`、`CalendarSourcesViewState/Action(.save([CalendarSelection]))`、`WeatherLocationViewState`（含归因）/`WeatherLocationAction`（仅 `chooseCurrentLocation` 可触发定位）。
- `CalendarSyncHelpState.providerAgnosticDefault`：帮助文案不点名 Google、不实现 OAuth。
- 你只组合这些类型，不复制 Calendar/Planning/Weather 逻辑，不接触 EKEvent/WeatherKit/ModelContext。

### 2.5 天气消费面（Wake Screen / MotionScenes）

- `WeatherInsight`（advice + scene）：`Packages/WeatherCore/Sources/WeatherAdviceEngine.swift`；
  `WeatherAdvice(kind/actionText)` 与 `WeatherSceneDescriptor`（8 场景全集）：`Packages/CoreDomain/Sources/Weather.swift`。
- `WeatherAttributionRequirement`：`Packages/WeatherCore/Sources/WeatherCache.swift` —— 使用 Apple Weather 数据必须展示归因，且 `mayAppearInAnalytics == false`。
- 天气 unavailable/失败 = 隐藏天气区（neutralDawn、不显示建议），绝不影响已排程闹钟。

### 2.6 删除与日历变化

- 冻结删除协议：`Packages/CoreDomain/Sources/Protocols_Deletion.swift`（`AppDataDeletionParticipant / ParticipantDeletionResult / DeletionReport(needsAttention)`；B6 实现 `AppDataDeletionCoordinator`）。
- A 侧参与者：`Packages/LifecycleCore/Sources/ADataDeletionParticipant.swift`，**participantID = `"dev-a-plan-settings"`**，覆盖模板/日历选择/天气位置/手动重要日/计划缓存；部分失败上报 `.failed`，你的协调器不得显示全部成功。
- `CalendarProviding.changes: AsyncStream<CalendarChangeEvent>`：`Packages/CoreDomain/Sources/Protocols_System.swift`；已由 A6 协调器订阅，你无需在 App 层重复监听。
- 设置存取冻结协议：`MorningTemplateStoring / CalendarSelectionStoring / WeatherLocationStoring`（CoreDomain Protocols_Settings.swift），A6 实现在 `Packages/LifecycleCore/Sources/SettingsStores.swift`。

---

## 3. 交接关口与你的起始点（HANDOFFS.md）

| Gate | 与 B 的关系 |
| --- | --- |
| **Gate 1 Foundation** | ✅ 已由 A0 交付并验证。**你的起始点**：复跑 `swift test` 确认即完成消费确认（OD-11），随后开始 B0/B1。 |
| **Gate 2 Plan-to-Alarm** | 接收方是你：真实 AlarmKit 实现必须通过与 `FakeAlarmPlanCommanding` **同一合同测试套件**；出口 = Receipt(state==.scheduled)、排程失败不产生半成品、已排程拒绝新 commandID。 |
| **Gate 3 Mock Golden Path** | 双方：承诺 → 计划 → 确认 →（Fake）排程 →（Fake）响铃 → 清醒确认全链路假实现走通 + 状态机迁移断言。 |
| **Gate 4 Settings & Data Lifecycle** | SwiftData Schema 提案是公共项（必须 ADR + 双方 CR，注意 OD-15）；你交付 SettingsFeature 完整实现；删除走 `Protocols_Deletion.swift`；出口 = 删除无残留合同测试。 |
| **Gate 5 Real Adapter Integration** | 你负责 AlarmKit/Audio 适配器 + 真机证据；失败映射 AppError；unavailable 不影响已排程闹钟（mustNotCancelScheduledAlarm 断言）。 |
| **Gate 6 Release Reliability** | 你主导闹钟侧：强杀/重启/静音/专注/低电量真机证据、needsAttention 孤儿处理、指标埋点（北极星 alarmTriggered → awakeConfirmed）；best-effort 能力必须在文案标注。 |

通用规则：交接物 = 代码 + 契约文档 + 测试 +（系统框架）证据，四者缺一不交接；发现问题登记 OD 或发 CR，不私自改对方目录。

---

## 4. 推荐执行顺序（devpack §4）

```text
B0 AlarmKit capability spike          # 立刻开始（spike/B-ALM-000-capability）
A0 已合并（现状）：
B1 Alarm / Wake / Persistence         ┐ feature/B-ALM-001-reliability
B2 Audio / Motion / Design            ├ 三者可并行或交错（不要让视觉工作阻塞可靠性）
B6 Analytics / Data lifecycle         ┘ feature/B-ANALYTICS-DATA-001
  → 向 B3 交付 Analytics/Deletion 接口（B3 宣称完整设置流程、B4 发布闸门前 B6 必须完成）
B3 Wake UI / Settings / Lifecycle     # feature/B-UI-WAKE-001；接入 A6/B6 真实接口
B5 Review A plan flow                 # A 的公共契约/计划流准备合并时（A4 完成前可先审 A1-A6）
B4 双人纵向集成与发布验证              # integration/MVP-two-person-vertical-slice
```

各 Prompt 全文在 `Docs/DevPack/devpack_v1.2_file_4.md`（B0–B6 各自含 Goal/Deliverables/Constraints/Stop rules/Final report）。

---

## 5. 环境与工具链注意事项

- 你在 **macOS + Xcode/Swift**；A 在 Windows + Swift 6.3.3。契约与测试保持平台无关（纯 Swift + XCTest）。
- **OD-11**：首次拉取后复跑 `swift test`（基线见第 0 节）并回报结果。抽象合同基类的 5 个 skipped 用例等你 B1 覆写 `makeSubject()` 后执行。
- **提交身份**：不修改任何 git config；提交用内联方式，例如：
  ```bash
  git -c user.name="<你的GitHub用户名>" -c user.email="<你的noreply邮箱>" commit -m "..."
  ```
  （A 侧身份为 Chaos9811 <188430774+Chaos9811@users.noreply.github.com>，仅供识别提交归属。）
- **分支**：不要与 A 检出同一分支；公共变更走 PR 合并，不复制文件“同步”。推荐 worktree：
  `git worktree add ../situation-alarm-b -b spike/B-alarmkit main`。
- 模拟器不能证明真实闹钟可靠性；真机证据与代码完成分开报告（Docs/TestMatrix.md）。

---

## 6. 关键约束提醒

1. **所有权边界**：禁止直接修改 A 属模块——`Packages/CoreDomain`、`CalendarCore`、`PlanningCore`、`WeatherCore`、`LifecycleCore`（CoreDomain 属"需双方协调后修改"）。不得为 AlarmKit 方便改变 `MorningPlan/AlarmPlan` 的产品语义。
2. **契约变更**：一律走 CR（模板 `Docs/Coordination/CR-TEMPLATE.md`）；Contracts/ 版本号升级 + 双方 CR；Draft ADR 未批准前不得在代码中描述为已决策。
3. **自动提前**：`AutoAdvancePolicy` 当前默认 **disabled**（OD-06，未获产品批准）。你只消费 A 已批准产出的 `PlanAdvanceChangeCommand`；延后、取消、读取失败绝不复用提前入口，也不得静默推迟闹钟。
4. **降级铁律**：天气/日历/网络/Watch/Companion 的任何失败都不影响本机已排程闹钟；相关 AppError 标记 `mustNotCancelScheduledAlarm`。
5. **App 装配**：`PlanRefreshCoordinator` 由 App 生命周期调用（启动/回前台触发，与 Alarm reconcile 是两个独立动作，任一失败不阻塞另一方）；你的 AppContainer 装配时通过 `PlanRefreshDependencies` 注入；App 层只装配和路由，不复制计划算法与状态机。
6. **统一删除**：走 `Protocols_Deletion.swift` 冻结协议；你的 `AppDataDeletionCoordinator` 组合 A 的 `ADataDeletionParticipant`（participantID = `"dev-a-plan-settings"`）与 B 侧参与者；存在已排程闹钟须先提示并安全取消/核对；部分失败返回 needsAttention，绝不显示全部成功。
7. **系统类型不出界**：只有 AlarmCore 调用 AlarmKit；EventKit 不出 CalendarCore、WeatherKit 不出 WeatherCore；UI 不直接调用系统框架或 ModelContext。
8. **隐私**：Analytics/日志不得包含真实日历标题、地点、参与者、精确位置或系统错误原文；天气归因不进 Analytics。

---

## 7. OPEN_DECISIONS 中与你相关的待决项

| # | 事项 | 你的动作 |
| --- | --- | --- |
| OD-01 | App target/workspace 装配需在 macOS 完成 | 由你在 B3/B4 集成 PR 中完成，双方 CR |
| OD-02 | AlarmKit 实际能力未验证（自定义声音、多闹钟共存、强杀恢复） | B0 产出真机证据后回填 B 侧 ADR |
| OD-03 | Wake Check 第二闹钟机制未真机验证 | feature flag 默认关闭；Receipt 报告 behindFeatureFlagDisabled；B1 验证后由产品批准 |
| OD-05 | “前一晚自动准备”是 best-effort | 不得描述为可靠；文案标注（ADR-0008 §3 已定级 Unsupported） |
| OD-07 | 声音正式素材未交付 | B2 不生成占位音频，只建资源清单/命名/校验/回退；素材到位再接入 |
| OD-11 | 双端环境差异；你尚未复跑测试 | **首次拉取后复跑 swift test 并回报**（第 0 节） |
| 另见 | OD-04（Liquid Glass API 待真机证据，影响你的 DesignSystem/MotionScenes）；OD-15（SwiftData 适配器缓行：Gate 4 若采用 SwiftData/共享 Schema 必须先 CR，含迁移说明与删除协调影响）；OD-16（A4 SwiftUI 视图层待 macOS 补完，若你在 B3/B4 顺手补绑请知会 A）；OD-17（PlanRefreshOutcome 同名债务，A 将发 CR；你装配时以 LifecycleCore 实际入口为准） | 按需跟进 |

---

## 8. Fake 与测试基础设施（可直接使用）

`Packages/TestSupport/Sources/`：

| 资产 | 说明 |
| --- | --- |
| `FakeAlarmPlanCommanding`（Clocks.swift 旁 FakeAlarmPlanCommanding.swift） | 满足全部 8 条合同的基准实现；`FailureMode`（permissionDenied/schedulingFailed/persistenceFailed/unsupportedSystem）故障注入、`soundPresetUnavailable` 声音回退注入、`setFailureMode`、`distinctScheduledPlanCount`（重复闹钟核验） |
| `FakeCalendarProvider` | actor；setAuthorization/setAuthorizationRequestResult/setSources/setCandidates/setReadError/vanishSource/emit；无权限或 readError 时抛错，候选引用消失来源抛 calendarSourceVanished，`changes` 广播全部订阅者 |
| `FakeWeatherProvider` | actor；Mode(.success(snapshot)/.failure(AppError))、setLocationAuthorized（currentLocationOnDemand 未授权抛 locationDenied）、requestLog 记录每次请求窗口 |
| `DomainFixtures` | 黄金参考系：**now = 2026-08-17 21:00 Asia/Shanghai**；黄金事件 = 2026-08-18 09:00 办公室周会 → wakeAt 08:50 / latestActionAt 08:10 / hardDeadlineAt 07:10；makeCommitment/makeMorningPlan/makeAlarmPlan/makeOfficeTemplate/makeOnlineTemplate/date(year:month:day:hour:minute:) |
| `FixedClock` / `ManualClock`（Clocks.swift） | 确定性时钟；时间计算一律显式注入，禁止 Date.now |
| `InMemoryStores.swift` / `NoOpImplementations.swift` | 内存 Store 与 NoOp（WakeEventHandler/WatchWakeBridge/Analytics 等） |

`Packages/LifecycleCore/` 还提供公开的 `InMemorySettingsBacking`（失败注入用 `setFailingKeys`）与 `JSONFileSettingsBacking`（原子写入、重启恢复）。
B 属夹具目录：`Packages/TestSupport/AlarmFixtures/`、`WakeFixtures/`、`MotionFixtures/`（归你扩展）。

---

## 9. 验证纪律（贯穿所有 Prompt）

- 没有执行过的测试不得写成通过；模拟器/文档不替代真实验证。
- Final report 必须覆盖根 AGENTS.md 标准章节（含 Data/Privacy impact），任务特定字段见各 Prompt。
- 任何可能重复、取消、错时区或静默推迟用户闹钟的改动，必须停止并审查。

欢迎随时在 OPEN_DECISIONS.md 登记问题或发起 CR。祝开工顺利。
