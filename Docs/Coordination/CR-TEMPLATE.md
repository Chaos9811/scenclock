# CR 模板（跨所有权变更 / 公共项变更）

> 适用：修改对方目录、公共依赖（Package.swift）、App 装配、Configuration、
> SwiftData Schema、Contracts/ 任一文档。依据 AGENTS.md 协调规则：先说明，后动手。

---

## CR-<序号>：<一句话标题>

- 发起人：<A / B>
- 日期：YYYY-MM-DD
- 关联 ADR / OPEN_DECISIONS 编号：
- 涉及关口（Gate 1–6）：

### 1. 变更动机
（为什么必须改？不改的后果？）

### 2. 变更范围
- 目录 / 文件清单：
- 是否触碰对方所有权目录：是 / 否（是 → 需对方 Approve）
- 是否触碰公共项（Package.swift / App / Configuration / Schema / Contracts）：是 / 否

### 3. 契约影响（Contract impact）
- 冻结契约是否变化：无 / 有（列出 Contracts/ 中条目与版本升级方式）
- 对 B 侧影响：
- 对 A 侧影响：

### 4. 隐私与可靠性影响（Data-Privacy / Reliability impact）
- 新增权限 / 数据采集：无 / 有（引用 PRD §17）
- best-effort 能力是否被描述为可靠：否（必须为否）

### 5. 验证证据（Verification）
- 已执行的测试及输出：（没有执行过的测试不得写成通过）
- 系统框架证据（真机 / SDK 文档摘录）：（不得凭记忆发明 API）

### 6. 回退方案
（如何撤销；是否影响已排程闹钟 / 用户数据）

### 7. 决议
- [ ] 双方 Approve
- [ ] 转入 Draft ADR / OPEN_DECISIONS
- 结论记录：
