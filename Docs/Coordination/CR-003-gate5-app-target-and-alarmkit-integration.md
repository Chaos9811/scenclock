# CR-003：Gate 5 App Target 与 AlarmKit 公共集成

- 发起人：开发者 B
- 日期：2026-08-22
- 状态：Approved（仅最小公共集成边界）；实施中；Gate 5 未通过
- 关联 ADR / OPEN_DECISIONS：ADR-0000、ADR-0001、ADR-0002、ADR-0005、OD-01、OD-02、OD-03、OD-07
- 涉及关口：Gate 5 — Real Adapter Integration

## 1. 变更动机

当前仓库只有 Swift Package 与 `App/README.md` / `Configuration/README.md` 占位，没有可供
`xcodebuild -list`、iOS Simulator 或真机使用的 workspace/project、App target 和 scheme。
AlarmKit 的真实 Adapter 还需要 iOS 26 SDK、AppIntents、权限说明、可能的 entitlement 与签名能力。

这些都属于 `App/`、`Configuration/`、workspace/project 或公共 `Package.swift` 范围，不能混入
B 的普通 AlarmCore 功能提交。Gate 5 必须先明确公共集成边界，再由独立集成 PR 实施。

PR #3 仅交付 Gate 5 的纯 Swift 安全子集。它在 A 对精确最新 head 最终复审 Approve 且该 head
CI 全绿后可以先合入 main，不等待本 CR 后续集成 PR 才能产生的 Simulator/真机证据。
PR #3 合入不代表 Gate 5 通过。开发者 A 已在最终 review
[`5000111385`](https://github.com/Chaos9811/scenclock/pull/3#pullrequestreview-5000111385)
正式批准本 CR 的最小公共集成边界；该批准不是 Gate 5 验收结论。

## 2. 建议范围

在开发者 A 批准且 B 获得匹配的完整 Xcode/iPhoneOS SDK 后，由 B 创建独立集成 PR：

1. 创建最小 iOS 26+ App target、workspace/project 与稳定 scheme；不写入生产 Team ID、Bundle ID、
   证书、密钥或真实账户值。
2. App 层只装配现有 `AlarmPlanCoordinator`、`ApplicationLifecycleCoordinator`、A 的
   `PlanRefreshCoordinator` 与路由；不复制 A 的计划、日历、天气或设置业务。
3. 只有 AlarmCore 的 Adapter 文件允许 `import AlarmKit`；AlarmKit/AppIntents 类型不离开该边界。
4. 仅加入完整 iPhoneOS SDK、Apple 官方能力页和实际签名错误共同证明为必要的 entitlement、
   usage-description 与 capability。Apple 官方文档已确认 `NSAlarmKitUsageDescription` 为必需且
   不得为空；未发现官方资料要求额外 AlarmKit entitlement，因此当前不添加或猜测 entitlement。
5. Wake Check 第二闹钟 feature flag 固定默认关闭；没有真机证据时继续注入 NoOp/安全降级。
6. 若 SwiftPM 平台声明、target dependency 或资源规则必须变更，限制为实现 App 构建所需的最小差异，
   并在该集成 PR 中单独列出；不得创建共享 SwiftData 可变 Schema。

## 3. 不在本 CR 范围

- 不修改冻结的 `AlarmPlan`、`AlarmScheduleReceipt`、`AppError`、`AlarmPlanCommanding` 或状态机。
- 不修改 A 所有的 CalendarCore、PlanningCore、WeatherCore、LifecycleCore、TomorrowFeature、
  ConfirmationFeature 实现。
- 不实现 EventKit/WeatherKit Adapter。
- 不开启 Wake Check 第二闹钟默认值。
- 不声明 AlarmKit 已通过真机验证。

## 4. SDK 前置证据

2026-08-22 已安装并核对 Apple 官方 Xcode 26.6（17F113）、Swift 6.3.3、iPhoneOS 26.5 与
iPhoneSimulator 26.5 SDK。已从真实 iPhoneOS SDK 的 335 行 AlarmKit Swift interface 核对：

- `AlarmManager` 的授权、排程、取消、停止、查询与更新声明；
- 调用方提供 UUID，`schedule` 返回可核对的 `Alarm.id`；
- Alert 只有一个可选 secondary action；
- 自定义声音为 `AlertSound.default/named`；
- AppIntent 自定义按钮使用 `LiveActivityIntent`。

Apple 官方文档明确要求非空 `NSAlarmKitUsageDescription`，已加入最小 App Info.plist。官方 AlarmKit
文档没有列出额外 entitlement；本机也没有签名身份或受信任真机，因此设备 provisioning/capability
仍是 Blocked，不根据论坛或名称猜测配置。

已安装 iOS 26.5 runtime（build `23F77`），用户在桌面会话启动 iPhone 17 Pro；Codex 会话仍不能
连接 CoreSimulator/CoreDevice XPC。真实 `AlarmKitSystemScheduler`、单一 Snooze/Open 次操作与
AppIntent 已通过 iPhoneSimulator 26.5 和 iPhoneOS 26.5 编译，但 App run、自定义声音成功路径及
可靠性仍遵守 Stop Rule，不以 generic build 替代 Simulator/真机验证。

A review [`5001652402`](https://github.com/Chaos9811/scenclock/pull/4#pullrequestreview-5001652402)
已正式批准 MVP daily Snooze 固定 9 分钟。B 已将其记录为 ADR-0001 产品规则并新增精确配置测试；
这不代表系统 Snooze 已在 Simulator/真机验证。真实 Adapter 已抽出框架中性、可注入的 AlarmKit
client；新增 `ScenClockTests` iOS target 并加入 shared scheme，Testables 不再为空。11 个 Adapter
合同测试源码已在 iPhoneSimulator/iPhoneOS 26.5 SDK typecheck；当前 Codex 会话因 Xcode manifest
sandbox 与 CoreSimulator XPC 限制，XCTest 执行和当前 head 完整 App build 仍为 Blocked / Not run。

## 5. 验证要求

独立集成 PR 至少必须提供：

- `xcodebuild -list`；
- 使用真实 workspace/project/scheme 的 iOS Simulator build；
- AlarmCore 真实 Adapter 与 Fake 复用同一合同测试；
- 首次确认才请求权限、拒绝、打开设置、前台返回、reconcile、同 commandID 重试；
- App 启动/强杀/重启后 local/system 四组合；
- 真机排程、真实 AlarmKit ID、取消、响铃、停止、自定义声音回退证据；
- GitHub macOS CI 全绿；
- 开发者 A 严格只读复审 Approve。

任何证据缺失都必须在 PR 中标为 Blocked/Not run，不得把 Gate 5 标记为通过。

## 6. 数据与隐私影响

- 不新增日历、天气、位置、身份或远程分析数据。
- Alarm/Wake 继续使用 B 分域 JSON 边界；A 数据继续使用 CR-002 的 A 逻辑 Schema v1。
- App target 只保存现有领域所需的最小 AlarmKit ID、计划 Receipt 与恢复记录。
- 不保存系统错误原文、完整闹钟标签、真实事件标题、地点、参与者或精确位置轨迹。

## 7. 回退方案

- A 批准前：不修改任何 App/Configuration/workspace/project/Package 公共配置。
- 集成构建或签名失败：回退独立集成 PR，保留本分支的纯 Swift 安全强化和 SDK 证据；
  继续注入 `UnsupportedAlarmSystemScheduler`，不生成假 Receipt。
- 设备排程后若本地持久化与补偿均失败且无法建立可恢复 orphan：停止测试并人工核对系统闹钟，
  不继续盲目重试。

## 8. 决议

- [x] 开发者 B 提案并批准上述最小边界（2026-08-22）
- [x] 开发者 A Approve（review `5000111385`；仅批准本 CR 最小公共边界）
- [x] 完整 Xcode/iPhoneOS SDK 声明证据齐全（Xcode 26.6 / iPhoneOS 26.5）
- [x] 独立公共集成 Draft PR 已创建：[#4](https://github.com/Chaos9811/scenclock/pull/4)

实现分支：`feature/B-gate5-app-alarmkit-integration-001`，基于 PR #3 合并后的 main
`10215c2fb21f1af137b6fd9deed7a314c341e14e`。

结论：**A 已正式批准最小公共集成边界；App/project/config 和真实 AlarmKit Adapter 已在独立
Draft PR 实施并通过 SDK 编译。Simulator App run、签名与真机矩阵仍未完成，Gate 5 仍未通过。**
