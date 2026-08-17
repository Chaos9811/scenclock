// CoreDomain/WakeSessionLifecycle.swift
// 清醒会话状态机（A0 冻结）。与闹钟生命周期状态机协作：
// - 闹钟侧负责 scheduled/ringing/dismissed 等系统事实；
// - 会话侧负责停止后的清醒确认、一次 Wake Check、备用与升级。
// 协作图与 PRD 文案映射见 Contracts/StateMachines.md。

import Foundation

/// 清醒会话事件。
public enum WakeSessionEvent: Hashable, Sendable {
    /// 主闹钟被停止，进入一次清醒确认等待。
    case alarmStopped
    /// 用户确认清醒（stoppedPendingCheck 或 backupRinging 均可到达）。
    case awakeConfirmed
    /// Wake Check 超时，备用提醒开始（feature flag 后）。
    case wakeCheckTimedOut
    /// 重要日保障升级。
    case escalated
    /// 会话完成收尾（awakeConfirmed / escalated -> completed）。
    case completed
    /// 会话取消（计划安全取消、或提前确认清醒后取消备用提醒的收尾）。
    case cancelled
}

/// 纯函数状态机。
public enum WakeSessionMachine {

    public static func transition(
        from state: WakeSessionState,
        on event: WakeSessionEvent
    ) -> WakeSessionState? {
        switch (state, event) {
        case (.active, .alarmStopped):
            return .stoppedPendingCheck
        case (.stoppedPendingCheck, .awakeConfirmed):
            return .awakeConfirmed
        case (.stoppedPendingCheck, .wakeCheckTimedOut):
            return .backupRinging
        // B1 约束：备用响铃后仍允许确认清醒。
        case (.backupRinging, .awakeConfirmed):
            return .awakeConfirmed
        case (.backupRinging, .escalated):
            return .escalated
        case (.awakeConfirmed, .completed):
            return .completed
        case (.escalated, .completed):
            return .completed
        case (.active, .cancelled), (.stoppedPendingCheck, .cancelled), (.backupRinging, .cancelled):
            return .cancelled
        default:
            return nil
        }
    }

    /// 重复命令幂等判定：这些 (状态, 事件) 组合应被视为“已完成过的动作”，
    /// 实现方返回当前状态且不产生副作用（B1 幂等要求）。
    public static func isIdempotentRepeat(
        of state: WakeSessionState,
        on event: WakeSessionEvent
    ) -> Bool {
        switch (state, event) {
        case (.awakeConfirmed, .awakeConfirmed),
             (.completed, .completed),
             (.cancelled, .cancelled),
             (.stoppedPendingCheck, .alarmStopped):
            return true
        default:
            return false
        }
    }
}
