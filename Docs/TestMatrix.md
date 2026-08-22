# Gate 5 Test Matrix — B Alarm/Wake

最后更新：2026-08-22

最新 main：`10215c2fb21f1af137b6fd9deed7a314c341e14e`（PR #3 merge commit）

分支：`feature/B-gate5-app-alarmkit-integration-001`

PR #3 合并基线：276 executed / 0 failures / 5 skipped；GitHub macOS CI run #17 success。
以下严格区分纯 Swift、SDK-only build、可启动 Simulator 与真机证据。

## Toolchain and SDK verification

| 场景 | 状态 | 证据/备注 |
|---|---|---|
| 远端 main SHA | Pass | PR #3 合并 commit = `10215c2f…` |
| 工作分支 | Pass | 从该 SHA 创建 `feature/B-gate5-app-alarmkit-integration-001`；未继续 PR #3/A 分支 |
| Xcode / Swift | Pass | Xcode 26.6（17F113）；Swift 6.3.3；developer dir = `/Applications/Xcode.app/Contents/Developer` |
| iPhoneOS / Simulator SDK | Pass | iPhoneOS 26.5 与 iPhoneSimulator 26.5 路径均由 `xcrun` 返回 |
| AlarmKit declaration inspection | Pass（声明取证） | 读取真实 iPhoneOS26.5 SDK 的 335 行 AlarmKit interface；同时核对 AppIntents/ActivityKit 相关声明 |
| usage-description | Pass（配置/产物） | Apple 官方要求非空 `NSAlarmKitUsageDescription`；源码 Info.plist 与 Debug/Release 产物均已核对 |
| entitlement / capability / signing | Blocked | 官方文档未列额外 AlarmKit entitlement，仓库不猜测；本机 0 signing identity、无受信任真机，实际 provisioning 未验证 |
| Simulator runtime / device discovery | Blocked | 未安装/挂载 iOS 26 runtime；Codex 会话无法访问 CoreSimulator/CoreDevice XPC；没有可报告的 Simulator destination 或目标 iPhone |

## Automated verification

| 场景 | 状态 | 证据/备注 |
|---|---|---|
| `swift test` | Pass | Xcode 26.6 工具链：276 executed / 0 failures / 5 skipped |
| `swift build -c release` | Pass | Xcode 26.6 工具链，Build complete |
| Package iOS 平台 | Pass | `Package.swift` = iOS 26.0 + macOS 13；本地 products 被 App target 成功消费 |
| project / shared scheme | Pass | `xcodebuild -list -project ScenClock.xcodeproj` 列出 ScenClock target/scheme 与全部 package schemes |
| workspace 文件 | Blocked（当前会话） | XML lint 通过；当前沙箱中的 `xcodebuild -workspace` 无法识别 bundle，需在正常 Xcode 会话复核 |
| iPhoneSimulator Debug SDK-only build | Pass | `ScenClock.app` 编译/链接成功，`BUILD SUCCEEDED`；未启动 Simulator |
| iPhoneSimulator Release SDK-only build | Pass | production configuration 编译/链接成功；usage key 与中性 bundle ID 在产物中存在 |
| 指定可启动 Simulator destination | Blocked / Not run | 无 Simulator runtime，不得把 generic SDK build 描述为 run |
| `git diff --check` | Pass | 无 whitespace error（最终上传前再次执行） |
| GitHub macOS CI | Pending | 新分支推送并创建 Draft PR 后，以精确最新 head Checks 为准，不在纯文档变更中追逐写死 run 编号 |

## App composition

| 场景 | 状态 | 说明 |
|---|---|---|
| 最小 iOS 26+ App target/project/scheme | Pass（SDK build） | 中性开发 Bundle ID；无 Team ID/证书/密钥/真实账户配置 |
| 生命周期顺序 | Pass（既有测试 + 装配审查） | `ApplicationLifecycleCoordinator` 先 reconcile，再 PlanRefresh；reconcile 失败不阻塞 refresh |
| A PlanRefreshCoordinator 装配 | Blocked（依赖） | 保留具体类型的 DI 入口；A 的 EventKit/WeatherKit Adapter 未交付，不复制实现 |
| Alarm/Wake 持久化 | Pass（安全子集） | 继续 B 分域 JSON；未创建共享 SwiftData Schema |
| 当前系统调度器 | Safe fallback | 明确注入 `UnsupportedAlarmSystemScheduler`，不会伪造系统 ID、闹钟或 Receipt |
| Wake Check 第二闹钟 | Pass（flag 语义） | 默认关闭；真实第二闹钟未实现、未验证 |

