# Gate 5 Test Matrix — B Alarm/Wake

最后更新：2026-08-25

最新 main：`2cd0b9168d80925939e398ab296e4a2609ee60a7`（PR #5 merge commit）

分支：`feature/B-gate5-app-alarmkit-integration-001`

PR #3 合并基线：276 executed / 0 failures / 5 skipped；GitHub macOS CI run #17 success。
以下严格区分纯 Swift、SDK-only build、可启动 Simulator 与真机证据。

## Toolchain and SDK verification

| 场景 | 状态 | 证据/备注 |
|---|---|---|
| 远端 main SHA | Pass | PR #5 合并 commit = `2cd0b916…` |
| 工作分支 | Pass | `feature/B-gate5-app-alarmkit-integration-001` 已用普通 merge 合入精确新 main；未 rebase/force-push，也未修改 A 分支 |
| Xcode / Swift | Pass | Xcode 26.6（17F113）；Swift 6.3.3；developer dir = `/Applications/Xcode.app/Contents/Developer` |
| iPhoneOS / Simulator SDK | Pass | iPhoneOS 26.5 与 iPhoneSimulator 26.5 路径均由 `xcrun` 返回 |
| AlarmKit declaration inspection | Pass（声明取证） | 读取真实 iPhoneOS26.5 SDK 的 335 行 AlarmKit interface；同时核对 AppIntents/ActivityKit 相关声明 |
| usage-description | Pass（配置/产物） | `NSAlarmKitUsageDescription`、`NSCalendarsFullAccessUsageDescription`、`NSLocationWhenInUseUsageDescription` 均为非空；源码 plist 与 unsigned Debug/Release 产物已核对 |
| entitlement / capability / signing | Blocked | 官方文档未列额外 AlarmKit entitlement，仓库不猜测；本机 0 signing identity、无受信任真机，实际 provisioning 未验证 |
| Simulator runtime / device discovery | Blocked | iOS 26.5 build `23F77` 已安装，本机 metadata 存在 iPhone 17 Pro；当前 Codex 进程的 CoreSimulatorService connection invalid / simdiskimaged 不响应，`simctl` 无法枚举或附着设备，不把历史 boot metadata 当作当前运行证据 |

## Automated verification

| 场景 | 状态 | 证据/备注 |
|---|---|---|
| `swift test --disable-sandbox` | Pass | Xcode 26.6 工具链：318 executed / 0 failures / 5 skipped；包含 A 的 Provider/PlanRefresh 与 B 的 alarm/recovery/Stop inbox/幂等测试 |
| `swift build -c release` | Pass | Xcode 26.6 工具链，Build complete |
| Package iOS 平台 | Pass | `Package.swift` = iOS 26.0 + macOS 13；本地 products 被 App target 成功消费 |
| project / shared scheme | Pass（结构/build） | `project.pbxproj` lint 与 `xcodebuild -list -project ScenClock.xcodeproj` 通过；shared scheme 的 `ScenClockTests` Testables 非空 |
| iOS XCTest target | Test build Pass / execution Not run | 11 个 AlarmKit Adapter + 8 个 AppContainer integration cases 已由本次 `build-for-testing` 编译并链接；指定 iPhone 17 Pro / iOS 26.5 的 `test-without-building` 因 CoreSimulator XPC 无可用 destination 退出 70，实际 executed = 0 |
| iOS AlarmKit Adapter 合同源码 | Pass（SDK build）/ execution Not run | iPhoneSimulator 26.5 arm64 与 iPhoneOS 26.5 arm64 编译真实 Adapter；11 个 contract cases 覆盖授权、ID、schedule/cancel/query、单一次操作与声音回退；XCTest 尚未运行 |
| CR-006 Stop inbox 聚焦测试 | Pass（22 tests） | store 8 + coordinator/deletion 10 + WakeSession resolver 4；新增 reconcile 不一致仍安全 drain 但不报告完成，以及 WakeSession 首次读/解码失败后同实例修复重试；继续覆盖 v0/v1、稳定 ID、唯一解析、重启/租约、幂等、删除和最小隐私字段 |
| iPhoneSimulator Debug generic build | Pass / runtime Not run | CR-006 实现后的源码在 `generic/platform=iOS Simulator` 完成 Debug 双架构 build；generic build 不等于 Simulator 安装/启动 |
| iPhoneOS Release generic no-signing build | Pass / device Not run | CR-006 实现后的源码在 `generic/platform=iOS` 完成 Release arm64、`CODE_SIGNING_ALLOWED=NO` build；未连接真机 |
| 指定可启动 Simulator destination | Blocked / Not run | `simctl list/install/launch` 均因 CoreSimulatorService connection invalid / Connection refused 失败；App 未安装、未启动，generic build 不描述为 App run |
| `git diff --check` | Pass | 无 whitespace error（最终上传前再次执行） |
| GitHub macOS CI | 以 PR 最新 head 为准 | run #22 只对应旧 head `bd8db66c…`；本次推送后必须以 PR Checks 的最新精确 head 全绿为合并闸门，run 链接记录在 PR/任务报告，不在纯文档变更中追逐写死编号 |

