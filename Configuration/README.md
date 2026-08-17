# Configuration/

构建与签名配置目录（feature flag、构建变体、entitlement 声明的文档化位置）。

- 状态：A0 阶段为空。真实配置（Bundle ID、AlarmKit entitlement 等）由开发者 B 在 B0/B1 依据 SDK 证据补齐。
- 规则：
  - 不提交签名、证书、Team ID、生产 Bundle ID、密钥（AGENTS.md §8.7）；
  - 本目录只在集成 PR 或经双方协调后修改（AGENTS.md §13）；
  - Wake Check 第二闹钟方案的 feature flag 默认关闭，开启前置条件见 ADR-0002。
