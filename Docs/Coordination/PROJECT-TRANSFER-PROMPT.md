# 情境闹钟 App — 项目移植提示词（交接给任意新 Agent）

> 生成方：开发者 A ｜ 日期：2026-08-22 ｜ 仓库：`https://github.com/Chaos9811/scenclock`（私有）｜ Gate 4 集成 PR：`#2`
> 用法：将本文作为新 Agent 会话的**第一条系统提示词**。它假设你对本项目零先验，
> 目标是让你在 30 分钟内建立完整上下文并能安全地继续开发。
> 本提示词只给地图与纪律；所有事实以仓库内文件为准（冲突时仓库优先）。

---

## 1. 这是什么项目

情境闹钟 App（iOS 26+，SwiftUI + AlarmKit）：前一晚根据日历承诺推导"明早计划"
（为什么起 / 几点起 / 最晚何时行动），用户确认后排程闹钟；起床页结合天气场景；
重要日有本地保障与 Wake Check 备用提醒。产品基线见 `Docs/PRD/PRD_v1.0_iOS_product_baseline.docx`。

**双人分布式开发**：开发者 A（明早计划/数据/契约）+ 开发者 B（闹钟运行时/起床体验/发布可靠性）。
你可能是来替代其中一方、或作为第三方加入。先确认你的角色再动手。

## 2. 第一步：建立环境并验证（必做，不可跳过）

```bash
git clone https://github.com/Chaos9811/scenclock.git
cd scenclock
git checkout main   # Gate 4 合并后应包含 PR #2；以 origin/main 为准
```

**验证基线（二选一或都做）**：
- macOS（完整 Xcode）：`swift build && swift test`；
- Windows：需 Swift 6.3.3 工具链，每个新 shell 先设环境（见 `Docs/` 或 AGENTS 说明），再 `swift test`；
- 或直接看 GitHub Actions `swift-test-macos`（Xcode 16.4）最近一次 main 运行结果。

**Gate 4 合并后的预期基线**：macOS CI **264 用例：259 passed / 0 failures / 5 skipped**
（5 skipped = 抽象合同基类 `AlarmPlanCommandingContractTests` 自身，属正常）。
**结果不符 → 先登记 `OPEN_DECISIONS.md` 或提 CR，不要直接改代码。**

## 3. 仓库地图（17 模块 + 18 测试目标）

```
Package.swift            # 根聚合包（公共配置，改动需记录；macOS 部署目标 v13）
Contracts/               # 五份冻结契约（DomainModels/InterfaceContracts/StateMachines/ErrorCatalog/Events）
Packages/
  CoreDomain/            # A0：ID、领域模型、AppError、状态机、冻结协议（双端共享，改动需 CR）
  CalendarCore/          # A1：日历领域路径（稳定键/标准化/手动重要日；EventKit 适配器未实现 OD-12）
  PlanningCore/          # A2：时间推导引擎 + 唯一承诺选择（评分权重见源码注释）
  WeatherCore/           # A3：天气领域路径（阈值引擎/建议/场景描述符；WeatherKit 适配器未实现 OD-14）
  LifecycleCore/         # A6：PlanRefreshCoordinator + 五个设置 Store + SettingsBacking 端口 + 删除参与者
  OnboardingFeature/     # A4：三页状态机（纯 Swift 展示层；SwiftUI 视图层缓行 OD-16）
  TomorrowFeature/       # A4：明天首页展示层（render(PlanViewState) → 8 态矩阵）
  ConfirmationFeature/   # A4：确认 Sheet 应用服务（只调 AlarmPlanCommanding，幂等 CommandID）
  AlarmCore/             # B：AlarmPlanCoordinator（事务/幂等/补偿/orphan/reconcile）+ AlarmSystemScheduling 边界
  WakeSessionCore/       # B：WakeSessionCoordinator（起床会话状态机 + Wake Check 备用闹钟）
  AudioCore/             # B：声音目录/试听/偏好 Store
  MotionScenes/          # B：天气场景渲染计划（只消费 WeatherSceneDescriptor）
  DesignSystem/          # B：设计令牌 + SwiftUI 兼容组件
  AnalyticsCore/         # B：Consent 门控分析 + AppDataDeletionCoordinator（跨 A/B 删除协调）
  WakeFeature/           # B：起床页 Feature + App 生命周期协调器
  SettingsFeature/       # B：设置页（组合 LifecycleCore 路由，不复制算法）
Tests/                   # 16 个模块测试目标 + ContractTests（合同）+ IntegrationTests（Gate 3/4）
Docs/
  ADR/                   # 架构决策记录（ADR-0000..0008）
  Coordination/          # 全部协作文档（见 §4）
  DevPack/               # 双人开发包 v1.2 原文（A/B 各阶段 Prompt 全文）
  Spike/                 # B0 AlarmKit 能力 Spike（结论：Blocked by toolchain）
  TestMatrix.md          # B4 测试矩阵（真机场景全部 Not run）
App/                     # 仅 README 占位（App 装配在 macOS 进行，OD-01）
OPEN_DECISIONS.md        # 待决事项登记（OD 编号全局唯一，禁止复用）
AGENTS.md                # 协作总规则（所有权/CR/验证纪律/铁律）
.github/workflows/       # swift-test-macos.yml（CI：push/PR 自动跑 macOS 测试）
```

## 4. 必读协作文档（按此顺序）