## App composition

| 场景 | 状态 | 说明 |
|---|---|---|
| 最小 iOS 26+ App target/project/scheme | Pass（SDK build） | 中性开发 Bundle ID；无 Team ID/证书/密钥/真实账户配置 |
| 生命周期顺序 | Pass（SwiftPM + iOS test build）/ iOS execution Not run | `ApplicationLifecycleCoordinator` 严格执行 alarm reconcile → Stop inbox drain → PlanRefresh；不一致报告仍允许安全 drain，但最终 `alarmReconcileSucceeded = false`，且 PlanRefresh 继续执行 |
| A PlanRefreshCoordinator 装配 | Pass（build）/ runtime Not run | `AppContainer` 复用真实 EventKit/WeatherKit Provider、A 的设置/偏好存储与唯一 PlanRefreshCoordinator；未复制 A 业务逻辑 |
| 启动权限边界 | Tests built / runtime Not run | 8 个 iOS integration cases 覆盖冷启动请求计数为 0、显式日历/位置允许拒绝、固定城市 0 次定位请求、reconcile-first、reconcile mismatch 最终失败、监听单例及六类触发映射；因 CoreSimulator XPC 阻塞尚未执行 |
| 授权/偏好动作后刷新 | Test build Pass / execution Not run | A review `5007821573` 的 P2 已修复：日历授权、固定城市、当前位置成功后各 `.preferencesChanged` 一次；拒绝路径 0 次；`.userInitiated` / `.preferencesChanged` 不再被丢弃，App 依赖图没有 Alarm schedule/cancel 入口 |
| Alarm/Wake 持久化 | Pass（安全子集） | 新增独立 `alarm-stop-inbox-v1.json`；既有 Alarm/Wake Snapshot 字段不变，未创建共享 SwiftData Schema |
| 当前系统调度器 | Compiled / behavior Not run | iOS 装配 `AlarmKitSystemScheduler`；首次确认才请求权限；启动只 reconcile，不创建闹钟 |
| Wake Check 第二闹钟 | Pass（flag 语义） | 默认关闭；真实第二闹钟未实现、未验证 |

## AlarmCore / permission / persistence focus

| 场景 | 纯 Swift状态 | AlarmKit/真机状态 | 说明 |
|---|---|---|---|
| 未正式确认不请求权限 | Pass | Compiled / Not run | 权限只从 `confirmAndSchedule` 进入；真实系统提示未验证 |
| 首次确认请求权限 | Pass | Compiled / Not run | `notDetermined -> requestAuthorization` 合同已测，SDK Adapter 已编译 |
| 用户拒绝，不生成 Receipt | Pass | Blocked | schedule call count = 0 |
| 设置返回后重读/重试 | Pass | Blocked | 先 reconcile，复用同 commandID；真实设置页/前台返回未运行 |
| unsupported/denied 不生成成功 Receipt | Pass | Compiled / Not run | Adapter 映射 typed state/error；系统行为待运行 |
| schedule 成功 + 本地持久化成功 | Pass（Fake） | Compiled / Not run | Adapter 返回 AlarmKit `Alarm.id` 的 UUID；真实 ID 待运行 |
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
| daily Snooze 9 分钟 / important-day Open App 二选一 | SDK contract Pass；系统行为 Blocked / Not run |
| 自定义声音成功、缺失与 systemDefault 回退 | Blocked / Not run |
| Wake Check 第二闹钟共存、取消、恢复 | Blocked / Not run |
| 删除未来闹钟后的系统核对 | Blocked / Not run |

