# Chronos Watch Health (`ChronosPulse`)

[![ChronosLearnKit](https://img.shields.io/badge/ChronosLearnKit-v0.6.15%2B-2ea44f)](https://github.com/AtomGradient/chronos-kit)
[![Platforms](https://img.shields.io/badge/Platforms-watchOS%2010%2B%20%7C%20iOS%2018%2B%20%7C%20macOS%2014%2B-007aff)](Package.swift)
[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

**Apple Watch + iPhone On-Device Continual-Learning Health Memory Companion**  
**Apple Watch + iPhone 端侧持续学习健康记忆助手（100% 绑定公网 `ChronosLearnKit v0.6.15+`，零云端上传）**

> [中文教程](#-中文手把手教程5-分钟跑通) · [English Guide](#-english-guide-5-minute-quickstart) · [Architecture](#-系统架构--system-architecture) · [Core Code Walkthrough](#-核心代码导读--core-code-walkthrough)

---

## 系统架构 / System Architecture

`chronos-watch-health` 展示了如何仅依赖 `~1.5 MiB` 零大模型推理依赖的 [`ChronosLearnKit`](https://github.com/AtomGradient/chronos-kit) 在手腕穿戴设备上实现**亚毫秒级增量学习、主观线索跨跳重解释（Causal Reinterpretation）、`X25519` 零裸密钥跨设备加密迁移**以及**防串槽结构化记忆胶囊路由（`ZERO_GATE`）**。

```mermaid
flowchart LR
    subgraph Watch["Apple Watch (watchOS 10+)"]
        HK["HealthKit 闭合生理窗口<br/>(Sleep / RHR / HRV / HR / Temp)"] --> WN["WatchHealthLearnerNode<br/>(ChronosMemory)"]
        WN -->|"亚毫秒加密入账"| WHC["Hot H / Paged Cold C<br/>(AEAD Vault)"]
        WHC -->|"exportBundle(peerPubkey: chrpk1_...)"| BND["零裸密钥便携包<br/>(.chronosbundle)"]
    end

    BND -->|"WCSession.transferFile<br/>点对点加密投递"| PN

    subgraph Phone["Paired iPhone (iOS 18+)"]
        PN["PhoneHealthCompanionNode<br/>(importBundle)"] --> PHC["Synced Hot H / Cold C"]
        CLUE["用户主观生活线索<br/>(如：熬夜 / 浓咖啡 / 训练)"] -->|"remember + replay"| PHC
        PHC -->|"analyzePersonalBaseline()"| BRIEF["个体基线偏离评估 & 锁屏卡片"]
        PHC -->|"askHealthQuestion() + ZERO_GATE"| LLM["结构化防串槽记忆胶囊 (Format=3)<br/>可 3 行闭包接入本地或外部 LLM"]
    end
```

### 核心特性 / Highlights

1. **零私有依赖**：`Package.swift` 100% 绑定公网 SwiftPM `https://github.com/AtomGradient/chronos-kit.git`（`from: "0.6.15"`，`ChronosLearnKit`）。
2. **手腕亚毫秒增量入账**：`WatchHealthLearnerNode` 按闭合时间窗口（`boundedWindow`）采集生理通道数据，并记录在腕/充电状态（`device:wrist_wear`）。
3. **零裸密钥跨设备认知延续**：iPhone 生成主权 `X25519` 设备公钥令牌（`chrpk1_...`），Apple Watch 调用 `ChronosMemory.exportBundle(to:peerPubkey:)` 加密封包，全程无明文主密钥落盘或跨网传输。
4. **新线索重解释旧经历 & 物理级被遗忘权**：补充「昨晚熬夜改方案、中午喝了双份冰美式」后触发冷库重解释；调用 `ChronosMemory.purge(...)` 可物理擦除敏感记录并写入 `32 B` HMAC 墓碑。
5. **免真表一键体验**：既支持在命令行直接 `swift test` 跑通完整跨设备加密接力测试，也在 iOS / watchOS App UI 内置了一键注入 5 日合成生理流接力按钮。

---

## 中文手把手教程（5 分钟跑通）

### 环境要求

- macOS 14.0+（Apple Silicon `arm64`）
- Xcode 16.0+（含 Swift 5.9+ 工具链）
- （可选，用于生成 `.xcodeproj`）：`brew install xcodegen`

### 第一步：克隆仓库并一键运行端侧记忆与跨端加密接力测试（免真表/免模拟器）

无需连接真机，直接在终端运行 SwiftPM 单元测试套件，实测 **Apple Watch 5 日生理窗口入账 -> `X25519` 零裸钥加密导出 -> iPhone 导入与个体基线偏离检测 -> `ZERO_GATE` 防串槽问答 -> `purge` 物理擦除**：

```bash
git clone https://github.com/AtomGradient/chronos-watch-health.git
cd chronos-watch-health
swift test
```

看到 `Executed 3 tests, with 0 failures` 即表示 `ChronosLearnKit v0.6.15+` 在本机验证通过。

### 第二步：生成 Xcode 工程并编译 iOS + watchOS 四大组件

仓库内置了 `project.yml`（含 `ChronosPulse` iOS App、`ChronosPulseIOSWidget` 锁屏灵动岛卡片、`ChronosPulseWatch` 手表端 App、`ChronosPulseWatchWidget` 表盘复杂功能小组件）：

```bash
xcodegen generate

xcodebuild -project ChronosWatchHealthApp.xcodeproj \
  -target ChronosPulse -configuration Release -sdk iphoneos \
  SYMROOT="$PWD/DerivedData/Products" OBJROOT="$PWD/DerivedData/Intermediates.noindex" \
  ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO ASSETCATALOG_COMPILER_APPICON_NAME="" \
  CODE_SIGNING_ALLOWED=NO build

xcodebuild -project ChronosWatchHealthApp.xcodeproj \
  -target ChronosPulseWatch -configuration Release -sdk watchos \
  SYMROOT="$PWD/DerivedData/Products" OBJROOT="$PWD/DerivedData/Intermediates.noindex" \
  ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO ASSETCATALOG_COMPILER_APPICON_NAME="" \
  CODE_SIGNING_ALLOWED=NO build
```

### 第三步：在 Xcode 双模拟器免真表交互体验

1. 打开生成的工程：`open ChronosWatchHealthApp.xcodeproj`。
2. 在 Xcode 顶部设备栏选择一个配对的 **iPhone + Apple Watch Simulator**（或单独选择任意 iPhone 模拟器运行 `ChronosPulse` Scheme）。
3. App 启动后，直接点击首页的 **「免真表一键体验：注入 5 日手腕记忆接力」**：
   - 系统会在后台沙箱模拟 Apple Watch 连续学习 4 天平稳睡眠/心率/HRV 基线 + 第 5 天熬夜高压后的生理偏移，使用 iPhone 的 `chrpk1_...` 公钥加密封包并导入 iPhone。
   - 点击 **「喝了浓咖啡」/「熬夜了」** 预设胶囊，体验新线索对历史生理波动的因果归因更新。
   - 在提问框输入健康问题查看 `Format=3` 防串槽结构化记忆胶囊；或输入无关问题（如“明天东京天气如何”）验证 **`ZERO_GATE` 零记忆泄漏**。

### 第四步：Apple Watch + iPhone 真机签名部署

1. 在 Xcode 中打开 `ChronosWatchHealthApp.xcodeproj`，选中全部 4 个 Target（`ChronosPulse`、`ChronosPulseIOSWidget`、`ChronosPulseWatch`、`ChronosPulseWatchWidget`）。
2. 在 **Signing & Capabilities** 面板中：
   - 将 **Team** 切换为你自己的 Apple Developer Team；
   - 将 `PRODUCT_BUNDLE_IDENTIFIER` 前缀 `com.atomgradient.chronospulse` 与 App Group `group.com.atomgradient.chronospulse` 改为你名下唯一的反向域名标识（同步更新 `WatchHealthConstants.watchAppGroupID` 与 `.entitlements`）。
3. 连接已配对的 iPhone 与 Apple Watch 真机（开启开发者模式），分别运行 `ChronosPulse` 与 `ChronosPulseWatch`，首次启动授权 HealthKit 只读权限即可开始在腕静默持续学习。

---

## English Guide (5-Minute Quickstart)

### Prerequisites

- macOS 14.0+ on Apple Silicon (`arm64`)
- Xcode 16.0+ (Swift 5.9+)
- Optional (for `.xcodeproj` generation): `brew install xcodegen`

### 1. Run the End-to-End Continual Learning & Encrypted Relay Tests

No physical Apple Watch is required to verify the core learning, `X25519` zero-raw-key bundle migration, personal baseline shift detection, `ZERO_GATE` anti-bleed routing, and cryptographic `purge`:

```bash
git clone https://github.com/AtomGradient/chronos-watch-health.git
cd chronos-watch-health
swift test
```

### 2. Generate the Xcode Project & Verify iOS + watchOS Builds

```bash
xcodegen generate

xcodebuild -project ChronosWatchHealthApp.xcodeproj \
  -target ChronosPulse -configuration Release -sdk iphoneos \
  SYMROOT="$PWD/DerivedData/Products" OBJROOT="$PWD/DerivedData/Intermediates.noindex" \
  ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO ASSETCATALOG_COMPILER_APPICON_NAME="" \
  CODE_SIGNING_ALLOWED=NO build

xcodebuild -project ChronosWatchHealthApp.xcodeproj \
  -target ChronosPulseWatch -configuration Release -sdk watchos \
  SYMROOT="$PWD/DerivedData/Products" OBJROOT="$PWD/DerivedData/Intermediates.noindex" \
  ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO ASSETCATALOG_COMPILER_APPICON_NAME="" \
  CODE_SIGNING_ALLOWED=NO build
```

### 3. Simulator Walkthrough & Real-Device Deployment

- **Simulator (No Physical Watch Needed)**: Open `ChronosWatchHealthApp.xcodeproj` in Xcode, run the `ChronosPulse` scheme on any iOS Simulator, and tap **"Inject 5-Day Wrist Memory Relay"** on the home screen to experience the full Watch-to-iPhone encrypted cognitive bundle flow, lifestyle clue reinterpretation, and `ZERO_GATE` query routing.
- **Physical iPhone + Apple Watch**: Select your personal **Development Team** under **Signing & Capabilities** for all 4 targets, customize the bundle identifier prefix and App Group ID (`group.<your-org>.chronospulse`), and run on your paired devices.

---

## 核心代码导读 / Core Code Walkthrough

### 1. 手表端亚毫秒生理窗口写入与零裸钥加密导出 (`Sources/WatchHealthCore/WatchHealthLearnerNode.swift`)

```swift
import ChronosLearnKit
import WatchHealthCore

// 1. iPhone 获取本机主权 X25519 设备公钥令牌 (chrpk1_...)
let phonePubkey = try PhoneHealthCompanionNode.devicePublicKey()

// 2. Apple Watch 写入闭合生理窗口与主观线索
let watch = try WatchHealthLearnerNode(stateDirURL: watchStateURL)
try watch.ingestObservation(
    HealthWindowObservation(
        channel: "hrv",
        observedAtUtc: "2026-11-22T07:50:00Z",
        value: 34.0,
        unit: "ms_sdnn",
        motion: "resting"
    )
)

// 3. 仅针对配对 iPhone 公钥加密导出便携认知包（零明文密钥暴露）
let gen = try watch.commitAndExportBundle(to: bundleURL, peerPhonePubkey: phonePubkey)
```

### 2. iPhone 端验签导入、基线评估与 3 行闭包接入推理 (`Sources/WatchHealthCore/PhoneHealthCompanionNode.swift`)

```swift
let phone = try PhoneHealthCompanionNode(syncedStateDirURL: phoneStateURL)
try phone.importWatchBundle(from: bundleURL)

// 纯 CPU 评估个体多日生理基线偏离
let summary = try phone.analyzePersonalBaseline(nowUtcIso: "2026-11-22T15:10:00Z")

// 结构化防串槽记忆路由（无关问题自动触发 ZERO_GATE 返回 0 记忆槽位）
let answer = try phone.askHealthQuestion("昨晚熬夜 冰美式咖啡 hrv rhr sleep") { routedCapsule, question in
    myOnDeviceOrExternalLLM(routedCapsule, question)
}
```

---

## 目录结构 / Repository Layout

- [`Package.swift`](Package.swift) — 独立 SwiftPM 包定义，100% 依赖公网 `AtomGradient/chronos-kit` (`>= 0.6.15`)
- [`project.yml`](project.yml) — XcodeGen 工程规约（iOS App + iOS Live Activity Widget + watchOS App + watchOS Complication Widget，零硬编码个人 Team ID）
- [`Sources/WatchHealthCore/`](Sources/WatchHealthCore/) — 跨端核心库（`WatchHealthLearnerNode`、`PhoneHealthCompanionNode`、结构化观测契约与 5 日合成示例流）
- [`WatchApp/`](WatchApp/) & [`WatchWidget/`](WatchWidget/) — Apple Watch 端静默采集器、`WCSession` 投递器与表盘小组件
- [`iOSApp/`](iOSApp/) & [`iOSWidget/`](iOSWidget/) — iPhone 端生理节律看板、免真表一键模拟接力、线索补充与灵动岛卡片
- [`Tests/WatchHealthCoreTests/`](Tests/WatchHealthCoreTests/) — 端到端加密迁移、基线偏移、`ZERO_GATE` 与 `purge` 物理擦除自动化测试

## License

Licensed under the [Apache License, Version 2.0](LICENSE).
