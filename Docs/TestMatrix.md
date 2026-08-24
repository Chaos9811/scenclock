# Gate 5 Test Matrix — B Alarm/Wake

最后更新：2026-08-22

基线：`main` = `82df11ab7c3f59d0c17cf1376d8f0b123f5fa54b`

分支：`feature/B-gate5-alarm-adapter-001`

Gate 4 基线：264 executed / 0 failures / 5 skipped。以下只记录本轮实际执行结果；
静态检查、临时 stub 类型检查、Simulator 与真机证据不得互相替代。

## Toolchain and SDK verification

| 场景 | 状态 | 证据/备注 |
|---|---|---|
| 远端 main SHA | Pass | GitHub branch API = `82df11ab…`，与任务基线一致 |
| 工作分支 | Pass | 从该 SHA 创建 `feature/B-gate5-alarm-adapter-001`；未使用 A 分支 |
| Xcode / Swift | Blocked | 仅 CommandLineTools；无 Xcode；Swift 6.3.3，macOS SDK 由 6.3.2 构建 |
| iPhoneOS / Simulator SDK | Blocked | `xcrun --sdk iphoneos/iphonesimulator` 均无法定位 SDK |
| AlarmKit declaration inspection | Pass（声明取证） | 读取 MacOSX26.5 iOSSupport 内 335 行 AlarmKit 6.3.2 macabi interface；该接口明确 macCatalyst unavailable |
| entitlement / usage key | Blocked | interface 未提供可确认信息；不猜测配置 |
| Simulator / device discovery | Blocked | 无完整 Xcode/Simulator 工具；USB 信息未发现 iPhone/iPad |

## Automated verification

| 场景 | 状态 | 证据/备注 |
|---|---|---|
| SwiftPM production build | Pass | 临时 `/tmp` compiler wrapper 降级 6.3.2/6.3.3 interface diagnostic；`swift build --disable-sandbox` 成功 |
| 正式 `swift test --filter AlarmCoreTests` | Blocked | 已进入编译，但 CLT 无 `XCTest` module；未执行用例 |
| 修改测试源码 parse | Pass | `swiftc -frontend -parse`：AlarmCoreTests、WakeFeatureTests |
| 修改测试源码 typecheck | Pass（未执行） | 临时 `/tmp` XCTest API stub；两个修改测试文件完整类型检查通过；stub 不入库 |
| `git diff --check` | Pass | 无 whitespace error |
| iOS `xcodebuild -list` | Blocked | `xcodebuild` 要求完整 Xcode，仓库当前也只有 `App/README.md` |
| iOS Simulator build | Blocked | 无 workspace/project/scheme 与 iPhoneSimulator SDK |
| GitHub macOS CI run #15（历史代码 head） | Pass | head `0778185184fcbcbfaf3276e9132ba06c4c647c2c`；Build 与 Test steps 均 success |
| GitHub macOS CI run #16（A 复审 head） | Pass | head `f01c9554a9811c05818c2105b3a7a2f8ee7cb1d8`；275 executed / 0 failures / 5 skipped |
| PR #3 合并 CI 闸门 | Required | 本次及后续修复始终以 PR Checks 中**精确最新 head** 全绿为准；不因纯文档提交继续在本矩阵写死新 run 编号 |

## AlarmCore / permission / persistence focus

| 场景 | 自动化状态 | 系统/真机状态 | 说明 |
|---|---|---|---|
| 未正式确认不请求权限 | Pass（既有测试源码） | Blocked | 权限只从 `confirmAndSchedule` 进入；真实 AlarmKit 待真机 |
| 首次确认请求权限 | Pass（新增/既有测试已类型检查） | Blocked | `notDetermined -> requestAuthorization` |
| 用户拒绝，不生成 Receipt | Pass（新增测试已类型检查） | Blocked | schedule call count 保持 0 |
| 设置返回后重读/重试 | Pass（新增测试已类型检查） | Blocked | 先 reconcile，复用同 commandID；仅 scheduled Receipt 记恢复成功 |
| unsupported/denied 不生成成功 Receipt | Pass（既有测试源码） | Blocked | 当前生产注入 Unsupported adapter |
| schedule 成功 + 本地持久化成功 | Pass（既有测试源码） | Blocked | 真实 AlarmKit ID 待设备 |
| 持久化失败 + 补偿取消成功 | Pass（既有测试源码） | Blocked | 同 commandID 可重试 |
| 持久化失败 + 补偿取消失败 | Pass（新增重启测试已类型检查） | Blocked | 持久化 orphan；重启后继续阻断盲目重试 |
| recovery record 清理失败 | Pass（公开行为测试） | Blocked | remove 抛错映射 `alarmPersistenceFailed`；记录保留、reconcile 不报一致、排程调用保持 0；恢复后同 commandID 可重试 |
| JSON App 重启恢复 | Pass（新增测试已类型检查） | Blocked | durable Receipt 不重复创建系统闹钟 |
| local 有 / system 无 | Pass（新增测试已类型检查） | Blocked | stale Receipt 返回 `alarmSystemMismatch`，不返回成功 |
| local 无 / system 有 | Pass（既有 reconcile 测试源码） | Blocked | `systemAlarmIDsMissingLocally` |
| local / system 都有 | Pass（新增/既有测试源码） | Blocked | reconcile 一致后同 commandID 返回原 Receipt |
| local / system 都无 | Pass（既有 reconcile 测试源码） | Blocked | 一致，可在正式确认后排程 |
| 未 reconcile 前盲目排程 | Pass（生产构建） | Blocked | `confirmAndSchedule` 授权后强制 reconcile；不一致即阻断 |
| App 启动/前台顺序 | Pass（新增测试已类型检查） | Blocked | B 生命周期协调器先 reconcile，失败也继续 plan refresh；App target 待 CR-003 |
| 自定义声音缺失回退 | Pass（纯目录合同） | Blocked | `.named` 的真实失败与回退事务未在设备验证 |
| Wake Check 第二闹钟 | Pass（flag 语义） | Blocked | 默认关闭；Receipt = `behindFeatureFlagDisabled` |

