# 情境闹钟 UI 设计总览

> 设计快照：2026-09-03。本文归档本次设计讨论中的 **17 个界面 + 1 张风格参考板**，包括 7 个主流程界面和其他备选方案。PNG 已随文档提交，可直接在 GitHub 查看，不依赖本地绝对路径或临时截图地址。
>
> **状态：视觉设计归档，非实现验收、非已批准 PRD/ADR。** 最新猫咪视觉主方案为第 07 张「回头猫 · 自然尾巴搭卡」。第 01–06 张为流程参考稿，不意味着所有产品参数与仓库契约已对齐。Figma 中含“AlarmKit”的画板名称沿用设计讨论命名，不证明该整屏能够自定义到系统响铃界面。
>
> 本文不改变 [根目录协作规则](../../AGENTS.md)、[产品基线](../PRD/PRD_v1.0_iOS_product_baseline.docx)、已冻结 Contracts 或 Accepted ADR。冲突按仓库事实源优先级处理。

## 1. 主流程 · 7 个界面

流程关系：日历授权 / 手动跳过 → 准备时间 → 明天首页 → 添加重要安排 → 确认明早计划 → 实际排程成功 → 次日响铃概念。
若已有可用日历事件，可直接生成建议计划，不必经过空状态与手动添加。

| 01 · 日历授权引导 | 02 · 准备时间设置 |
| --- | --- |
| ![日历授权引导](images/01-calendar-permission.png) | ![准备时间设置](images/02-preparation-time.png) |
| [Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=47-2) | [Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=55-2) |

| 03 · 明天首页 · 首次空状态 | 04 · 添加明天的重要安排 |
| --- | --- |
| ![明天首页 · 首次空状态](images/03-tomorrow-empty.png) | ![添加明天的重要安排](images/04-add-commitment.png) |
| [Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=61-2) | [Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=66-2) |

| 05 · 确认明早计划 | 06 · 明天首页 · 闹钟设置成功 |
| --- | --- |
| ![确认明早计划](images/05-confirm-plan.png) | ![明天首页 · 闹钟设置成功](images/06-alarm-scheduled.png) |
| [Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=70-2) | [Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=74-2) |

### 07 · 最新回头猫视觉主方案

![最终回头猫 · 自然尾巴搭卡](images/07-cat-final-natural-tail.png)

[Figma 可编辑源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=142-2)

当前保留的视觉选择：

- 回头猫是主角；白色身体、黑色眼斑、自然弯曲的黑尾巴，沿用原形象。
- 干净的近白底色；右侧仅三枚低对比猫爪，不做满屏图案。
- 时间居中且优先可读，角色左侧保留「早呀，今天慢慢来」。
- 黄色日程卡比早期版更宽、更高；猫咪尾巴自然搭在卡片上。
- 尾巴前景复用原图局部裁切，与背景中的猫咪准确重合，**不再额外拼接一条人工黑色曲线**。
- 底部「稍后醒来 / 停止」集中在一张左右滑动概念卡中。具体系统映射与无障碍替代待验证，不能以此覆盖系统控制。

## 2. 各页意图与状态边界

| 编号 | 页面职责 | 实现时必须保留的边界 |
| --- | --- | --- |
| 01 | 解释日历连接价值、读取范围与隐私；允许跳过 | 不把授权作为手动模式的前提；权限说明应反映真实数据处理 |
| 02 | 设置默认准备时间、通勤缓冲、早晨类型 | 后续可修改；偏好不是已确认计划，不直接排程 |
| 03 | 没有候选事件时的首页空状态 | 明确未自动设置闹钟；保留手动入口 |
| 04 | 手动输入重要安排、开始时间、线上/出门和地点 | 必填验证；通勤来源按已批准规则，不暗示已接入实时地图 |
| 05 | 解释建议起床/出门时间，用户明确确认 | 首次正式确认才请求闹钟权限；确认前不创建正式闹钟 |
| 06 | 展示实际排程成功与计划摘要 | 必须有可核对的 AlarmKit ID 和本地状态，失败不可展示成功 |
| 07 | 回头猫陪伴主题的响铃视觉探索 | 系统控制边界、可定制范围、手势和真机行为均不能由静态稿证明 |

## 3. 视觉语言

- **风格方向**：BingBang 参考的黑白手绘、低信息密度、短句陪伴感；功能区保持清晰的系统字体。
- **颜色**：近白背景、墨黑主信息、柔黄日程卡；橙色只作为状态/行动点缀。浅灰猫爪为装饰。
- **字体**：时间、日期与操作强调读数准确；手写感只用于短句和情绪标签。最终应选择合法授权字体，并保留 Dynamic Type。
- **线条**：圆润、不僵硬，允许轻微不规则；日期圈不能机械地画成粗重正圆。插画与装饰线条应保持一致。
- **层级**：背景 → 角色 → 日程卡 → 尾巴局部前景 → 功能控制；尾巴只轻触卡片，不能遮挡文字。
- **Liquid Glass**：仅作为状态和交互控制层的轻微材质方向，不把插画、正文或整张便签玻璃化；静态导出不等于真实 SwiftUI Liquid Glass 实现。
- **参考归属**：BingBang 字样与风格板中的商店截图仅作设计参考；本文不主张其商标、插画或字体授权。对外发布前需确认项目正式命名与素材使用权。

## 4. 已知差异 · 开发前必须对齐

