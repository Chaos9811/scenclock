// AlarmCore | Owner: 开发者 B
// A0 skeleton. 只有 AlarmCore 可调用 AlarmKit；所有排程/取消/reconcile 经 AlarmPlanCoordinator；系统成功但持久化失败必须执行补偿事务并进入可恢复状态。
// Details: Packages/AlarmCore/README.md, Contracts/InterfaceContracts.md, AGENTS.md.

public enum AlarmCoreModuleInfo {
    public static let owner = "开发者 B"
    public static let status = "Gate5-safe-core-sdk-blocked"
}
