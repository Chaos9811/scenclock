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

## B 侧：macOS（已验证，2026-08-22）

- macOS 26.6.2（25G83），Apple Silicon；
- Xcode 26.6（17F113），Swift 6.3.3；
- iPhoneOS 26.5 与 iPhoneSimulator 26.5 SDK 已安装；
- `swift test`：276 executed / 0 failures / 5 skipped；`swift build -c release` 成功；
- `ScenClock.xcodeproj` / `ScenClock.xcworkspace` / shared scheme 已创建，iPhoneSimulator 26.5
  Debug 与 Release SDK-only build 成功；
- 当前无 iOS 26 Simulator runtime、无签名 identity、无受信任目标 iPhone。SDK-only build
  不能替代 Simulator run 或真机 AlarmKit 证据；
- iOS 26+ 同时由 App target 与根 Package 的字符串平台版本固定，macOS 13 基线保持不变。

## 双端一致性约定

- 契约与测试保持平台无关（纯 Swift + XCTest，不依赖平台路径/换行符语义）；
- 任何仅单端可复现的行为差异，须登记 OPEN_DECISIONS.md，不得私下适配。
