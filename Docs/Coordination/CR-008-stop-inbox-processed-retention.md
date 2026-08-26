# CR-008：Stop inbox processed tombstone 保留与安全裁剪

- 发起人：开发者 B
- 日期：2026-08-25
- 状态：Proposed / 未实施
- 关联：CR-004、CR-006、Gate 5 代码审计
- 涉及关口：Gate 5 — Real Adapter Integration
- 影响所有权：B 的 AlarmCore Stop inbox v1；不修改 A 所有模块

## 1. 变更动机

Stop inbox 的 `processed` 记录承担重复系统投递的幂等 tombstone，但当前除“删除所有数据”外永久保留。
每次加载还会解码、复制和排序全部记录，长期使用会让 JSON 文件、启动 I/O 和内存持续增长。

CR-006 允许按“获批的最短保留期”清理，但尚未定义具体窗口。直接猜测窗口可能让迟到的重复 Stop
事件再次产生业务效果，因此本 CR 在批准前不实施裁剪。

## 2. 建议的最小策略

- 仅裁剪 `state == processed` 的记录；
- `pending`、`processing`、`needsAttention` 永不自动裁剪；
- 建议 MVP tombstone 最短保留期为 **30 天**，需要 A/产品明确批准；
- 使用记录已有的 `lastAttemptAt` 作为 processed 完成时间，不新增 Snapshot 字段或 schemaVersion；
- 只有 `lastAttemptAt <= now - retentionInterval` 才可删除；缺少或非法时间进入 needsAttention，不删除；
- 清理在加载完成后和成功 markProcessed 后 best-effort 执行；清理失败保留原记录，不重复业务效果；
- 时间由注入 Clock 提供，禁止 `Date.now`；系统时间倒退时不裁剪；
- 不以固定条数强制删除仍处于保留窗口内的 tombstone。

## 3. 契约与 Schema 影响

- 不修改 CoreDomain、Contracts、`AlarmStopInboxRecord` 字段或 schemaVersion 1；
- 为 `JSONFileAlarmStopInboxStore` / `InMemoryAlarmStopInboxStore` 增加 B 内部可配置 retention policy；
- 默认策略在批准前为“不自动裁剪”；批准后 App 装配显式注入获批窗口；
- 自定义 Stop Intent 继续关闭，直到 CR-006 的共享容器和真机证据完成。

## 4. 隐私与可靠性

- 裁剪减少本地稳定 ID 与时间戳的保留量，不新增采集；
- 不读取或保存标签、日历、位置、账户、UDID 或系统错误原文；
- 裁剪失败不得影响系统 Stop、WakeSession 状态或已排程闹钟；
- 迟到重复投递超过保留窗口的行为必须在真机验证中如实记录。

## 5. 验证要求

- 窗口内 processed 保留且重复投递幂等；
- 窗口外 processed 被裁剪；
- pending/processing/needsAttention 永不裁剪；
- 缺失/未来/非法完成时间 fail closed；
- 清理写入失败保留 tombstone；
- App 重启后裁剪一致；
- 大量历史 processed 记录的文件大小和加载内存基准；
- 真机验证系统 Stop 重投递的实际时间范围。

## 6. 回退方案

把 retention policy 恢复为禁用即可停止裁剪；不恢复已安全删除的过期 tombstone。回退不调用 AlarmKit，
不修改或取消任何系统闹钟。

## 7. 决议

- [x] B 确认现有 processed 记录存在无界增长风险
- [ ] A/产品批准 30 天最短保留期
- [ ] 实施、性能测试和真机重投递证据完成

结论：**Proposed。保留窗口获批前不实施自动裁剪，也不把无界增长项标记为已解决。**
