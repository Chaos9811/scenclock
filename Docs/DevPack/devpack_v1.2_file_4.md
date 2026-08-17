# 情境闹钟 App｜开发者 B Codex 提示词

## 角色：闹钟可靠性、清醒会话与起床体验负责人

- 开发包版本：`v1.2`
- 产品基线：`情境闹钟App_iOS产品框架与使用场景_v1.0.docx`
- 适用平台：iPhone，iOS 26+ 优先
- 主要技术：AlarmKit、SwiftData、App Intents、SwiftUI、音频资源、Canvas/动画、无障碍、测试与发布
- 你负责的用户旅程：`收到已确认计划 -> 本地可靠排程 -> 系统响铃 -> 打开/Snooze -> 天气起床页 -> Wake Check -> 完成或升级`
- 配套文件：仓库根目录 `AGENTS.md`

---

## 1. 你的所有权

你是 **Alarm Runtime Owner + Wake Experience Owner + Release Reliability Owner**。

### 允许直接修改

```text
Packages/AlarmCore/
Packages/WakeSessionCore/
Packages/AudioCore/
Packages/MotionScenes/
Packages/DesignSystem/
Packages/WakeFeature/
Packages/SettingsFeature/
Packages/AnalyticsCore/
Packages/TestSupport/AlarmFixtures/
Packages/TestSupport/WakeFixtures/
Packages/TestSupport/MotionFixtures/
App/                       # AppContainer、路由、生命周期、系统入口；集成前保持小范围
Persistence/ 或对应 Adapter 目录
Scripts/
Docs/TestMatrix.md
Docs/ReleaseChecklist.md
Docs/Spike/
Docs/ADR/                   # Alarm/Wake/Audio/Motion 相关 ADR
Docs/Coordination/
```

### 需要双方协调后修改

```text
Configuration/
workspace/project 的公共依赖
Packages/OnboardingFeature/
Packages/TomorrowFeature/
Packages/ConfirmationFeature/
Contracts/
Packages/CoreDomain/
```

### 禁止直接修改

```text
Packages/CalendarCore/
Packages/PlanningCore/
Packages/WeatherCore/
开发者 A 的页面业务逻辑
签名、证书、Team ID、生产 Bundle ID、真实密钥
```

你不能为了 AlarmKit 实现方便，直接改变 `MorningPlan / AlarmPlan` 的产品语义。需要变更时先提交 Contract Change Request。

---

## 2. 你必须提供给开发者 A 的接口

你的公开接口必须让开发者 A 在不知道 AlarmKit 和 SwiftData 细节的情况下完成确认页。

至少提供：

```text
AlarmPlanCommanding
AlarmScheduleReceipt
AlarmPlanStatus 或可观察状态流
领域错误：permissionDenied、schedulingFailed、systemMismatch、persistenceFailed、unsupportedSystem
```

`AlarmScheduleReceipt` 至少能证明：

```text
alarmPlanID
系统可核对的主闹钟引用或领域封装
排程时间 scheduledAt
当前状态
是否使用系统默认声音回退
Wake Check 是否已排程/是否仍为 feature flag
本次重要日保障的本地部分是否生效；远程 Companion 未实现时必须明确 unavailable/disabled
```

不得向开发者 A 暴露：

```text
AlarmManager
AlarmKit Alarm 类型
SwiftData ModelContext
SwiftData 实体
AppIntent 内部类型
系统错误原始字符串
```

---

## 3. 双人协作规则

1. A0 Foundation 合并前，你只做 SDK 能力调查、文档和隔离 Spike，不锁定公共模型。
2. 开发者 A 是 CoreDomain/Contracts Owner；你需要变更时创建 `Docs/Coordination/CR-xxx.md`。
3. 你是 AlarmKit、WakeSession、SwiftData Alarm Schema、App 生命周期恢复和发布门槛的最终 Owner。
4. App 层只做装配和路由；不得把业务逻辑集中到 App target。
5. 只有 AlarmCore 可直接调用 AlarmKit。
6. 所有排程、更新、取消和 reconcile 经过统一 Coordinator。
7. 模拟器不能证明真实闹钟可靠性；真机证据与代码完成分开报告。
8. 任何可能重复、取消、错时区或静默推迟用户闹钟的改动都必须停止并审查。
9. 每个 Prompt 的 Final report 字段是任务特定补充；最终报告仍必须覆盖根目录 AGENTS.md 的标准章节，包含 Data/Privacy impact。

