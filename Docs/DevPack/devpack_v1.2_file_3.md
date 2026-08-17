# 情境闹钟 App｜开发者 A Codex 提示词

## 角色：明早计划、数据接入与契约负责人

- 开发包版本：`v1.2`
- 产品基线：`情境闹钟App_iOS产品框架与使用场景_v1.0.docx`
- 适用平台：iPhone，iOS 26+ 优先
- 主要技术：Swift、SwiftUI、EventKit、WeatherKit、Swift Package、确定性领域逻辑
- 你负责的用户旅程：`日历或手动输入 -> 选择重要承诺 -> 计算明早计划 -> 用户确认 -> 交给闹钟运行时`
- 配套文件：仓库根目录 `AGENTS.md`

---

## 1. 你的所有权

你是 **Contract Owner + Morning Plan Owner**。

### 允许直接修改

```text
Packages/CoreDomain/
Packages/CalendarCore/
Packages/PlanningCore/
Packages/WeatherCore/
Packages/OnboardingFeature/
Packages/TomorrowFeature/
Packages/ConfirmationFeature/
Packages/TestSupport/DomainFixtures/
Packages/TestSupport/CalendarFixtures/
Packages/TestSupport/PlanningFixtures/
Packages/TestSupport/WeatherFixtures/
Contracts/
Docs/ADR/                 # 仅公共契约、规划、日历、天气数据相关 ADR
Docs/Coordination/
```

### 需要双方协调后修改

```text
App/
Configuration/
Package.swift 或 workspace/project 的公共依赖
Packages/DesignSystem/ 的公开 API
Packages/SettingsFeature/
SwiftData Schema
```

### 禁止直接修改

```text
Packages/AlarmCore/
Packages/WakeSessionCore/
Packages/AudioCore/
Packages/MotionScenes/
Packages/WakeFeature/
AlarmKit App Intent / 系统响铃适配层
签名、证书、Team ID、生产 Bundle ID、真实密钥
```

你可以提出跨边界变更，但不能为了方便在自己的 PR 中顺手修改开发者 B 的模块。

---

## 2. 你必须交付的边界

你的最终交付不是一个真实响铃，而是一个经过用户确认、足够让开发者 B 安全排程的领域结果。

公共交接语义至少包含：

```text
alarmPlanID
commandID
commitmentID
事件开始时间 eventStartsAt
硬截止时间 hardDeadlineAt
最晚行动时间 latestActionAt
建议起床时间 wakeAt
计划时区 timeZoneIdentifier
简短起床原因 reasonSummary
响铃模式：日常 / 重要日
重要日保障策略标识：本次计划值，不等同于全局默认
声音预设标识
Wake Check 策略标识
用户确认时间 confirmedAt
```

具体 Swift 类型以 `Contracts/` 中冻结版本为准。不要自行创建第二套 `ImportantEvent`、`SmartAlarm` 或 `WakeEventModel`。

开发者 B 应向你提供一个领域接口，语义类似：

```swift
protocol AlarmPlanCommanding {
    func confirmAndSchedule(_ plan: AlarmPlan, commandID: CommandID) async throws -> AlarmScheduleReceipt
}
```

名称可按仓库既有规范调整，但 UI 不得直接看到 AlarmKit 类型。

---

## 3. 双人协作规则

1. `main` 必须始终可构建；公共契约变更先单独提 PR。
2. 你是 `CoreDomain`、`Contracts` 和公共 ID/时间语义的最终 Owner。
3. 开发者 B 若需要修改公共契约，先提交 `Docs/Coordination/CR-xxx.md`，说明：当前限制、最小变更、兼容影响、迁移和测试。
4. 你不得在公共契约中泄漏 `EKEvent`、WeatherKit 类型、SwiftUI、SwiftData 或 AlarmKit 类型。
5. 每个功能分支尽量只修改一个模块或一个纵向小切片。
6. 合并 B 的公开接口前，使用 Codex `/review` 做一次只读审查。
7. 没有执行过的测试不能写成通过。
8. 产品冲突、SDK 不确定或不可逆数据变更必须停在 ADR，不凭猜测继续。
9. 每个 Prompt 的 Final report 字段是任务特定补充；最终报告仍必须覆盖根目录 AGENTS.md 的标准章节，包含 Data/Privacy impact。

