# Security Policy & Safety Guarantees

## Supported Versions

| Version | Supported |
| :--- | :--- |
| Latest release (`v1.0.x`) | Yes |
| Older pre-releases | No |

## Safety Architecture Invariants

SysPane is designed around strict least-damage rules enforced in `Sources/Core/Utilities/SafetyGuards.swift`:

1. **Trash-Only Operations:** SysPane never executes `rm -rf` or permanent file unlinking on user caches. All removals use `FileManager.trashItem(at:resultingItemURL:)`.
2. **Explicit Whitelist:** Scanning and cleaning operate strictly on an explicit, user-visible catalog of cache paths — never full-disk recursive deletion.
3. **Symlink Escape Prevention:** Every target item is resolved via `resolvingSymlinksInPath().standardizedFileURL` before removal. Its resolved path must start strictly with `<HOME>/` (trailing slash enforced to prevent prefix collisions such as `/Users/alex` matching `/Users/alex2`).
4. **Hard-Blocked Paths:** Deletion is programmatically rejected for:
   - macOS system locations (`/System`, `/usr`, `/bin`, `/sbin`, `/Library`, `/private`, `/Volumes`).
   - Non-macOS and external volumes (including Windows Boot Camp partitions).
   - Cloud sync folders (`~/Library/Mobile Documents`, `~/Library/CloudStorage`, Dropbox, OneDrive, Google Drive) and ubiquitous/dataless placeholder items.
   - Audio/DJ/DAW libraries and databases (`~/Library/Pioneer`, `~/Music/Audio Music Apps`, `~/Documents/Image-Line`, `~/Library/Application Support/Image-Line`).
   - Any user-configured entry in **Custom Exclusions**.
5. **Running Application Protection:** Application caches inside `~/Library/Caches` matching running processes are locked from selection by default.
6. **No Shell String Interpolation:** External tools (`diskutil`, `tmutil`, `mdutil`, `launchctl`, optional `smartctl`) are invoked with argument arrays, never through `/bin/sh -c` with user paths.
7. **On-Demand Elevation Only:** SysPane has no persistent helper daemon (`SMJobBless`). Administrator privileges are requested only when the user clicks an explicit elevated action (e.g., DNS cache flush) via macOS `NSAppleScript` prompt.
8. **Zero Third-Party Binaries:** SysPane does not bundle `smartctl` or any third-party executable inside the app bundle.

## Code Signing & Gatekeeper Notice (Ad-hoc Releases)

Public builds distributed without an Apple Developer ID certificate are **ad-hoc signed** and not notarized.
- Verify the download checksum against `SHA256SUMS.txt` published alongside every GitHub Release.
- Only download releases from the official GitHub repository Releases page.
- Note that macOS resets Full Disk Access permissions after updating an ad-hoc signed build because its code hash changes.

## Reporting a Vulnerability

Please report security issues (especially any path traversal, symlink bypass, unintended deletion, or privilege escalation) privately via **GitHub Security Advisories** on the repository (or by opening a private inquiry through the maintainer contact listed at `rafanuf.cv`). Do not post exploit steps targeting destructive deletion in public issues.

Please include:
- SysPane version and commit hash (if built from source)
- macOS version and architecture (`arm64` / `x86_64`)
- Minimal steps to reproduce (redact personal usernames and file names)