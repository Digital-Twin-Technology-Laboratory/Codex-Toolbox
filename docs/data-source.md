# Codex Toolbox 数据源说明

1.4.1 起，榜单与历史统一通过稳定的数据接口读取。服务端负责抓取、转换和校验，支持动态调整；现有协议范围内的适配无需软件更新。协议与运维细节见 [managed-radar-v1.md](managed-radar-v1.md)。

## 1.5.0

四类接口共用 `https://toolbox.zy3dprint.cn/api/codex-toolbox/v1/`，路径和 v1 格式保持稳定。2026-12-20 已切换至新接口。升级保留快照，首次向新 URL 完整下载，之后在相同 URL 使用对应校验器。推荐的合法空态保留旧缓存。上游异常时，已有榜单继续可读，手动刷新显示失败。

推荐接口不可用时，可读取[雷达站首页](https://codexradar.com/)站长明确指定的结构化推荐。当前对应日常开发、难题攻坚和后台自动化三个场景，不用电脑自动化等其他类别填补龙虾类任务，不合成评分或更新时间。

API 等值价格独立核对 [OpenAI API 价格总表](https://developers.openai.com/api/docs/pricing.md)的 Standard、Fast 及上下文分档。八个 GPT-6 系列型号的离线记录来自 2026-12-17 核对的官方表，按 v1 使用 30 分钟缓存写入价格。未将 12 小时缓存、Batch 或 Ultrafast 价格代入。仅允许在核对后 180 天内补充历史上从未出现的型号，不覆盖已有价格，不追溯生效，不能据此标记在线核价成功。[订阅速度计费](https://learn.chatgpt.com/docs/pricing?codex-pricing-speed=fast)另受套餐及用量类型影响。

四题费用和耗时分别按 API 等价估算合计、四题用时合计解释。精确成绩时间转换为设备时区，日期不换日。标准 Credits 交叉核对 [OpenAI 个人及 Business 费率表](https://help.openai.com/en/articles/12642688-chatgpt-rate-card-for-plus-pro-and-business)与[企业及教育费率表](https://help.openai.com/en/articles/11481834-chatgpt-rate-card-for-enterprise-and-edu-credit-based-pricing)中明确适用于 Codex 的同型号条目。仅使用单位和数值一致的记录，不推算快速模式倍率或 API 价格。

1.5.0 在 v1 费率版本中增加可选的 `fast_plan_rates`。服务端每轮核对两张帮助表中的 Fast 条款，按已复核的速度分组限定范围。Plus、Pro 只采用套餐内与另购倍率一致的三个型号。Business、team 的八个型号按优惠期内标准费率计算，截止日按 UTC 包含当天。套餐、用量或期限不足以确定倍率时不估算。既有 `fast_multipliers` 继续服务历史型号。

官方 API 总表可一次核对 12 个型号。2026-12-20 已启用[独立 GitHub 采集工作流](https://github.com/Digital-Twin-Technology-Laboratory/Codex-Toolbox/actions/workflows/collect-openai-prices.yml)，计划每 4 小时采集。直连有 HTTP 或网络错误时，服务从固定的公开文件读取 12 小时内的采集结果，复验并记录原采集时间及直连错误。重复交付不会延长有效期。GPT-5.6 Sol 的 Fast 价格暂按分档总表，官方页面差异见[验证记录](verification/v1.5.0-build66.md)。

## 历史兼容行为

- 客户端默认每 30 分钟刷新，沿用用户原有设置及按需刷新；同一时刻重复请求合并，支持 ETag/304。
- 来源署名仍保留 Codex Radar。数据适配不代表原始评测由 Codex Toolbox 完成。
- 源成绩日期、服务端同步时间和客户端检查时间分别记录；上游未提供成绩日期时明确显示未提供，不将抓取时间冒充成绩时间。
- 首版默认提供旧 DeepSWE 历史数据；恢复 85 个旧缓存档位的评分及 36 个 GPT 档位费用的数值对照通过。非 GPT 费用和 Radar 综合成本指数尚未验证恢复，因此不补造数值。
- 新 Radar Bench 由服务端预览、验证后显式启用；只有评分时费用/耗时及相关综合榜暂无数据。不同基准及统计口径不拼接。
- 服务端失败保留已发布快照；服务端不可达时客户端保留本地缓存。1.4.0 的 `radar-intelligence-efficiency-v2.json` 仍可读取，旧上游 ETag 不发送给新接口。
- 同口径历史由服务端汇总；旧历史费用缺乏统计口径时不混入费用趋势。没有真实成绩日期时不生成趋势点。
- Build 61 起，站长推荐、官方费率、API 价格分别读取同一 v1 目录的 recommendations.json、codex-rate-card.json、api-price-card.json。服务端集中适配；客户端清除旧源校验标识并保留缓存，实验开关与原 UI 不变。账户、Token、本机统计和软件更新链路不迁移。
- 原 GitHub 费率任务只镜像服务端已验证发布，供旧客户端使用；不再独立采集上游。所有历史费率保留，回退以新的生效版本恢复价格。

## 归属与授权状态

原始评测数据来自 [Codex 雷达](https://codexradar.com/)，Codex Toolbox 不是其官方客户端。公开 URL 可访问不等于自动获得再分发或商业使用授权；公开发布、大范围分发或商业使用前应核对提供方声明及所需授权。此说明不把服务端转换表述为拥有上游数据版权。

服务端只提供公开模型评测聚合结果，不上传用户的 Codex 账户、Token 日志、客户端偏好，也不发布原始逐题记录中的参与者资料。其他本地功能的只读边界见 [privacy.md](privacy.md)。
