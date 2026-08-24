# AlarmKit Capability Spike（Gate 5 真实 SDK 更新）

日期：2026-08-23

执行环境：MacBook Air（Apple Silicon）、macOS 26.6.2（25G83）

结论：**真实 iPhoneOS/iPhoneSimulator SDK 声明、iOS 26.5 runtime 安装/手动启动和真实
AlarmKit Adapter 编译已验证；Simulator App 自动运行、签名和真机可靠性仍 Blocked。**

## Toolchain evidence

- `xcode-select -p`：`/Applications/Xcode.app/Contents/Developer`。
- Xcode：26.6（build 17F113）。
- Swift：Apple Swift 6.3.3（swiftlang-6.3.3.1.3）。
- iPhoneOS SDK：
  `/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS26.5.sdk`。
- iPhoneSimulator SDK：
  `/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator26.5.sdk`。
- `xcodebuild -showsdks`：iOS 26.5 与 iOS Simulator 26.5 均可见。
- 本机无有效代码签名 identity；未发现已连接且受信任的目标 iPhone。
- 已安装 iOS 26.5 Simulator runtime（build `23F77`，约 19 GB），本机 metadata 存在
  iPhone 17 Pro；历史 boot metadata 不作为本轮当前运行证据。
- Codex 会话仍无法连接 CoreSimulator/CoreDevice XPC；本轮 `xcodebuild test` 指定 iPhone 17 Pro /
  iOS 26.5 时退出 70，`simctl` list/install/launch 均失败，因此不能枚举可用 destination、
  安装 App、启动 App 或抓取 Simulator UI；不得把手动 boot 描述成 App run。

## Installed AlarmKit declaration evidence

已直接读取真实 iPhoneOS SDK 的 335 行 Swift interface：

```text
/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/
iPhoneOS26.5.sdk/System/Library/Frameworks/AlarmKit.framework/Modules/
AlarmKit.swiftmodule/arm64e-apple-ios.swiftinterface
```

接口元数据：Swift 6.3.2，target `arm64e-apple-ios26.5`，AlarmKit user module
`2303.5.3`。已直接核对：

- 授权：`AlarmManager.authorizationState`、`requestAuthorization()`、
  `authorizationUpdates`；状态为 `notDetermined / denied / authorized`。
- 排程：`schedule(id:configuration:) async throws -> Alarm`；调用方提供 UUID，返回 `Alarm.id`。
- 配置：`AlarmConfiguration.alarm(schedule:attributes:stopIntent:secondaryIntent:sound:)`。
- 时间：`Alarm.Schedule.fixed(Date)` 或 `relative(Time, recurrence)`。
- 系统事实：`AlarmManager.alarms`（throws）、`alarmUpdates`；Alarm 状态包含
  `scheduled / countdown / paused / alerting`。
- 取消/停止：`cancel(id:)` 与 `stop(id:)` 均为 throwing API，另有 pause/resume/countdown。
- 次操作：Alert 只有一个可选 `secondaryButton` 与 behavior；配置只接受一个
  `secondaryIntent`，不能同时假设 Open 和 Snooze 可见。
- 声音：`ActivityKit.AlertConfiguration.AlertSound.default/named(String)`。
- iOS 26.1 新增不带 `stopButton` 的 Alert initializer；带 stopButton 的旧 initializer 已 deprecated。
- AppIntents：自定义 AlarmKit 按钮要求 `LiveActivityIntent`；iOS 26 前台模式通过
  `supportedModes` 表达。

## Authorization, entitlement and signing evidence

