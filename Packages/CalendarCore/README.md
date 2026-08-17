# CalendarCore

- Owner: 开发者 A
- Status: A1 领域路径已交付（稳定键 / 标准化引擎 / 手动重要日，真实测试通过）；
  EventKitCalendarProvider 适配器待 macOS SDK 证据（OD-12 / ADR-0007）。
- Follow-up task: EventKit 适配器（需 macOS/Xcode 环境证据）

已交付（纯 Swift，双端可构建/测试）：

- `CommitmentStableKey`：providerID+calendarID+eventID+occurrenceStart → `cal:<hash>`；手动重要日 `manual:<localKey>`。
- `NormalizedCalendarEvent` + `CommitmentNormalization`：低置信度输入（Free/生日/节假日/取消/全天）标准化；输出保留全部候选并用标志表达，`isQualifiedForPlanning` 供 A2 资格过滤。
- `ManualImportantDayInput` → `Commitment(manual:)`：无日历权限时的等价候选路径。
- TestSupport `FakeCalendarProvider`：权限/来源/读取错误/变化流全部可注入。

实现 EventKitCalendarProvider 与手动重要日领域路径；EKEvent 类型不得离开 Adapter 边界；日历读取失败不得产生取消已排程闹钟的命令。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
