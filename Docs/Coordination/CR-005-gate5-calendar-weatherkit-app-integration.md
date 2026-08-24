# CR-005：Gate 5 EventKit / WeatherKit App 装配与权限配置

- 发起人：开发者 A
- 日期：2026-08-23
- 状态：Approved / Implementing；开发者 B review `5004680276` 已批准最小 App/Configuration 边界
- 涉及关口：Gate 5 — Real Adapter Integration
- 影响所有权：A 的 CalendarCore / WeatherCore / LifecycleCore；B 的 App / Configuration

## 1. 问题

A 已在所属模块内实现 `EventKitCalendarProvider` 与 `WeatherKitProvider` 的安全边界、框架中性
client 注入点和合同测试，但最新 `main` 尚无 App target；App/Xcode 工程仍在 B 的 Draft PR #4。
按照所有权规则，A 不在功能 PR 中修改 B 的 App/Configuration，也不能在 Windows 环境伪报
iOS 26 SDK 编译或系统权限行为。

## 2. 建议的最小集成

PR #4 完成自身阻塞并重新基于合入后的 A 分支时，由 B 在 App 集成 PR 中：

1. 在 `AppContainer` 创建 `EventKitCalendarProvider()` 与
   `WeatherKitProvider(clock:)`，注入唯一的 `PlanRefreshCoordinator`；
2. App 启动只读取 `authorizationStatus()`，不得请求日历或位置权限；
3. 日历 Full Access 只从正式确认/明确的权限修复动作调用
   `requestAuthorization()`；
4. `currentLocationOnDemand` 的首次 When-In-Use 请求只能来自用户明确选择当前位置或权限修复
   动作，并调用 `WeatherKitProvider.requestCurrentLocationAuthorization()`；App 启动、回前台和
   普通计划刷新不得隐式请求权限，状态仍为 `.notDetermined` 时返回 `locationDenied` 并隐藏天气建议；
   已授权后的普通刷新才调用一次性 `requestLocation()`，固定城市始终不得触发位置权限；
5. 生命周期保持 B 已冻结的顺序：Alarm reconcile 完成后，再调用 A 的 plan refresh；
6. App 启动时调用一次 `startObservingCalendarChanges()`，Feature/UI 不直接监听 EventKit；
7. `Info.plist` 增加非空 `NSCalendarsFullAccessUsageDescription` 与
   `NSLocationWhenInUseUsageDescription`；WeatherKit capability/entitlement 以实际签名环境验证，
   不提交 Team ID、证书、profile、UDID 或账户信息；
8. 设置/天气 UI 显示 Apple Weather attribution，不写入 Analytics。

## 3. 契约与兼容

- 不修改 CoreDomain 冻结协议、AlarmPlan、Receipt、状态机或 A/B 持久化 Schema；
- EventKit/WeatherKit/MapKit/CoreLocation 类型不离开各自 A-owned Adapter 文件；
- WeatherKit 失败只返回 `weatherUnavailable/locationDenied`，隐藏建议，不改变 AlarmPlan；
- EventKit 失败只返回冻结的 calendar AppError，保留最近计划并标记 stale，不产生取消命令；
- 固定城市仍只持久化城市名与时区，不新增坐标历史。

## 4. 验证要求

- A 侧跨平台合同与生命周期集成测试全绿，包括 App 启动 + 当前定位偏好不调用权限入口，
  以及明确权限动作调用独立入口；
- iOS 26 SDK 对两个 Live client 和 App target 编译成功；
- Simulator：日历未决定/允许/拒绝、来源/事件读取、App 启动无权限弹窗、固定城市无定位弹窗；
- 真机：日历变化/来源消失、WeatherKit 成功与不可用、当前位置允许/拒绝、前后台与重启；
- 所有失败路径断言 `mustNotCancelScheduledAlarm == true`；
- 不记录真实事件标题、地点、参与者、备注、精确坐标、系统错误原文或 UDID。

## 5. 当前决议

- [x] A 提交 Adapter 安全边界、纯映射与合同测试
- [x] A 提交 App/Configuration 最小装配建议
- [x] B 只读 Approve 集成边界（review `5004680276`，PR #5 head `0c9edbabe…`）
- [x] 两个 Live client 的 Mac iOS 26.5 Swift 6 条件编译
- [x] B 在 PR #4 实施 AppContainer、权限文案、reconcile-first 与单次日历监听装配
- [x] PR #4 合并后源码的 Xcode list、Simulator Debug generic build、iPhoneOS Release 无签名 build
  与非空 iOS test target build-for-testing
- [ ] iOS XCTest 实际执行、Simulator App 安装/启动与权限行为证据
- [ ] 真机 WeatherKit / EventKit 证据

结论：**CR-005 的最小边界已经批准并在 PR #4 实施中；Xcode/Simulator/真机矩阵未完成前，
不得据此把 Gate 5 描述为通过。**
