// TestSupport/NoOpImplementations.swift
// MVP NoOp 实现（A0 交付）：WakeEventHandler、WatchWakeBridge、AnalyticsRecorder。
// 契约测试覆盖：扩展失败不阻塞核心链路；无后端不得伪造远程状态。

import Foundation
import CoreDomain

/// PRD §15.1：MVP 不集成 HomeKit；事件发布但不消费。
public struct NoOpWakeEventHandler: WakeEventHandling {
    public init() {}
    public func handle(_ event: WakeEvent) async {}
}

/// PRD §15.2：MVP 不创建 watchOS target；桥接保持静默且报告未配对。
public struct NoOpWatchWakeBridge: WatchWakeBridging {
    public init() {}

    public func publish(_ snapshot: WakeSessionSnapshot) async {}

    public func connectionStatus() async -> WatchConnectionStatus { .notPaired }

    public var commands: AsyncStream<WatchWakeCommand> {
        AsyncStream { continuation in continuation.finish() }
    }
}

/// 内存分析记录器：开发与测试默认实现（B6 之前的占位；永不失败、永不阻塞）。
/// 记录仅供测试断言；不得在生产构建中承载远程上传。
public actor InMemoryAnalyticsRecorder: AnalyticsRecording, AnalyticsDeleting {
    public struct Recorded: Hashable, Sendable {
        public let event: AnalyticsEvent
        public let context: AnalyticsEventContext
        public let sequence: Int
    }

    private var records: [Recorded] = []

    public init() {}

    public func record(_ event: AnalyticsEvent, context: AnalyticsEventContext) async {
        records.append(Recorded(event: event, context: context, sequence: records.count))
    }

    public func snapshot() -> [Recorded] { records }

    public func contains(_ event: AnalyticsEvent) -> Bool {
        records.contains { $0.event == event }
    }

    public func deleteLocalAnalyticsData() async -> ParticipantDeletionResult {
        let count = records.count
        records.removeAll()
        return ParticipantDeletionResult(
            participantID: "analytics",
            status: .succeeded,
            deletedRecordCount: count
        )
    }
}

/// 拒绝一切记录的 NoOp 分析器：验证调用方在记录器不可用时仍能完成核心流程。
public struct NoOpAnalyticsRecorder: AnalyticsRecording {
    public init() {}
    public func record(_ event: AnalyticsEvent, context: AnalyticsEventContext) async {}
}
