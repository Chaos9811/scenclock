# 情境闹钟 App（Situation Alarm）

日程驱动的起床助手：`明天第一项重要承诺 -> 明早计划 -> 用户确认 -> AlarmKit 本地排程 -> 可靠响铃 -> 一次清醒确认 -> 开始行动`。

- 平台：iPhone，iOS 26+ 优先（SwiftUI + AlarmKit + Liquid Glass）
- 协作规范：根目录 [AGENTS.md](AGENTS.md)（事实源优先级、非谈判约束、所有权、Stop Rules）
- 产品基线：[Docs/PRD/PRD_v1.0_iOS_product_baseline.docx](Docs/PRD/PRD_v1.0_iOS_product_baseline.docx)
- 开发包归档：`Docs/DevPack/`（v1.2：AGENTS / CHANGELOG / 开发者 A / 开发者 B 提示词）
- 交接关口：[Docs/Coordination/HANDOFFS.md](Docs/Coordination/HANDOFFS.md)
- 未决事项：[OPEN_DECISIONS.md](OPEN_DECISIONS.md)

## 仓库布局

```text
App/                 # Xcode App target 装配（macOS 侧，集成 PR 中处理；Owner: B）
Packages/            # 16 个 Swift 模块（所有权见 AGENTS.md §13）
Contracts/           # 已冻结契约（Owner: A，变更走 CR）
Docs/ADR/            # 架构决策记录
Docs/PRD/            # 产品文档
Docs/Coordination/   # 双人协调：HANDOFFS、CR
Docs/Spike/          # B 的 SDK 能力调查
Configuration/       # 构建/签名配置（仅集成 PR 修改）
Tests/ContractTests/ # Plan-to-Alarm 合同测试（约束 B 的真实实现）
```

根目录 `Package.swift` 用 path 方式聚合 `Packages/*` 全部模块，使纯 Swift 模块（CoreDomain、PlanningCore、TestSupport 等）可在任意装有 Swift 工具链的环境中 `swift build` / `swift test`；系统框架（EventKit / WeatherKit / AlarmKit / SwiftUI）相关代码一律以 `#if canImport(...)` 隔离。Xcode workspace 与 App target 的装配在 macOS 环境经集成 PR 完成（见 ADR-0000）。

## 常用命令（需 Swift 工具链）

```bash
swift build          # 构建全部纯 Swift 目标
swift test           # CoreDomainTests + ContractTests
```

> 当前 A0 提交在无 Swift 工具链的 Windows 环境完成：代码与测试已编写但**未执行**，
> 复现命令与待验证清单见 A0 最终报告与 OPEN_DECISIONS.md。未执行的测试不得声称通过。

## 依赖方向（强制）

```text
System Frameworks -> Adapters -> Application/Coordinators -> Core Domain <- Features/UI
```

CoreDomain 不依赖 SwiftUI / SwiftData / EventKit / WeatherKit / AlarmKit；
EventKit 类型不出 CalendarCore、WeatherKit 类型不出 WeatherCore、只有 AlarmCore 调用 AlarmKit。
