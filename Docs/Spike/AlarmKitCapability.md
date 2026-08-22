# AlarmKit Capability Spike（Gate 5 更新）

日期：2026-08-22

执行环境：MacBook Air（Apple Silicon）、macOS 26.6.2（25G83）

结论：**已取得部分 SDK 声明证据；真实 iPhone Adapter、Simulator 与真机能力仍 Blocked。**

## Toolchain evidence

- `xcode-select -p`：`/Library/Developer/CommandLineTools`。
- `/Applications` 与 Spotlight 均未发现 Xcode。
- `xcodebuild -version`：失败，active developer directory 是 CommandLineTools。
- Swift：Apple Swift 6.3.3（swiftlang-6.3.3.1.3），target `arm64-apple-macosx26.0`。
- 已安装 base SDK：MacOSX 15.4、MacOSX 26.5；没有 `iPhoneOS*.sdk` 或
  `iPhoneSimulator*.sdk`，`xcrun --sdk iphoneos/iphonesimulator` 均失败。
- 没有可用 Simulator 管理工具，也未发现连接的 iPhone/iPad。
- MacOSX 26.5 SDK 由 Swift 6.3.2 构建，与当前 6.3.3 compiler 不匹配；本机生产构建只能用
  临时 `-downgrade-typecheck-interface-error` 取证路径，不能替代 Xcode/iPhoneOS 构建。

## Installed AlarmKit declaration evidence

在以下只读路径发现 335 行 AlarmKit Swift interface：

```text
/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk/System/iOSSupport/
System/Library/Frameworks/AlarmKit.framework/Versions/A/Modules/
AlarmKit.swiftmodule/arm64e-apple-ios-macabi.swiftinterface
```

接口元数据：Swift 6.3.2，target `arm64e-apple-ios19.0-macabi`，AlarmKit user module
`2303.5.3`。所有公开类型标记 iOS 26+，同时明确 `macCatalyst, unavailable`。

已直接核对的声明：

- 授权：`AlarmManager.authorizationState`、`requestAuthorization()`、
  `authorizationUpdates`；状态为 `notDetermined / denied / authorized`。
- 排程：`schedule(id:configuration:) async throws -> Alarm`；调用方提供 UUID，返回 `Alarm.id`。
- 配置：`AlarmConfiguration.alarm(schedule:attributes:stopIntent:secondaryIntent:sound:)`。
- 时间：`Alarm.Schedule.fixed(Date)` 或 `relative(Time, recurrence)`。
- 系统事实：`AlarmManager.alarms`（throws）、`alarmUpdates`；Alarm 状态包含
  `scheduled / countdown / paused / alerting`。
- 取消/停止：`cancel(id:)` 与 `stop(id:)` 均为 throwing API，另有 pause/resume/countdown。
- 次操作：`AlarmPresentation.Alert` 只有一个可选 `secondaryButton` 与对应 behavior；
  配置只接受一个 `secondaryIntent`。不能同时假设 Open 和 Snooze 可见。
- 声音：配置使用 `ActivityKit.AlertConfiguration.AlertSound`；同 SDK 声明提供
  `.default` 与 `.named(String)`。
- iOS 26.1 新增不带 `stopButton` 的 Alert initializer；包含 `stopButton` 的旧 initializer
  已标记 deprecated。实际最低系统兼容写法仍需 iPhoneOS SDK 编译确认。

接口中没有找到可据以确认的 AlarmKit entitlement 或 usage-description key。不得根据名称猜测；
必须由完整 Xcode/iPhoneOS SDK、签名能力和 Apple 开发者账户实际结果确认。

## Safe implementation completed without system claims

- `AlarmSystemScheduling` 仍是唯一系统边界；AlarmKit 类型不会离开 AlarmCore。
- `UnsupportedAlarmSystemScheduler` 在当前环境继续返回 `alarmUnsupportedSystem`，不产生 ID/Receipt。
- 正式确认在取得权限后先 reconcile；local-only、system-only 或 orphan 时不会返回旧成功 Receipt，
  也不会盲目重复排程。
- 权限拒绝后返回设置页的恢复路径复用同一 commandID；只有实际得到一致 scheduled Receipt
  才记录 permission recovery success。
- JSON 重启恢复、stale Receipt、持久化 orphan 的测试已新增；本机完成解析与类型检查，
  正式执行等待 GitHub macOS CI。

## Still blocked / not verified

- 用真实 iPhoneOS SDK 编译 `AlarmManager` Adapter。
- 实际 entitlement、Info.plist 权限说明、签名与付费账户要求。
- `schedule`/`cancel` 的设备幂等性、取消不存在 ID 的行为及系统上限错误。
- 自定义声音文件名、格式、时长、循环、触觉、音量和失败后的安全回退事务。
- daily Snooze 与 important-day Open App 的真实 Intent/前台打开行为。
- 前台、后台、强杀、重启、静音、专注、低电量与时区变化。
- 第二 AlarmKit 闹钟作为 Wake Check 的共存、取消和可靠性。

## Product impact and stop decision

- 本分支不新增 `import AlarmKit` 的生产 Adapter；否则无法在当前 iPhoneOS SDK 上编译验证。
- Wake Check 第二闹钟 feature flag 继续默认关闭；Receipt 只报告
  `behindFeatureFlagDisabled`。
- 自定义声音在真实 Adapter 合入前继续使用安全失败路径；不生成占位素材。
- App target、entitlement、Info.plist、Package/workspace 变更已单独起草 CR-003，A 批准前不实施。
- Gate 5 与 Release Gate 均不得标记为通过。

## Reproduction commands

```bash
xcode-select -p
xcodebuild -version
xcrun swift -version
xcrun --sdk iphoneos --show-sdk-path
xcrun --sdk iphonesimulator --show-sdk-path
find /Applications -maxdepth 2 -type d -name 'Xcode*.app' -print
find /Library/Developer/CommandLineTools -iname '*AlarmKit*' -print
sed -n '1,360p' <AlarmKit.swiftinterface>
```
