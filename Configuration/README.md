# Configuration/

构建与签名配置目录（feature flag、构建变体、权限说明与本地签名覆盖）。

- `Base.xcconfig` 使用中性的开发 Bundle ID，并依据 Apple 官方 AlarmKit 文档加入
  `NSAlarmKitUsageDescription`。当前官方资料没有要求额外 AlarmKit entitlement，仓库不猜测或添加。
- `LocalSigning.xcconfig.example` 只提供占位说明；实际 `LocalSigning.xcconfig` 已被 `.gitignore`
  排除，开发者可在本机填写自己的 Team ID 与开发 Bundle ID。
- 规则：
  - 不提交签名、证书、Team ID、生产 Bundle ID、密钥（AGENTS.md §8.7）；
  - 本目录只在集成 PR 或经双方协调后修改（AGENTS.md §13）；
  - Wake Check 第二闹钟方案的 feature flag 默认关闭，开启前置条件见 ADR-0002；
  - 不提交 `LocalSigning.xcconfig`，也不把本地签名错误或设备标识原文写入仓库。