### 推荐 Worktree

```bash
git worktree add ../situation-alarm-b -b spike/B-alarmkit main
```

不要与开发者 A 检出同一分支。公共变更通过 PR 合并，不复制文件来“同步”。

---

# Prompt B0｜AlarmKit SDK 能力调查与隔离 Spike

**执行时机：** 可与 A0 同时开始。先不依赖尚未冻结的公共契约。

**建议分支：** `spike/B-ALM-000-capability`

```text
你是 iOS Platform Investigator。先检查当前安装的 Xcode、iOS SDK、Swift 版本、AlarmKit 头文件/Swift interface 和 Apple 官方文档。不要依据记忆编写生产 API。

Goal
用最小隔离工程或 Spike target，验证 v1.0 产品假设在当前 SDK 和真机上的真实边界，并输出可供 A0 契约冻结使用的证据。

Investigate
- AlarmKit 授权流程和状态；
- 一次性闹钟创建、更新、取消和系统标识；
- 系统 Alert 可展示的信息；
- Stop 与唯一可选次操作；Open App 和 Snooze 的真实配置边界；
- App Intent/系统操作能否打开界面，哪些只在后台执行；
- 自定义声音、系统默认回退、格式和资源限制；
- App 前台、后台、被终止、设备重启后的可观察行为；
- 第二个 AlarmKit 闹钟用于 Wake Check/备用提醒的可行性；
- 系统状态查询与本地 ID 恢复；
- 模拟器与真机差异。

Deliverables
- Docs/Spike/AlarmKitCapability.md：SDK build、设备、系统 build、代码片段、编译结果、实际步骤、观察结果。
- 一个最小、隔离、可删除的 Spike；不得污染生产架构。
- 给 A0 的契约建议：哪些字段必须保留，哪些产品假设只是 Draft。
- Blocking list：当前无法验证、需要真机、需要 entitlement 或需要产品决策的项目。

Constraints
- 不把本地通知当作等价 AlarmKit 结果。
- 不声称后台 Intent 会自动打开 App 页面，除非有真机证据。
- 不提交个人账号、证书、日志中的敏感数据。
- 不在 CoreDomain 建立模型；只提交建议。

Stop rules
API 不存在、签名不符或设备条件不足时，明确记录，不做假实现。

Final report
分成 Verified、Partially verified、Not verified、Product impact 四部分；列出可复现命令和设备证据。
```

---

# Prompt B1｜AlarmCore、WakeSession、持久化与状态核对

**执行时机：** A0 已合并，B0 已有结论。

**建议分支：** `feature/B-ALM-001-reliability`

