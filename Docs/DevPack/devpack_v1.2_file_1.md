# 情境闹钟 App｜Codex 项目指令

开发包版本：`v1.2`

本文件放在 Git 仓库根目录。Codex 在执行任何任务前都必须先读取本文件，以及当前目录下更具体的 `AGENTS.md` / `AGENTS.override.md`。

## 1. 产品目标

构建一个面向 iPhone、优先支持 iOS 26+ 的“日程驱动起床助手”。

核心闭环：

`明天第一项重要承诺 -> 明早计划 -> 用户确认 -> AlarmKit 本地排程 -> 可靠响铃 -> 一次清醒确认 -> 开始行动`

首页必须让用户在约 3 秒内理解：

1. 为什么起床；
2. 几点起床；
3. 最晚何时行动。

## 2. 事实源与冲突处理

按以下优先级读取项目事实：

1. `Docs/PRD/` 中最新且已批准的产品文档；
2. `Contracts/` 中已冻结的领域模型、状态机、错误与事件契约；
3. `Docs/ADR/` 中状态为 `Accepted` 的架构决策；
4. 已通过测试的实现；
5. 当前任务提示词。

发生冲突时：

- 不要静默选择其中一套；
- 不要凭记忆发明 Apple API；
- 优先保持已排程闹钟和用户数据安全；
- 在最终报告中列出冲突、采用的临时处理和需要批准的决策；
- 对不可逆或会改变产品承诺的冲突，停止该部分实现，但继续完成不受影响的工作。

## 3. MVP 非谈判约束

- 正式闹钟必须经过用户明确确认。
- 排程成功必须有可核对的 AlarmKit ID 和本地状态；失败不得展示成功。
- 日程延后不得未经确认静默推迟已确认闹钟。
- 日历、天气、网络、伴侣或未来扩展失败，不得破坏已排程本地闹钟。
- 无日历权限时，手动重要日仍须完成核心闭环。
- 一个早晨只生成一个主要明早计划，不做完整日历、待办或晨间任务编排。
- MVP 使用确定性规则，不以 AI 分类为依赖。
- 天气只输出一个可执行动作；不展示完整天气面板。
- WeatherKit 不可用时隐藏建议，并退化为中性天气场景。
- 本地优先、最小数据、最小权限；不保存精确位置轨迹。
- iPhone 是闹钟和清醒状态的唯一事实源。
- “重要日保障”是每个 `AlarmPlan` 的单次策略；设置页只提供默认值，不能覆盖用户对本次计划的明确选择。
- 明早计划至少在首次设置、App 启动、回前台、用户主动刷新和日历变化时可预测地刷新；不得把 best-effort 后台执行描述为固定时刻可靠运行。
- Analytics、诊断、数据删除或任何远程能力失败，不得阻塞确认、排程、停止、Snooze、Wake Check 或清醒确认。
- 删除数据必须跨模块核对结果；系统闹钟取消或任一 participant 删除失败时，不得显示“全部删除成功”。

## 4. MVP 范围

必须覆盖：

- SwiftUI iOS 26+ App；
- AlarmKit 授权、排程、停止及经确认的 Snooze/Open 模式；
- EventKit 系统日历读取与手动重要日；
- 到场、线上两类时间计算与少量早晨模板；
- 明天首页、确认 Sheet、系统响铃原因、天气起床页、一次 Wake Check、设置页；
- WeatherKit + 本地 WeatherAdviceEngine；
- 明早计划生命周期协调、早晨模板/日历选择/天气位置等偏好持久化；
- 本机持久化、状态恢复、AlarmKit 权限修复、离线可靠性；
- 隐私安全的 AnalyticsCore、统一数据删除接口和产品验证口径；默认允许使用 NoOp/InMemory 实现，不要求真实远程分析后端；
- Liquid Glass 控制层、深色模式、Dynamic Type、VoiceOver、降低透明度、增强对比度、减少动态效果；
- `WakeEventHandler` 与 `WatchWakeBridge` 的 NoOp 实现和契约测试。

默认不做：

- Google OAuth / Google Calendar REST API；
- MapKit 实时路线重算；
- 可信联系人后端和 APNs 升级；
- watchOS target、WatchConnectivity 真实适配器；
- HomeKit / Matter；
- 二维码离床任务；
- 睡眠阶段、医学建议、社交、积分或复杂任务系统。

## 5. 初步产品预设（可由 Accepted ADR 覆盖）

