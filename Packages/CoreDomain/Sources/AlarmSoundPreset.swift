// CoreDomain/AlarmSoundPreset.swift
// 声音预设标识（AGENTS.md §5.5）。
// 真实资源、格式、循环与音量行为以 B2 AudioCore 的 SDK/真机证据为准；
// 自定义声音失败必须回退 systemDefault，不能导致排程失败。

import Foundation

public enum AlarmSoundPreset: String, Codable, Sendable, CaseIterable {
    case systemDefault
    case departure
    case morningMist
    case clearSignal
    case importantDay
    case wakeCheck
}