### 推荐 Worktree

```bash
git worktree add ../situation-alarm-a -b feature/A-foundation main
```

Codex 桌面环境可直接创建独立 Worktree；使用 CLI 时由 Git 手动管理。不要让两个人在不同目录同时检出同一分支。

---

# Prompt A0｜工程基座、公共契约与可并行骨架

**执行时机：** 第一个任务。开发者 B 可以同时做只读的 AlarmKit SDK 能力调查，但生产代码必须等本任务合并。

**建议分支：** `foundation/A-ARCH-001`

```text
你是情境闹钟项目的 Staff iOS Architect，也是双人团队的公共契约负责人。

先读取根目录 AGENTS.md、Docs/PRD/ 中最新 v1.0 产品基线、当前代码、测试和已有 ADR。先检查仓库，不要假设它是空仓库。

Goal
建立一个可编译、可测试、可供两名开发者并行修改的 iOS 26+ SwiftUI 工程基座。冻结第一版领域语言、协议、时间语义、错误目录和模块依赖，但不要实现真实 EventKit、WeatherKit 或 AlarmKit 生产适配器。

Required outcome
- 建立或整理 App target、workspace 和以下模块：
  CoreDomain、CalendarCore、PlanningCore、WeatherCore、AlarmCore、WakeSessionCore、AudioCore、MotionScenes、DesignSystem、OnboardingFeature、TomorrowFeature、ConfirmationFeature、WakeFeature、SettingsFeature、AnalyticsCore、TestSupport。
- CoreDomain 中建立最小、Sendable 优先、与 Apple 业务框架解耦的模型：
  Commitment、MorningPlan、AlarmPlan、WakeSession、MorningTemplate、WeatherSnapshot、WeatherAdvice、WeatherSceneDescriptor、AlarmSoundPreset、AutoAdvancePolicy、ImportantDayProtectionPolicy，以及强类型 ID。
- 明确以下时间字段的语义：
  eventStartsAt、hardDeadlineAt、latestActionAt、wakeAt、scheduledAt、triggeredAt、stoppedAt、awakeConfirmedAt。
- 冻结最小协议：
  Clock、CalendarProviding、WeatherProviding、AlarmPlanCommanding 或 AlarmScheduling、AlarmPlanStoring、WakeSessionStoring、WakeEventHandling、WatchWakeBridging、MorningTemplateStoring、CalendarSelectionStoring、WeatherLocationStoring、PlanRefreshCoordinating、AppDataDeleting、AnalyticsRecording、AnalyticsConsentProviding、AnalyticsDeleting。
- 将闹钟状态和清醒确认状态建模为两个协作状态机；与 PRD 文案的映射写入 Draft ADR。
- 建立 AppError、CommandID、EventID、AlarmPlanID、MainAlarmID、WakeCheckAlarmID、WakeSessionID。
- 创建 FixedClock、NoOp 实现、InMemory Store、Preview Fixtures 和测试工厂，使两边不依赖真实系统框架也可开发。
- 建立：
  Contracts/DomainModels.md
  Contracts/InterfaceContracts.md
  Contracts/StateMachines.md
  Contracts/ErrorCatalog.md
  Contracts/Events.md
- `Contracts/Events.md` 至少冻结 AnalyticsEvent 的命名、敏感字段禁止目录和 NoOp 语义，使 A/B Feature 可以记录同一套类型安全事件；具体 Recorder、同意和删除实现由开发者 B 的 AnalyticsCore 提供。
- 在公共契约中明确设置与数据生命周期的所有权：A 提供日历来源、早晨模板、计划偏好和天气位置的领域服务；B 的 SettingsFeature 只通过公开 View State/Action/Route 组合这些设置。删除数据必须经统一 AppDataDeleting 协调，不允许某个页面只删一半。
- 建立 Draft ADR：
  Open 与 Snooze、Wake Check 触发机制、自动提前边界、严重天气映射、声音资源与回退、MVP 通勤来源。
- 建立最小 CI/测试入口，但不要伪造不存在的 macOS/Xcode runner。

Architecture constraints
- CoreDomain 不依赖 SwiftUI、SwiftData、EventKit、WeatherKit、AlarmKit。
- System Framework -> Adapter -> Coordinator/Application -> CoreDomain <- Feature/UI。
- 所有时间计算必须显式注入 Clock、Calendar 和 TimeZone。
- 不使用 Any、无约束字典或重复模型绕过契约设计。
- 不添加未批准的第三方生产依赖。
- Draft ADR 不得标记为 Accepted。

Two-person handoff
- 明确开发者 A 与 B 的目录所有权。
- 为 B 提供可消费的 AlarmPlan、AlarmScheduleReceipt 和 FakeAlarmPlanCommanding。
- 为 A 提供 B 后续实现真实接口时需要满足的 Contract Tests。
- 在 Docs/Coordination/HANDOFFS.md 中列出并解释 6 个合并关口：Foundation、Plan-to-Alarm、Mock Golden Path、Settings & Data Lifecycle、Real Adapter Integration、Release Reliability；名称和顺序必须与根目录 AGENTS.md 一致。

Verification
运行当前环境支持的 swift test、xcodebuild -list、App 构建和依赖检查。无法运行时写出准确原因与可复现命令。

Stop rules
若产品文档、现有代码和当前 SDK 对公共契约存在不可安全协调的冲突，创建 OPEN_DECISIONS.md，只暂停冲突部分，继续完成不受影响的基座。不要凭记忆发明 Apple API。

Final report
按 Result / Changed / Verification / Contract-ADR impact / Risks / Next 输出。明确：哪些契约已冻结，哪些只是 Draft，开发者 B 从哪个 commit 开始工作。
```