### 5.1 响铃操作

- 日常模式：系统次操作优先 `Snooze`。
- 重要日模式：系统次操作优先 `Open App`，进入天气起床页。
- AlarmKit 系统界面只有一个可选次操作；不得同时假设 Open 与 Snooze 可见。

### 5.2 Wake Check

- 默认只检查一次。
- 可用“第二个 AlarmKit 闹钟”作为技术验证方案，但必须置于 feature flag 后。
- 未通过真机验证前，不得把该机制描述为已可靠成立。

### 5.3 路程

- MVP 的通勤时间来自用户填写或已保存模板。
- 不提前依赖 MapKit。

### 5.4 自动提前

- 默认关闭。
- 即使启用，也只允许受控提前，永不自动延后。
- 所有边界必须由 `AutoAdvancePolicy` 和 ADR 定义。

### 5.5 声音

预设标识：

- `systemDefault`
- `departure`
- `morningMist`
- `clearSignal`
- `importantDay`
- `wakeCheck`

声音资源、循环、锁屏、音量、音频路由和触觉行为必须以安装的 SDK 与真机结果为准。自定义声音失败时回退系统默认，不能导致排程失败。

### 5.6 天气场景

场景标识：

- `neutralDawn`
- `clearUV`
- `cloudy`
- `rain`
- `coldFog`
- `windy`
- `snowIce`
- `severe`

减少动态效果时必须静止；低电量或性能压力下允许降级为静态渐变。时间数字区域不得被粒子遮挡。

### 5.7 明早计划刷新

- 可靠基线：首次完成设置、App 启动、回前台、用户主动刷新、日历变化和相关偏好变化时统一刷新。
- 刷新结果必须区分 `suggested`、`changed`、`unchanged`、`needsConfirmation`、`unavailable/stale`；旧异步结果不得覆盖较新的计划。
- 日程变化先经过 Planning change policy；刷新协调器不得直接排程、更新或取消 AlarmKit 闹钟。
- “前一晚自动准备”只能采用经 SDK 证据和 ADR 批准的 best-effort 方案；不得使用后台 Timer 或声称每天 21:00 必定执行。
- 天气刷新只更新建议和场景；MVP 不得据此修改正式闹钟。

### 5.8 分析、隐私与删除

- Analytics 使用冻结、类型安全的事件，不接受自由文本字典。
- 不记录真实事件标题、地点、参与者、备注、精确位置、完整闹钟标签或系统错误原文。
- 可选远程产品分析默认关闭，不得成为使用核心闹钟的前提；无后端或未授权时使用 NoOp。
- 统一删除必须组合 A/B 的 deletion participant。存在未来已排程闹钟时，先向用户说明影响并确认，再安全取消、持久化和 reconcile。
- 部分失败返回结构化 `partialFailure/needsAttention` 并允许重试；没有远程后端时不得伪造服务器删除证明。

## 6. 架构规则

推荐依赖方向：

`System Frameworks -> Adapters -> Application/Coordinators -> Core Domain <- Features/UI`

强制规则：

- `CoreDomain` 不依赖 SwiftUI、EventKit、WeatherKit、AlarmKit、SwiftData。
- EventKit 类型不得离开 `CalendarCore` 的 Adapter 边界。
- WeatherKit 类型不得离开 `WeatherCore` 的 Adapter 边界。
- UI 不直接调用 AlarmKit、EventKit、WeatherKit 或 `ModelContext`。
- 只有 `AlarmCore` 可以调用 AlarmKit。
- 所有排程、取消、恢复和核对经 `AlarmPlanCoordinator`。
- 系统排程成功但本地持久化失败时必须执行可验证补偿；无法安全取消或保存恢复记录时进入 orphan/systemMismatch/needsAttention，并阻止盲目重试。
- 所有清醒确认与升级经 `WakeSessionCoordinator`。
- 所有明早计划刷新经 `PlanRefreshCoordinator`；Feature 和 App 生命周期不得复制候选选择、变化策略或天气刷新逻辑。
- 所有跨模块数据删除经 `AppDataDeletionCoordinator`；App 层只装配 participants，不实现删除业务。
- AnalyticsCore 不依赖 SwiftUI、EventKit、WeatherKit、AlarmKit 或 SwiftData 实体；Feature 只依赖 `AnalyticsRecording` 和冻结事件。
- 系统错误必须转换为项目错误，不把原始错误字符串当作 UI 文案。
- 所有时间计算显式注入 `Clock`、`Calendar` 和 `TimeZone`；测试不得依赖 `Date.now`。
- 跨模块只传领域模型、ID、命令或事件，不传可变对象引用。
- 新生产依赖必须有 ADR；优先使用 Apple 原生框架和 Swift Package。

