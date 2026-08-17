# ADR-0006：MVP 通勤时间来源

- 状态：**Draft**（待产品确认是否在后续版本引入地图估算）
- 日期：2026-08-17

## 背景

明早计划需要通勤时长参与 latestActionAt / wakeAt 计算（PRD §6）。
MVP 阶段是否接入 MapKit / 实时路况尚无产品决策；接入会引入新的系统框架
依赖与隐私面（位置），违反“最小依赖、克制”原则。

## 提议

1. MVP 通勤时间**只来自用户显式输入**：
   - 手动计划：明早计划表单中的通勤分钟数（`Minutes`，0–1440）；
   - 模板：`MorningTemplate.commuteMinutes`（办公室/在线等内置模板带默认值，
     用户可改）。
2. 不依赖 MapKit、不做实时路况估算、不请求定位；
   通勤变化仅通过用户编辑计划 / 模板触发（对应 `AdvanceReasonCode.userTemplateChanged`）。
3. 域层字段已冻结：MorningPlan / AlarmPlan 相关时间均由
   eventStartsAt − 准备时长 − 通勤时长 推导，推导逻辑在 PlanningCore（A2）。
4. 未来若引入地图估算：须新建 ADR，评估隐私（位置权限升级）与
   AutoAdvancePolicy 的自动提前边界交互，并更新 Contracts/DomainModels.md。

## 待验证

- 产品是否要求“通勤时长智能建议”进入路线图（当前不实现、不承诺）。
