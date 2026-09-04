# Developer B — Code Audit Remediation Tracker

- 日期：2026-08-25
- 分支：`feature/B-gate5-app-alarmkit-integration-001`
- 状态：A Review 5027109496 的两项 P1 已修复；CR-007/CR-008 保持 Proposed；等待 CI 与 A 严格只读复审
- 原则：只修改 B 所有模块；A 所有模块和冻结契约只移交，不代改

| # | 原审计项 | Owner | 当前状态 | 证据 / 下一闸门 |
|---|---|---|---|---|
| 1 | 同一 AlarmPlan 并发确认可创建重复系统闹钟 | B / AlarmCore | 已修复 | 同 command 合并、不同 command 拒绝；并发回归测试通过 |
| 2 | 旧 PlanRefresh 结果可在 generation 检查前覆盖持久化缓存 | A / LifecycleCore | 待 A 修复 | 需测试 UI 为新状态且重启缓存也保持新 generation |
| 3 | PlanRefresh `try? load/save` 把损坏缓存当 missing 并可能覆盖 confirmed 数据 | A / LifecycleCore | 待 A 修复 | 需区分 missing/readFailed，读取失败禁止写回 |
| 4 | AlarmRuntime 首次读取/解码失败后错误缓存空 Snapshot | B / AlarmCore | 已修复 | 同实例 read/decode 失败、修复文件、恢复 Receipt 两项测试通过 |
| 5 | Analytics 撤回同意写失败后仍读取旧 granted | B / AnalyticsCore | 已修复 | 私有持久化安全标记先撤销 grant；重建 store 后 recorder 仍不发送，恢复磁盘后可安全写回 |
| 6 | CoreDomain 合成 Decodable 绕过 ID/Minutes/MorningTemplate 不变量 | A / CoreDomain | 待 A + 契约审查 | 需自定义 decode 并覆盖空 ID、负数、超界及字段组合 |
| 7 | Wake Check 系统成功、会话持久化失败可遗留重复备用闹钟 | B / WakeSessionCore | CR-007 Proposed | 需批准独立恢复 Schema；feature flag 继续关闭 |
| 8 | Stop inbox processed tombstone 永久增长 | B / AlarmCore | CR-008 Proposed | 需批准最短保留期；批准前不猜测裁剪窗口 |
| 9 | CoreLocation continuation 无取消和超时，可能永久挂起 | A / WeatherCore | 待 A 修复与运行时验证 | 需 cancellation handler、单次结束和有限超时 |
| 10 | Stop inbox `attemptCount + 1` 可在 Int.max 崩溃 | B / AlarmCore | 已修复 | 基线复现 signal 5；加载与运行时双层溢出防护测试通过 |
| 11 | 过期 AlarmPlan 仍可能请求权限并排程过去时间 | B 最终排程边界 | 已修复 | 保留入口检查，并在授权与 reconcile 后、系统 schedule 前再次校验注入 Clock；两种等待跨期测试均为 0 次 schedule |
| 12 | SettingsBacking 删除枚举错误被 `try?` 吞成 0 条成功 | A / LifecycleCore | 待 A 修复 | 仅 file-not-found 可返回 0，其他错误必须上抛 |
| 13 | FakeCalendarProvider 广播器无锁并发访问订阅字典 | A / TestSupport | 待 A 修复 | 文件声明 Owner A；需锁或 actor 化并移除 unchecked Sendable |

## A-owned 六项严格移交

以下项目只记录证据和最小建议；B 未修改对应文件。

