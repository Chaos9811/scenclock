# ADR-0001：AlarmKit 系统次操作 —— Open 与 Snooze 二选一

- 状态：**Draft**（待 B0 真机证据 + 产品批准）
- 日期：2026-08-17

## 背景

PRD §13.4：AlarmKit 系统 Alert 只有一个可选次操作（打开 / 稍后提醒二选一），
App 不能假设两者同时可见。AGENTS.md §5.1 给出预设。

## 提议

1. `RingMode.daily`：次操作优先 **Snooze**。
2. `RingMode.importantDay`：次操作优先 **Open App**，进入天气起床页。
3. AlarmPlan 确认时按 ringMode 决定次操作；设置页提供日常/重要日模式开关（B3）。
4. Open App 路径只有在系统真实提供明确操作后才进入；Stop 不得被假设为自动打开页面
   （LiveActivityIntent 后台启动不等于打开界面，PRD 附录 C[19]）。

## 待验证（B0）

- 当前 SDK 中次操作的真实配置 API 与限制；
- Snooze 时长是否可配置；
- Open 操作能否深链到指定页面（App Intent 前台能力）。

## 未决

若 SDK 只允许固定次操作类型，退化为统一 Snooze 并修改产品文案；该退化需产品批准。
