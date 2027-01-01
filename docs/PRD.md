# Product Requirements Document (PRD) — SysPane

- **Version:** 1.0 (Public Open-Source Release)
- **Maintainer:** Asyiraaf Nufail (`rafanuf.cv`)
- **Platform:** macOS 13.0 (Ventura) or newer — Universal Binary (`arm64` + `x86_64`)
- **License:** MIT (open-source, zero cost / Rp0 distribution via GitHub Releases)
- **Build Toolchain:** Xcode Command Line Tools (CLT) + SwiftPM + GitHub Actions (no full Xcode, no Homebrew required)

## 1. Product Vision & Principles
SysPane adalah utilitas pembersih cache dan diagnostik perangkat keras native macOS yang jujur secara teknis, ringan, dan transparan. Dibuat untuk pengguna macOS yang menginginkan visibilitas nyata atas kondisi disk, baterai, memori, dan cache sistem tanpa langganan, iklan, bloatware, background daemon, maupun skor kesehatan buatan.

### Non-Negotiable Principles
1. **Zero Telemetry & Offline by Default:** Tidak ada analitik, crash uploader, atau request jaringan di latar belakang. Satu-satunya jaringan adalah pengecekan rilis GitHub secara manual saat pengguna menekan tombol.
2. **Trash-Only Deletion:** Tidak ada `rm -rf` atau penghapusan permanen. Seluruh pembersihan melalui `FileManager.trashItem(at:resultingItemURL:)`.
3. **Single-Window, Zero-Idle-Cost:** Tidak ada menu bar agent, LaunchAgent bawaan, atau privileged helper (`SMJobBless`). Polling berhenti otomatis saat jendela tidak terlihat/tidak fokus.
4. **Honest Metrics:** Tampilkan angka mentah (mAh, siklus, Watt, TBW, byte riil) — dilarang memakai skor ketakutan buatan atau dark patterns.
5. **Minimalist High-Contrast UI:** Tipografi sistem (`SF Pro` & `SF Mono` / `.monospacedDigit()`), dukungan penuh Light/Dark Mode Ventura, tanpa glassmorphism, blur, glow, badge dekoratif, atau emoji.

## 2. Target Users & Environment Matrix
- **Pengguna Utama (Publik):** Pemilik Mac Intel & Apple Silicon (laptop maupun desktop tanpa baterai) di macOS 13+.
- **Lingkungan Pengujian Awal Maintainer:** MacBook Pro 13-inch 2019 (A1989, Intel Core i7-8569U, 16 GB RAM, 500 GB SSD, Apple T2), macOS Ventura 13.x, dual-boot Windows 10 Boot Camp, tanpa Xcode penuh dan tanpa Homebrew.
- **Lingkungan Wajib Pra-Rilis v1.0.0:** Minimal 1 unit Mac Apple Silicon fisik untuk smoke test pembacaan baterai, page size RAM, dan SMART.

## 3. Non-Goals (Out of Scope)
- Distribusi Mac App Store (dibatasi App Sandbox).
- Pengunci keyboard / Touch Bar (`CGEventTap` tetap dipisah di aplikasi terpisah agar izin `Accessibility` dan risiko input terisolasi).
- Modifikasi NVRAM, parameter kernel, `pmset`, atau penonaktifan SIP/Spotlight secara otomatis.
- Bundling binary pihak ketiga berlisensi GPLv2 seperti `smartctl` ke dalam `.app`.
- Background cleaner terjadwal atau auto-empty Trash.
- Penggantian Macs Fan Control / modifikasi kurva kipas (sensor suhu CPU & RPM kipas via `AppleSMC` di v1.0 bersifat **read-only**).

## 4. Functional Requirements

### FR-01: Overview
- Menampilkan 4 indikator inti:
  1. **SSD Free** (APFS *available for important usage* + angka *purgeable*).
  2. **SSD Health / SMART Status** (persentase dari NVMe jika tersedia, atau status `Verified`/`Failing`).
  3. **Battery Health % + Cycle Count** (atau state rapi `"No internal battery detected"` pada Mac desktop).
  4. **RAM Pressure + Swap Used**.
- Menampilkan status pasif **Thermal State** (`Nominal`, `Fair`, `Serious`, `Critical`) dan status netral read-only **Spotlight Indexing** (`mdutil -s /`).
- Polling otomatis setiap 3–5 detik hanya saat jendela terlihat & aktif; berhenti saat minimize/background/quit.