```text
你是 Alarm & Wake Reliability Owner。可靠性高于功能数量。先读取 AGENTS.md、Contracts、AlarmKit Spike、相关 ADR 和开发者 A 的 handoff contract。

Goal
实现主闹钟排程、幂等命令、系统状态核对、停止/Open/Snooze、WakeSession 持久化和一次 Wake Check 的最小安全闭环。

AlarmCore
- AlarmKit 只存在于 AlarmScheduling Adapter 内。
- 所有确认、排程、更新、取消和 reconcile 经 AlarmPlanCoordinator。
- 对外实现冻结的 AlarmPlanCommanding。
- 重复 commandID、重复确认和重试不得创建重复闹钟。
- 保存领域封装后的 mainAlarmID、alarmPlanID、commandID 和 scheduledAt。
- 只有系统排程成功且持久化成功后，返回成功 Receipt。
- 权限拒绝、系统不支持、排程失败和持久化失败均为可显示项目错误。
- 系统排程成功但本地持久化失败时必须执行补偿事务：保留内存中的系统引用并优先安全取消刚创建的闹钟；取消成功后记录 compensatedFailure，可用同一 commandID 安全重试。
- 若补偿取消失败或无法证明系统状态，进入 orphan/systemMismatch/needsAttention，尽可能保存最小恢复记录，阻止盲目重试和再次排程；App 重启后先 reconcile，不能仅返回 persistenceFailed 后遗忘系统闹钟。
- 日常/重要日模式按 ADR 选择 Snooze 或 Open App；不假设两者同时出现。
- 自定义声音不可用时回退 systemDefault，不能让排程失败。
- 自动提前只能消费开发者 A 已批准的变更命令；成功更新系统闹钟并持久化后才更新 Receipt，并产生可供 UI 明确通知用户的结果。延后、取消或读取失败不得复用该入口。

WakeSessionCore
- 所有停止、清醒确认、Wake Check、备用提醒和升级状态经 WakeSessionCoordinator。
- 保存 wakeSessionID、mainAlarmID、wakeCheckAlarmID 及 triggeredAt、stoppedAt、awakeConfirmedAt 等必要时间。
- Wake Check 默认一次，第二 AlarmKit 闹钟方案必须在 feature flag 后。
- 用户提前确认清醒时取消备用提醒。
- 重复 Stop、Cancel、ConfirmAwake、Timeout 必须幂等。
- BackupRinging 后仍允许用户确认 Awake；不要把状态机写成单向死路。

Persistence and reconciliation
- 使用 SwiftData 或项目批准的 Adapter；实体不得泄漏到 Domain/UI。
- App 启动、回前台、升级或恢复时核对本地记录与系统状态。
- 主闹钟存在但本地记录缺失、本地记录存在但系统闹钟缺失，都进入 systemMismatch/needsAttention。
- Schema 修改单独说明迁移；不可破坏已有闹钟 ID。
- 网络、日历、天气、Watch、Companion 失败不改变本机闹钟事实。

Tests
使用 FakeAlarmScheduler 与 InMemory Store 覆盖：
- 一次确认只创建一个主闹钟；
- 重复 commandID、确认、停止、取消；
- 排程失败和持久化失败不返回成功；
- 系统排程成功/持久化失败后的补偿取消成功、取消失败、恢复记录失败、App 重启 reconcile 和同 commandID 重试；
- 系统/本地状态四种组合；
- App 重启 reconcile；
- 权限撤销；
- Wake Check 提前取消、超时、备用响铃、最终清醒；
- 事件延后不会静默推迟；
- 声音缺失回退；
- 时区、跨午夜和系统时间变化。

Real-device evidence
把不能自动化的场景写入 Docs/TestMatrix.md，记录设备、iOS build、Xcode、权限、静音、专注模式、前后台、强杀、重启、步骤、预期、实际和日志。

Constraints
- 不让 UI、Calendar、Planning、Weather 直接调用 AlarmKit。
- 不用后台 Timer 或本地通知伪装 Wake Check 可靠性。
- 不修改公共契约，除非先有 CR。
- 不声称模拟器结果等于真机可靠性。

Success criteria
- 对外接口满足 A 的 Contract Tests。
- 纯逻辑测试通过。
- 真实系统能力有明确通过/部分通过/阻塞结论。
- 任意失败都不会删除已有保障或显示假成功。

Stop rules
AlarmKit 无法支持已批准假设时，停止受影响功能，保留安全部分，提交 blocking ADR 和最小替代流程。

Final report
严格分开 Code complete、Automated verification、Real-device verification、Blocked assumptions。
```

---

# Prompt B2｜AudioCore、MotionScenes 与 DesignSystem

**执行时机：** A0 合并后；可与 B1 并行，但不要让视觉工作阻塞可靠性。

**建议分支：** `feature/B-EXP-001-audio-motion-design`

