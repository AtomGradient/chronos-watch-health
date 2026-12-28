# Chronos Watch Health — Extended Guide

English | [简体中文](GUIDE.zh-CN.md)

This document covers command-line builds, physical device signing, core Swift types, and repository layout for [`chronos-watch-health`](../README.md).

## Headless iOS and watchOS Builds

Generate the Xcode project with `xcodegen` and compile both targets without code signing:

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

## Deploying to a Paired iPhone and Apple Watch

1. Open `ChronosWatchHealthApp.xcodeproj` in Xcode and select all four targets: `ChronosPulse`, `ChronosPulseIOSWidget`, `ChronosPulseWatch`, and `ChronosPulseWatchWidget`.
2. Under **Signing & Capabilities**, choose your Apple Development Team.
3. Replace the bundle identifier prefix `com.atomgradient.chronospulse` and App Group `group.com.atomgradient.chronospulse` with identifiers under your own domain (update `WatchHealthConstants.watchAppGroupID` and the `.entitlements` files to match).
4. Connect your paired iPhone and Apple Watch with Developer Mode enabled, build and run `ChronosPulse` and `ChronosPulseWatch`, and grant read-only HealthKit access on first launch.

## Swift API Overview

### Watch Ingestion and Encrypted Bundle Export

[`Sources/WatchHealthCore/WatchHealthLearnerNode.swift`](../Sources/WatchHealthCore/WatchHealthLearnerNode.swift) records time-bounded sensor observations and seals a portable bundle addressed to the paired phone's X25519 public key (`chrpk1_...`):

```swift
import ChronosLearnKit
import WatchHealthCore

// On iOS/watchOS sandboxes, bind CHRONOS_KEYSTORE_DIR to a writable container subdirectory before opening ChronosMemory:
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

### Phone Import, Baseline Analysis, and Query Routing

[`Sources/WatchHealthCore/PhoneHealthCompanionNode.swift`](../Sources/WatchHealthCore/PhoneHealthCompanionNode.swift) imports the watch bundle, computes deviations from the user's multi-day baseline on CPU, and passes relevant memory entries (or nothing when a question is unrelated to health history) into your model callback:

```swift
let phone = try PhoneHealthCompanionNode(syncedStateDirURL: phoneStateURL, keystoreDirURL: keystoreURL)
try phone.importWatchBundle(from: bundleURL)

let summary = try phone.analyzePersonalBaseline(nowUtcIso: "2026-11-22T15:10:00Z")

let answer = try phone.askHealthQuestion("How did late work and coffee affect my HRV and sleep?") { context, question in
    myLocalModel(context, question)
}

// Record reminder adoption/dismissal outcomes (V9SP strategy learning) and co-recall with Mac (Chronos Jarvis):
try phone.recordReminderOutcome(
    HealthReminderOutcomeFeedback(
        reminderID: "rem_evening_wind_down",
        actionSummary: "22:30 gentle recovery sleep & caffeine cutoff reminder after HRV drop",
        polarity: .adopted,
        observedAtUtc: "2026-11-22T22:35:00Z"
    )
)
let handles = try phone.exportFederatedCognitiveHandles()
let federated = try phone.askFederatedQuestion(peerWorldMemory: jarvisMemory, "How should I schedule tomorrow morning's focus session?")
```

To permanently delete matching records on device, use `ChronosMemory.purge(...)` as shown in [`Tests/WatchHealthCoreTests/WatchHealthCoreTests.swift`](../Tests/WatchHealthCoreTests/WatchHealthCoreTests.swift).

When downloading local Chronos models (`ChronosInferKit`, `chronos-cli`, or Python `from_pretrained`) in Mainland China, switch to the [ModelScope mirror](https://modelscope.cn/organization/AtomGradIent) (or set a custom `CHRONOS_MODEL_BASE_URL`):

```bash
export CHRONOS_MODEL_MIRROR=modelscope
```

## Repository Layout

- `Package.swift` — SwiftPM manifest depending on `AtomGradient/chronos-kit` (`0.8.0`, `ChronosLearnKit` & `ChronosInferKit`).
- `project.yml` — XcodeGen specification for the iOS app, iOS Live Activity widget, watchOS app, and watchOS complication widget.
- `Sources/WatchHealthCore/` — shared library (`WatchHealthLearnerNode`, `PhoneHealthCompanionNode`, data models, and 5-day sample trace).
- `WatchApp/` & `WatchWidget/` — watchOS collector, `WCSession` transfer manager, and watch complication widget.
- `iOSApp/` & `iOSWidget/` — iPhone dashboard, simulator demo trigger, lifestyle note entry, and Live Activity widget.
- `Tests/WatchHealthCoreTests/` — unit tests for watch-to-phone encrypted bundle transfer, baseline shift detection, unrelated-query filtering, and record deletion.