---

# Prompt A1｜CalendarCore、事件标准化与手动重要日

**执行时机：** A0 合并后。

**建议分支：** `feature/A-CAL-001`

```text
你是 CalendarCore Owner。先读取 AGENTS.md、Contracts、相关 ADR、v1.0 产品基线和现有实现。

Goal
实现 EventKitCalendarProvider 和手动重要日输入的领域路径，把设备可见日历事件转换成稳定、最小化、可测试的 CommitmentCandidate；本任务不排程闹钟，也不实现最终页面。

Required behavior
- 封装 EventKit 授权状态与请求；App 启动时不主动弹权限。
- 枚举设备可见日历来源，但不根据名称猜测是否为 Google。
- 读取指定时间区间，正确处理重复事件 occurrence。
- EKEvent 只存在于 Adapter 内；业务与测试只使用领域类型。
- 处理取消、未接受、Free、生日、节假日、无意义全天事件等低置信度输入。
- 稳定键优先使用 providerID + calendarID + eventID + occurrenceStart。
- 提供来源筛选、刷新信号或变化流，并明确 Actor/线程边界。
- 无权限、来源消失、Event Store 错误、空结果均转成项目错误或可预测状态。
- 无日历权限时，手动重要日必须能产生与日历来源等价的领域候选。
- 日历读取失败不得产生取消已排程闹钟的命令。

Privacy
- 不记录真实事件标题、参与者、地点和备注到日志。
- Fixtures 使用合成数据。
- 只为产品任务保留最小字段。

Tests
至少覆盖权限状态、多个来源、重复事件、跨午夜、取消/拒绝/Free、全天事件、稳定 ID、来源消失、空结果、手动重要日和并发刷新。

Constraints
- 不修改 AlarmCore、WakeSessionCore、UI 或 SwiftData Alarm Schema。
- 不实现 Google OAuth 或 Google Calendar REST API。
- 不因 EventKit 失败破坏已有 AlarmPlan。

Success criteria
- CalendarProviding 契约得到完整实现或明确报告契约缺口。
- 领域层不出现 EKEvent。
- 所有转换可在不访问真实个人日历的情况下测试。

Stop rules
当前 SDK 的 EventKit 授权、事件变化或并发约束与契约冲突时，不发明 API；给出编译证据和最小契约修订请求。

Final report
列出实际能力、测试证据、权限/隐私风险、公开接口变化和给 PlanningCore 的输入保证。
```

---

# Prompt A2｜PlanningCore、唯一承诺选择与时间计算

**执行时机：** 可与 A1 后半段交叉进行，但必须基于同一冻结契约。

**建议分支：** `feature/A-PLN-001`