## 7. 建议目录与所有权

```text
App/
Packages/CoreDomain/
Packages/PlanningCore/
Packages/CalendarCore/
Packages/AlarmCore/
Packages/WakeSessionCore/
Packages/WeatherCore/
Packages/AudioCore/
Packages/MotionScenes/
Packages/DesignSystem/
Packages/OnboardingFeature/
Packages/TomorrowFeature/
Packages/ConfirmationFeature/
Packages/WakeFeature/
Packages/SettingsFeature/
Packages/AnalyticsCore/
Packages/TestSupport/
Persistence/                    # 或对应 Adapter 目录
Contracts/
Docs/ADR/
Docs/PRD/
Docs/Coordination/
Configuration/
```

公共领域契约由开发者 A 最终批准；Alarm/Wake 持久化 Schema 由开发者 B 最终批准。A 可在自己的模块内维护计划偏好、模板、日历选择和天气位置的领域协议与 Adapter；若修改共享 SwiftData Schema、公共依赖或迁移路径，必须先提交 `Docs/Coordination/CR-xxx.md`，并在经双方批准的契约或集成 PR 中修改。其他任务不得在功能 PR 中顺手改变公共契约或 Schema。

## 8. 工作方式

执行任务时：

1. 先检查仓库、当前分支、现有实现、测试和相关文档。
2. 用简短计划说明要实现的结果与主要风险，然后开始执行。
3. 保持改动聚焦；不要重写不相关代码。
4. 优先复用现有模式，不为“看起来更现代”引入新架构。
5. 为公共行为编写测试；修复缺陷时先增加可复现测试。
6. 更新受影响的契约、ADR、README 或测试矩阵。
7. 不修改签名、证书、团队 ID、生产 Bundle ID、密钥或真实账户配置。
8. 不提交生成物、DerivedData、密钥、用户数据或个人日历内容。
9. 涉及刷新、持久化、分析或删除时，明确数据来源、保留范围、失败语义、重试和隐私边界。

## 9. Apple API 与验证纪律

- 先检查当前安装的 Xcode、SDK 和编译器版本。
- 对 AlarmKit、Liquid Glass、WeatherKit 等新 API，优先检查安装 SDK 的声明和 Apple 官方文档。
- 不得根据旧示例或猜测创造类型、方法、参数或 entitlement。
- 模拟器无法证明的行为必须标记为“真机待验证”。
- 没有执行过的测试不得声称通过。
- 不能在当前环境运行 Xcode 时，仍需完成纯 Swift 测试、静态检查和可复现的真机验证清单。

## 10. 最低验证要求

按改动范围运行可用的最小完整集合：

- `swift test`：纯 Swift Package；
- `xcodebuild -list`：确认 workspace/scheme；
- iOS 构建：使用项目真实 workspace/project、scheme 和可用 simulator destination；
- 单元测试：领域、状态机、时间、天气规则、Adapter 转换；
- UI 改动：至少验证浅色、深色、大字体和 Reduce Motion；
- AlarmKit 改动：提供真机验证步骤和结果证据；
- 状态或持久化改动：覆盖重复命令、App 重启、系统状态不一致和迁移。
- Alarm 排程事务改动：覆盖系统成功/持久化失败、补偿取消成功/失败、最小恢复记录、orphan reconcile 和同 commandID 重试。
- 计划生命周期改动：覆盖启动/回前台/手动/日历变化刷新、并发刷新、旧结果晚到、读取失败和 stale 状态。
- 设置与偏好改动：覆盖 CRUD、非法值、来源消失、App 重启恢复、迁移和 A/B 设置交接。
- 权限恢复改动：覆盖首次正式确认才请求 AlarmKit 权限、拒绝、打开设置、返回 reconcile 和幂等重试。
- Analytics 改动：覆盖冻结 schema、敏感字段拒绝、同意开关、NoOp/失败不阻塞和指标映射。
- 数据删除改动：覆盖存在/不存在已排程闹钟、系统取消失败、participant 部分失败、重启恢复和可重试结果。

## 11. Stop Rules

遇到以下情况停止受影响部分并报告，不要伪造完成：