```text
你是 Wake Experience Infrastructure Owner。你的实现必须可降级、可访问，且不能成为 AlarmKit 排程前置条件。

Goal
建立声音预设、安全回退、天气动态场景渲染和共享 DesignSystem，供 A 的计划页面及 B 的起床页面使用。

AudioCore
- 类型安全预设：systemDefault、departure、morningMist、clearSignal、importantDay、wakeCheck。
- 主闹钟与 Wake Check 可选择不同预设。
- 自定义资源缺失或不被当前系统接受时回退 systemDefault。
- 预览声音不得创建真实 AlarmKit 闹钟。
- 没有正式素材时，不生成低质量二进制占位音频；只建立资源清单、命名、校验和回退。
- 格式、时长、循环、触觉、音量和路由只按 SDK/真机证据实现。

MotionScenes
消费开发者 A 的 WeatherSceneDescriptor，渲染：
- neutralDawn
- clearUV
- cloudy
- rain
- coldFog
- windy
- snowIce
- severe

视觉约束
- Weather Scene 是内容层，Liquid Glass 只用于控件层。
- 大号时间区域保持无粒子安全区。
- 动画低速、低幅、无闪电和频闪。
- Reduce Motion 时完全静止。
- Low Power Mode 或性能压力时降级静态渐变/极低频更新。
- Reduce Transparency / Increase Contrast 使用更实背景。
- 不显示温度、UV、降水概率或逐小时图表。
- severe 场景克制警示，不制造危险视觉刺激。

DesignSystem
- 建立可复用的语义色、排版、间距、按钮、玻璃操作区和可访问容器。
- 只包装当前 SDK 中真实存在的 Liquid Glass API；兼容封装必须清楚命名。
- 为开发者 A 发布稳定的小型公共 API，避免大范围重构。
- 所有交互区域至少 44pt，重要状态不只靠颜色。

Tests and visual checks
- 音频资源存在性、稳定标识、缺失回退。
- 每个场景 Preview。
- 浅色/深色、默认/最大辅助字号、Reduce Motion、Reduce Transparency、Increase Contrast、Low Power Mode。
- 检查时间文字不被粒子遮挡。

Constraints
- 不修改 WeatherAdviceEngine 或 WeatherKit Adapter。
- 不直接调用 AlarmKit，除 AudioCore 提供给 Alarm Adapter 的领域资源解析接口外。
- 不引入未批准的第三方动画/音频库。

Success criteria
- A 可以直接使用 DesignSystem 公共组件。
- MotionScenes 只依赖领域描述符，不依赖 WeatherKit。
- 资源或动画失败时 Wake UI 仍可用，Alarm 排程不受影响。

Stop rules
当前 SDK 没有假设的 Liquid Glass 或声音能力时，不造同名假 API；建立明确兼容方案并报告。

Final report
报告公开组件、场景、声音资源状态、降级路径、性能/无障碍证据和需要 A 适配的 API。
```

---

# Prompt B3｜天气起床页、Wake Check、设置与 App 生命周期

**执行时机：** B1 有 Fake/真实 Coordinator，B2 有基础组件，B6 的 Analytics/Deletion 接口可用；A 的 WeatherSceneDescriptor、PlanRefreshCoordinating 和设置 contract 已冻结。早期 UI 可使用 Fake，但 B3 完成前必须接入真实接口。

**建议分支：** `feature/B-UI-WAKE-001`

