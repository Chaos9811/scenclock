# ADR-0000：仓库布局、聚合包与工具链策略

- 状态：**Accepted**（A0 基座决策，Owner：开发者 A）
- 日期：2026-08-17

## 背景

双人分布式开发需要在无 macOS 环境时也能推进纯 Swift 工作；AGENTS.md §7 给出目录所有权；
当前开发环境为 Windows（无 Xcode/Swift 工具链）。

## 决策

1. 根目录单一 `Package.swift` 以 path 方式聚合 `Packages/*` 全部 16 个模块；
   每个模块源码位于 `Packages/<Module>/Sources/`，可并行修改、边界清晰。
2. CoreDomain / PlanningCore / TestSupport 等保持纯 Swift，任意工具链可 `swift build/test`。
3. 系统框架（EventKit/WeatherKit/AlarmKit/SwiftUI）代码一律 `#if canImport(...)` 隔离；
   A0 阶段不实现生产适配器（由 A1/A3/B1 交付）。
4. Xcode workspace 与 App target 在 macOS 环境经集成 PR 装配（B3/B4）；
   iOS 26+ 平台声明由 App target 固定，根 Package.swift 不写 platforms
   （避免引用可能不存在的 SwiftPM 平台枚举——不凭记忆发明 API）。
5. 文件名与目录名一律 ASCII（Docs 内文档标题可含中文），规避跨平台编码问题。

## 备选与否决理由

- 每模块独立 Package.swift + 多包 workspace：SwiftPM 多包协作支持有限，增加 B 的装配负担。
- 直接在无工具链环境伪造构建结果：违反验证纪律，否决。

## 影响

- `Package.swift` 属公共依赖配置：修改须遵守 AGENTS.md 跨所有权协调规则。
- 合同测试位于 `Tests/ContractTests/`（A 维护基准），B1 真实实现接入同一套件。
