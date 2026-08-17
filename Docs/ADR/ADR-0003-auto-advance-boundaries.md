# ADR-0003：自动提前（Auto-Advance）边界

- 状态：**Draft**（待产品批准阈值）
- 日期：2026-08-17

## 背景

日程提前或通勤变化时，PRD §10 允许“只自动提前、不自动延后”，且重要日保障开启时才允许；
其他情况要求用户确认。AGENTS.md §5.4：默认关闭，边界由本 ADR 定义。

## 提议

1. `AutoAdvancePolicy` 默认 `disabled`；启用需用户明确开启。
2. 受控边界（待产品批准的初值）：
   - 最大提前幅度：30 分钟（`maximumAdvance`）；
   - 只处理 wakeAt 提前；latestActionAt/hardDeadline 只作展示更新；
   - 每次提前必须产出 `PlanAdvanceChangeCommand`（旧/新时间 + 原因码），
     经 `AlarmPlanCommanding` 更新系统闹钟并持久化后才更新 Receipt；
   - UI 必须明确通知用户（不得静默）。
3. 延后永不自动：任何延后都生成 needsConfirmation 结果。
4. 取消事件只产生“需要用户处理”，不直接删除闹钟（PRD §10）。

## 边界函数（已冻结于 CoreDomain）

- `AutoAdvancePolicy.allowsAdvance(of:)`：只允许 (0, maximumAdvance] 区间；
- `AdvanceReasonCode`：eventStartMovedEarlier / travelTimeIncreased / userTemplateChanged。

## 待验证

- 用户对“自动提前通知”的可理解文案；
- 频繁小幅提前是否造成打扰（指标：planAdjusted 比率）。