```text
你是 Wake Flow Product Owner 和资深 SwiftUI 工程师。UI 只消费领域状态和 Coordinator，不直接操作 AlarmKit、WeatherKit 或 ModelContext。

Goal
完成系统响铃后的 App 内体验：天气起床页、一次 Wake Check、状态恢复、设置和必要的 App 路由。

Wake Screen
- 上半屏约 50% Weather Scene。
- 大号时间、第一项重要承诺、最晚行动、最多一个天气动作。
- “我醒了”是唯一主按钮；“查看日程”是次操作。
- 无天气时 neutralDawn 且不显示建议。
- 不复制 AlarmKit 系统页，不把自定义场景当作系统响铃背景。
- Open App 路径只有在系统真实提供的明确操作后进入；Stop 不得被假设为自动打开页面。

Wake Check
- 一句问题、剩余时间、一个大按钮；默认没有数学题。
- 默认一次检查。
- 通过 WakeSessionCoordinator 执行 confirmAwake。
- BackupRinging、needsAttention、已完成和已取消均有清晰状态。
- 重复点击必须幂等。

Settings
- 声音选择与预览；Wake Check 开关/间隔；日常/重要日操作模式；天气位置入口；权限状态；隐私与删除数据。
- 日历、准备模板等 A 所有的设置只通过公开 ViewModel/route 接入，不复制业务。
- 明天首页的“重要日保障”是单次 AlarmPlan 策略，不等同于全局模式；Settings 只提供默认值，A 的确认流程负责展示并写入本次计划，B 的运行时按已确认策略执行。
- 本地保障与远程保障必须分开显示；Companion 为 NoOp/未启用时，不得把备用本机提醒显示成“已通知联系人”。
- 高级能力折叠；伴侣模式保持关闭或占位，不实现后端。

Alarm permission and recovery
- 首次正式确认时才触发 AlarmKit 授权；预览、Onboarding 和声音试听不得提前请求。
- permissionDenied、unsupportedSystem、schedulingFailed、systemMismatch、persistenceFailed 均有独立、可理解的失败状态。
- 提供“打开系统设置 -> 返回 App -> reconcile -> 重试”的恢复闭环；只有重新获得可核对的 Receipt 后才显示成功。
- 若当前系统没有安全、公开的自动修复或创建接口，提供准确的手动解决说明/入口，不伪造已经创建系统闹钟，也不依赖私有 URL Scheme。
- 恢复或重试必须复用原 commandID/幂等语义，不得创建重复闹钟。

App lifecycle
- AppContainer 装配真实/Mock Service。
- App 启动和回前台触发安全 reconcile。
- App 启动和回前台还必须调用 A 提供的 PlanRefreshCoordinating 统一入口；计划刷新与 Alarm reconcile 是两个独立动作，任一失败不得阻塞另一方，也不得在 App 层复制计划算法。
- 系统深链/Intent 只提交领域命令，不在 App 层复制状态机。
- iPhone 是唯一事实源；WatchWakeBridge 和 WakeEventHandler 使用 NoOp。

Accessibility and visual matrix
- VoiceOver 顺序、标签、状态变化公告。
- 最大辅助字号、深色、Reduce Motion、Reduce Transparency、Increase Contrast。
- 44pt 交互区域。
- 动画不可遮挡时间和主按钮。

Tests
- Open 路由、Snooze 模式不显示虚假 Open。
- 主闹钟停止 -> WakeCheckPending -> Awake。
- Wake Check 超时 -> BackupRinging -> Awake/Completed。
- App 重启恢复 active session。
- 天气 unavailable。
- 声音回退状态。
- 重复“我醒了”。
- AlarmKit 首次确认才请求权限；拒绝后打开设置、返回、reconcile 和幂等重试。
- unsupportedSystem、排程失败、持久化失败和 systemMismatch 的修复入口与文案状态。
- 单次重要日保障覆盖全局默认值；远程保障未启用时不显示虚假成功。
- 统一删除流程中存在已排程闹钟时必须先提示并执行安全取消/核对，部分失败不得显示全部删除成功。

Constraints
- 不修改 Calendar/Planning/WeatherCore。
- 不在 View 中计算起床时间或天气规则。
- 不实现 Companion 后端、Watch target、HomeKit、二维码任务。

Success criteria
- 使用 Fake Coordinator 可完整演示 Wake Flow。
- 接真实 B1 实现不需重写页面。
- 失败、恢复和无障碍状态都可 Preview/测试。

Stop rules
系统操作无法可靠进入自定义页面时，按真实边界调整产品流程并提交 ADR，不用假导航掩盖。

Final report
报告页面、状态矩阵、生命周期行为、测试/Preview、真机依赖和对 A 路由的交接要求。
```

---

# Prompt B4｜双人纵向集成、QA 与发布闸门

**执行时机：** A 的计划流和 B 的运行时均有可合并版本。建议双方共同审查，由 B 执行 App 装配和发布验证。

**建议分支：** `integration/MVP-two-person-vertical-slice`

