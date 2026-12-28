# Chronos Watch Health — 构建指南与代码参考

[English](GUIDE.md) | 简体中文

本文档提供 [`chronos-watch-health`](../README.zh-CN.md) 的命令行编译、真机签名部署、核心 Swift 接口示例及工程目录说明。

## 命令行无签名编译（iOS 与 watchOS）

使用 `xcodegen` 生成工程后，可在不配置开发者证书的情况下验证 iOS 与 watchOS 四组件编译：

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

## iPhone + Apple Watch 真机签名部署

1. 在 Xcode 中打开 `ChronosWatchHealthApp.xcodeproj`，选中全部 4 个 Target：`ChronosPulse`、`ChronosPulseIOSWidget`、`ChronosPulseWatch`、`ChronosPulseWatchWidget`。
2. 在 **Signing & Capabilities** 面板选择你的 Apple Developer Team。
3. 将 Bundle Identifier 前缀 `com.atomgradient.chronospulse` 与 App Group `group.com.atomgradient.chronospulse` 替换为你名下的唯一反向域名标识（同步更新 `WatchHealthConstants.watchAppGroupID` 与各 `.entitlements` 文件）。
4. 连接已开启开发者模式的配对 iPhone 与 Apple Watch，分别构建运行 `ChronosPulse` 与 `ChronosPulseWatch`，首次启动时授予 HealthKit 只读权限。

## 核心 Swift 接口

### 手表端记录与公钥加密导出

[`Sources/WatchHealthCore/WatchHealthLearnerNode.swift`](../Sources/WatchHealthCore/WatchHealthLearnerNode.swift) 按时间窗口写入传感器观测，并针对配对手机的 X25519 公钥令牌（`chrpk1_...`）导出加密数据包：

```swift
import ChronosLearnKit
import WatchHealthCore

// 在 iOS / watchOS 沙盒中，启动时先将 CHRONOS_KEYSTORE_DIR 指向容器内可写目录：
let keystoreURL = try WatchHealthKeystore.prepare(
    explicit: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ChronosPulseKeystore", isDirectory: true)
)
let phonePubkey = try PhoneHealthCompanionNode.devicePublicKey(keystoreDir: keystoreURL)

let watch = try WatchHealthLearnerNode(stateDirURL: watchStateURL, keystoreDirURL: keystoreURL)
try watch.ingestObservation(
    HealthWindowObservation(
        channel: "hrv",
        observedAtUtc: "2026-11-22T07:50:00Z",
        value: 34.0,
        unit: "ms_sdnn",
        motion: "resting"
    )
)

let generation = try watch.commitAndExportBundle(to: bundleURL, peerPhonePubkey: phonePubkey)
```

### 手机端导入、基线分析与问答检索

[`Sources/WatchHealthCore/PhoneHealthCompanionNode.swift`](../Sources/WatchHealthCore/PhoneHealthCompanionNode.swift) 验签解封手表数据包，在 CPU 上计算多日个体基线偏移，并将相关历史记录传入模型推理闭包（无关问题自动跳过健康记录注入）：

```swift
let phone = try PhoneHealthCompanionNode(syncedStateDirURL: phoneStateURL, keystoreDirURL: keystoreURL)
try phone.importWatchBundle(from: bundleURL)

let summary = try phone.analyzePersonalBaseline(nowUtcIso: "2026-11-22T15:10:00Z")

let answer = try phone.askHealthQuestion("熬夜和冰美式咖啡对我的 HRV 与睡眠有什么影响？") { context, question in
    myLocalModel(context, question)
}

// 记录健康提醒采纳/忽略回执（V9SP 策略演化）并与 Mac（Chronos Jarvis）跨节点联合检索：
try phone.recordReminderOutcome(
    HealthReminderOutcomeFeedback(
        reminderID: "rem_evening_wind_down",
        actionSummary: "HRV 下降后的 22:30 温和恢复睡眠与下午戒咖啡提醒",
        polarity: .adopted,
        observedAtUtc: "2026-11-22T22:35:00Z"
    )
)
let handles = try phone.exportFederatedCognitiveHandles()
let federated = try phone.askFederatedQuestion(peerWorldMemory: jarvisMemory, "结合昨晚 HRV 恢复状态，明早重点工作时段该如何安排？")
```

如需在本地彻底删除指定记录，可按 [`Tests/WatchHealthCoreTests/WatchHealthCoreTests.swift`](../Tests/WatchHealthCoreTests/WatchHealthCoreTests.swift) 中的示例调用 `ChronosMemory.purge(...)`。

在中国大陆网络环境下拉取本地 Chronos 模型（通过 `ChronosInferKit`、`chronos-cli` 或 Python `from_pretrained`）时，可切换至[魔搭 ModelScope 镜像](https://modelscope.cn/organization/AtomGradIent)（或通过 `CHRONOS_MODEL_BASE_URL` 指定自定义地址）：

```bash
export CHRONOS_MODEL_MIRROR=modelscope
```

## 目录结构

- `Package.swift` — SwiftPM 包配置，依赖 `AtomGradient/chronos-kit`（`0.8.0`，`ChronosLearnKit` 与 `ChronosInferKit`）。
- `project.yml` — XcodeGen 工程定义（iOS 应用、灵动岛小组件、watchOS 应用与表盘小组件）。
- `Sources/WatchHealthCore/` — 跨端核心模块（`WatchHealthLearnerNode`、`PhoneHealthCompanionNode`、数据模型与 5 日合成示例数据）。
- `WatchApp/` 与 `WatchWidget/` — watchOS 端采集管理、`WCSession` 传输与表盘组件。
- `iOSApp/` 与 `iOSWidget/` — iPhone 端看板、免真表模拟入口、作息线索补充与锁屏灵动岛组件。
- `Tests/WatchHealthCoreTests/` — 跨设备加密包同步、基线偏移检测、无关问题过滤与数据删除单元测试。
