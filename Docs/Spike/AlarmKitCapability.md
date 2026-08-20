# AlarmKit Capability Spike（B0）

日期：2026-08-20  
执行环境：macOS 26，Apple Silicon  
结论：**Blocked by local toolchain；未验证任何 AlarmKit 产品能力。**

## Verified

- `xcode-select -p` 返回 `/Library/Developer/CommandLineTools`。
- `/Applications` 下不存在 `Xcode.app` 或其他 Xcode 安装。
- `xcodebuild -version` 明确报错：当前 active developer directory 是 CommandLineTools，而不是 Xcode。
- `swift --version` 返回 Apple Swift 6.3.3；当前 CommandLineTools 的 macOS SDK 是 Swift 6.3.2 构建，二者不匹配，因此本机 `swift test` 无法加载 manifest。
- 当前环境没有可读取的 iOS SDK、AlarmKit Swift interface、Simulator 或真机连接证据。

可复现命令：

```bash
xcode-select -p
xcodebuild -version
swift --version
find /Applications -maxdepth 2 -type d -name 'Xcode*.app' -print
swift test
```

## Partially verified

- AlarmCore 已建立唯一系统边界 `AlarmSystemScheduling`；系统框架类型不会离开该边界。
- `UnsupportedAlarmSystemScheduler` 在缺少已验证 SDK 时只返回 `alarmUnsupportedSystem`，不会产生系统 ID 或成功回执。
- `AlarmPlanCoordinator` 的纯 Swift 事务、幂等、补偿、orphan 和 reconcile 逻辑可由可控 scheduler 自动化验证。

这些是架构与失败语义验证，不是 AlarmKit API 或真机行为验证。

## Not verified

- AlarmKit 授权 API、状态枚举与授权恢复。
- 一次性闹钟创建、更新、取消、系统标识和状态查询。
- Stop、Open App、Snooze 的真实系统操作边界。
- App Intent 是否只执行后台动作，何时可进入 App 页面。
- 自定义声音格式、时长、循环、触觉、音量和回退限制。
- 前台、后台、强杀、重启、静音、专注模式下的行为。
- 第二个 AlarmKit 闹钟作为 Wake Check/备用提醒的可靠性。
- 模拟器与真机差异。

## Product impact

- Wake Check 第二闹钟 feature flag 必须继续默认关闭；Receipt 只能报告 `behindFeatureFlagDisabled`。
- 不得声称 Stop 自动打开天气起床页；只有未来真机证据证明的明确 Open 操作才可进入该路由。
- 自定义声音资源缺失时只回退系统默认；正式声音素材和系统格式仍是 OD-07 阻塞项。
- 在安装匹配的完整 Xcode、iOS 26 SDK 并完成真机矩阵之前，B4 发布闸门保持阻塞。

## Blocking list

1. 安装与 macOS/Swift 版本匹配的完整 Xcode。
2. 连接支持目标 iOS 版本的真实 iPhone。
3. 从本机 SDK interface 和 Apple 官方文档确认 AlarmKit/AppIntents 精确签名。
4. 完成 `Docs/TestMatrix.md` 中全部 AlarmKit 真机场景并保存非敏感证据。