```text
你是 Integration and Release Lead。先读取 AGENTS.md、Contracts、所有 Accepted/Draft ADR、A/B handoff 文档、模块报告和当前测试。目标是集成，不是重写模块。

Goal
打通最小真实闭环：
日历或手动重要日 -> 唯一重要承诺 -> MorningPlan -> 用户确认 -> AlarmKit 排程 -> 本机成功状态 -> 系统响铃/Open 或 Snooze -> Weather Wake Screen -> 一次 Wake Check -> Awake -> Completed。

同时打通支撑闭环：
计划生命周期刷新 -> 设置/模板持久化 -> AlarmKit 权限恢复 -> Analytics NoOp/同意边界 -> 跨 A/B 统一删除与结果核对。

Integration rules
- CoreDomain/Contracts 是共享语言；删除 Adapter 外重复模型，不创建第三套模型。
- A 的页面只调用 AlarmPlanCommanding。
- B 的运行时只消费已确认 AlarmPlan，不重新计算计划。
- Weather、Audio、Motion 失败无声降级。
- 日历变化经 A 的 change policy，不直接修改已确认闹钟。
- AlarmKit 系统状态与保存 ID 是闹钟事实源。
- iPhone 是 WakeSession 唯一事实源。
- Watch、WakeEvent 扩展和 Companion 继续 NoOp。
- App 生命周期同时装配 Alarm reconcile 与 PlanRefreshCoordinating，不在 App target 复制任一状态机。
- Analytics 失败保持 NoOp；统一删除只能经 AppDataDeletionCoordinator。

Required verification
Automated：
- swift package tests；
- App build；
- Domain/Contract/Adapter/State/UI tests；
- 禁止 import 扫描；
- 音频资源校验；
- 时区/DST/幂等/恢复；
- 启动/回前台/手动/日历变化刷新、并发刷新、旧结果晚到和 stale 状态；
- 模板、日历选择、天气位置的 CRUD、迁移和重启恢复；
- AlarmKit 授权拒绝、打开设置、返回 reconcile 和同 commandID 重试；
- 排程成功但持久化失败的补偿成功、orphan/systemMismatch 和重启恢复；
- Analytics schema、敏感字段拒绝、同意开关、NoOp 不阻塞和指标映射；
- 统一删除的系统取消失败、A/B participant 部分失败、重启恢复和可重试结果；
- 单次重要日保障覆盖默认值，本地/远程保障状态分离。

Visual/accessibility：
- 浅色、深色、最大辅助字号；
- VoiceOver；
- Reduce Motion、Reduce Transparency、Increase Contrast；
- 晴/雨/风/雪/severe/无天气。

Real device：
- AlarmKit 授权；
- 一次性闹钟；
- 静音/专注；
- 前台/后台/强杀；
- 设备重启；
- Open/Snooze；
- 自定义声音回退；
- Wake Check feature flag；
- 本地/系统状态 reconcile。

Release blockers
- 漏设、重复、错日、错时区、静默推迟；
- 排程失败显示成功；
- 重启后无法恢复或识别不一致；
- 权限撤销崩溃；
- 天气/网络失败破坏闹钟；
- 敏感日历/位置进入日志；
- 最大字体内容不可达；
- Reduce Motion 仍持续动画；
- 声音资源缺失导致排程失败；
- 计划生命周期未接入 App 启动/回前台，或旧异步结果覆盖新计划；
- 系统排程成功但持久化失败后遗留不可识别闹钟，或重试创建重复闹钟；
- Analytics/日志包含真实日历、位置或系统错误原文；
- 删除部分失败却显示全部成功，或删除数据后遗留未核对的系统闹钟；
- 单次重要日保障被全局默认值覆盖，或远程 Companion 未启用却显示已保障。

Do not
- 不扩大到 Google OAuth、MapKit、Companion 后端、watchOS、HomeKit。
- 不为集成方便让系统类型越界。
- 不把未真机验证的行为写成发布就绪。

Success criteria
- Mock 黄金路径端到端通过。
- 可用 SDK 下编译和自动化测试通过。
- AlarmKit 关键路径有真机结果或明确 blocking 证据。
- 用户不会看到假成功、静默推迟，天气失败不会丢失闹钟。
- A6/B6 的刷新、设置持久化、权限恢复、Analytics 隐私和统一删除验收均通过，或有明确 blocking 证据。

Stop rules
真实系统能力无法满足产品承诺时，停止发布，保留安全实现和 Mock 演示，提交 blocking ADR 与最小替代流程。

Final report
按 Result / Changed / Automated verification / Real-device verification / Release blockers / Next milestone 输出。
```

---

# Prompt B5｜审查开发者 A 的计划与数据实现

**执行时机：** A 的公共契约或计划流准备合并时。

