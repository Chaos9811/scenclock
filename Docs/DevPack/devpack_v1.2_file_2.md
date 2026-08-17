# 情境闹钟 App｜双人 Codex 开发包 v1.2 变更说明

## 基线

- 开发包版本：`v1.2`
- 产品基线：`情境闹钟App_iOS产品框架与使用场景_v1.0.docx`
- 上一开发包：`v1.1`（保留，不覆盖）

## v1.2 完成的补充

- 新增 A6：明早计划生命周期、设置服务与偏好持久化。
- 新增 B6：AnalyticsCore、统一数据生命周期与产品验证。
- 将交接关口统一为 6 个：Foundation、Plan-to-Alarm、Mock Golden Path、Settings & Data Lifecycle、Real Adapter Integration、Release Reliability。
- A0 增加 AnalyticsCore 骨架、Analytics 公共协议、敏感字段边界和冻结事件要求。
- 调整 A4/A6 执行顺序：A4 可用 Fake 开发，但完成前必须接入 A6 的真实 Store。
- 调整 B3/B6 执行顺序：B3 可用 Fake 开发，但完成前必须接入 B6 的真实 Analytics/Deletion 接口。
- B1 增加“系统排程成功、本地持久化失败”的补偿事务、orphan/systemMismatch 和重启恢复要求。
- B3 明确同时触发 Alarm reconcile 与 PlanRefreshCoordinating，二者互不阻塞。
- B4 扩充最终集成范围：计划刷新、设置持久化、权限恢复、补偿事务、Analytics 隐私、统一删除和单次重要日保障。
- A5/B5 扩充互审范围，覆盖 A6/B6 新增的公共行为和风险。
- 明确单次重要日保障优先于设置页全局默认值，本地保障与远程 Companion 状态分离。
- 将产品基线 DOCX 纳入 v1.2 开发包，便于独立交付和核对。

## 有意延后

- Google OAuth / Google Calendar REST API
- MapKit 实时路线与航班自动计算
- 可信联系人后端与 APNs 升级
- watchOS target / WatchConnectivity 真实适配器
- HomeKit / Matter
- StoreKit、订阅、付费墙和远程 Analytics 后端
- ActivityKit / WidgetKit / 其他未批准 SystemSurfaces

以上能力不得因架构图或未来接口中出现就被描述为 MVP 已完成。
