// swift-tools-version:5.10
// 情境闹钟 App｜根聚合包（A0 Foundation）
//
// 设计意图（见 Docs/ADR/ADR-0000-repository-layout-and-toolchain.md）：
// - 单一根 Package.swift 通过 path 聚合 Packages/* 全部模块；
// - 纯 Swift 模块可在任意 Swift 工具链环境构建/测试（Linux/Windows/macOS）；
// - 依赖系统框架的代码在模块内以 #if canImport(...) 隔离，不产生跨平台编译错误；
// - 本文件属于公共依赖配置：后续修改需遵守 AGENTS.md 的跨所有权协调规则。
//
// iOS 26+ 同时由 App target 与根 Package 固定，确保本地 Package 产品可被 iOS App target 消费。
// 使用字符串版本而非新版枚举，保持较旧 PackageDescription 解析器的兼容性。
// 2026-08-21 公共配置变更：macOS 部署目标补为 13（AsyncStream/Concurrency 最低要求；
// 此前缺省 10.10 导致 macOS CI 构建失败；Windows/Linux 无部署目标概念不受影响）。

import PackageDescription

let package = Package(
    name: "SituationAlarm",
    platforms: [.iOS("26.0"), .macOS(.v13)],
    products: [
        .library(name: "CoreDomain", targets: ["CoreDomain"]),
        .library(name: "PlanningCore", targets: ["PlanningCore"]),
        .library(name: "CalendarCore", targets: ["CalendarCore"]),
        .library(name: "WeatherCore", targets: ["WeatherCore"]),
        // A6：计划生命周期与设置服务（ADR-0008；新增模块属公共配置变更，已在 ADR 记录）。
        .library(name: "LifecycleCore", targets: ["LifecycleCore"]),
        .library(name: "AlarmCore", targets: ["AlarmCore"]),
        .library(name: "WakeSessionCore", targets: ["WakeSessionCore"]),
        .library(name: "AudioCore", targets: ["AudioCore"]),
        .library(name: "MotionScenes", targets: ["MotionScenes"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "AnalyticsCore", targets: ["AnalyticsCore"]),
        .library(name: "OnboardingFeature", targets: ["OnboardingFeature"]),
        .library(name: "TomorrowFeature", targets: ["TomorrowFeature"]),
        .library(name: "ConfirmationFeature", targets: ["ConfirmationFeature"]),
        .library(name: "WakeFeature", targets: ["WakeFeature"]),
        .library(name: "SettingsFeature", targets: ["SettingsFeature"]),
        .library(name: "TestSupport", targets: ["TestSupport"]),
    ],
    targets: [
        // ── 领域核心（Owner: A）──────────────────────────────
        .target(
            name: "CoreDomain",
            path: "Packages/CoreDomain/Sources"
        ),

        // ── A 的应用/适配模块 ────────────────────────────────
        .target(
            name: "CalendarCore",
            dependencies: ["CoreDomain"],
            path: "Packages/CalendarCore/Sources"
        ),
        .target(
            name: "PlanningCore",
            dependencies: ["CoreDomain"],
            path: "Packages/PlanningCore/Sources"
        ),
        .target(
            name: "WeatherCore",
            dependencies: ["CoreDomain"],
            path: "Packages/WeatherCore/Sources"
        ),
        // A6：应用层协调器与设置 Store（纯 Swift；依赖方向 Coordinator -> CoreDomain）。
        .target(
            name: "LifecycleCore",
            dependencies: ["CoreDomain", "CalendarCore", "PlanningCore", "WeatherCore"],
            path: "Packages/LifecycleCore/Sources"
        ),

        // ── B 的运行时与体验模块（A0 仅提供骨架占位）────────────
        .target(
            name: "AlarmCore",
            dependencies: ["CoreDomain", "AudioCore"],
            path: "Packages/AlarmCore/Sources"
        ),
        .target(
            name: "WakeSessionCore",
            dependencies: ["CoreDomain"],
            path: "Packages/WakeSessionCore/Sources"
        ),
        .target(
            name: "AudioCore",
            dependencies: ["CoreDomain"],
            path: "Packages/AudioCore/Sources"
        ),
        .target(
            name: "DesignSystem",
            path: "Packages/DesignSystem/Sources"
        ),
        .target(
            name: "MotionScenes",
            dependencies: ["CoreDomain"],
            path: "Packages/MotionScenes/Sources"
        ),
        .target(
            name: "AnalyticsCore",
            dependencies: ["CoreDomain"],
            path: "Packages/AnalyticsCore/Sources"
        ),
        .target(
            name: "WakeFeature",
            dependencies: ["CoreDomain", "AlarmCore", "WakeSessionCore", "MotionScenes", "DesignSystem", "AnalyticsCore"],
            path: "Packages/WakeFeature/Sources"
        ),
        .target(
            name: "SettingsFeature",
            dependencies: ["CoreDomain", "LifecycleCore", "AudioCore", "AnalyticsCore"],
            path: "Packages/SettingsFeature/Sources"
        ),

        // ── A 的 Feature 模块 ────────────────────────────────
        .target(
            name: "OnboardingFeature",
            dependencies: ["CoreDomain"],
            path: "Packages/OnboardingFeature/Sources"
        ),
        // A4：展示层只消费领域 View State；依赖均为 A 属模块（公共配置变更已在 A4 报告记录）。
        .target(
            name: "TomorrowFeature",
            dependencies: ["CoreDomain", "PlanningCore", "WeatherCore", "LifecycleCore"],
            path: "Packages/TomorrowFeature/Sources"
        ),
        .target(
            name: "ConfirmationFeature",
            dependencies: ["CoreDomain", "PlanningCore"],
            path: "Packages/ConfirmationFeature/Sources"
        ),

        // ── 测试支撑与合同测试 ───────────────────────────────
        .target(
            name: "TestSupport",
            dependencies: ["CoreDomain"],
            path: "Packages/TestSupport/Sources"
        ),
        .testTarget(
            name: "CoreDomainTests",
            dependencies: ["CoreDomain", "TestSupport"],
            path: "Packages/CoreDomain/Tests"
        ),
        .testTarget(
            name: "ContractTests",
            dependencies: ["CoreDomain", "AlarmCore", "TestSupport"],
            path: "Tests/ContractTests"
        ),
        // A1：CalendarCore 领域路径测试（纯 Swift，双端可跑）。
        .testTarget(
            name: "CalendarCoreTests",
            dependencies: ["CalendarCore", "CoreDomain", "TestSupport"],
            path: "Tests/CalendarCoreTests"
        ),
        // A2：PlanningCore 时间推导与选择/变更策略测试（纯 Swift，双端可跑）。
        .testTarget(
            name: "PlanningCoreTests",
            dependencies: ["PlanningCore", "CoreDomain", "TestSupport"],
            path: "Tests/PlanningCoreTests"
        ),
        // A3：WeatherCore 建议引擎/场景/缓存测试（纯 Swift，双端可跑）。
        .testTarget(
            name: "WeatherCoreTests",
            dependencies: ["WeatherCore", "CoreDomain", "TestSupport"],
            path: "Tests/WeatherCoreTests"
        ),
        // A6：LifecycleCore 刷新管线/设置 Store/持久化/删除测试（纯 Swift，双端可跑）。
        .testTarget(
            name: "LifecycleCoreTests",
            dependencies: ["LifecycleCore", "CoreDomain", "CalendarCore", "PlanningCore", "WeatherCore", "TestSupport"],
            path: "Tests/LifecycleCoreTests"
        ),
        // A4：三个 A 属 Feature 的展示层测试（纯 Swift，双端可跑；SwiftUI 视图层缓行至 macOS）。
        .testTarget(
            name: "OnboardingFeatureTests",
            dependencies: ["OnboardingFeature", "CoreDomain", "TestSupport"],
            path: "Tests/OnboardingFeatureTests"
        ),
        .testTarget(
            name: "TomorrowFeatureTests",
            dependencies: ["TomorrowFeature", "LifecycleCore", "PlanningCore", "WeatherCore", "CoreDomain", "TestSupport"],
            path: "Tests/TomorrowFeatureTests"
        ),
        .testTarget(
            name: "ConfirmationFeatureTests",
            dependencies: ["ConfirmationFeature", "CoreDomain", "PlanningCore", "TestSupport"],
            path: "Tests/ConfirmationFeatureTests"
        ),
        .testTarget(
            name: "AlarmCoreTests",
            dependencies: ["AlarmCore", "CoreDomain", "TestSupport"],
            path: "Tests/AlarmCoreTests"
        ),
        .testTarget(
            name: "WakeSessionCoreTests",
            dependencies: ["WakeSessionCore", "CoreDomain", "TestSupport"],
            path: "Tests/WakeSessionCoreTests"
        ),
        .testTarget(
            name: "AudioCoreTests",
            dependencies: ["AudioCore", "CoreDomain"],
            path: "Tests/AudioCoreTests"
        ),
        .testTarget(
            name: "MotionScenesTests",
            dependencies: ["MotionScenes", "CoreDomain"],
            path: "Tests/MotionScenesTests"
        ),
        .testTarget(
            name: "DesignSystemTests",
            dependencies: ["DesignSystem"],
            path: "Tests/DesignSystemTests"
        ),
        .testTarget(
            name: "AnalyticsCoreTests",
            dependencies: ["AnalyticsCore", "CoreDomain"],
            path: "Tests/AnalyticsCoreTests"
        ),
        .testTarget(
            name: "WakeFeatureTests",
            dependencies: ["WakeFeature", "WakeSessionCore", "AlarmCore", "AnalyticsCore", "CoreDomain", "TestSupport"],
            path: "Tests/WakeFeatureTests"
        ),
        .testTarget(
            name: "SettingsFeatureTests",
            dependencies: ["SettingsFeature", "AnalyticsCore", "AudioCore", "CoreDomain"],
            path: "Tests/SettingsFeatureTests"
        ),
        // Gate 3：A/B Mock Golden Path 跨模块集成测试（双方所有权；仅使用 Fake/InMemory/NoOp）。
        .testTarget(
            name: "IntegrationTests",
            dependencies: [
                "AnalyticsCore",
                "CoreDomain",
                "LifecycleCore",
                "TomorrowFeature",
                "ConfirmationFeature",
                "WeatherCore",
                "WakeSessionCore",
                "WakeFeature",
                "MotionScenes",
                "TestSupport",
            ],
            path: "Tests/IntegrationTests"
        ),
    ]
)
