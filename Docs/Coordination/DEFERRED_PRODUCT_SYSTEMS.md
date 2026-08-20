# Deferred Product Systems

本文件记录不属于当前 MVP B 端实现的系统，避免架构占位被误解为已交付能力。

- 远程 Analytics 后端、第三方分析 SDK、A/B 实验平台：Deferred；默认 NoOp/本地内存实现。
- StoreKit、订阅和付费墙：Deferred。
- Companion 后端与远程联系人通知：Deferred；MVP 始终报告 `notImplementedInMVP`。
- watchOS target、HomeKit、ActivityKit、WidgetKit：Deferred；现有桥接协议继续 NoOp。
- Google OAuth、MapKit 通勤、二维码/数学题唤醒任务：Deferred。
- SwiftData 共享 schema：等待 OD-15 和双方 CR；B 当前使用端口 + 原子 JSON adapter。

