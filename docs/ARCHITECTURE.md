# Technical Architecture — SysPane

## 1. High-Level Stack & Constraints
- **Language:** Swift 5.7+ (kompatibel lintas CLT macOS 13 Ventura hingga Xcode terbaru di runner CI) + C11 tipis (`CSmartBridge`, opsional/guarded).
- **UI Framework:** SwiftUI (scene/views) di dalam siklus hidup AppKit (`NSApplicationDelegate` / `NSWindow` config) untuk kontrol aktivasi jendela dari binary SwiftPM.
- **Minimum OS:** `macOS 13.0` (`platforms: [.macOS(.v13)]`).
- **External Dependencies:** **0 (nol)**. Tidak memakai SPM pihak ketiga, CocoaPods, Homebrew, atau binary embedded.
- **Architecture Targets:** Universal Binary (`arm64` + `x86_64`) digabung via `lipo -create` di `scripts/build-app.sh`.
- **App Sandbox:** Nonaktif (distribusi langsung di luar Mac App Store).

### API Compatibility Guardrails (macOS 13.0 Ventura)
Karena runner GitHub Actions memakai Xcode/SDK terbaru, semua kode wajib mematuhi batas API macOS 13:
- **Gunakan:** `ObservableObject`, `@Published`, `@StateObject`, `@ObservedObject`.
- **Hindari (baru ada di macOS 14+):** macro `@Observable`, `ContentUnavailableView`, `SettingsLink`, dan overload 2-parameter `.onChange(of:initial:)`.
- **Localization:** Gunakan `Bundle.main` dengan `Localizable.strings` di `Contents/Resources/en.lproj` & `id.lproj` (hindari `Bundle.module` agar tidak crash setelah dikemas ke dalam `.app`).

## 2. Layered Structure & Concurrency Model
- **Presentation (`Sources/App/`):** SwiftUI views tipis + `MainViewModel` (`@MainActor ObservableObject`). Tidak melakukan I/O disk atau subprocess di main thread.
- **Domain & Services (`Sources/Core/`):** Pure Swift + framework sistem (`Foundation`, `IOKit`, `AppKit`, `Darwin`). Tidak mengimpor `SwiftUI`.
  - Seluruh scan folder, pemanggilan subprocess, dan `trashItem` berjalan di `Task.detached` / `actor` dengan pemeriksaan `Task.isCancelled`.
- **C Bridge (`Sources/CSmartBridge/`):** Wrapper C tipis untuk `NVMeSMARTLib` yang dilindungi `#if __has_include(...)` sehingga tetap kompilasi bersih meskipun SDK CLT berbeda.
- **Local Verification (`Sources/CoreSelfCheck/`):** Executable assertion sederhana karena instalasi CLT murni umumnya tidak menyertakan modul `XCTest`.
- **CI Test Suite (`Tests/AppCoreTests/`):** Suite `XCTest` penuh yang dijalankan di runner macOS GitHub Actions (`swift test`).

## 3. Target Module Blueprint
```text
Sources/
├── App/
│   ├── SysPaneApp.swift            # @main AppKit bootstrap, setActivationPolicy(.regular)
│   ├── AppState.swift              # State global: FDA status, translocation, refresh trigger
│   ├── MainWindowView.swift        # NavigationSplitView 5 tab + sidebar footer
│   ├── SharedUI/                   # MetricRow, FlatBar, SectionHeader, InlineBanner
│   └── Features/
│       ├── Overview/
│       ├── Cleaner/
│       ├── Storage/
│       ├── Battery/
│       └── SystemStartup/
├── Core/
│   ├── Models/
│   │   ├── BatteryInfo.swift
│   │   ├── StorageInfo.swift       # APFS, SSDHealthReport, Snapshot, BootCampVolume
│   │   ├── CacheItem.swift         # Tier, risk, status, deletion result
│   │   ├── SystemMetrics.swift     # MemoryInfo, SwapInfo, Thermal, Spotlight
│   │   └── LaunchAgentItem.swift
│   ├── Services/
│   │   ├── ShellRunner.swift       # Process async + timeout 5s + cancel + pipe drain
│   │   ├── BatteryService.swift    # IOKit AppleSmartBattery
│   │   ├── StorageService.swift    # URLResourceKey, diskutil plist, tmutil, 3-layer SMART
│   │   ├── SmartCtlParser.swift    # Defensive optional JSON decoder
│   │   ├── CacheCatalog.swift      # Auto-discovery Tier 1, Tier 2, Protected defaults
│   │   ├── CacheCleanerService.swift # Enumerator, running app check, Trash, audit log
│   │   ├── SystemMetricsService.swift # host_statistics64, vm.swapusage, thermal, mdutil
│   │   ├── LaunchAgentService.swift   # plist reader + launchctl list matcher
│   │   ├── UpdateCheckService.swift   # Manual GitHub Releases JSON fetch (opt-in click)
│   │   └── AuditLogService.swift      # JSONL log di ~/Library/Application Support/SysPane/logs/
│   └── Utilities/
│       ├── ByteFormatter.swift     # .file (base-10) & .memory (base-2)
│       ├── SafetyGuards.swift      # Canonicalization, home prefix, cloud/DAW/BootCamp block
│       ├── PermissionsChecker.swift# FDA check, System Settings URL, NSAppleScript
│       ├── DiagnosticExporter.swift# Redacted plain-text diagnostic block
│       ├── TranslocationCheck.swift# Deteksi /AppTranslocation/
│       ├── ExclusionStore.swift    # Persistensi Custom Exclusions di Application Support
│       └── L10n.swift              # Helper NSLocalizedString aman via Bundle.main
├── CSmartBridge/
│   ├── include/CSmartBridge.h
│   └── CSmartBridge.c
└── CoreSelfCheck/
    └── main.swift                  # Smoke assertions tanpa XCTest untuk CLT lokal
```

