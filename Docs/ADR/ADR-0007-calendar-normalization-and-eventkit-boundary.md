# ADR-0007：CalendarCore 标准化规则与 EventKit 适配器边界

- 状态：**Draft**（Gate 5 Adapter 外壳与合同测试已实现；iOS 26 SDK 编译/运行待 Mac 证据，见 OD-12）
- 日期：2026-08-17；2026-08-23 Gate 5 更新
- Owner：开发者 A（A1）

## 背景

A1 要求把设备可见日历事件转换成稳定、最小化、可测试的 `Commitment` 候选。
开发者 A 当前在 Windows 环境（OD-10/OD-11），无法访问 EventKit SDK，
无法对 `EKEventStore` / `EKEvent` 的行为提供编译或运行证据；
按 Stop rules（不发明 API），适配器实现暂缓，领域路径先行交付。

## 决定

### 1. 标准化映射规则（已实现、已测试）

低置信度输入统一收敛到冻结的 `CommitmentAcceptance`，不扩展领域枚举：

- **Free**（忙碌状态为空闲）→ `.declined`：空闲时段不要求到场，不驱动起床；
- **生日 / 节假日**（`CalendarEventKind.birthday/.holiday`）→ `.declined`；
- **取消**：`isCancelled = true` 原样保留（可解释、可追踪，由 A2/UI 解释）；
- **全天**：`isAllDay = true` 原样保留；
- 稳定键：`cal:<FNV-1a64(providerID|calendarID|eventID|epochMillis)>`，
  手动重要日：`manual:<localKey>`（键空间不冲突）。

### 2. 资格规则收紧：`Commitment.isQualifiedForPlanning`

A0 的 `isEligibleForPlanning` 仅排除 declined；A1 新增
`isQualifiedForPlanning = !isCancelled && acceptance == .accepted && !isAllDay`
（tentative / unknown 亦不合格）。
**A2 与 UI 一律使用 `isQualifiedForPlanning`**；`isEligibleForPlanning` 保留不删除，
避免破坏 A0 已冻结表面。

### 3. EventKit 适配器边界（已实现安全子集）

- `EventKitCalendarProvider` 实现 `CalendarProviding`，
  且 `EKEvent` / `EKSource` / `EKEventStore` 类型不得离开 Adapter 文件；
- Adapter 输出统一为 `NormalizedCalendarEvent`，经 `CommitmentNormalization` 进入领域层；
- 授权请求只在首次正式确认时发起（App 启动不弹窗）；
- 读取失败映射 `AppError.calendarReadFailed`，来源消失映射
  `calendarSourceVanished`，均满足 `mustNotCancelScheduledAlarm`；
- 重复事件由 `predicateForEvents` + `events(matching:)` 在时间窗内按 occurrence 展开，
  再以 occurrence start 进入稳定键；
- `.writeOnly` 不满足读取承诺，规范化为 `.denied`；`.none/.confirmed` 映射 accepted，
  `.tentative` 映射 tentative，`.canceled` 映射 declined + cancelled；Free 映射 isFree；
- `EKEventStoreChanged` 只进入 `CalendarChangeEvent`，Feature/App 不直接订阅 EventKit；
- 跨平台 Provider 通过框架中性 client 注入复用合同测试；iOS Live client 仅在
  `os(iOS) && canImport(EventKit)` 编译。

Apple 官方依据：

- [EKEventStore 读取工作流](https://developer.apple.com/documentation/eventkit/ekeventstore)
- [EKAuthorizationStatus](https://developer.apple.com/documentation/eventkit/ekauthorizationstatus)
- [EKEventStatus](https://developer.apple.com/documentation/eventkit/ekeventstatus)
- [EKEventAvailability](https://developer.apple.com/documentation/eventkit/ekeventavailability)

## 待验证（OD-12）

- Mac/Xcode 侧：iOS 26 SDK 对 Live client 完整编译；Simulator 上 Full Access
  授权、拒绝、事件读取、重复事件与 `EKEventStoreChanged`；
- 真机侧：来源消失、同步后标识变化、时区与 App 重启；
- 证据到位后本 ADR 转 Accepted，并补充适配器合同测试子类
  （复用 `Tests/ContractTests` 的抽象基类模式）。
