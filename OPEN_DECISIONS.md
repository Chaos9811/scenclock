# OPEN_DECISIONS.md — 待决事项登记（A0 起）

> 规则：每条登记“冲突/未知点 → 影响范围 → 当前处理 → 责任方与解除条件”。
> 只暂停冲突部分，不受影响的工作继续推进（AGENTS.md §4）。

| # | 事项 | 影响范围 | 当前处理 | 责任方 / 解除条件 |
|---|------|----------|----------|--------------------|
| OD-01 | Xcode workspace 与 App target 装配需在 macOS 完成（B 在 macOS 开发） | App/ 装配、真机构建 | CR-003 已由 A review `5000111385` 批准；Xcode 26.6、iPhoneOS/Simulator 26.5 SDK 与 iOS 26.5 runtime 已安装。当前合并后源码的 project/list、Simulator generic build、iPhoneOS 无签名 build 与非空 iOS test target build-for-testing 均通过；当前进程仍无法连接 CoreSimulator/CoreDevice XPC，不能声称 XCTest 已执行或 App 已安装/启动 | 最新 Draft PR CI 全绿；在可连接 CoreSimulator 的 Xcode 会话执行 test/install/launch，并连接受信任真机补证据 |
| OD-02 | AlarmKit 实际能力未验证（自定义声音、多闹钟共存、强杀恢复） | B 全部闹钟模块、ADR-0002 | 已从 iPhoneOS26.5 SDK 核对 API 并实现真实 Adapter；新增框架中性 AlarmKit client 与 11 个 iOS contract tests，Simulator/iPhoneOS SDK typecheck 通过。A review `5001652402` 已批准 daily Snooze = 9 分钟；系统 Snooze、响铃、Stop、声音与恢复仍 Not run | 在可用 Simulator/真机运行 iOS target；完成授权、真实 ID、响铃、取消、停止、9 分钟 Snooze、声音回退和恢复矩阵 |
| OD-03 | Wake Check 第二闹钟机制未通过真机验证 | ADR-0002、Configuration flag | feature flag 默认关闭；Receipt.wakeCheck 报告 behindFeatureFlagDisabled | B1 验证后由产品批准开启 |
| OD-04 | Liquid Glass / iOS 26 UI API 可用性未验证 | DesignSystem、MotionScenes（B）与 Tomorrow/Confirmation（A）的视觉实现 | 骨架只依赖 SwiftUI 通用 API；具体 Glass API 使用待真机/SDK 文档核对后增量引入 | 各自 Owner 在实现 PR 中附 SDK 证据 |
| OD-05 | “前一晚自动准备”的后台刷新能力是 best-effort | PlanRefreshCoordinator（A） | 不得把 best-effort 描述为可靠；刷新失败不影响已排程闹钟 | A1/A3 阶段给出刷新策略 ADR |
| OD-06 | 自动提前阈值（30 分钟）未获产品批准 | ADR-0003、AutoAdvancePolicy 默认值 | 默认 disabled；阈值以常量形式可配置 | 产品批准 → ADR-0003 转 Accepted |
| OD-07 | 声音正式素材未交付 | ADR-0005、AudioCore（B） | 不生成占位音频；回退合同已冻结 | B2 素材到位 |
| OD-08 | 严重天气阈值未获产品批准、WeatherKit 区域覆盖未知 | ADR-0004、WeatherCore（A） | 阈值可配置；unavailable 不影响响铃 | A3 真机验证 + 产品批准 |
| OD-09 | ~~git 提交者身份未配置~~ 已解除（2026-08-17） | 提交历史 | 已采用 GitHub 身份，继续使用 `git -c` 内联方式，不修改全局 config | 见“已解除” |
| OD-10 | ~~本机无 Swift 工具链~~ 已解除（2026-08-17） | 全部测试 | Swift 6.3.3 已装（Windows），swift build/test 全绿 | 见“已解除” |
| OD-11 | ~~双端环境差异~~ **已解除（2026-08-21）** | 合同测试复验、构建脚本 | macOS 侧正式 swift test 已在 GitHub Actions（Xcode 16.4）全绿，详见“已解除” | 见“已解除” |
| OD-12 | EventKitCalendarProvider 的 iOS 26 Live client 尚未在 Simulator/真机运行 | CalendarCore 真实数据链路；App 在系统证据前不得声称可用 | Provider 已在 iPhoneSimulator/iPhoneOS 26.5 编译并装配进 App；合同测试与 iOS App integration tests 已 build-for-testing。系统 Full Access、事件读取、变化通知与权限弹窗行为仍 Not run | B 在可连接 CoreSimulator/真机的环境执行 CR-005 系统矩阵；证据通过后 ADR-0007 转 Accepted |
| OD-13 | A1 契约的 Commitment 无“日历优先级”字段，A2 排序暂不消费该因子 | CommitmentSelection 评分规则 | 评分只用已有字段（手动标记/关键词/接受状态/地点链接/模板匹配/时间次序）；若产品要求优先级参与排序，需 CR 扩展 Commitment | 产品提出需求时发起 CR |
| OD-14 | WeatherKit Live client 尚未在签名 iOS 26 App/真机验证；中国区数据、配额与 alert 覆盖未知（关联 OD-08） | WeatherCore 真实数据链路；失败时必须隐藏建议 | Provider 已装配进 unsigned App，非空位置权限文案和显式授权入口已加入；固定城市 0 次权限请求的 iOS test 已 build-for-testing。不保存坐标轨迹，系统错误统一降级；本机 0 signing identity，未凭猜测提交 capability/entitlement | 在具备真实签名配置时核对并启用 WeatherKit capability，完成 Simulator/真机系统矩阵；阈值与 alert 覆盖另行产品批准 |
| OD-15 | ~~SwiftData 持久化适配器缓行~~ **已解除（2026-08-22，CR-002）** | — | 详见“已解除” | 见“已解除” |
| OD-16 | A4 的 SwiftUI 视图层无法在 Windows 交付（工具链无 SwiftUI 模块，swiftc -typecheck 已证实）；本次只交付展示层领域模型与测试 | Onboarding/Tomorrow/Confirmation Feature 的视图、Preview、无障碍视觉验证 | State/Action/Service 展示层已交付并测试（PLAN_TO_ALARM_HANDOFF.md 记录交接语义）；不发明私有替代 API（Stop rules） | macOS 侧（A 在 B5 前或 B 协助）补薄视图层绑定 State/Action，并附 Preview/无障碍证据 |
| OD-17 | ~~同名类型债务~~ **已解除（2026-08-22，CR-001 实施完成）** | — | 详见“已解除” | 见“已解除” |
| OD-18 | 自定义 AlarmKit Stop Intent 的共享容器与系统行为尚无 Simulator/真机证据 | AlarmCore / WakeSessionCore / App 生命周期 / 删除协调 | A review `5008851756` 已批准 CR-006；PR #4 已实施独立 `alarm-stop-inbox-v1.json`、稳定 ID、唯一 Receipt/WakeSession 查询、reconcile 后 drain、重启恢复、幂等、删除 participant 和隐私测试；未修改 Contracts、A 模块、既有 snapshots、App Group 或 entitlement；自定义 Stop Intent 保持关闭 | 在可连接 Simulator/真机的宿主 Xcode 会话实际执行 iOS XCTest，并证明 Intent 进程可访问同一容器及系统 Stop 独立成功后再启用 |

