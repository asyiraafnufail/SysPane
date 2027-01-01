<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/logo-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/logo-light.svg">
    <img alt="SysPane" src="docs/assets/logo-light.svg" width="228">
  </picture>

  <p><strong>Native macOS hardware diagnostics and safe cache cleaning utility.</strong></p>
  <p>Zero telemetry. Zero external dependencies. Trash-only deletion. Built for macOS 13.0+ Ventura.</p>

  <p>
    <a href="https://github.com/asyiraafnufail/SysPane/actions/workflows/release.yml"><img src="https://github.com/asyiraafnufail/SysPane/actions/workflows/release.yml/badge.svg" alt="Release & CI"></a>
    <img src="https://img.shields.io/badge/macOS-13.0%2B_Ventura-141416?style=flat" alt="macOS 13.0+">
    <img src="https://img.shields.io/badge/arch-arm64_%7C_x86__64-141416?style=flat" alt="Universal arm64 + x86_64">
    <img src="https://img.shields.io/badge/dependencies-0-141416?style=flat" alt="0 Dependencies">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-141416?style=flat" alt="MIT License"></a>
  </p>
</div>

---

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/overview-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/overview-light.png">
    <img alt="SysPane Overview" src="docs/screenshots/overview-dark.png" width="840">
  </picture>
  <br>
  <sub>Captured live on MacBook Pro 13-inch 2019 (A1989, Intel T2, macOS 13.7.8 Ventura) — adaptive Light and Dark Mode.</sub>
</p>

> [!NOTE]
> **Testing Status:** SysPane is built as a Universal Binary (`arm64` + `x86_64`), but so far it has only been tested on an **Intel Mac** (`MacBookPro15,2`, macOS 13.7.8 Ventura). Physical **Apple Silicon (`arm64`)** testing is still pending — feedback and bug reports from Apple Silicon users on `v1.0.0-beta.1` are welcome before the stable `v1.0.0` release.

## Screenshots

| Cleaner | Storage & SSD | System & Startup |
| :---: | :---: | :---: |
| <img src="docs/screenshots/cleaner-dark.png" alt="Cleaner" width="280"> | <img src="docs/screenshots/storage-dark.png" alt="Storage & SSD" width="280"> | <img src="docs/screenshots/system-dark.png" alt="System & Startup" width="280"> |

## Core Principles

- **Offline by Default & Zero Telemetry** — No analytics, no crash uploaders, no background network calls. The only HTTP request is an optional, manual **Check for Updates**.
- **Trash-Only Deletion** — Never executes `rm -rf` or permanent unlinking. Every removal uses `FileManager.trashItem(at:resultingItemURL:)`.
- **Single-Window, Zero-Idle-Cost** — No menu bar agent, no LaunchAgent, no privileged helper (`SMJobBless`). In-process polling stops automatically when the window loses focus, minimizes, or switches to the Cleaner tab.
- **Honest Raw Metrics** — Real mAh, cycle counts, Watts, TBW, CPU temperatures, fan RPM, and allocated bytes. No fabricated health scores or scare tactics.
- **Consistent Units** — Base-10 (`.file`) for SSD, disk, cache, snapshots, and Boot Camp; base-2 (`.memory` / `GiB`) for RAM and swap.

## Features (v1.0.0)

### Overview
- Flat 2x2 hairline grid for **SSD Free** (APFS *available for important usage* + purgeable), **SSD Health / SMART**, **Battery Health & Cycles** (desktop-safe when no battery is present), and **RAM & Swap**.
- **System State** table showing Thermal State, Spotlight Indexing (`mdutil -s /`), resolved Boot Volume, Architecture, plus read-only **CPU Temperature** and **Fan Speed** via `AppleSMC`.

### Cleaner
- Whitelist-based 3-tier inspection:
  - **Tier 1 — Safe:** User Logs, Xcode DerivedData, Cargo Registry Cache, npm Cache, and inactive app subfolders inside `~/Library/Caches` (running apps are locked). Includes one-click **Select All Safe** and per-row **Reveal**.
  - **Tier 2 — Re-downloadable:** Browser caches (Safari, Chrome, Brave, Edge, Firefox, Arc) and dev caches (pub-cache, Gradle, CoreSimulator, Homebrew, CocoaPods, Yarn, pnpm, pip, uv) with one-line impact notes.
  - **Tier 3 — Protected:** Permanently locked cloud sync folders (`Mobile Documents`, `CloudStorage`, Dropbox, OneDrive, Google Drive), audio/DJ/DAW libraries (`Pioneer`, `Audio Music Apps`, `Image-Line`), Boot Camp partitions, and user-defined **Custom Exclusions**.
- Every cleanup session is recorded locally in a rotated JSONL audit log and can be inspected via the built-in **View History** sheet.

### Storage & SSD
- Segmented APFS capacity bar (`Used` / `Purgeable` / `Free`) and key-value breakdown.
- Dynamic physical boot disk resolution via `diskutil info -plist /` -> `APFSPhysicalStores` -> `ParentWholeDisk` (never hardcodes `/dev/disk0`).
- **3-Layer SMART Architecture** (zero Homebrew required):
  | Layer | Source | Requirements | Metrics |
  | :--- | :--- | :--- | :--- |
  | 1 | `diskutil` | Built into macOS | `Verified` / `Failing` / `Not Supported` |
  | 2 | `CSmartBridge` (`NVMeSMARTLib`) | Built-in, no `sudo` | Health %, Available Spare, TBW, Temp, Power-On Hours, Media Errors |
  | 3 | `smartctl` (optional) | User-installed only | Same NVMe fields via defensive optional JSON decoder |
