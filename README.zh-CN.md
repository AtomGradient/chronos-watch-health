# Chronos Watch Health

[English](README.md) | 简体中文

基于 [Chronos SDK 0.6.17](https://github.com/AtomGradient/chronos-kit) 构建的 Apple Watch 与 iPhone 本地健康记忆示例工程。手表端在不运行语言模型的情况下本地记录心率、HRV、睡眠与佩戴状态窗口，将记忆加密打包同步给配对的 iPhone；手机端在本地完成个体基线偏移分析与健康问答上下文检索。

## 环境要求

- macOS 14.0 及以上（Apple Silicon `arm64`）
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

## 开源协议

Apache License 2.0，详见 [LICENSE](LICENSE)。