## Real-device matrix

真机证据必须包含设备型号、iOS/Xcode/SDK 版本、时间、步骤、真实 AlarmKit ID、系统结果、
本地状态、截图/日志位置及失败恢复。当前没有设备或完整 Xcode，以下均为 **Blocked / Not run**。

| 场景 | 状态 |
|---|---|
| 首次正式确认授权、拒绝、打开设置、回前台恢复 | Blocked |
| 一次性主闹钟排程、真实 ID、本地 scheduled | Blocked |
| 重复 commandID / 新 commandID | Blocked |
| 排程、取消、响铃、停止 | Blocked |
| 前台、后台、强杀、重启恢复 | Blocked |
| local/system 四种组合 reconcile | Blocked |
| 静音、专注、低电量、时区变化 | Blocked |
| daily Snooze / important-day Open App 二选一 | Blocked |
| 自定义声音成功、缺失与 systemDefault 回退 | Blocked |
| Wake Check 第二闹钟共存、取消、恢复 | Blocked |
| 删除未来闹钟后的系统核对 | Blocked |

## PR #3 merge gate and Gate 5 release gate

- **PR #3（纯 Swift 安全子集）**：A 对精确最新 head 最终只读复审 Approve，且该 head 的 PR Checks
  全绿后可以先合入 main；不等待 CR-003 后续集成 PR 才能产生的 Simulator 或真机证据。
- **Gate 5：Blocked。** PR #3 合入不代表 Gate 5 通过。真实 AlarmKit Adapter、App target、
  Simulator build、真机矩阵继续由 CR-003 获正式批准后的独立集成 PR 交付；不得描述为 release-ready。

## Gate 5 A-side EventKit / WeatherKit（2026-08-23）

分支：`feature/A-gate5-eventkit-weatherkit-001`；基线：`main` = `10215c2fb21f1af137b6fd9deed7a314c341e14e`。

| 场景 | 自动化状态 | 系统状态 | 说明 |
|---|---|---|---|
| EventKit Provider Full Access/来源/occurrence/错误合同 | Pass（7 tests） | Not run | client fake 复用真实 Provider 外壳；Live client 的通知观察使用可取消 Sendable Task，待 B 复跑 iOS Swift 6 双 target 编译 |
| EventKit change stream / source vanished | Pass（含于 7 tests） | Not run | 框架中性事件已覆盖；系统通知待 Simulator/真机 |
| WeatherKit hourly 字段/条件码/错误合同 | Pass（8 tests） | Not run | injected Clock；原生错误不越界；显式权限入口与普通刷新隔离 |
| 固定城市 | Pass（边界/映射） | Not run | iOS 26 `MKGeocodingRequest`；不得弹位置权限 |
| 当前定位 | Pass（偏好/权限路由） | Not run | 首次 When-In-Use 仅来自显式动作；普通刷新不弹框；不后台运行/不保存轨迹 |
| Provider → PlanRefresh 生命周期 | Pass（2 tests） | Not run | 建议进入唯一协调器；appLaunch + 当前定位不请求权限；依赖图无 Alarm command |
| Windows Swift build/test | Blocked | — | 当前桌面会话未检测到 Swift 可执行文件，不伪报执行 |
| GitHub macOS SwiftPM CI | Pass | — | run #23，adapter head `202bbddc…`：290 executed / 0 failures / 5 skipped；后续 head 仍须全绿 |
| iOS 26 SDK typecheck/build | Blocked | Not run | 等待 B 在 CR-005 批准后的 Mac 集成验证 |
| Simulator/真机 EventKit/WeatherKit | Blocked | Not run | 权限、区域可用性、变化通知、前后台与重启均待证据 |
