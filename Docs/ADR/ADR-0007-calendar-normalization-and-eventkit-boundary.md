# ADR-0007：CalendarCore 标准化规则与 EventKit 适配器边界

- 状态：**Draft**（标准化规则已在 A1 测试中真实验证；EventKit 适配器实现因缺 macOS SDK 证据暂缓，见 OD-12）
- 日期：2026-08-17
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

### 3. EventKit 适配器边界（实现暂缓）

- 未来 `EventKitCalendarProvider` 必须实现 `CalendarProviding`，
  且 `EKEvent` / `EKSource` / `EKEventStore` 类型不得离开 Adapter 文件；
- Adapter 输出统一为 `NormalizedCalendarEvent`，经 `CommitmentNormalization` 进入领域层；
- 授权请求只在首次正式确认时发起（App 启动不弹窗）；
- 读取失败映射 `AppError.calendarReadFailed`，来源消失映射
  `calendarSourceVanished`，均满足 `mustNotCancelScheduledAlarm`；
- 重复事件按 occurrence 展开（具体展开 API 待 SDK 证据）；
- 在证据到位前，所有合同测试与上层开发使用 `FakeCalendarProvider`（TestSupport）。

## 待验证（OD-12）

- macOS/Xcode 侧：`EKEventStore` 授权模型（writeOnly vs fullAccess）、
  occurrence 展开 API、`EKEventStoreChanged` 通知线程语义；
- 证据到位后本 ADR 转 Accepted，并补充适配器合同测试子类
  （复用 `Tests/ContractTests` 的抽象基类模式）。