## AlarmCore / permission / persistence focus

| 场景 | 纯 Swift状态 | AlarmKit/真机状态 | 说明 |
|---|---|---|---|
| 未正式确认不请求权限 | Pass | Blocked | 权限只从 `confirmAndSchedule` 进入；真实系统提示未验证 |
| 首次确认请求权限 | Pass | Blocked | `notDetermined -> requestAuthorization` 合同已测 |
| 用户拒绝，不生成 Receipt | Pass | Blocked | schedule call count = 0 |
| 设置返回后重读/重试 | Pass | Blocked | 先 reconcile，复用同 commandID；真实设置页/前台返回未运行 |
| unsupported/denied 不生成成功 Receipt | Pass | Blocked | App 当前安全注入 Unsupported adapter |
| schedule 成功 + 本地持久化成功 | Pass（Fake） | Blocked | 真实 AlarmKit ID 待设备 |
| 持久化失败 + 补偿取消成功 | Pass（Fake） | Blocked | 同 commandID 可安全重试 |
| 持久化失败 + 补偿取消失败 | Pass（Fake） | Blocked | orphan 持久化；重启后阻断盲目重试 |
| recovery record 清理失败 | Pass（公开行为测试） | Blocked | 映射 `alarmPersistenceFailed`；记录保留、reconcile 不一致、schedule count = 0 |
| JSON App 重启恢复 | Pass | Blocked | durable Receipt 不重复创建 Fake 系统闹钟 |
| local 有 / system 无 | Pass | Blocked | stale Receipt -> `alarmSystemMismatch` |
| local 无 / system 有 | Pass | Blocked | `systemAlarmIDsMissingLocally` |
| local / system 都有 | Pass | Blocked | 一致后同 commandID 返回原 Receipt |
| local / system 都无 | Pass | Blocked | 一致，可在正式确认后排程 |
| 未 reconcile 前盲目排程 | Pass | Blocked | 不一致即阻断 |
| 自定义声音缺失回退 | Pass（纯目录合同） | Blocked | `.named` 的真实失败分类与回退事务未在设备验证 |

## Real-device matrix

真机证据必须包含设备型号、iOS/Xcode/SDK 版本、时间、步骤、真实 AlarmKit ID、系统结果、
本地状态、截图/日志位置及失败恢复。不得记录 UDID。当前无可用目标设备，全部为 **Blocked / Not run**。

| 场景 | 状态 |
|---|---|
| 首次正式确认授权、拒绝、打开设置、回前台恢复 | Blocked / Not run |
| 一次性主闹钟排程、真实 ID、本地 scheduled | Blocked / Not run |
| 重复 commandID / 新 commandID | Blocked / Not run |
| 排程、取消、响铃、停止 | Blocked / Not run |
| 前台、后台、强杀、重启恢复 | Blocked / Not run |
| local/system 四种组合 reconcile | Blocked / Not run |
| 静音、专注、低电量、时区变化 | Blocked / Not run |
| daily Snooze / important-day Open App 二选一 | Blocked / Not run |
| 自定义声音成功、缺失与 systemDefault 回退 | Blocked / Not run |
| Wake Check 第二闹钟共存、取消、恢复 | Blocked / Not run |
| 删除未来闹钟后的系统核对 | Blocked / Not run |

## Gate status

- PR #3 已由 A Approve、CI run #17 全绿并合入 main；这只代表纯 Swift 安全子集合入。
- CR-003 最小公共集成边界已由 A review `5000111385` 正式批准。
- 本分支已完成当前环境可安全验证的 App/project/config 子集；真实 AlarmKit Adapter 仍按 Stop Rule
  等待可启动 Simulator 后实施。
- **Gate 5：Blocked / 未通过。** Simulator run、真实 Adapter、签名/真机矩阵和 A 侧
  EventKit/WeatherKit Adapter 仍未完成。