### FR-02: Cache Cleaner (Whitelist + Tiered Risk)
- **Tier 1 (Aman — boleh dicentang setelah scan):**
  - `~/Library/Logs`
  - `~/Library/Developer/Xcode/DerivedData`
  - `~/.cargo/registry/cache`
  - `~/.npm/_cacache`
  - Subfolder `~/Library/Caches/<bundle>` yang aplikasinya **tidak sedang berjalan**.
- **Tier 2 (Aman, perlu re-download — default tidak dicentang):**
  - Browser: Safari, Chrome, Brave, Edge, Firefox, Arc (auto-discovery hanya jika ada).
  - Dev caches: `~/.pub-cache`, `~/.gradle/caches`, `~/Library/Developer/CoreSimulator/Caches`, `~/Library/Caches/Homebrew`, `~/Library/Caches/CocoaPods`, cache Yarn/pnpm, pip/uv.
  - Wajib menampilkan catatan dampak singkat (mis. dependency akan diunduh ulang pada build berikutnya).
- **Tier 3 (Protected — read-only, dikunci di kode):**
  - Database audio/DJ & project DAW (`~/Library/Pioneer`, `~/Music/Audio Music Apps`, `~/Documents/Image-Line`, `~/Library/Application Support/Image-Line`).
  - Folder sinkronisasi cloud (`~/Library/Mobile Documents`, `~/Library/CloudStorage`, Dropbox, OneDrive, Google Drive) serta file dataless/placeholder iCloud.
  - Partisi Windows Boot Camp (`/Volumes/BOOTCAMP` atau volume eksternal mana pun).
  - Daftar **Custom Exclusions** yang ditambahkan pengguna (disimpan lokal).
- **Alur wajib:** `Scan` → `Preview ukuran & jumlah item` → `Konfirmasi pilihan` → `Move to Trash` → `Laporan hasil` (berhasil dipindah vs dilewati karena aktif/terkunci + detail error).
- **Audit Log Lokal:** Mencatat timestamp, daftar path, byte dipindahkan, dan status berhasil/gagal di `~/Library/Application Support/SysPane/logs/`.

### FR-03: Storage & SSD Health
- **APFS Space:** Tampilkan total kapasitas, ruang bebas standar, ruang tersedia untuk *important usage*, dan estimasi *purgeable*.
- **Dynamic Boot Disk:** Resolve disk boot dari `diskutil info -plist /` (`ParentWholeDisk`) — dilarang hardcode `/dev/disk0`.
- **Strategi SMART 3 Lapis (tanpa wajib Homebrew):**
  1. **Lapis 1 (Pasti jalan):** `SMARTStatus` dari `diskutil info -plist <wholeDisk>` (`Verified` / `Failing` / `Not Supported`).
  2. **Lapis 2 (Native, tanpa dependensi):** `IOKit` `NVMeSMARTLib` via bridging C tipis (`CSmartBridge`) untuk `percentage_used`, `available_spare`, `temperature`, `data_units_written` (TBW), `power_on_hours`, `media_errors`. (Wajib lulus PoC di Phase 0 pada A1989 T2.)
  3. **Lapis 3 (Opsional):** `smartctl -a -j /dev/<wholeDisk>` hanya jika pengguna sudah memasang `smartmontools` sendiri (`/opt/homebrew/bin/smartctl`, `/usr/local/bin/smartctl`, atau `PATH`). Tidak ada pesan error yang memaksa install Homebrew.
- **APFS Local Snapshots (Read-only):** Daftar snapshot dari `tmutil listlocalsnapshots /`.
- **Windows Boot Camp (Read-only):** Tampilkan hanya jika partisi Windows/NTFS terdeteksi melalui `diskutil list -plist`.

### FR-04: Battery Condition & Power
- Baca langsung via `IOKit` (`AppleSmartBattery`) tanpa `sudo`.
- Metrik: Health % & nilai absolut (`AppleRawMaxCapacity / DesignCapacity` mAh), Cycle Count, Status Charging, Tegangan (mV), Arus (mA), Daya instan (Watt), info watt adaptor (`AppleRawAdapterDetails`), dan estimasi waktu (abaikan nilai invalid `65535`).
- Suhu baterai hanya ditampilkan setelah skala mentah `Temperature` terverifikasi di hardware target.
- Desktop Mac tanpa baterai: tampilkan state netral tanpa crash atau error merah.

