# CalendarCore

- Owner: 开发者 A
- Status: Gate 5 `EventKitCalendarProvider` 外壳、iOS Live client 与合同测试已交付；
  iOS 26 SDK / Simulator / 真机证据待 CR-005（OD-12 / ADR-0007）。
- Follow-up task: 由 B 的 Mac App 集成 PR 完成 CR-005 编译与系统行为矩阵。

已交付（纯 Swift，双端可构建/测试）：

- `CommitmentStableKey`：providerID+calendarID+eventID+occurrenceStart → `cal:<hash>`；手动重要日 `manual:<localKey>`。
- `NormalizedCalendarEvent` + `CommitmentNormalization`：低置信度输入（Free/生日/节假日/取消/全天）标准化；输出保留全部候选并用标志表达，`isQualifiedForPlanning` 供 A2 资格过滤。
- `ManualImportantDayInput` → `Commitment(manual:)`：无日历权限时的等价候选路径。
- TestSupport `FakeCalendarProvider`：权限/来源/读取错误/变化流全部可注入。
- `EventKitCalendarProvider`：Full Access、可见日历、occurrence、来源消失与错误映射；
  跨平台 client 注入使 Provider 合同可在 CI 执行，EventKit 类型只存在于单一 Adapter 文件。

实现 EventKitCalendarProvider 与手动重要日领域路径；EKEvent 类型不得离开 Adapter 边界；日历读取失败不得产生取消已排程闹钟的命令。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