- **Large & Old Files Finder:** Scan any chosen folder (`> 100 MB`, `> 500 MB`, `> 1 GB`, or `Older than 6 mo`) with `Reveal` and `SafetyGuards`-validated Trash.
- Daily local **SSD Health History** trend (recorded only when SysPane runs, zero background daemon).
- Read-only **APFS Local Snapshots** and **Boot Camp Partition** (shown only when detected).

### Battery
- Direct IOKit `AppleSmartBattery` inspection without `sudo`: Health %, Cycle Count, `AppleRawMaxCapacity / DesignCapacity` mAh, Voltage (mV), signed Amperage (mA), instantaneous Power Draw (W), Adapter Watts, Time Estimate (invalid `65535` filtered), and Temperature (`0.1 K` deci-Kelvin conversion).
- Daily local **Battery Health History** trend.
- Clean empty state on desktop Macs without an internal battery.

### System & Startup
- Dynamic `host_page_size` RAM breakdown (`Active`, `Wired`, `Compressed`, `Free` in GiB) and `vm.swapusage`.
- Read-only **Thermal & Fans** readout (`AppleSMC`: `sp78` / `fpe2` / `flt `).
- Read-only **LaunchAgents & Daemons** inspector with live search, scope filter (`All` / `User` / `System` / `Daemon`), `Reveal`, and async `Inspect` plist viewer (capped at 512 KB).
- Quick actions: on-demand **Flush DNS Cache** (admin prompt only when clicked), **Restart Finder**, redacted **Copy Diagnostic Info**, **Export Report...** (`.md`/`.txt`), and manual **Check for Updates**.

## Safety Guarantees

| Guarantee | Enforcement |
| :--- | :--- |
| Trash-only removal | `FileManager.trashItem(at:resultingItemURL:)` exclusively |
| Symlink escape prevention | `resolvingSymlinksInPath()` + `destinationOfSymbolicLink()` + strict `<HOME>/` trailing-slash check |
| Permanent blocks | `/System`, `/usr`, `/bin`, `/sbin`, `/Library`, `/private`, `/Volumes`, cloud sync, dataless (`SF_DATALESS`), audio/DAW, Custom Exclusions |
| Running app lock | Matched against `NSWorkspace.shared.runningApplications` |
| No shell interpolation | `ShellRunner` passes argument arrays with concurrent pipe drain and 5s timeout |
| On-demand elevation | No persistent helper; `NSAppleScript` prompt only when clicking **Flush DNS Cache** |

## Installation & Gatekeeper Verification

Public v1.0 builds distributed without an Apple Developer ID are **ad-hoc signed** and not notarized:

1. Download the `.dmg` and `SHA256SUMS.txt` from **GitHub Releases**.
2. Verify the checksum:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```
3. Drag `SysPane.app` into `/Applications`.
4. First launch: right-click `SysPane.app` and select **Open** (or run `xattr -dr com.apple.quarantine /Applications/SysPane.app`).
5. **Full Disk Access (optional):** Only required to scan protected browser/system cache folders. Because ad-hoc builds change code hash per release, macOS resets Full Disk Access after updating.

## Building from Source

Requires only **Xcode Command Line Tools** (no full `Xcode.app`, no Homebrew):

```bash
# Run safety, parser, and live hardware smoke checks
./scripts/selfcheck.sh

# Build local ad-hoc signed app bundle
./scripts/build-app.sh --local
open build/SysPane.app

# Build Universal Binary (.dmg + SHA256SUMS.txt) on CI / full Xcode
./scripts/build-app.sh --universal --dmg
```

> On standalone macOS Ventura CLT 14.3 (`Swift 5.8.1`), where `swift build` cannot resolve `PlatformPath`, `scripts/selfcheck.sh` and `scripts/build-app.sh --local` automatically fall back to direct `swiftc` compilation while keeping `Package.swift` 100% standard SwiftPM for CI.

## Hardware Verification Status

| Environment | Status | Notes |
| :--- | :--- | :--- |
| MacBook Pro 13-inch 2019 (`MacBookPro15,2`, Intel T2, macOS 13.7.8) | Verified | `72/72` `CoreSelfCheck`, Native NVMe SMART (`86%`), Battery, Boot Camp, `AppleSMC` (`CPU` + 2 fans), `1.3 MB` bundle |
| GitHub Actions `macos-15` Universal CI | Configured | `swift test`, `CoreSelfCheck`, `lipo -info`, `codesign --verify --deep --strict` |
| Physical Apple Silicon Mac (`arm64`) | Not yet tested | Currently tested on Intel Mac only; physical Apple Silicon smoke test pending via `v1.0.0-beta.1` before stable `v1.0.0` |

## Documentation & License

- [SECURITY.md](SECURITY.md) — Safety invariants & vulnerability reporting
- [PRIVACY.md](PRIVACY.md) — Zero-telemetry privacy policy & local files
- [docs/PRD.md](docs/PRD.md) — Product requirements
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Technical architecture & Phase 0 hardware PoC results
- [docs/DESIGN.md](docs/DESIGN.md) — Visual design specification
- [LICENSE](LICENSE) — MIT License