### FR-05: System & Startup
- **RAM & Swap:** Baca `host_statistics64` (menggunakan ukuran halaman dinamis dari `host_page_size` — krusial untuk perbedaan 4 KB Intel vs 16 KB Apple Silicon) serta `sysctlbyname("vm.swapusage")`.
- **LaunchAgents / LaunchDaemons Inspector (Read-only di v1.0):** Daftar plist dari `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`, cocokkan status berjalan lewat `launchctl list`. Sediakan aksi `Reveal in Finder` dan `Inspect Plist`.
- **Aksi Manual Cepat:** `Flush DNS Cache` (meminta izin admin sekali lewat `NSAppleScript` saat diklik) dan `Restart Finder` (tanpa admin).

### FR-06: Trust, Portability & Diagnostics
- **App Translocation Guard:** Jika bundle path mengandung `/AppTranslocation/`, tampilkan banner satu baris menyarankan pemindahan ke `/Applications`.
- **Permissions Banner:** Status `Full Disk Access` (`Active` / `Limited`) dengan tombol pembuka System Settings tanpa memblokir fitur standar.
- **Copy Diagnostic Info:** Menyalin ringkasan bug report (versi app, versi macOS, `arm64`/`x86_64`, `hw.model`, status FDA, layer SMART aktif) tanpa username, serial number, UUID, atau daftar file pengguna.
- **Manual Update Check:** Tombol cek versi ke endpoint GitHub Releases JSON (opsional, hanya saat diklik).
- **Lokalisasi:** Default Bahasa Inggris (`en.lproj/Localizable.strings`) dan dukungan Bahasa Indonesia (`id.lproj/Localizable.strings`).

## 5. UX & Visual Specification
- **Ukuran jendela:** Default `920 x 620`, minimum `800 x 540`.
- **Navigasi:** `NavigationSplitView` 2 kolom, sidebar tetap ~190 px berisi 5 menu (`Overview`, `Cleaner`, `Storage & SSD`, `Battery`, `System & Startup`) + footer status FDA.
- **Konsistensi satuan:**
  - Disk, SSD, Boot Camp, Snapshot, Cache: `ByteCountFormatter` `.file` (**base-10**, `1 GB = 1000^3 B`).
  - RAM & Swap: `ByteCountFormatter` `.memory` (**base-2**, `1 GiB = 1024^3 B`).
- **Warna fungsional saja:** Monokrom sebagai dasar; warna aksen status hanya pada teks/bar datar 4 px:
  - Kuning: kesehatan baterai/SSD kurang dari 85%, atau ruang bebas kurang dari 20%.
  - Merah: kesehatan baterai/SSD kurang dari 80%, `media_errors` lebih dari 0, `SMARTStatus == Failing`, atau ruang bebas kurang dari 10%.

## 6. Release Milestones
- **v0.1 (Alpha):** 5 tab inti jalan di CLT lokal (A1989 Ventura), `CoreSelfCheck` lulus, PoC `NVMeSMARTLib` selesai.
- **v0.5 (Public Beta):** Audit log lokal, App Translocation banner, Copy Diagnostic Info, lokalisasi `en`/`id`, CI GitHub Actions menghasilkan Universal `.dmg` + `SHA256SUMS.txt`, smoke test di Mac Apple Silicon fisik.
- **v1.0.0 (Stable Public Release):** 5 tab inti + seluruh fitur tambahan v1.0 (Large & Old Files Finder, ekspor laporan `.md`/`.txt`, riwayat kesehatan baterai/SSD lokal tanpa daemon, filter & pencarian LaunchAgents, viewer Audit Log in-app, serta sensor read-only `AppleSMC`), `README.md` lengkap (screenshot asli + panduan Gatekeeper ad-hoc), `LICENSE`, `PRIVACY.md`, `SECURITY.md`, zero crash di semua skenario fallback.
- **v1.1+ (Roadmap):** Toggle enable/disable khusus `~/Library/LaunchAgents`, serta opsi Developer ID Notarization + Sparkle 2 bila sudah memakai Apple Developer Program.