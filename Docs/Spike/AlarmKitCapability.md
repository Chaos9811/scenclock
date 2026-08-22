# AlarmKit Capability Spike（Gate 5 真实 SDK 更新）

日期：2026-08-22

执行环境：MacBook Air（Apple Silicon）、macOS 26.6.2（25G83）

结论：**真实 iPhoneOS/iPhoneSimulator SDK 声明与 SDK-only App 编译已验证；可启动的
Simulator runtime、真实 AlarmKit Adapter、签名和真机可靠性仍 Blocked。**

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
- 当前没有已安装/挂载的 iOS 26 Simulator runtime。Codex 会话无法连接
  CoreSimulator/CoreDevice XPC，因此 device discovery、boot、launch 均未执行。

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
- AppContainer 只装配现有 `AlarmPlanCoordinator` 与 `ApplicationLifecycleCoordinator`；
  生命周期保持 reconcile 先于 PlanRefresh，且两者失败隔离。
- A 的 EventKit/WeatherKit Adapter 尚未交付，`PlanRefreshCoordinator` 仅保留依赖注入边界，
  未复制 A 的 Provider 或业务逻辑。
- 当前 App 明确注入 `UnsupportedAlarmSystemScheduler`：不会排程、取消或伪造系统闹钟/Receipt。
- Alarm/Wake 持久化继续使用 B 分域 JSON；未创建共享 SwiftData Schema。
- Wake Check 第二闹钟继续默认关闭。
- `xcodebuild -project ScenClock.xcodeproj -scheme ScenClock -sdk iphonesimulator` 的 Debug 与
  Release SDK-only build 均成功。该结果证明 iOS 编译，不代表 Simulator 已启动或设备行为已验证。

## Still blocked / not verified

- 安装并启动 iOS 26 Simulator runtime，指定真实 Simulator destination 运行 App。
- 实现与合同测试真实 AlarmKit Adapter（遵守本 Spike 先启动 Simulator 的 Stop Rule）。
- 设备授权、排程、真实 AlarmKit ID、取消、停止、响铃与 App 前台恢复。
- provisioning/capability、签名、付费账户要求。
- 自定义声音文件格式/时长与失败后回退事务。
- daily Snooze 与 important-day Open App 的真实 Intent 行为。
- 强杀、重启、静音、专注、低电量、时区变化。
- 第二 AlarmKit 闹钟 Wake Check 的共存、取消和可靠性。

## Product impact and stop decision

- 未新增 `import AlarmKit` 的生产 Adapter；当前前置条件只能安全交付 App/project/config 子集。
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
