# B4 Test Matrix

最后更新：2026-08-20

## Automated verification

| 场景 | 环境 | 状态 | 证据/备注 |
|---|---|---|---|
| Swift parser（B 新增源码与测试） | Apple Swift 6.3.3 CLT | Passed | 每个新增 `.swift` 文件执行 `swiftc -frontend -parse` |
| 禁止系统框架越界扫描 | `rg` | Passed | B 模块无 AlarmKit/EventKit/WeatherKit/SwiftData 直接导入；真实 AlarmKit adapter 尚未实现 |
| 禁止不确定时间源/伪提醒扫描 | `rg` | Passed | B 模块无 `Date.now`、后台 `Timer`、`UNUserNotification` |
| SwiftPM production build | Apple Swift 6.3.3 CLT（target macOS 14） | Passed | 全部 production targets 构建成功；SDK interface 6.3.2 mismatch 仅以 compiler diagnostic downgrade 绕过 |
| 全部 XCTest 源码类型检查 | 临时本地 XCTest API stub（不入库） | Passed | 所有原有/新增测试编译至最终 link；系统缺失真实 XCTest 库，不能声称测试已执行 |
| B 关键事务运行时验证 | 临时 SwiftPM executable（验证后移除） | Passed | `B_MANUAL_VERIFICATION_PASS checks=15`：幂等、补偿、orphan、reconcile、Wake、Audio、Motion、Analytics、Deletion |
| 正式 `swift test` 执行 | 完整 Xcode 或官方 Swift Linux 容器 | Blocked | CLT 无 XCTest module；Docker Hub 多次连接失败/`unexpected EOF` |
| App build / SwiftUI Preview | Xcode + iOS SDK | Blocked | 本机没有完整 Xcode |

## Real-device verification

以下项目均需要记录设备型号、iOS build、Xcode build、权限前置、步骤、预期、实际和非敏感日志。当前没有真机/完整 Xcode，全部为 **Not run**。

| 场景 | 预期 | 当前状态 |
|---|---|---|
| AlarmKit 首次正式确认授权 | Onboarding/试听不请求；首次确认才请求 | Not run |
| 一次性主闹钟 | 系统排程 + 本地持久化后才显示成功 | Not run |
| 重复 commandID | 不创建重复系统闹钟 | Not run |
| 新 commandID 重复确认 | 拒绝并保持原闹钟 | Not run |
| 持久化失败补偿成功 | 新建系统闹钟被安全取消，可同 commandID 重试 | Not run |
| 补偿失败/orphan | 保留最小恢复记录，阻止盲目重试 | Not run |
| 前台/后台/强杀/重启 | 本地记录与系统状态可 reconcile | Not run |
| 静音/专注模式 | 记录真实 AlarmKit 行为，不做产品推测 | Not run |
| Open App / Snooze | 每个 RingMode 只展示系统真实支持的次操作 | Not run |
| 自定义声音缺失 | 回退系统默认且排程继续 | Not run |
| Wake Check 第二闹钟 | flag 默认关闭；验证后才允许开启 | Not run |
| 权限撤销后恢复 | 打开系统设置 → 返回 → reconcile → 同 commandID 重试 | Not run |
| 本地有/系统无 | `systemMismatch/needsAttention` | Not run |
| 系统有/本地无 | `systemMismatch/needsAttention`，不伪造成功 | Not run |
| 删除未来闹钟 | 先确认影响；取消+核对成功后才删本地引用 | Not run |
| Reduce Motion | 天气场景完全静止 | Not run |
| Reduce Transparency / Increase Contrast | 使用更实背景且状态不只靠颜色 | Not run |
| 最大辅助字号 / VoiceOver | 内容可达；主操作顺序清晰；按钮不小于 44pt | Not run |

## Release gate

当前结论：**Blocked**。纯 Swift 安全核心可以评审和合并；AlarmKit/AppIntents/Liquid Glass/App target 不具备发布完成证据，不能描述为 release-ready。