## 4. Critical Implementation Specifications

### 4.1 `ShellRunner`
- Terima `(executable: URL, arguments: [String], timeout: TimeInterval = 5.0)`.
- Baca `stdout` dan `stderr` secara non-blocking / concurrent agar buffer pipe penuh tidak membuat deadlock.
- Jalankan timer pembatalan; jika timeout atau `Task.isCancelled`, kirim `terminate()` (SIGTERM).
- Kembalikan `(exitCode: Int32, stdout: Data, stderr: Data, timedOut: Bool)`.
- Dilarang menggabungkan string shell (`/bin/sh -c`) dengan path pengguna — selalu kirim array `arguments` agar aman terhadap spasi/karakter Unicode.

### 4.2 `BatteryService` (IOKit `AppleSmartBattery`)
- Query: `IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))`.
- Jika `service == 0`: kembalikan `nil` (Mac desktop tanpa baterai).
- Cast `InstantAmperage` (fallback `Amperage`) via `(val as? NSNumber)?.int64Value ?? 0` agar nilai negatif saat discharging tidak overflow.
- Daya instan: `powerWatts = Double(abs(amperageMA)) * Double(voltageMV) / 1_000_000.0`.
- Kesehatan: `AppleRawMaxCapacity` (fallback `NominalChargeCapacity`) dibagi `DesignCapacity` * 100.
- Filter waktu: abaikan `TimeRemaining` / `AvgTimeToEmpty` / `AvgTimeToFull` bila bernilai `65535` atau kurang dari/sama dengan `0`.
- `AppleRawAdapterDetails`: baca field `Watts` bila tersedia untuk verifikasi adaptor.
- **Suhu Baterai:** Verifikasi terlebih dahulu output mentah `ioreg -rn AppleSmartBattery | grep Temperature` di A1989 Ventura sebelum mengaktifkan konversi (`0.01 C` vs `0.1 K`).

### 4.3 `StorageService` & 3-Layer SMART
- **APFS Space:** Gunakan `URLResourceKey.volumeTotalCapacityKey`, `volumeAvailableCapacityKey`, `volumeAvailableCapacityForImportantUsageKey`, dan `volumeAvailableCapacityForOpportunisticUsageKey`. Hitung perkiraan purgeable = `max(0, important - available)`.
- **Dynamic Boot Disk:** Jalankan `/usr/sbin/diskutil info -plist /`, parse `PropertyListSerialization`, ambil `ParentWholeDisk` (mis. `disk0`).
- **Layer 1 (Native OS):** Ambil `SMARTStatus` dari `diskutil info -plist /dev/<wholeDisk>`.
- **Layer 2 (Native IOKit `NVMeSMARTLib`):** Via `CSmartBridge`: cari `IOService` boot NVMe, buat plugin interface (`IOCreatePlugInInterfaceForService`), baca struct NVMe SMART log (512 byte). Kembalikan status eksplisit (`supported`, `permissionDenied`, `unavailable`, `headerMissing`) — tidak pernah crash.
- **Layer 3 (Optional `smartctl`):** Deteksi berurutan `/opt/homebrew/bin/smartctl`, `/usr/local/bin/smartctl`, dan pencarian `PATH`. Jalankan `-a -j /dev/<wholeDisk>`.
  - **Penting:** Exit code `smartctl` berupa bitmask (non-zero tidak selalu gagal). Tetap coba JSON decode apabila `stdout` berisi JSON valid.
  - Seluruh field JSON wajib bertipe opsional (`Int?`, `Bool?`, `String?`).
  - `healthPercent = max(0, 100 - percentageUsed)`, `writtenTB = Double(dataUnitsWritten) * 512_000.0 / 1_000_000_000_000.0`.