| 严重级别 | 文件：行号 | 问题 | 最小复现方式 | 最小建议 |
|---|---|---|---|---|
| 隐患 | `Packages/LifecycleCore/Sources/PlanRefreshCoordinator.swift:145-156, 240-245` | generation 只保护 `currentState`；旧管线在检查 generation 前已经保存建议计划，并可能刷新天气缓存。 | 让第一轮 calendar/weather provider 延迟，启动第二轮刷新并先完成；第一轮随后返回。断言 UI 为第二轮结果，再重建 coordinator 读取缓存，当前实现可能恢复第一轮旧建议。 | 把管线拆成纯计算和受 generation 保护的 commit；计划及天气缓存写入前重新核对 generation，并测试重启后的持久化结果。 |
| 隐患 | `Packages/LifecycleCore/Sources/PlanRefreshCoordinator.swift:205, 240-245` | `try? planCache.load()` 把文件损坏/I/O 失败当成不存在，随后 suggested 路径可创建新记录并覆盖原 confirmed 数据。 | 先保存带 `confirmedAlarm/confirmedPlan` 的记录，再损坏或临时阻断缓存读取，同时让日历返回可生成 suggested 的候选；当前实现可能静默写回不含 confirmed 字段的新记录。 | 区分 missing 与 readFailed；读取失败返回 stale/unavailable 且禁止本轮写回，保存失败保持可观察状态。 |
| 隐患 | `Packages/CoreDomain/Sources/IDs.swift:24-31, 106-112`; `Packages/CoreDomain/Sources/MorningTemplate.swift:8-54` | 合成 `Decodable` 可绕过可失败构造器的不变量，接受空 DomainID、负数/超界 Minutes 或格式字段组合错误的 MorningTemplate。 | 直接解码含空 `rawValue`、`{"value":-1}`、`{"value":1441}`，或 inPerson 缺 travel/arrivalBuffer 的 JSON；需由 A 的测试确认当前合成行为。 | 为所有带不变量的类型实现自定义 `init(from:)`，复用现有验证构造器，非法数据抛 `DecodingError.dataCorrupted`。 |
| 隐患（需运行时验证） | `Packages/WeatherCore/Sources/WeatherKitProvider.swift:233-245` | One-shot 定位使用 checked continuation，但没有任务取消处理或有限超时；没有 delegate 回调时会长期保留 resolver、manager 和 continuation。 | 开始 current-location 请求后取消调用 Task，或在权限弹窗未处理/定位服务不回调的环境保持等待；观察任务是否永不结束。 | 用 `withTaskCancellationHandler` 和注入超时统一走 MainActor 上“恰好一次”结束逻辑，停止定位、清空并恢复 continuation。 |
| 代码味道 | `Packages/LifecycleCore/Sources/SettingsBacking.swift:115-120` | `try? contentsOfDirectory` 把目录不存在和目录读取失败都返回为删除 0 条成功。 | 创建含设置 JSON 的目录后令目录枚举失败（权限或注入 FileManager error），调用 `removeAll()`；当前返回 0 而非抛错，删除协调可能误报成功。 | 只把明确的 file-not-found 映射为 0；其他枚举错误原样抛出。 |
| 代码味道 | `Packages/TestSupport/Sources/FakeCalendarProvider.swift:108-123` | `@unchecked Sendable` broadcaster 从同步 `makeStream`、`onTermination` 和 actor 的 `broadcast` 无锁并发读写同一 Dictionary。 | 并行循环创建/释放 `changes` stream，同时调用 `emit`；在 Thread Sanitizer 下观察数据竞态或 Dictionary 变异期间迭代。 | 用锁保护注册、移除及快照复制，或改为 actor 化异步注册表；移除无保护的 `@unchecked Sendable`。 |

## 当前验证

- `swift test --disable-sandbox`：330 executed / 0 failures / 5 skipped；
- `AlarmPlanCoordinatorTests`：20 executed / 0 failures；`AnalyticsCoreTests`：9 executed / 0 failures；
- `swift build -c release --disable-sandbox`：通过；
- `git diff --check`：通过；
- Xcode/iOS：本轮未重复运行；当前 Codex 进程仍受 SwiftPM/CoreSimulator sandbox 限制，不能记为通过。

## 合并纪律

- CR-007、CR-008 获批前不得实施相应 Schema/保留策略；
- A 所有六项由 A 在独立分支修复并由 B 严格只读复审；
- 本轮只更新现有 PR #4 分支；PR 必须保持 Draft / Open / 未合并。
