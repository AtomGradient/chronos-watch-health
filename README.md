# Chronos Watch Health

English | [简体中文](README.zh-CN.md) · [![License: MITNC-1.1 + No Claude](https://img.shields.io/badge/License-MITNC--1.1%20%2B%20No%20Claude-red.svg)](LICENSE)

An Apple Watch and iPhone health memory sample built on [Chronos SDK 0.8.0](https://github.com/AtomGradient/chronos-kit). The watch app records bounded physiological windows (heart rate, HRV, sleep, wrist state) locally via the `v0.8.0` `PASSIVE_OBSERVATION` fast shunt without running a language model, encrypts zero-raw-key memory bundles and `256d` federated cognitive handles for a paired iPhone or Mac (`Chronos Jarvis`), records reminder adoption/dismissal outcomes (`V9SP`), and routes relevant context to a local model.

## Screenshots

Real runtime captures from Apple Watch (`ChronosPulseWatch` `0.8.0`) and paired iPhone (`ChronosPulse` `0.8.0`):

| Apple Watch Wrist Physiological Learner | Apple Watch Encrypted X25519 Relay |
| :---: | :---: |
| ![Apple Watch wrist physiological learner](assets/screenshots/00-apple-watch-wrist-learner.png) | ![Apple Watch encrypted X25519 sync](assets/screenshots/04-apple-watch-encrypted-sync.png) |
| On-wrist HRV, resting heart rate, sleep, and wear-state window learning without running a language model on the watch. | Updates past health context with lifestyle clues and relays end-to-end encrypted bundles to the paired iPhone. |

| iPhone Multi-Day Baseline Shift | iPhone Grounded Memory Context | iPhone Unrelated Query Privacy Shield |
| :---: | :---: | :---: |
| ![Home physiological baseline](assets/screenshots/01-home-physiological-baseline.png) | ![Grounded health memory insight](assets/screenshots/02-structured-memory-capsule-insight.png) | ![Privacy shield for unrelated query](assets/screenshots/03-privacy-unrelated-query-shield.png) |
| Encrypted 5-day HRV, sleep, and heart-rate baseline comparison with lifestyle notes and suggested questions. | Retrieves matching health windows and relevant memory context locally for grounded health answers. | No personal memory used (Privacy Protected) when a question is unrelated to the user's physiological history. |

## Requirements

- macOS 14.0 or later on Apple M-series chips (`arm64`)
- Xcode 16.0 or later (Swift 5.9+)
- Optional: `brew install xcodegen` (to generate the Xcode project)

## Quickstart

Run the end-to-end learning, encrypted watch-to-phone transfer, baseline analysis, and record deletion tests without a physical watch or simulator:

```bash
git clone https://github.com/AtomGradient/chronos-watch-health.git
cd chronos-watch-health
swift test
```

## Run in Xcode Simulator

Generate `ChronosWatchHealthApp.xcodeproj` and open it in Xcode:

```bash
xcodegen generate
open ChronosWatchHealthApp.xcodeproj
```

Run the `ChronosPulse` scheme on any iOS Simulator and tap **Inject 5-Day Wrist Memory Relay** on the home screen. The app simulates four days of steady baseline data followed by a fifth day of sleep-deprived strain, transfers an encrypted bundle from watch storage to phone storage, and lets you test lifestyle notes and health queries.

## Documentation

- **Mainland China model mirror**: When pairing the iPhone companion with local Chronos models, set `export CHRONOS_MODEL_MIRROR=modelscope` ([ModelScope organization](https://modelscope.cn/organization/AtomGradIent)).
- [Extended Guide & API Reference](docs/GUIDE.md) — command-line `xcodebuild` commands for iOS and watchOS, physical device signing, Swift API examples, and directory layout. Point your coding agent at [`docs/GUIDE.md`](docs/GUIDE.md) and [`Package.swift`](Package.swift) if you are adapting this code into your own app.

## License

[MIT + No Capture & No Claude License (`MITNC-1.1` + No-Anthropic Addendum)](LICENSE) — Source-Available (Not OSI Open Source). Free for personal and commercial use by everyone except Excluded Parties (explicitly prohibiting **Anthropic, PBC**, **Claude**, **Claude Code**, **ClaudeBot**, and any AI lab practicing asymmetric research restriction or VIP gating).
