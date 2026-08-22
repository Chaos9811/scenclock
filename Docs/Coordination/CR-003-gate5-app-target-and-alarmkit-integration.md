# CR-003：Gate 5 App Target 与 AlarmKit 公共集成

- 发起人：开发者 B
- 日期：2026-08-22
- 状态：Proposed；开发者 A 原则接受最小边界，正式最终 Approve 仍待完成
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
PR #3 合入不代表 Gate 5 通过，也不代表本 CR 已获正式批准。

## 2. 建议范围

在开发者 A 批准且 B 获得匹配的完整 Xcode/iPhoneOS SDK 后，由 B 创建独立集成 PR：

1. 创建最小 iOS 26+ App target、workspace/project 与稳定 scheme；不写入生产 Team ID、Bundle ID、
   证书、密钥或真实账户值。
2. App 层只装配现有 `AlarmPlanCoordinator`、`ApplicationLifecycleCoordinator`、A 的
   `PlanRefreshCoordinator` 与路由；不复制 A 的计划、日历、天气或设置业务。
3. 只有 AlarmCore 的 Adapter 文件允许 `import AlarmKit`；AlarmKit/AppIntents 类型不离开该边界。
4. 仅加入完整 iPhoneOS SDK、Apple 官方能力页和实际签名错误共同证明为必要的 entitlement、
   usage-description 与 capability。当前 Spike 未确认具体 key，禁止猜测。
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

Gate 5 Spike 已从 MacOSX26.5 SDK 的 iOSSupport 读取 AlarmKit 6.3.2 macabi interface，确认
`AlarmManager` 的授权、排程、取消、停止、查询与更新声明，以及单一 secondary action 和
`AlertSound.default/named`。但该接口明确 macCatalyst unavailable；本机没有 iPhoneOS 或
iPhoneSimulator SDK，也没有可用 Xcode/设备。

因此本 CR 只批准未来公共集成边界，不批准任何当前无法编译或真机验证的具体 entitlement、
Intent 行为、自定义声音格式或可靠性结论。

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
- [ ] 开发者 A Approve
- [ ] 完整 Xcode/iPhoneOS SDK 证据齐全
- [ ] 独立公共集成 PR 已创建

开发者 A 在 PR #3 review `4999821595` 中仅表示最小公共集成边界“原则上可接受”；这不是正式
最终 Approve，所以上述复选框保持未勾选。

结论：**等待 A 正式批准。批准前不得实施公共 App/配置变更；PR #3 可按自身独立闸门先合入，
但 Gate 5 仍未通过。**