```text
你是 Morning Planning Domain Owner。该模块必须是纯 Swift、确定性、可解释、可重放。

Goal
从规范化候选承诺、早晨模板、用户输入的通勤时长和偏好中，选择唯一的起床驱动承诺，并生成 MorningPlan 与可确认的 AlarmPlan 草稿。

Required behavior
- 资格过滤：取消、未接受、Free、无意义全天事件不进入正式候选。
- 排序至少考虑：用户手动标记、明确重要日关键词、接受状态、地点或会议链接、日历优先级、时间顺序、模板匹配。
- “绝对最早事件”不得自动等同于“起床驱动承诺”。
- 候选接近或信息不足时返回 needsConfirmation/ambiguity，不静默猜测。
- 到场计算：hardDeadline - travel - arrivalBuffer - preparation - wakeBuffer。
- 线上计算：eventStart - loginBuffer - preparation - wakeBuffer。
- 输出 wakeAt、latestActionAt、hardDeadlineAt、计算依据、reasonSummary 和时区。
- MVP 的 travel 只来自用户输入或 MorningTemplate，不依赖 MapKit。
- 提前默认需要确认；只有 AutoAdvancePolicy 明确允许时才受控提前。
- 受控自动提前必须输出明确的 change command 与用户通知所需的旧/新时间和原因；不得在 PlanningCore 内直接更新 AlarmKit。
- 延后永不静默推迟正式闹钟。
- 取消只产生“需要用户处理”的变化结果，不直接删除闹钟。
- 读取失败不得产生取消命令。
- 所有计算显式接收 Clock、Calendar、TimeZone，禁止直接使用 Date.now。

Tests
覆盖混合办公、客户现场、线上会议、早班、面试、手动重要日；健身早于面试但面试是驱动承诺；候选接近；跨午夜；DST；时区变化；航班出发地语义；非法时长；提前/延后/取消；幂等重算。

Constraints
- 不依赖 EventKit、WeatherKit、AlarmKit、SwiftUI 或 SwiftData。
- 不调用真实闹钟。
- 不使用 AI 或网络分类。
- 不复制公共模型。

Success criteria
- 每个 MorningPlan 都可解释“为什么选它、用了哪些时长、为何得到该时间”。
- 相同输入得到相同结果。
- 输出可供 ConfirmationFeature 和开发者 B 的 AlarmPlanCommanding 直接消费。

Stop rules
若 Contracts 无法表达 ambiguity、变更策略或时区，先提交最小 Contract Change Request，不创建平行模型。

Final report
报告规则、边界测试、待产品批准阈值、给 UI 的 View State 输入和给 B 的交接保证。
```

---

# Prompt A3｜WeatherCore、天气动作与场景描述符

**执行时机：** A0 合并后；可与 A1/A2 并行。

**建议分支：** `feature/A-WEA-001`

```text
你是 Weather Data & Advice Owner。天气是留存增强，不能成为闹钟主链路依赖。

Goal
实现 WeatherKit 适配、最小天气缓存、确定性单动作建议和 WeatherSceneDescriptor；不负责 Canvas 动画渲染。

Required behavior
- WeatherKit 类型只存在于 Adapter 内，转换为 WeatherSnapshot。
- 支持固定早晨城市；只有用户主动选择当前位置时才请求 When In Use/一次性定位。
- 出门型计划使用 latestActionAt 附近约 2 小时；线上/居家使用 wakeAt 附近约 3 小时，并只提示明显风险。
- WeatherAdviceEngine 最多返回一个 2–8 个汉字的动作或 nil。
- 严重天气至少区分 snowIce、heavyRain、strongWind、extremeHeat、thunderstorm、unknownSevere，不把所有预警映射成“穿防滑鞋”。
- 普通天气不返回“天气正常”或“不用带伞”。
- 过期、无位置、网络失败或 WeatherKit 错误返回 unavailable；不得影响 AlarmPlan。
- 输出 neutralDawn、clearUV、cloudy、rain、coldFog、windy、snowIce、severe 等场景描述符给开发者 B 的 MotionScenes。
- 为 Apple Weather 归因提供领域数据和设置页 contract，但不做完整天气页。

Tests
覆盖天气优先级、多信号只取一个动作、无动作、过期数据、严重天气安全映射、场景描述符、固定城市/位置拒绝降级、缓存过期。

Constraints
- 不修改闹钟时间。
- 不直接调用 AlarmKit。
- 不保存位置轨迹。
- 不实现完整天气 App。
- 不修改 MotionScenes 或 WakeFeature。

Success criteria
- WeatherCore 可脱离 SwiftUI 单元测试。
- WeatherKit 失败时输出明确 unavailable，核心流程继续。
- B 可以只凭 WeatherSceneDescriptor 渲染，无需导入 WeatherKit。

Stop rules
当前 SDK 字段或归因规则与假设不符时，调整 Adapter 并报告真实能力，不伪造字段。

Final report
报告建议规则、缓存/权限行为、场景描述符、归因要求和 B 需要消费的公开接口。
```

