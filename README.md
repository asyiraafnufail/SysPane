# SysPane

**SysPane** is a lightweight, open-source native macOS (13.0+ Ventura) hardware diagnostics and safe cache cleaning utility built with SwiftUI, AppKit, and zero external dependencies.

No telemetry. No subscriptions. No background daemons. No permanent `rm -rf` deletion.

## Features

- **Overview** — At-a-glance flat metrics for SSD Free (APFS *available for important usage* + purgeable), SSD Health / SMART status, Battery Health & Cycle Count (or desktop-safe state), RAM & Swap, Thermal State, Spotlight Indexing, Boot Volume, Architecture, plus read-only CPU Temperature & Fan RPM (`AppleSMC`).
- **Cleaner** — Whitelist-based, 3-tier cache inspection:
  - **Tier 1 (Safe):** Logs, Xcode DerivedData, Cargo/npm caches, and inactive app subfolders inside `~/Library/Caches` (running apps are locked), with one-click `Select All Safe` and `Reveal`.
  - **Tier 2 (Re-downloadable):** Browser and developer caches (Safari, Chrome, Brave, Edge, Firefox, Arc, pub-cache, Gradle, CoreSimulator, Homebrew, CocoaPods, Yarn, pnpm, pip, uv) with one-line impact notes.
  - **Tier 3 (Protected):** Permanently locked cloud sync folders, audio/DJ/DAW libraries, Boot Camp partitions, and user-defined Custom Exclusions.
  - Moves verified children strictly via macOS Trash (`FileManager.trashItem`), records each session in a rotated local JSONL audit log, and includes an in-app **View History** audit log viewer.
- **Storage & SSD** — APFS volume bar (Used / Purgeable / Free), dynamic physical boot disk resolution via `APFSPhysicalStores`, 3-layer SMART detection without requiring Homebrew (native `CSmartBridge` via `NVMeSMARTLib` -> optional user-installed `smartctl` -> OS `diskutil`), daily local SSD **Health History** trend, a **Large & Old Files** finder (`> 100 MB`, `> 500 MB`, `> 1 GB`, `Older than 6 mo`, with `Reveal` and safe Trash), read-only APFS local snapshots, and read-only Boot Camp partition display when present.
- **Battery** — Direct IOKit `AppleSmartBattery` inspection (Health %, Cycle Count, mAh max/design, Voltage, Amperage, Power Draw, Adapter Watts, Time Estimate, Temperature in deci-Kelvin conversion), daily local **Health History** trend (no background daemon), and graceful empty state on desktop Macs.
- **System & Startup** — Dynamic `host_page_size` RAM breakdown (GiB) + Swap, read-only `AppleSMC` **Thermal & Fans** section, read-only LaunchAgents/LaunchDaemons inspector with search & scope filter (`All` / `User` / `System` / `Daemon`) + `Reveal` / `Inspect` plist, on-demand `Flush DNS Cache` (admin prompt only when clicked), `Restart Finder`, redacted `Copy Diagnostic Info`, **Export Report...** (`.md`/`.txt`), and manual `Check for Updates`.

## Design & Compatibility

- Minimum OS: **macOS 13.0 Ventura** (no macOS 14+ APIs).
- Adaptive native Light/Dark Mode, high-contrast monochrome UI, `SF Pro` + `SF Mono` / `.monospacedDigit()`, keyboard navigation (`Cmd+1`–`Cmd+5`, `Cmd+R`, `Cmd+,`).
- Consistent units: base-10 (`.file`) for disk/SSD/cache/snapshots; base-2 (`.memory` / `GiB`) for RAM & Swap.
- Localized in **English** (`en`) and **Indonesian** (`id`).

## Screenshots

*Screenshots from macOS Ventura (Light and Dark Mode) will be added to `docs/screenshots/` prior to `v1.0.0`.*

## Building from Source (Command Line Tools Only)

No full `Xcode.app` and no Homebrew required:

```bash
# Run core safety, parser, and hardware smoke checks
./scripts/selfcheck.sh

# Build local app bundle (ad-hoc signed)
./scripts/build-app.sh --local
open build/SysPane.app

# Build Universal Binary (.dmg + SHA256SUMS.txt) on CI / full Xcode
./scripts/build-app.sh --universal --dmg
```

On standalone macOS Ventura Command Line Tools 14.3 (`Swift 5.8.1`), where `swift build` cannot resolve `PlatformPath`, both `scripts/selfcheck.sh` and `scripts/build-app.sh --local` automatically fall back to direct `swiftc` compilation while keeping `Package.swift` 100% standard SwiftPM for CI (`swift test`).

## Release Verification & Gatekeeper (Ad-hoc Builds)

Public v1.0 builds distributed without an Apple Developer ID are ad-hoc signed:

1. **Verify checksum** before opening:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```
2. **First launch:** Right-click `SysPane.app` in `/Applications` and select **Open** (or remove quarantine via `xattr -dr com.apple.quarantine /Applications/SysPane.app`).
3. **Full Disk Access (optional):** Only needed to scan protected browser/system caches. Because ad-hoc builds change code hash on each update, macOS resets Full Disk Access after updating to a new version.

## Verification Status

- Verified locally on **MacBook Pro 13-inch 2019 (A1989 / `MacBookPro15,2`, Intel T2, macOS 13.7.8 Ventura)** via `./scripts/selfcheck.sh` and `./scripts/build-app.sh --local`.
- **Universal Binary (`arm64` + `x86_64`) CI build and physical Apple Silicon smoke testing** are scheduled in Phase 6 prior to tagging `v1.0.0`.

## Documentation & License

- [SECURITY.md](SECURITY.md) — Safety invariants & vulnerability reporting
- [PRIVACY.md](PRIVACY.md) — Zero-telemetry privacy policy
- [docs/PRD.md](docs/PRD.md) — Product requirements
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Technical architecture & Phase 0 hardware PoC results
- [docs/DESIGN.md](docs/DESIGN.md) — Visual design specification
- [LICENSE](LICENSE) — MIT License
