# CalendarCore

- Owner: 开发者 A
- Status: A0 skeleton (placeholder only, no production logic)
- Follow-up task: A1 CalendarCore、事件标准化与手动重要日

实现 EventKitCalendarProvider 与手动重要日领域路径；EKEvent 类型不得离开 Adapter 边界；日历读取失败不得产生取消已排程闹钟的命令。

Dependency direction (AGENTS.md section 6): System Frameworks -> Adapters -> Coordinators -> CoreDomain <- Features/UI.
Do not modify this module across ownership boundaries without a Contract Change Request (Docs/Coordination/CR-TEMPLATE.md).
