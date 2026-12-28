# Chronos Watch Health

[English](README.md) | 简体中文 · [![License: MITNC-1.1 + No Claude](https://img.shields.io/badge/License-MITNC--1.1%20%2B%20No%20Claude-red.svg)](LICENSE)

基于 [Chronos SDK 0.8.0](https://github.com/AtomGradient/chronos-kit) 构建的 Apple Watch 与 iPhone 本地健康记忆示例工程。手表端在不运行语言模型的情况下通过 `v0.8.0` `PASSIVE_OBSERVATION` 零阻塞快道记录心率、HRV、睡眠与佩戴状态窗口，将加密记忆增量与 `256d` 联邦认知句柄同步至配对的 iPhone 或 Mac（`Chronos Jarvis`），记录健康提醒采纳/忽略回执（`V9SP`），并在端侧完成个体基线偏移分析与跨节点联合检索。

## 真机运行截图

以下为 Apple Watch 真机（`ChronosPulseWatch` `0.8.0`）与配对 iPhone 真机（`ChronosPulse` `0.8.0`）的实拍运行界面：

| Apple Watch 手腕生理基线静默学习 | Apple Watch 线索更新与 X25519 加密同步 |
| :---: | :---: |
| ![Apple Watch 手腕生理基线学习](assets/screenshots/00-apple-watch-wrist-learner.png) | ![Apple Watch 端到端加密同步](assets/screenshots/04-apple-watch-encrypted-sync.png) |
| 手表端零大模型本地记录在腕佩戴状态与 HRV、静息心率、睡眠时间窗口。 | 结合主观作息线索更新历史记忆理解，并通过配对 iPhone 公钥端到端加密同步。 |

| iPhone 多日个体生理基线偏移 | iPhone 相关记忆摘要与生理解读 | iPhone 无关提问隐私保护 |
| :---: | :---: | :---: |
| ![首页个体生理基线看板](assets/screenshots/01-home-physiological-baseline.png) | ![相关记忆摘要与生理偏移解读](assets/screenshots/02-structured-memory-capsule-insight.png) | ![未调用个人记忆（隐私保护）](assets/screenshots/03-privacy-unrelated-query-shield.png) |
| 加密同步 5 日 HRV、睡眠与心率个体基线对比，融合主观作息线索并生成个性化追问。 | 本地检索相关生理窗口与生活线索（相关记忆摘要），为健康问答提供依据。 | 面对与个人健康无关的问题时未调用个人记忆（隐私保护），防止隐私外泄。 |

## 环境要求

- macOS 14.0 及以上（Apple M 系列芯片 `arm64`）
- Xcode 16.0 及以上（含 Swift 5.9+）
- 可选：`brew install xcodegen`（用于生成 `.xcodeproj` 工程）

## 快速开始

无需真机或模拟器，直接在命令行验证手表窗口记录、跨设备公钥加密导出、基线偏离分析与记录擦除：

```bash
git clone https://github.com/AtomGradient/chronos-watch-health.git
cd chronos-watch-health
swift test
```

## 使用 Xcode 模拟器体验

生成并打开 Xcode 工程：

```bash
xcodegen generate
open ChronosWatchHealthApp.xcodeproj
```

选择任意 iPhone 模拟器运行 `ChronosPulse` Scheme，点击首页的**免真表一键体验：注入 5 日手腕记忆接力**，即可体验 5 天合成生理数据从手表端加密同步到手机端、补充作息/咖啡因线索以及健康问答的完整流程。

## 扩展文档

- **中国大陆模型镜像（魔搭 ModelScope）**：在 iPhone 或 Mac 端配合本地 Chronos 模型运行时，可先设置 `export CHRONOS_MODEL_MIRROR=modelscope` 从[魔搭 ModelScope 组织空间](https://modelscope.cn/organization/AtomGradIent)下载模型。
- [构建指南与代码参考](docs/GUIDE.zh-CN.md) — iOS 与 watchOS 命令行编译、真机签名配置、核心 Swift 接口用法与目录结构。若你使用编程 Agent 二次开发，可直接让其阅读 [`docs/GUIDE.zh-CN.md`](docs/GUIDE.zh-CN.md) 与 [`Package.swift`](Package.swift)。

## 开源与使用协议

[MIT + No Capture & No Claude 协议（`MITNC-1.1` + 禁止 Anthropic / Claude 附加条款）](LICENSE) — Source-Available 源码可用协议（非 OSI 开源协议）。除被排除方外，允许个人与商业免费使用；**明确禁止 Anthropic, PBC 及其关联方与 Claude、Claude Code、ClaudeBot 等一切相关产品、爬虫、训练与评测系统使用，同时排除任何抓公开数据却对公众实施非对称研究封锁或 VIP 准入设限的 AI 实验室**。