---

# Prompt A4｜Onboarding、明天首页、确认 Sheet 与交接

**执行时机：** A1/A2 可用；A6 的 Store/Settings contract 可先使用 Fake，但 A4 完成前必须回接真实实现；B 的 AlarmPlanCommanding 可先使用 Fake。

**建议分支：** `feature/A-UI-PLAN-001`

```text
你是 Plan Setup Flow Owner 和资深 SwiftUI 工程师。界面只消费领域 View State，不直接依赖 EventKit、WeatherKit、AlarmKit 或 ModelContext。

Goal
完成从首次启动到“用户确认明早计划”的可交互路径，并通过开发者 B 提供的 AlarmPlanCommanding 交给闹钟运行时。

Screens
- Onboarding：三页以内；价值说明 -> 日历用途 -> 准备时间；允许稍后连接日历。
- Tomorrow：首页 3 秒内回答为什么起、几点起、最晚何时行动；只显示一个主要计划；可为本次计划开启或关闭“重要日保障”。
- Confirmation Sheet：默认显示结论，依据可展开；支持调整时间、准备、通勤、保存模板，并明确本次重要日保障策略。
- Manual Important Day：无日历权限也能完成相同闭环。
- 日历不可用、候选不确定、计划已确认、排程失败、需要处理等状态。

Architecture
- 使用 State/Action/Service 或仓库既有模式。
- 确认按钮调用 AlarmPlanCommanding，不直接调用 AlarmKit。
- 只有获得 AlarmScheduleReceipt 后才显示“闹钟已在本机设置”。
- 使用 FakeAlarmPlanCommanding 完成 Mock 黄金路径。
- A6 未完成时允许使用 Fake MorningTemplateStoring；A4 不得在 Fake 状态下宣称模板持久化完成，A6 合并后必须补跑真实 Store 的保存与重启恢复测试。
- WeatherAdvice 是可选字段；不可用时布局自然收缩。
- 重要日保障是写入本次 AlarmPlan 的策略值；全局设置只提供默认值，用户本次修改不得被 B 的 SettingsFeature 覆盖。
- DesignSystem 只消费开发者 B 已发布的公共组件；缺组件时先提 CR，不在本分支重构 DesignSystem。

Visual and accessibility
- 核心时间使用大号等宽数字。
- Liquid Glass 只用于导航、底部操作和交互控件。
- 支持浅色、深色、最大辅助字号、VoiceOver、Reduce Transparency、Increase Contrast。
- 不展示全天计划、多个同权重卡片、完整天气指标或任务清单。

Tests and previews
- 建议中、候选不确定、无日历、手动重要日、确认中、排程成功、排程失败、needsAttention。
- 日常/重要日默认值、本次开启/关闭重要日保障，以及远程 Companion 未启用时只显示本地保障。
- 浅色、深色、最大辅助字号。
- Mock 流程：手动/日历 -> MorningPlan -> 确认 -> Fake Receipt -> 成功状态。

Handoff acceptance
- 确认层只依赖 AlarmPlanCommanding 和 AlarmScheduleReceipt。
- 若 B 修改其公开接口，先通过 Contract Change Request；不得在 UI 内适配 AlarmKit 类型。
- 在 Docs/Coordination/PLAN_TO_ALARM_HANDOFF.md 记录字段、错误映射、加载/重试和幂等行为。

Stop rules
若当前 SDK 没有所假设的 Liquid Glass API，不造同名私有替代；使用明确兼容封装并报告。设计与无障碍冲突时，以可读和可操作优先。

Final report
报告页面、状态矩阵、Preview/测试证据、对 B 接口的依赖和剩余集成项。
```

