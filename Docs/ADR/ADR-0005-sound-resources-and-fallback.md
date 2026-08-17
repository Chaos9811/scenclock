# ADR-0005：声音资源与失败回退

- 状态：**Draft**（格式/循环/音量行为以 B2 AudioCore 真机证据为准）
- 日期：2026-08-17

## 背景

AGENTS.md §5.5：声音由 6 个预设标识（已冻结为 `AlarmSoundPreset`）驱动；
自定义声音失败不得导致排程失败，必须回退系统默认。正式素材尚未交付。

## 提议

1. `AlarmSoundPreset` 6 值冻结：systemDefault / departure / morningMist /
   clearSignal / importantDay / wakeCheck。域层只传递标识，不持有资源。
2. 失败回退合同（已冻结于 AlarmPlanCommanding 合同 §6）：
   资源缺失或加载失败 → 使用 systemDefault 排程成功，
   Receipt.didFallBackToSystemDefaultSound = true，UI 必须告知用户。
3. 无正式音频素材前**不生成占位音频**；FakeAlarmPlanCommanding 以
   `soundPresetUnavailable` 注入模式模拟回退路径（TestSupport 已实现）。
4. importantDay 预设用于重要日保障；wakeCheck 预设用于 ADR-0002 的备用闹钟。
5. 素材交付后由 B2（AudioCore Owner）决定资源存放与加载实现，
   域契约不变；如需新增预设须走契约变更（Contracts/DomainModels.md 版本升级）。

## 待验证

- AlarmKit 自定义声音的真实能力边界（B0/B1 真机证据）；
- 静音 / 专注模式下的响铃行为（B1 验证，影响文案而非契约）。
