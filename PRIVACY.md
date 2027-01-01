# Privacy Policy — SysPane

SysPane is built to inspect and clean your Mac locally without collecting any personal data.

## Data We Collect
**None.** SysPane contains:
- No analytics or telemetry SDKs
- No crash-reporting uploads
- No advertising identifiers or user accounts
- No background network connections

## Local Files Created by SysPane
To operate transparently, SysPane writes only small local configuration and audit files on your Mac:
- `~/Library/Application Support/SysPane/exclusions.json` — paths you manually add to Custom Exclusions.
- `~/Library/Application Support/SysPane/logs/cleanup-history.jsonl` — local record of items moved to Trash (timestamp, path, size, result), rotated locally.
- `~/Library/Application Support/SysPane/logs/health-history.jsonl` — optional daily summary of battery health/cycles and SSD health/TBW recorded only when you open SysPane (no background daemon).

These files never leave your computer. Deleting `~/Library/Application Support/SysPane/` removes them completely.

## Optional Network Access
SysPane only performs a network request when you explicitly click **Check for Updates**. That request fetches public release metadata (`GET https://api.github.com/repos/asyiraafnufail/SysPane/releases/latest`) over HTTPS with no personal identifiers attached.

## Permissions Used
- **Full Disk Access (optional):** Grants read access to protected user cache folders (such as browser caches). You may revoke it anytime in **System Settings → Privacy & Security → Full Disk Access**. Core diagnostics (battery, RAM, disk space, Boot Camp, LaunchAgents) work without it.
- **Administrator Prompt (on-demand):** Triggered strictly when you manually run **Flush DNS Cache**. SysPane never stores your password.

## Copy Diagnostic Info
When you click **Copy Diagnostic Info**, SysPane places a redacted plain-text summary onto your clipboard (app version, macOS version, CPU architecture, hardware model identifier, Full Disk Access state, and SMART detection mode). It intentionally omits your username, serial number, device UUID, and personal file names. You decide if and where to paste it.