---

# Prompt A5｜审查开发者 B 的公共接口与集成准备

**执行时机：** B 准备合并 Alarm/Wake 公共接口时。

```text
只审查，不修改 working tree。审查开发者 B 当前分支相对 main 的 diff，重点验证它是否满足开发者 A 的已确认计划交接。

检查：
- UI 或 Planning 是否被迫导入 AlarmKit、SwiftData 或系统类型；
- AlarmPlanCommanding / Receipt 的错误、幂等和取消语义是否完整；
- 是否可能显示假成功；
- 是否可能重复排程、错时区、静默推迟；
- 公共契约是否被 B 未经 CR 直接修改；
- Weather、网络和扩展失败是否保持本地闹钟；
- 测试是否覆盖重复 commandID、App 重启和系统不一致；
- 系统排程成功但持久化失败时，是否有安全补偿、orphan/systemMismatch 状态和阻止重复重试的策略；
- AlarmKit 权限拒绝、返回 App、reconcile 与重试是否复用幂等 commandID；
- Analytics 是否只使用冻结事件并拒绝敏感日历/位置字段，失败是否完全不阻塞闹钟；
- AppDataDeletionCoordinator 是否组合 A/B participants，部分失败是否避免显示全部成功；
- 单次重要日保障、本地保障和远程 Companion unavailable 状态是否准确。

按 P0/P1/P2 输出，每条包含文件位置、触发场景、违反的契约和最小修复。不要修改代码。
```

---

# Prompt A6｜明早计划生命周期、设置服务与偏好持久化

**执行时机：** A1/A2/A3 的领域能力可用后、A4 宣称真实模板/设置完成前。可与 A4 前半段使用 Fake 交错，但必须使用同一冻结契约，并在进入双人纵向集成前合并。

**建议分支：** `feature/A-LIFECYCLE-SETTINGS-001`