1. `AGENTS.md` — 总规则：所有权边界、CR 流程、验证纪律、降级铁律；
2. `Docs/Coordination/HANDOFFS.md` — Gate 1–6 关口状态（Gate 1/2/3 已交付，Gate 4 见 PR #2）；
3. `OPEN_DECISIONS.md` — 当前待决项（**先读这个，避免踩已知坑**）；
4. `Contracts/InterfaceContracts.md` §2 — AlarmPlanCommanding 8 条合同（B 侧核心约束）；
5. `Docs/Coordination/A5-B-REVIEW.md` + `B5-A-REVIEW.md` — 双方互审结论与遗留风险；
6. 角色对应：A 看 `Docs/DevPack/devpack_v1.2_file_3.md`，B 看 `file_4.md`。

## 5. 当前进行中的事项（接手点）

| 项 | 状态 | 谁在做 / 下一步 |
|---|---|---|
| ~~CR-001~~（OD-17：PlanRefreshOutcome 同名收敛） | **已实施完成（2026-08-22）** | B 已 Approve，A 已实施：旧类型 deprecated、InterfaceContracts v0.2、OD-17 关闭；CI 全绿 |
| **OD-01**（App 装配） | 未开始；契约前置（CR-001）已清 | macOS 侧集成 PR，需双方 CR；剩余前置为真机证据 |
| **B4 真机矩阵** | Blocked（B 本机无完整 Xcode/真机） | B 解决设备后按 Docs/TestMatrix.md 逐条记录证据 |
| ~~Gate 3~~（Mock Golden Path 端到端） | **双方验收通过（2026-08-22）** | 跨 A/B 的 IntegrationTests 全绿；B 只读复审 Approve，见 HANDOFFS 与 B-GATE3-REVIEW |
| **CR-002 / Gate 4**（设置与数据生命周期） | **实施完成，待最终 B 复审与 CI** | ADR-0008 Accepted、OD-15 关闭；Settings 消费与真实删除集成全绿；见 HANDOFFS、A-GATE4-AUDIT |
| OD-12/14/16 | 真实适配器/视图层缓行 | 各有解除条件，见 OPEN_DECISIONS.md |

## 6. 铁律（违反即返工）

1. **所有权边界**：A 属 = CoreDomain/CalendarCore/PlanningCore/WeatherCore/LifecycleCore/三个 A Feature；
   B 属 = AlarmCore/WakeSessionCore/AudioCore/MotionScenes/DesignSystem/AnalyticsCore/WakeFeature/SettingsFeature；
   公共项 = Package.swift/Contracts/App/Schema。**改对方目录或公共项必须先 CR 并获对方 Approve。**
2. **验证纪律**：没执行过的测试不得写成通过；不凭记忆发明 Apple API（用 Stop rules：无 SDK 证据就不写）。
3. **时间源**：禁止 `Date.now`，一律注入 `ClockProviding`（测试用 FixedClock/ManualClock）。
4. **隐私**：计划标题/内容不进 Analytics；远程分析默认关闭（Consent 门控）。
5. **删除**：部分失败必须如实上报 `.needsAttention`，绝不显示全部成功；系统取消未核对成功前保留全部本地引用。
6. **降级**：天气/日历不可用不影响已排程闹钟；声音素材缺失回退系统默认；Wake Check flag 默认关闭。
7. **best-effort 不得描述为可靠**（如前一晚自动准备的后台刷新）。

## 7. 工程纪律

- **提交身份**：`git -c user.name="<你的GitHub用户名>" -c user.email="<你的GitHub邮箱>" commit -m "..."`（内联，**不改任何 git config**）。
- **分支**：`feature/<角色>-<模块>-<序号>` 开发，ff-only 合 main；跨所有权 PR 需对方审查。
- **提交信息**：公共配置变更（Package.swift/Contracts/CI）必须在提交信息中明确记录。
- **CI**：push/PR 自动跑 `swift-test-macos`（macos-15）；红了先修再合。
- **日志**：结构性变化同步更新 `OPEN_DECISIONS.md` / `HANDOFFS.md` / 相关 README。

## 8. 已知环境坑（节省你的时间）

- **OD-17 同名债务已收敛（CR-001，2026-08-22）**：CoreDomain 旧版 `PlanRefreshOutcome`（五态）与
  `PlanRefreshCoordinating` 已标记 `@available(*, deprecated)`（保留不删，零代码消费方）；实际入口是
  LifecycleCore `PlanRefreshCoordinator.refresh(trigger:) async -> PlanViewState`（七态）。新代码不得引用旧类型。
- **Windows Swift 工具链无 SwiftUI 模块**（`swiftc -typecheck` 实证）：A4 只交付纯 Swift 展示层，
  视图层缓行（OD-16）。不要试图在 Windows 写 SwiftUI。
- **B 本机只有 CommandLineTools**（无 XCTest、SDK mismatch）：本地跑不了测试，用 GitHub Actions 代替。
- **Package.swift 缺省 macOS 部署目标 10.10 会导致 CI 构建失败**（AsyncStream 需 10.15+）：
  已修为 `macOS(.v13)`，不要再降回去。
- **XCTest autoclosure 不支持 await**：断言前把 async 结果提取为局部变量。
- **actor 不能满足同步协议要求**：同步端口（如 SettingsBacking）用 `final class + NSLock + @unchecked Sendable`。
- **git 直连 GitHub 可能被重置**：本机有 WinHTTP 代理 `127.0.0.1:9674`，推送失败时设
  `$env:HTTPS_PROXY='http://127.0.0.1:9674'` 再推（仅当前 shell，不改 config）。

## 9. 你的第一个动作清单

1. 克隆 + 跑通基线测试（§2）；
2. 通读 §4 的六份文档；
3. 在 `OPEN_DECISIONS.md` 找到与你角色相关的开放项（当前开放：OD-01/02/03/07/08/12/13/14/16；OD-09/10/11/15/17 已解除）；
4. 向另一方（或项目协调人）报到，说明你的角色与计划接手的项；
5. 任何改动前先确认所有权归属（§6.1），不确定就问。