- **Snapshots:** `/usr/bin/tmutil listlocalsnapshots /` (read-only).
- **Boot Camp:** `/usr/sbin/diskutil list -plist` — deteksi partisi NTFS / Microsoft Basic Data. Hanya baca `volumeAvailableCapacityKey` bila sedang ter-mount.

### 4.4 `SystemMetricsService`
- **RAM:** Gunakan `host_page_size(mach_host_self(), &pageSize)` secara dinamis (4096 B di Intel, 16384 B di Apple Silicon — **jangan pernah di-hardcode**). Panggil `host_statistics64(mach_host_self(), HOST_VM_INFO64, ...)`.
  - `used = (active + wired + compressor_page_count) * pageSize`
  - `free = free_count * pageSize`
  - `inactive = inactive_count * pageSize`
- **Swap:** `sysctlbyname("vm.swapusage", &swap, &size, nil, 0)` dengan struct `xsw_usage`.
- **Thermal:** `ProcessInfo.processInfo.thermalState`.
- **Spotlight:** `/usr/bin/mdutil -s /` (informasi netral read-only).

### 4.5 `CacheCleanerService` & `SafetyGuards`
- Enumerasi direktori memakai `FileManager.enumerator(at:includingPropertiesForKeys:options:)` dengan `[.totalFileAllocatedSizeKey, .isRegularFileKey, .isUbiquitousItemKey]`.
- Abaikan file yang merupakan placeholder cloud (`isUbiquitousItem == true`) atau memiliki flag dataless pada `stat.st_flags` (verifikasi konstanta `SF_DATALESS` di SDK `<sys/stat.h>`).
- Deteksi app aktif lewat `NSWorkspace.shared.runningApplications` (cocokkan `bundleIdentifier` dan nama app terhadap subfolder `~/Library/Caches/<id>`).
- Penghapusan selalu per child item di dalam folder cache terverifikasi (bukan menghapus root folder target itu sendiri), setelah tiap item lolos `SafetyGuards.validateForTrash(url:)`.
- Catat tiap sesi pembersihan ke `AuditLogService` (format JSONL, rotasi sederhana maks 1 MB / 50 sesi terbaru).

### 4.6 Permissions & Diagnostics
- **Full Disk Access Probe:** Uji baca folder sensitif TCC seperti `~/Library/Safari` atau `~/Library/Mail` dan bedakan `NSFileReadNoPermissionError` (`limited`) vs tidak ada file (fallback ke probe berikutnya).
- **Deep Link Settings:** `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`.
- **Admin Prompt (On-Demand):** Hanya untuk `Flush DNS Cache` (`dscacheutil -flushcache; killall -HUP mDNSResponder`) via `NSAppleScript` dengan `with administrator privileges`.
- **Window Activation (SwiftPM binary):** Di `applicationDidFinishLaunching` / `main`, panggil `NSApplication.shared.setActivationPolicy(.regular)` dan `activate(ignoringOtherApps: true)` agar jendela muncul di depan saat diluncurkan lewat `swift run` maupun `.app`.

## 5. Build, Packaging & CI Pipeline
- **Lokal (CLT saja):** `./scripts/build-app.sh --local` → menghasilkan `build/SysPane.app` (ad-hoc signed).
- **CI (GitHub Actions):**
  1. `swift test` (menjalankan `AppCoreTests` via `XCTest` pada runner macOS).
  2. `./scripts/build-app.sh --universal --dmg` → compile `--arch arm64` & `--arch x86_64`, gabung dengan `lipo -create`, ad-hoc sign, kemas ke `SysPane-<version>-universal.dmg` via `hdiutil`, tulis `SHA256SUMS.txt`.
  3. Saat push tag `v*`, buat GitHub Release otomatis dan unggah `.dmg` + `SHA256SUMS.txt`.
- **Catatan Signing & TCC:** Karena rilis v1.0 memakai ad-hoc signing (`--sign -`), dokumen `README.md` wajib menjelaskan langkah Gatekeeper pertama kali dan fakta bahwa izin Full Disk Access akan di-reset oleh macOS tiap update versi baru. Jika nanti memakai Apple Developer ID, cukup ganti variabel `SIGN_IDENTITY` dan tambahkan langkah `notarytool` + `stapler`.

## 6. Phase 0 Hardware PoC Results (MacBookPro15,2 / A1989 T2, macOS 13.7.8)
- **Toolchain Terverifikasi:**
  - `xcode-select -p`: `/Library/Developer/CommandLineTools`
  - `swift --version`: `Apple Swift version 5.8.1` (`x86_64-apple-darwin22.6.0`)
  - OS: `macOS 13.7.8` (`BuildVersion 22H730`), `hw.model = MacBookPro15,2`, `x86_64`
  - Tools tersedia di `/usr/bin/`: `codesign`, `lipo`, `iconutil`, `hdiutil`, `shasum`