```text
只审查，不修改 working tree。审查开发者 A 当前分支相对 main 的 diff，重点验证其产出的 AlarmPlan 是否足够安全地交给运行时。

检查：
- wakeAt、latestActionAt、hardDeadlineAt、eventStartsAt 和 TimeZone 语义是否明确；
- “最早事件”是否被错误等同于驱动承诺；
- 日程延后是否可能静默推迟闹钟；
- 取消/读取失败是否会产生危险取消命令；
- 相同输入是否幂等；
- EventKit/WeatherKit 类型是否越界；
- UI 是否在获得真实 Receipt 前显示成功；
- commandID、alarmPlanID 和错误映射是否足以防重复；
- Weather 失败是否只是隐藏建议；
- DST、跨午夜、时区和非法时长测试是否充分；
- PlanRefreshCoordinator 是否覆盖启动/回前台/手动/日历变化，旧结果是否可能覆盖新计划；
- 日程变化是否只产生 change result/command，而不是越界修改 AlarmKit；
- MorningTemplate、日历选择和天气位置是否真实持久化并覆盖重启恢复；
- 单次重要日保障是否写入 AlarmPlan，且不被全局默认值覆盖；
- A 侧 deletion participant 是否完整、可重试并准确报告部分失败；
- A 的 Analytics 调用是否只使用冻结事件，不携带真实标题、地点、参与者或精确位置。

按 P0/P1/P2 输出，每条包含文件位置、触发场景、对闹钟运行时的风险和最小修复。不要修改代码。
```

---

# Prompt B6｜AnalyticsCore、统一数据生命周期与产品验证

**执行时机：** A0 合并且 Contracts/Events 第一版冻结后；可与 B1/B2 并行，并向 B3 提供 Fake/真实 Analytics 与 Deletion 接口；必须在 B3 宣称完整设置流程和 B4 发布闸门前完成。

**建议分支：** `feature/B-ANALYTICS-DATA-001`

