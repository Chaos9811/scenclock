// CalendarCore | Owner: 开发者 A
// A1：稳定键、标准化引擎、手动重要日领域路径已交付（纯 Swift，已真实验证）。
// EventKitCalendarProvider 适配器待 macOS SDK 证据（OD-12 / ADR-0007，不发明 API）。
// EKEvent 类型不得离开 Adapter 边界；日历读取失败不得产生取消已排程闹钟的命令。
// Details: Packages/CalendarCore/README.md, Contracts/InterfaceContracts.md, AGENTS.md.

public enum CalendarCoreModuleInfo {
    public static let owner = "开发者 A"
    public static let status = "A1-domain-delivered"
}