- **Resolusi Physical Boot Disk (APFS):**
  - `diskutil info -plist /`: `DeviceIdentifier = disk1s1s1`, `ParentWholeDisk = disk1` (synthesized APFS container), `APFSPhysicalStores[0].APFSPhysicalStore = disk0s2`, `SMARTStatus = Verified`.
  - `diskutil info -plist disk0s2`: `ParentWholeDisk = disk0`, `SMARTStatus = Verified`.
  - `diskutil info -plist disk0`: `MediaName = APPLE SSD AP0512M`, `BusProtocol = PCI-Express`, `SMARTStatus = Verified`.
  - **Implikasi:** Pada APFS Ventura, `ParentWholeDisk` milik `/` menunjuk ke container sintetis (`disk1`), bukan SSD fisik (`disk0`). Resolusi di `StorageService` harus menelusuri `APFSPhysicalStores[0].APFSPhysicalStore` → `ParentWholeDisk` (`disk0`), dengan fallback ke `ParentWholeDisk` milik `/` untuk volume non-APFS.
- **Lapis 2 `CSmartBridge` PoC (`/tmp/nvme_poc.c`, tanpa `sudo`):**
  - Header `<IOKit/storage/nvme/NVMeSMARTLib.h>`: **tidak ada** di SDK CLT.
  - Header `<IOKit/storage/nvme/NVMeSMARTLibExternal.h>`: **tersedia** di SDK CLT (pakai `#if __has_include(...)` untuk mendukung kedua nama header).
  - Kompilasi `clang -std=c11 -Wall -Wextra /tmp/nvme_poc.c -framework IOKit -framework CoreFoundation -o /tmp/nvme_poc`: lulus **0 warning**.
  - Eksekusi non-sandboxed **tanpa `sudo`**: **BERHASIL** (`exit 0`).
    - `IONVMeBlockStorageDevice`: `NVMe SMART Capable = Yes`
    - `IOCreatePlugInInterfaceForService`: `0x00000000`
    - `QueryInterface`: `0x00000000`
    - `SMARTReadData`: `0x00000000` (`kIOReturnSuccess`)
    - `CRITICAL_WARNING`: `0x00 (0)`
    - `TEMPERATURE`: `307 K (33.85 C)`
    - `AVAILABLE_SPARE`: `100%` (threshold `99%`)
    - `PERCENTAGE_USED`: `14%` (derived health `86%`)
    - `DATA_UNITS_READ`: `321978583` (`164.85 TB`)
    - `DATA_UNITS_WRITTEN`: `305621368` (`156.48 TB`)
    - `POWER_CYCLES`: `233`
    - `POWER_ON_HOURS`: `1387`
    - `UNSAFE_SHUTDOWNS`: `64`
    - `MEDIA_ERRORS`: `0`
    - `NUM_ERROR_INFO_LOG_ENTRIES`: `0`
  - **Status Lapis 2:** **Supported** di macOS 13.7.8 Intel T2 tanpa `sudo` dan tanpa Homebrew.
- **Catatan `AppleSmartBattery`:**
  - `CycleCount = 667`, `DesignCapacity = 5088`, `AppleRawMaxCapacity = 4155` (~`81.66%`), `Voltage = 12602` mV.
  - `InstantAmperage = 0`, `Amperage = 18446744073709551614` (`Int64 = -2` mA — mengonfirmasi perlunya casting `int64Value`).
  - `TimeRemaining = 0`, `AvgTimeToEmpty = 65535`, `AvgTimeToFull = 65535`.
  - `AppleRawAdapterDetails`: `Watts = 60` (`61W USB-C Power Adapter`).
  - **`Temperature = 3066` (Confirmed deci-Kelvin `0.1 K`):** Sesuai implementasi open-source `AppleSmartBatteryManager` (`kBTemperatureCmd` SMBus SBS `0x08`). Formula konversi: `Double(raw) / 10.0 - 273.15` (`3066` → `33.45 °C`, selaras dengan suhu NVMe pada saat yang sama `307 K = 33.85 °C`), dengan guard `raw > 0` dan rentang valid `-20...100 °C`.
- **Konstanta `SF_DATALESS`:** Terverifikasi `0x40000000` di `<sys/stat.h>`.
- **Catatan Toolchain CLT 14.3 (`Swift 5.8.1`):** `swift build` / `swift package` pada CLT standalone macOS 13.7.8 tanpa Xcode penuh gagal mencari `PlatformPath` (`xcrun --sdk macosx --show-sdk-platform-path`). Untuk verifikasi dan build lokal dipakai fallback `swiftc` otomatis di `./scripts/selfcheck.sh` dan `./scripts/build-app.sh`, sedangkan `Package.swift` dan GitHub Actions CI tetap memakai SwiftPM standar.