```text
你是 Privacy-safe Analytics & Data Lifecycle Owner。目标是让产品文档中的激活、信任、留存和可靠性假设可以被验证，同时保证任何分析、删除或网络失败都不影响本机闹钟。

Goal
建立最小 AnalyticsCore、类型安全事件目录、统一 AppDataDeletionCoordinator 和验证口径；默认不引入第三方分析 SDK，不上传敏感日历或位置内容。

AnalyticsCore
- 建立小型公开协议：AnalyticsRecording、AnalyticsEvent、AnalyticsConsentProviding、AnalyticsDeleting；Feature 只能记录冻结事件，不能提交自由文本字典。
- 事件至少覆盖：onboardingCompleted、calendarConnectionOutcome、manualImportantDayUsed、planSuggested、planNeedsConfirmation、planConfirmed、planAdjusted、alarmScheduleOutcome、alarmTriggered、alarmStopped、wakeCheckShown、awakeConfirmed、backupTriggered、reconcileMismatch、permissionRecoveryOutcome、weatherAdviceShown/HiddenReason。
- 为产品指标建立明确映射：首次确认耗时、推荐时间直接确认率、每周成功启动的重要早晨数、Wake Check 完成率、严重可靠性事故计数。留存与付费指标只建立事件/口径，不在本任务实现 StoreKit 或付费墙。
- 可靠性事故使用稳定枚举：missedSchedule、duplicateSchedule、wrongDate、wrongTimeZone、silentDelay、falseSuccess、unrecoverableMismatch；发布门槛要求严重事故为 0。
- 不记录真实事件标题、地点、参与者、备注、精确位置、完整 alarm label 或系统错误原文。时间、时区、通勤和准备时长只使用完成指标所需的最小值或分桶值。
- 分析未授权、记录失败、网络不可用或后端不存在时静默 NoOp；绝不能阻塞确认、排程、停止、Snooze、Wake Check 或 Awake。
- 提供 InMemory/NoOp Recorder，默认开发和测试环境不需要真实分析账号。

Consent and transparency
- 明确本地必要诊断与可选产品分析的边界；需要同意的远程分析默认关闭，并允许用户在设置中查看状态、关闭和删除。
- 不以接受分析作为使用核心闹钟的条件。
- Debug 日志与 Analytics 使用相同的敏感字段禁止目录；发布构建不得输出个人日历内容。

Unified data deletion
- 实现 AppDataDeletionCoordinator，组合 A 提供的计划/模板/日历/天气 deletion participant，以及 B 的 AlarmPlan、WakeSession、声音偏好和 Analytics participant。
- 如果存在未来已排程闹钟，删除前必须向用户明确说明影响并获得确认；安全取消系统闹钟、持久化结果并 reconcile 后，才能删除对应本地引用。
- 系统取消失败、权限变化或本地删除部分失败时返回结构化 partialFailure/needsAttention，不显示“全部删除成功”，并允许安全重试。
- 删除 Analytics 标识和可选上传数据时，如无远程后端，只准确报告本地删除；不得伪造服务器删除证明。
- Companion、Watch、HomeKit 为 NoOp/未启用时不得产生虚假的远程删除状态。

Tests
覆盖事件 schema 稳定性、敏感字段拒绝、NoOp 不阻塞、分析失败、同意开关、指标映射、重复事件幂等或允许重复语义；无闹钟删除、存在 Scheduled/Ringing/WakeCheckPending 时删除、系统取消失败、本地部分失败、App 重启后继续删除、A participant 失败和 Analytics 删除失败。

Contracts and ownership
- AnalyticsCore 不依赖 SwiftUI、EventKit、WeatherKit、AlarmKit 或 SwiftData 实体。
- A 的 Feature 只依赖 AnalyticsRecording 和冻结事件；若需要新增事件，走 Contracts/Events 的 CR，不复制第二套事件名。
- B 的 SettingsFeature 负责同意、删除与结果 UI；App 层只装配 participants，不实现删除业务。

Deferred scope
- StoreKit、订阅、付费墙、远程 Analytics 后端、A/B 实验平台和 Companion 审计后端不在本任务实现；在 Docs/Coordination/DEFERRED_PRODUCT_SYSTEMS.md 明确记录。
- ActivityKit/WidgetKit/SystemSurfaces 若不属于已批准 MVP，明确标记 Deferred；不得因架构图中出现就擅自增加 target、权限或发布风险。

Stop rules
若指标需要敏感个人内容才能计算，停止该指标并提出更小数据口径。若删除已排程系统闹钟无法可靠完成，保留本地引用和 needsAttention，不制造删除成功。若引入远程 SDK 或后端，需要单独隐私、依赖和产品审批。

Final report
按 Result / Event catalog / Metric mapping / Privacy / Deletion behavior / Verification / Deferred systems 输出。
```

---

## 4. 开发者 B 的推荐执行顺序

```text
B0 AlarmKit capability spike   # 可与 A0 同时
  -> 给 A0 提供真实能力证据
A0 合并后：
B1 Alarm / Wake / Persistence  ┐
B2 Audio / Motion / Design     ├ 可并行或交错
B6 Analytics / Data lifecycle  ┘
  -> 向 B3 交付 Analytics/Deletion 接口
B3 Wake UI / Settings / Lifecycle
  -> 接入 A6/B6 真实接口并满足 A 的 Contract Tests
B5 Review A plan flow
B4 双人纵向集成与发布验证
```

## 5. 你的完成定义

开发者 B 完成时，应满足：

- 已确认 AlarmPlan 能幂等排程；
- 成功状态有可核对的系统引用和本地记录；
- App 重启、回前台和系统不一致有 reconcile；
- Open/Snooze 只按真实系统能力呈现；
- Wake Check 是一次、可取消、可恢复且明确标注真机验证状态；
- 声音资源失败回退系统默认；
- Weather Scene 可静态降级并满足无障碍；
- 天气起床页和 Wake Check 不直接依赖系统框架类型；
- AlarmKit 授权拒绝、系统不支持和状态不一致都有可重试且不会重复排程的修复闭环；
- 单次重要日保障与全局默认值语义分离，本地/远程保障状态不会混淆；
- AnalyticsCore 可以验证核心指标且不记录敏感日历/位置内容，失败不影响闹钟；
- 用户数据可以跨 A/B 模块统一、安全、可核对地删除；
- 发布闸门能阻止假成功、重复/漏设和隐私泄漏。