## Gate status

- PR #3 已由 A Approve、CI run #17 全绿并合入 main；这只代表纯 Swift 安全子集合入。
- CR-003 最小公共集成边界已由 A review `5000111385` 正式批准。
- A review `5001652402` 已接受 daily Snooze = 9 分钟产品规则；配置/合同测试通过不等于真机 Snooze 已验证。
- CR-004 最小协调边界已由 A review `5002834075` 批准；CR-006 最小 Schema/查询边界已由
  A review `5008851756` 批准。PR #4 已实施独立 Stop inbox v1、稳定 ID、唯一 Receipt/WakeSession
  解析、reconcile 后 drain、重启恢复、幂等、删除 participant 和隐私测试；未修改 Contracts、
  既有 Alarm/Wake Snapshot、App Group、capability 或 entitlement。
- 自定义 Stop Intent 仍 feature-disabled；Simulator/真机证明 Intent 共享容器和系统 Stop 独立行为前，
  不把 CR-004 的真实系统闭环描述为完成。
- 本分支已完成真实 AlarmKit Adapter 的可注入 client 与 iOS 测试 target；系统行为仍等待
  Simulator/真机运行。
- PR #5 已由 B review `5004680276` Approve，并合入 main `2cd0b916…`；CR-005 最小
  App/Configuration 集成边界已批准，正在 PR #4 实施。
- A review `5010198579` 的 P1/P2 已在 B 分支修复并等待精确新 head CI/A 复核：reconcile mismatch
  不再被 Stop drain completion 隐藏；WakeSession 首次读/解码失败不再缓存空快照，保留同 eventID/
  commandID 的后续自愈重试。
- **Gate 5：Blocked / 未通过。** Stop inbox 的纯 Swift安全子集已通过；iOS XCTest 实际执行、
  Simulator 安装/启动与权限行为、签名/真机矩阵和 Stop/WakeSession 真实系统闭环仍须取得证据。

## Gate 5 A-side EventKit / WeatherKit（2026-08-24）

PR #5 原 head `0c9edbabeff0b98bcf5eda625e9e93967cef8161`，已合入
`main` = `2cd0b9168d80925939e398ab296e4a2609ee60a7`。

| 场景 | 自动化状态 | 系统状态 | 说明 |
|---|---|---|---|
| EventKit Provider Full Access/来源/occurrence/错误合同 | Pass（7 tests） | Not run | client fake 复用真实 Provider 外壳；B 已在 iPhoneSimulator/iPhoneOS 26.5 完成 Live client Swift 6 条件编译 |
| EventKit change stream / source vanished | Pass（含于 7 tests） | Not run | 框架中性事件已覆盖；系统通知待 Simulator/真机 |
| WeatherKit hourly 字段/条件码/错误合同 | Pass（8 tests） | Not run | injected Clock；原生错误不越界；显式权限入口与普通刷新隔离 |
| 固定城市 | Pass（边界/映射） | Not run | iOS 26 `MKGeocodingRequest`；不得弹位置权限 |
| 当前定位 | Pass（偏好/权限路由） | Not run | 首次 When-In-Use 仅来自显式动作；普通刷新不弹框；不后台运行/不保存轨迹 |
| Provider → PlanRefresh 生命周期 | Pass（2 tests） | Not run | 建议进入唯一协调器；appLaunch + 当前定位不请求权限；依赖图无 Alarm command |
| Windows Swift build/test | Blocked | — | 当前桌面会话未检测到 Swift 可执行文件，不伪报执行 |
| GitHub macOS SwiftPM CI | Pass | — | PR #5 run #27，head `0c9edba…`：293 executed / 0 failures / 5 skipped；PR #4 新 head 仍须全绿 |
| iOS 26 SDK 条件编译 | Pass | Not run | B review `5004680276`：两个 Live client 在 iPhoneSimulator/iPhoneOS 26.5 Swift 6 编译通过；不等于系统行为通过 |
| Simulator/真机 EventKit/WeatherKit | Blocked | Not run | 权限、区域可用性、变化通知、前后台与重启均待证据 |