| 项目 | 图中表现 | 仓库规则 / 本次处理 |
| --- | --- | --- |
| Snooze 时长 | 最新图中仍为「10 分钟」 | [ADR-0001](../ADR/ADR-0001-alarm-secondary-action-open-vs-snooze.md) 已批准 daily 为 **9 分钟**。原图留档不改，开发必须用 9 分钟；不是新产品决策 |
| 系统响铃界面 | 全屏猫咪、日历桌面、自定义左右滑动卡 | [AlarmKit Capability Spike](../Spike/AlarmKitCapability.md) 未证明这些整屏布局和手势可以配置到系统 Alert。只归档为概念；不能用自绘界面取代可靠系统闹钟 |
| 系统次操作 | 原稿主要展示稍后醒来 + 停止 | ADR-0001：daily 次操作为 Snooze；importantDay 为 Open App，只有一个可选次操作。不能同时假定 Open 与 Snooze 可见，也不能假定 Stop 自动打开 App |
| 准备/通勤示例 | 准备页选了 20 分钟缓冲，确认页示例写 10 分钟 | 这些是独立静态例图，不是一条已验证的同一计划状态。实现应统一消费领域 View State，避免复制硬编码数值 |
| 日期/标题/地点 | 9 月 3 日、07:10、客户提案等 | 都是设计示例，非当前设备状态、真实用户日历或排程证据；上线前统一“今天/明天”的日期语义 |
| 天气建议 | 部分原稿为“带伞”等 | 遵守 WeatherKit 失败隐藏建议、退化中性场景，不修改正式闹钟 |
| 主题一致性 | 主流程前 6 页仍为早期工具型布局 | 本次只是归档，尚未把猫咪/暖白语言统一重绘到所有页 |
| 可访问性与真实设备 | 仅有浅色静态图片 | 深色、大字体、VoiceOver、降低透明度、增强对比度、减少动态和真机响铃都未在本次验证 |

上表是归档提示，不对现有产品规则、公共契约或 ADR 做隐式修改。系统表面限制未核实前，不应把第 07 页作为已经可实施的 AlarmKit 系统 UI 规范。

## 5. 其他界面与历史备选

以下画板用于回顾，不替代第 07 页的最新猫咪主方向。保留每种当前画板方案，不把被弃用的人工尾巴接缝试验混作最终稿。

<details>
<summary>08 · 明天首页 · 初始建议态（备选）</summary>

![明天首页 · 初始建议态](images/08-tomorrow-suggested.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=34-2)

</details>

<details>
<summary>09 · 明天首页 · 手帐日历版（备选）</summary>

![明天首页 · 手帐日历版](images/09-journal-calendar-home.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=78-2)

</details>

<details>
<summary>10 · 明天首页 · 金毛陪伴版（备选）</summary>

![明天首页 · 金毛陪伴版](images/10-golden-retriever-home.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=84-2)

</details>

<details>
<summary>11 · 明天首页 · 回头猫咪版（备选）</summary>

![明天首页 · 回头猫咪版](images/11-looking-back-cat-home.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=88-2)

</details>

<details>
<summary>12 · 回头猫 · 方案 A · 尾巴沉入背景（备选）</summary>

![回头猫 · 方案 A · 尾巴沉入背景](images/12-cat-option-a.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=92-2)

</details>

<details>
<summary>13 · 响铃概念 · 日历桌面立体猫版（备选）</summary>

![响铃概念 · 日历桌面立体猫版](images/13-calendar-cat-alarm.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=94-2)

</details>

<details>
<summary>14 · 响铃概念 · 日历桌面冰棒版（备选）</summary>

![响铃概念 · 日历桌面冰棒版](images/14-calendar-popsicle-alarm.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=99-2)

</details>

<details>
<summary>15 · 响铃概念 · 日历桌面金毛版（备选）</summary>

![响铃概念 · 日历桌面金毛版](images/15-calendar-dog-alarm.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=99-72)

</details>

<details>
<summary>16 · 响铃概念 · 日历桌面黑白棒冰版（备选）</summary>

![响铃概念 · 日历桌面黑白棒冰版](images/16-calendar-monochrome-popsicle.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=102-2)

</details>

<details>
<summary>17 · 响铃概念 · 暹罗猫陪伴版（备选）</summary>

![响铃概念 · 暹罗猫陪伴版](images/17-siamese-cat-alarm.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=134-2)

</details>

## 6. 风格参考板

<details>
<summary>展开 BingBang UI 风格参考板</summary>

![BingBang 风格参考板](images/18-style-board.png)

[Figma 源稿](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5?node-id=2-2)

</details>

## 7. 文件与维护

- 本文：`Docs/Design/UI_DESIGNS.md`，所有设计的统一查看入口。
- 图片：`Docs/Design/images/`，18 张 PNG；手机画板 393 × 852，风格板 1600 × 2596。
- [设计清单](design-manifest.json)：编号、Figma 节点、图片路径和版本类别。
- 快照日期：2026-09-03；之后 Figma 的修改不会自动同步到本次 Git 归档。
- 原始 Figma 文件：[打开设计文件](https://www.figma.com/design/cl4rUR5r9QoEtQgfqFvIs5)。
- 本次范围：新增设计文档和图片，不改 App、Packages、Contracts、排程逻辑、账户、签名或用户数据。

