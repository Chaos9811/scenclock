# OPEN_DECISIONS.md — 待决事项登记（A0 起）

> 规则：每条登记“冲突/未知点 → 影响范围 → 当前处理 → 责任方与解除条件”。
> 只暂停冲突部分，不受影响的工作继续推进（AGENTS.md §4）。

| # | 事项 | 影响范围 | 当前处理 | 责任方 / 解除条件 |
|---|------|----------|----------|--------------------|
| OD-01 | Xcode workspace 与 App target 装配需在 macOS 完成（B 在 macOS 开发） | App/ 装配、真机构建 | 根 Package.swift 聚合 16 模块（ADR-0000）；App/ 仅留 README 占位 | B 在 macOS 侧集成 PR（B3/B4），双方 CR |
| OD-02 | AlarmKit 实际能力未验证（自定义声音、多闹钟共存、强杀恢复） | B 全部闹钟模块、ADR-0002 | 契约按 PRD 语义冻结，实现细节留待真机证据；FakeAlarmPlanCommanding 提供行为基准 | B0 真机证据 → 回填 B 侧 ADR |
| OD-03 | Wake Check 第二闹钟机制未通过真机验证 | ADR-0002、Configuration flag | feature flag 默认关闭；Receipt.wakeCheck 报告 behindFeatureFlagDisabled | B1 验证后由产品批准开启 |
| OD-04 | Liquid Glass / iOS 26 UI API 可用性未验证 | DesignSystem、MotionScenes（B）与 Tomorrow/Confirmation（A）的视觉实现 | 骨架只依赖 SwiftUI 通用 API；具体 Glass API 使用待真机/SDK 文档核对后增量引入 | 各自 Owner 在实现 PR 中附 SDK 证据 |
| OD-05 | “前一晚自动准备”的后台刷新能力是 best-effort | PlanRefreshCoordinator（A） | 不得把 best-effort 描述为可靠；刷新失败不影响已排程闹钟 | A1/A3 阶段给出刷新策略 ADR |
| OD-06 | 自动提前阈值（30 分钟）未获产品批准 | ADR-0003、AutoAdvancePolicy 默认值 | 默认 disabled；阈值以常量形式可配置 | 产品批准 → ADR-0003 转 Accepted |
| OD-07 | 声音正式素材未交付 | ADR-0005、AudioCore（B） | 不生成占位音频；回退合同已冻结 | B2 素材到位 |
| OD-08 | 严重天气阈值未获产品批准、WeatherKit 区域覆盖未知 | ADR-0004、WeatherCore（A） | 阈值可配置；unavailable 不影响响铃 | A3 真机验证 + 产品批准 |
| OD-09 | ~~git 提交者身份未配置~~ 已解除（2026-08-17） | 提交历史 | 已采用 GitHub 身份，继续使用 `git -c` 内联方式，不修改全局 config | 见“已解除” |
| OD-10 | ~~本机无 Swift 工具链~~ 已解除（2026-08-17） | 全部测试 | Swift 6.3.3 已装（Windows），swift build/test 全绿 | 见“已解除” |
| OD-11 | 双端环境差异：A 为 Windows + Swift 6.3.3（swift test 已验证），B 为 macOS（仅 CommandLineTools，无 Xcode） | 合同测试复验、Line ending、构建脚本 | 契约/测试保持平台无关（纯 Swift + XCTest）。B 已消费 Gate 1（拉取、production 构建、全测试源码类型检查、15 项手动运行时验证，见 Docs/TestMatrix.md），但其本机 CLT 无 XCTest 模块且 SDK 6.3.2 与 Swift 6.3.3 mismatch，正式 swift test 未能在 macOS 执行；A 已对 B 分支在 Windows 全量复跑（249 用例全绿，见 Docs/Coordination/A5-B-REVIEW.md）。2026-08-21 A 增设 GitHub Actions workflow `.github/workflows/swift-test-macos.yml`（macos-15 自带完整 Xcode）在真实 Apple 工具链正式执行 swift test，作为 macOS 侧证据（公共基础设施变更，已随 commit 记录） | CI（swift-test-macos）在 main 全绿后即可解除 OD-11（解除时在“已解除”节登记 Actions run 证据）；本地 macOS 复跑作为可选补充，不再是阻塞项 |
| OD-12 | EventKitCalendarProvider 适配器未实现（A 侧 Windows 无 EventKit SDK，按 Stop rules 不发明 API） | CalendarCore 真实数据链路；A2/A6 在此之前使用 FakeCalendarProvider | 领域路径（稳定键/标准化/手动重要日）已交付并验证（ADR-0007）；契约 CalendarProviding 不变 | macOS/Xcode 侧（A 或 B 协助）提供 EKEventStore 授权/occurrence/变化通知证据后实现并补合同测试 |
| OD-13 | A1 契约的 Commitment 无“日历优先级”字段，A2 排序暂不消费该因子 | CommitmentSelection 评分规则 | 评分只用已有字段（手动标记/关键词/接受状态/地点链接/模板匹配/时间次序）；若产品要求优先级参与排序，需 CR 扩展 Commitment | 产品提出需求时发起 CR |
| OD-14 | WeatherKit 适配器未实现（A 侧 Windows 无 WeatherKit SDK，按 Stop rules 不发明 API；中国区数据/配额未知，与 OD-08 关联） | WeatherCore 真实数据链路；A6 在此之前使用 FakeWeatherProvider | 领域路径（条件码词汇/阈值引擎/单动作建议/场景描述符/缓存/归因契约）已交付并验证（ADR-0004）；契约 WeatherProviding 不变 | macOS/Xcode 侧提供 WeatherKit 授权/小时预报/severe alert 证据后实现 Adapter（WeatherKit 类型不得离开 Adapter）并补合同测试 |
| OD-15 | SwiftData 持久化适配器缓行（A 侧 Windows 无 SwiftData；iOS 侧 Store/迁移策略未定） | LifecycleCore 设置持久化（ADR-0008 §2） | 领域 Store 只依赖 SettingsBacking 端口；已交付 InMemorySettingsBacking（测试/无磁盘场景）与 JSONFileSettingsBacking（原子写入，重启恢复已验证） | 若采用 SwiftData 或共享 Schema，必须先提 CR（含迁移说明与删除协调影响），再实现 SettingsBacking 适配器 |
| OD-16 | A4 的 SwiftUI 视图层无法在 Windows 交付（工具链无 SwiftUI 模块，swiftc -typecheck 已证实）；本次只交付展示层领域模型与测试 | Onboarding/Tomorrow/Confirmation Feature 的视图、Preview、无障碍视觉验证 | State/Action/Service 展示层已交付并测试（PLAN_TO_ALARM_HANDOFF.md 记录交接语义）；不发明私有替代 API（Stop rules） | macOS 侧（A 在 B5 前或 B 协助）补薄视图层绑定 State/Action，并附 Preview/无障碍证据 |
| OD-17 | 同名类型债务：CoreDomain.PlanRefreshOutcome（A0 冻结）与 LifecycleCore.PlanRefreshOutcome（A6 扩展版）并存；A6 的 PlanRefreshCoordinator 未实现冻结协议 PlanRefreshCoordinating（返回类型不同） | 同时 import 两模块的消费方（TomorrowFeatureTests 首次踩到）；B3 按文档装配时需以 LifecycleCore 实际入口为准 | 测试内用模块限定名消歧；不改冻结类型（需 CR）。B5 审查（2026-08-21）正式请求 A 发起 CR；B3 装配已用显式闭包规避。**CR-001 已提交**（Docs/Coordination/CR-001-plan-refresh-outcome-unification.md，Proposed：旧类型 deprecated + 合同行正名 v0.2） | 待 B Approve CR-001 → A 实施（附构建/测试证据）→ OD-17 关闭；CR 前保持现状，App 装配使用模块限定名/显式闭包 |

## 已解除

- **OD-09（2026-08-17）**：用户确认提交身份为 `Chaos9811 <188430774+Chaos9811@users.noreply.github.com>`（GitHub noreply 邮箱）。A0 root-commit 已 amend 为新作者；后续提交继续用 `git -c` 内联方式，不修改任何 git config。
- **OD-10（2026-08-17）**：已安装 Swift 6.3.3 Windows 工具链（含 VS Build Tools 2022 + Windows SDK 10.0.26100）。`swift build` 全 16 模块通过；`swift test` 41 用例：36 passed / 0 failures / 5 skipped（抽象合同基类自动跳过）。首轮编译暴露的 39 处错误均为 DomainID 可失败构造缺失，已修复（为契约内语义增强，非破坏性变更）。