## 已解除

- **OD-15（2026-08-22）**：CR-002 经 A/B Approve，MVP 明确采用 A/B 分域持久化；
  A 的五域继续通过 `SettingsBacking` 使用原子 JSON，并冻结为逻辑 Schema v1。
  ADR-0008 已转 Accepted，记录新 key/version、原子写入、回读成功后清旧数据、失败保留旧数据的
  迁移纪律。MVP 不创建共享 SwiftData Schema；未来 SwiftData 只能作为 A 侧 adapter 另提 CR，
  且须附 macOS SDK、迁移、重启和删除协调证据。
- **OD-17（2026-08-22）**：CR-001 经 B Approve（`currylyu975-ui`，2026-08-21）后由 A 实施完成。
  CoreDomain 旧版 `PlanRefreshOutcome`（五态）与 `PlanRefreshCoordinating` 标记 `@available(*, deprecated)`
  （保留不删，零代码消费方）；`Contracts/InterfaceContracts.md` 升级 Frozen v0.2，§1 行正名为实际入口
  `PlanRefreshCoordinator.refresh(trigger:) async -> PlanViewState`（LifecycleCore，七态语义）；
  `App/README.md` 装配措辞同步。验证：Windows `swift build` 通过、`swift test` 249 用例 0 failures、
  deprecation 警告 0（符合 CR-001 §5 预期）。App 装配（OD-01）的契约前置已清。
- **OD-11（2026-08-21）**：双端验证完成。macOS 侧正式 swift test 由 GitHub Actions workflow
  `swift-test-macos`（macos-15 runner，Xcode 16.4，完整 XCTest）执行，run
  https://github.com/Chaos9811/scenclock/actions/runs/32441554195 全绿：**254 用例：249 passed /
  0 failures / 5 skipped**（skipped 为抽象合同基类自身）。Windows 侧基线 249 用例全绿（A5-B-REVIEW）。
  首次 CI 失败（run 32439977859）根因：Package.swift 缺省 macOS 部署目标 10.10 低于 AsyncStream 最低要求，
  已修复（macOS(.v13)，公共配置变更已记录）。B 本机 macOS 复跑作为可选补充，不再阻塞。
- **OD-09（2026-08-17）**：用户确认提交身份为 `Chaos9811 <188430774+Chaos9811@users.noreply.github.com>`（GitHub noreply 邮箱）。A0 root-commit 已 amend 为新作者；后续提交继续用 `git -c` 内联方式，不修改任何 git config。
- **OD-10（2026-08-17）**：已安装 Swift 6.3.3 Windows 工具链（含 VS Build Tools 2022 + Windows SDK 10.0.26100）。`swift build` 全 16 模块通过；`swift test` 41 用例：36 passed / 0 failures / 5 skipped（抽象合同基类自动跳过）。首轮编译暴露的 39 处错误均为 DomainID 可失败构造缺失，已修复（为契约内语义增强，非破坏性变更）。