```text
你是 Morning Plan Lifecycle & Planning Settings Owner。你的任务是补齐“数据能读、计划能算”到“App 知道何时刷新、设置能够长期保存”的应用层闭环，不负责 AlarmKit 排程或 App 根装配。

Goal
实现 PlanRefreshCoordinator、A 所有设置的领域服务与本地偏好持久化，使 App 在启动、回前台、用户主动刷新和日历变化后得到可预测的明早计划状态；向开发者 B 的 SettingsFeature 提供稳定、小型的 View State/Action/Route 接口。

Plan lifecycle
- 明确定义刷新触发：首次完成 onboarding、App 启动、回前台、用户下拉/手动刷新、CalendarProviding 变化信号、模板/日历来源/天气位置变化。
- 刷新流程固定为：读取候选 -> 标准化 -> 选择或返回 ambiguity -> 计算 MorningPlan -> 刷新可选天气建议 -> 生成 suggested/changed/unchanged/needsConfirmation/unavailable View State。
- 日历变化必须先通过 A2 的 change policy 产生差异结果；不得直接更新、取消或静默延后已确认闹钟。
- 读取失败保留最近可显示状态并标记 stale/unavailable；不得产生 AlarmPlan 取消命令。
- 对“前一晚自动准备计划”采用 best-effort 设计：可靠基线是启动/回前台刷新；任何后台刷新、本地提醒或系统调度都必须先验证当前 SDK 能力并写 ADR，不承诺 21:00 精确执行。
- 若后台刷新不可用或未执行，App 下次激活时立即刷新，并清楚展示计划最后更新时间；不能把旧建议伪装成已更新。
- WeatherKit 刷新遵循确认时缓存、回前台按过期策略刷新、无数据隐藏建议；天气变化只更新文案，不修改 AlarmPlan。

Planning settings services
- 提供 CalendarSelectionStoring：保存用户选择的设备可见日历和优先级；来源消失时进入可预测状态，不删除闹钟。
- 提供 MorningTemplateStoring：保存、更新、删除少量早晨模板，以及默认准备、通勤、到达/登录和起床缓冲；非法时长必须拒绝。
- 提供 WeatherLocationStoring：固定早晨城市或用户主动选择当前位置的偏好；不保存位置轨迹或不必要的精确坐标历史。
- 向 B 发布日历来源、模板、准备时间、天气位置所需的公开 View State/Action/Route 或 ViewModel factory；不得暴露 EKEvent、WeatherKit、SwiftData ModelContext 或无约束字典。
- 提供“Google 日历未出现在 iPhone 日历中”的帮助状态/文案输入；不得根据来源名称断言某个账户一定是 Google，也不实现 OAuth。
- A4 的“保存模板”必须调用真实 MorningTemplateStoring，并覆盖 App 重启后的恢复测试。

Persistence and deletion
- 持久化 Adapter 必须与领域协议隔离；若采用 SwiftData 或修改共享 Schema，先按协作规则提交 CR 和迁移说明。
- 保存最小必要数据；不得持久化真实事件备注、参与者或完整位置轨迹。
- 为统一 AppDataDeleting 提供 A 侧 deletion participant，覆盖模板、日历选择、天气位置、计划缓存和相关偏好；不得直接删除 B 已排程的 AlarmPlan/WakeSession。
- 删除操作可重试、可报告部分失败；测试不能把“只删 UI 状态”当作成功。

Tests
覆盖启动/回前台/手动/日历变化刷新；并发刷新合并或取消；旧结果晚到；读取失败；计划 unchanged/changed/ambiguity；日程提前/延后/取消；天气过期；模板 CRUD 与重启恢复；来源消失；固定城市/当前位置拒绝；Google 未同步帮助状态；A 侧数据删除和部分失败。

Constraints
- 不调用 AlarmKit，不直接排程、更新或取消闹钟。
- 不使用后台 Timer 假装可靠夜间执行。
- 不新增 Google OAuth、MapKit、BGTask 或通知方案，除非当前 SDK 证据、产品必要性和 ADR 均已满足。
- 不把业务逻辑放进 SettingsFeature 或 App target。

Handoff acceptance
- B 的 SettingsFeature 可只凭公开 View State/Action/Route 组合 A 的设置，不复制 Calendar/Planning/Weather 逻辑。
- AppContainer 可注入 PlanRefreshCoordinator，并在生命周期事件中调用统一入口。
- B 的统一删除流程可以调用 A 的 deletion participant，并准确报告结果。

Stop rules
若 iOS 后台能力无法满足“固定时间自动准备”的产品假设，记录 Verified / Best effort / Unsupported，保留可靠的前台刷新与用户提醒方案，不发明后台保证。若持久化需要共享 Schema 变更，先停在 CR，不自行跨边界修改。

Final report
按 Result / Refresh triggers / Settings contracts / Persistence / Deletion / Verification / Background limitations / B handoff 输出。
```

---

## 4. 开发者 A 的推荐执行顺序

```text
A0 Foundation / Contracts
  -> 合并 main
A1 CalendarCore        ┐
A2 PlanningCore        ├ 可并行或交错
A3 WeatherCore         ┘
  -> 冻结 Plan-to-Alarm handoff
A6 Plan lifecycle / Settings services / Persistence
  -> 向 A4/B3 交付 Store、设置与删除接口
A4 Onboarding / Tomorrow / Confirmation
  -> 与 B 的 Fake 接口跑通，并接回 A6 真实 Store
A5 Review B public interface
  -> 双方进入集成分支
```

## 5. 你的完成定义

开发者 A 完成时，应满足：

- 日历或手动重要日都能生成候选；
- 系统能选择或询问唯一的起床驱动承诺；
- MorningPlan 的每个时间都可解释、可重放；
- WeatherKit 只输出一个动作和场景描述符，失败无声降级；
- 用户可完成确认；
- App 在启动、回前台、用户刷新和日历变化后能可预测地刷新计划，不依赖虚假的固定时刻后台保证；
- 日历选择、早晨模板、准备偏好和天气位置能够持久化，并可被 B 的 SettingsFeature 通过公开接口消费；
- A 侧数据可参与统一删除，且不会误删 B 已排程的闹钟；
- UI 只通过领域接口请求排程；
- 没有任何 AlarmKit 类型越过开发者 B 的边界；
- 合同测试能够约束 B 的真实实现。