- Apple 官方 [Scheduling an alarm with AlarmKit](https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit)
  与 [NSAlarmKitUsageDescription](https://developer.apple.com/documentation/BundleResources/Information-Property-List/NSAlarmKitUsageDescription)
  明确要求 App Info.plist 包含非空 `NSAlarmKitUsageDescription`；缺失或空值时不能排程。
- Apple 官方 [WWDC25 session 230](https://developer.apple.com/videos/play/wwdc2025/230/)
  明确授权可在首次排程时由系统请求，也可调用 `requestAuthorization()` 手动请求；本项目按冻结规则
  只在用户正式确认时请求。
- 上述官方资料没有列出额外 AlarmKit entitlement。仓库因此不添加
  `com.apple.developer.alarmkit` 或 Critical Alerts entitlement，也不根据论坛内容猜测。
- `Configuration/Info.plist` 已加入经过官方文档确认的 usage description；生成 App 中已核对该 key
  与中性开发 Bundle ID。
- 本机无签名 identity/受信任真机，实际 capability、provisioning profile 与设备签名结果仍 Blocked。

## Safe implementation completed

- 创建最小 iOS 26+ `ScenClock` App target、Xcode project、workspace 与共享 scheme。
- 根 Swift Package 增加 iOS 26.0 平台，macOS 13 基线不变。
- AppContainer 装配现有 `AlarmPlanCoordinator` 与 `ApplicationLifecycleCoordinator`；CR-006 后生命周期
  保持 alarm reconcile → Stop inbox drain → PlanRefresh，失败隔离且不会从 drain 调用 Alarm 排程/取消。
- PR #5 已合入 main；AppContainer 现装配 A 的真实 EventKit/WeatherKit Provider、设置服务、
  偏好持久化与唯一 `PlanRefreshCoordinator`，未复制或修改 A 的 Provider/计划业务逻辑。
- iOS App 已装配 `AlarmKitSystemScheduler`。只有该 Adapter 文件导入 AlarmKit/AppIntents；框架类型
  不离开 AlarmCore。实现覆盖授权映射、固定时间排程、真实 UUID、取消幂等与系统 ID 查询。
- daily 使用唯一 Snooze countdown 次操作；important-day 使用唯一 Open App `LiveActivityIntent`；
  iOS 26.0/26.1 Alert initializer 均按真实 SDK availability 编译。
- 当前未交付自定义声音资源，所有自定义预设在排程前安全回退 system default 并如实标记 Receipt；
  `.named` 资源成功路径仍等待实际音频素材与真机验证。
- Alarm/Wake 持久化继续使用 B 分域 JSON；A review `5008851756` 批准后新增独立
  `alarm-stop-inbox-v1.json`，不修改既有 Alarm/Wake Snapshot，也未创建共享 SwiftData Schema。
- Wake Check 第二闹钟继续默认关闭。
- `xcodebuild` 的 iPhoneSimulator 26.5 Debug 双架构 build 与 iPhoneOS 26.5 Release arm64 build
  均成功，真实 Adapter/AppIntent 已参与编译。该结果不代表 App 已在 Simulator 或真机运行。

## Still blocked / not verified

- 从当前 Codex 会话附着已启动的 Simulator destination，安装并运行 App、抓取 UI/日志。
- 在 Simulator 执行授权、排程、取消、reconcile 与 App 重启路径；Simulator 不能证明的行为继续转真机。
- 设备授权、排程、真实 AlarmKit ID、取消、停止、响铃与 App 前台恢复。
- provisioning/capability、签名、付费账户要求。
- 自定义声音文件格式/时长与失败后回退事务。
- daily Snooze 与 important-day Open App 的真实 Intent 行为。
- 强杀、重启、静音、专注、低电量、时区变化。
- 第二 AlarmKit 闹钟 Wake Check 的共存、取消和可靠性。

## Product impact and stop decision

- 仅 `Packages/AlarmCore/Sources/AlarmKitSystemScheduler.swift` 导入 AlarmKit/AppIntents；Adapter 已编译，
  系统行为仍未宣称通过。
- Simulator build 成功不等于 Simulator run，更不等于真机可靠性。
- 任何 unsupported/denied 路径都不会生成成功 Receipt。
- Gate 5 与 Release Gate 均不得标记为通过。

## Reproduction commands

```bash
xcode-select -p
xcodebuild -version
swift --version
xcrun --sdk iphoneos --show-sdk-path
xcrun --sdk iphonesimulator --show-sdk-path
xcodebuild -showsdks
xcrun simctl list runtimes
xcrun simctl list devices available
security find-identity -v -p codesigning
sed -n '1,360p' <AlarmKit.swiftinterface>
xcodebuild -list -project ScenClock.xcodeproj
xcodebuild -project ScenClock.xcodeproj -scheme ScenClock -sdk iphonesimulator build
```
