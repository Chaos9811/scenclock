# ADR-0002：Wake Check 触发机制（第二个 AlarmKit 闹钟，feature flag 后）

- 状态：**Draft**（未通过真机验证前不得描述为已可靠成立，AGENTS.md §5.2）
- 日期：2026-08-17

## 背景

用户停止主闹钟后可能重新睡着。PRD §13.6 要求“一次 Wake Check”，默认没有数学题。

## 提议

1. 默认只检查一次：主闹钟停止 → App 内一次“还醒着吗？”确认。
2. 技术验证方案：用**第二个 AlarmKit 闹钟**作为备用提醒，置于 feature flag 后
   （`Configuration/` 默认关闭；Receipt.wakeCheck 报告 `behindFeatureFlagDisabled`）。
3. 用户提前确认清醒时必须取消备用闹钟。
4. 超时未确认且本次开启重要日保障 → BackupRinging → 可升级（MVP 本地语义）。

## 开启 flag 的前置条件

- B0/B1 真机证据：第二闹钟与主闹钟共存、取消、静音/专注下的行为；
- 强杀 / 重启后第二闹钟与 WakeSession 的恢复验证；
- 产品批准默认间隔（PRD 场景为停止后约 5–10 分钟一次）。

## 否决备选

- 后台 Timer：iOS 无保证，违反“不得把 best-effort 描述为可靠”；
- 本地通知：不等价 AlarmKit 突出提醒；
- 多次检查 / 数学题：违反“默认克制”。
