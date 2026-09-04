# 构建环境说明（A：Windows / B：macOS）

> 依据 ADR-0000：根 Package.swift 聚合 16 模块，纯 Swift 部分双端均可 `swift build/test`。
> 系统框架代码以 `#if canImport(...)` 隔离，Windows 侧不会编译 EventKit/WeatherKit/AlarmKit/SwiftUI 部分。

## A 侧：Windows（已验证，2026-08-17）

工具链：Swift 6.3.3（swift.org 官方安装器，含 VS Build Tools 2022 + Windows SDK 10.0.26100）。

安装器已将 `SDKROOT` 与 Swift bin 写入用户环境变量，但 **MSVC 的 `link.exe` 不在其中**，
`swift build` 前需在会话 PATH 中追加（PowerShell）：

```powershell
$env:SDKROOT = 'C:\Users\Lu Kai\AppData\Local\Programs\Swift\Platforms\6.3.3\Windows.platform\Developer\SDKs\Windows.sdk'
$env:Path = 'C:\Users\Lu Kai\AppData\Local\Programs\Swift\Runtimes\6.3.3\usr\bin;' `
  + 'C:\Users\Lu Kai\AppData\Local\Programs\Swift\Toolchains\6.3.3+Asserts\usr\bin;' `
  + 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Tools\MSVC\14.44.35207\bin\Hostx64\x64;' `
  + $env:Path
swift build; swift test
```

注意：MSVC 版本号目录（14.44.xxxxx）随 Build Tools 更新变化，以实际安装为准。
已知无害警告：`.build/debug` 符号链接创建失败（Windows 权限，不影响构建结果）。

## B 侧：macOS（更新于 2026-08-25）

- macOS 26.6.2（25G83），Apple Silicon；
- Xcode 26.6（17F113），Swift 6.3.3；
- iPhoneOS 26.5 与 iPhoneSimulator 26.5 SDK 已安装；
- `swift test --disable-sandbox`：318 executed / 0 failures / 5 skipped；
  `swift build -c release --disable-sandbox` 成功；
- `ScenClock.xcodeproj` / `ScenClock.xcworkspace` / shared scheme 已创建，iPhoneSimulator 26.5
  Debug generic build、iPhoneOS 26.5 Release arm64 无签名 build 与 `ScenClockTests`
  build-for-testing 均成功；CR-006 生命周期测试也参与编译，iOS target 且 scheme Testables 非空；
  当前 11 个 AlarmKit Adapter 与 8 个 AppContainer integration tests 均已编译链接；
- iOS 26.5 runtime 已安装且本机 metadata 存在 iPhone 17 Pro；当前 Codex 会话仍无法连接
  CoreSimulator/CoreDevice XPC。使用临时 `/tmp` module cache 后 xcodebuild 可编译，但指定 destination
  的 XCTest 退出 70，`simctl` list/install/launch 失败；实际 iOS executed = 0，App 未安装/未启动；
- iPhoneSimulator/iPhoneOS 26.5 SDK 下已直接编译真实 AlarmKit Adapter，并 typecheck 11 个 iOS
  contract tests；这不是完整 App build，也不替代 Simulator run 或真机 AlarmKit 证据；
- 当前 0 signing identity；`devicectl` 因 CoreDeviceService 初始化超时无法报告受信任目标 iPhone，
  USB 只读枚举也未发现目标设备；真机全部 Not run；
- iOS 26+ 同时由 App target 与根 Package 的字符串平台版本固定，macOS 13 基线保持不变。

## 双端一致性约定

- 契约与测试保持平台无关（纯 Swift + XCTest，不依赖平台路径/换行符语义）；
- 任何仅单端可复现的行为差异，须登记 OPEN_DECISIONS.md，不得私下适配。