- 所需 Apple API 在当前 SDK 中不存在或签名与假设不符；
- 必须修改未批准的产品规则、公开契约或持久化 Schema；
- 测试失败原因来自无关但已存在的仓库问题，且无法安全修复；
- 需要真实证书、生产密钥、付费账户或无法访问的服务；
- AlarmKit/Wake Check 的核心承诺无法由当前系统能力支持；
- 变更可能取消、重复或错误推迟用户闹钟。
- 系统闹钟已经创建但本地持久化或补偿失败，且无法建立可恢复的 systemMismatch/orphan 状态；
- 方案依赖固定时刻后台运行，但当前 SDK/系统没有可验证保证；
- 分析指标只能通过保存或上传敏感日历、位置或身份内容实现；
- 删除流程无法可靠取消/核对系统闹钟，或无法准确报告部分失败。

停止时仍需提交：已完成的安全部分、证据、阻塞原因、最小替代方案和下一决策。

## 12. 最终报告格式

每次任务结束按以下顺序报告：

1. `Result`：完成了什么；
2. `Changed`：关键文件与行为；
3. `Verification`：实际运行的命令及结果；
4. `Contract/ADR impact`：是否改变契约或决策；
5. `Data/Privacy impact`：持久化、分析、删除和敏感字段影响；无影响也要明确写出；
6. `Risks`：真机、SDK、权限、后台能力或未验证风险；
7. `Next`：唯一最重要的后续动作。

## 13. 双人开发所有权

### 开发者 A｜明早计划与数据

主要所有权：

```text
CoreDomain
Contracts
CalendarCore
PlanningCore
WeatherCore
OnboardingFeature
TomorrowFeature
ConfirmationFeature
PlanRefreshCoordinator
日历选择、早晨模板、计划偏好和天气位置设置服务
A 侧 AppDataDeleting participant
```

A 是公共领域模型、ID、时间语义、计划到闹钟交接契约、明早计划生命周期和 A 侧设置服务的 Owner。

### 开发者 B｜闹钟可靠性与起床体验

主要所有权：

```text
AlarmCore
WakeSessionCore
持久化与 reconcile
AudioCore
MotionScenes
DesignSystem
WakeFeature
SettingsFeature
AnalyticsCore
AppDataDeletionCoordinator
AlarmKit 权限恢复流程
App 生命周期与发布门槛
```

B 是 AlarmKit、WakeSession、闹钟持久化 Schema、AnalyticsCore、统一数据删除协调、真机可靠性和 Release Gate 的 Owner。

### 跨所有权变更

- 不在功能 PR 中顺手修改对方模块。
- 公共契约变更先创建 `Docs/Coordination/CR-xxx.md`，写明问题、最小变更、兼容影响、迁移和测试。
- A 批准公共领域契约；B 批准 Alarm/Wake 运行时和持久化变更。
- A 负责提供日历/模板/计划偏好/天气位置的公开 View State/Action/Route 或 ViewModel factory；B 的 SettingsFeature 负责组合，不复制 A 的业务逻辑。
- A 提供 A 侧 deletion participant；B 通过 AppDataDeletionCoordinator 组合 A/B participants，并负责删除流程 UI 与结果核对。
- 单次重要日保障由 A 写入已确认 AlarmPlan，B 按该值执行；设置中的全局值只作为默认值。
- `App/`、`Configuration/`、workspace/project 公共配置只在集成 PR 中修改，或由双方明确指定一人处理。
- 两人不得在不同 worktree 同时检出同一分支。
- 每个重要 PR 合并前由另一人执行一次只读 `/review`。

## 14. 双人交接关口

1. `Foundation`：A 冻结契约，B 提供 AlarmKit Spike 证据。
2. `Plan-to-Alarm`：A 交付已确认 AlarmPlan，B 交付 AlarmPlanCommanding/Receipt。
3. `Mock Golden Path`：两边用 Fake 完成端到端状态流。
4. `Settings & Data Lifecycle`：A 交付设置服务、偏好持久化和 deletion participant；B 完成 Settings 组合、AnalyticsCore 和统一删除协调。
5. `Real Adapter Integration`：接入 EventKit、WeatherKit、AlarmKit、计划生命周期和持久化；验证权限恢复与 App 重启。
6. `Release Reliability`：B 执行真机矩阵、隐私/删除/严重事故闸门，A 复核计划、时区、刷新和日程变化规则。
