# Design Specification — SysPane

Dokumen ini menetapkan sistem desain, token visual, tata letak layar, komponen bersama, dan aturan aksesibilitas untuk **SysPane** (native macOS 13.0+ Ventura, SwiftUI + AppKit).

## 1. Arah Visual & Prinsip Inti
Estetika **technical utility**: panel inspeksi native macOS yang datar, kontras tinggi, jujur pada angka, dan terasa seperti alat kerja profesional — bukan aplikasi cleaner komersial.

**Larangan Keras:**
- Tanpa glassmorphism, efek blur dekoratif (`.ultraThinMaterial`), bayangan tebal, neon glow, gradasi, pill badge warna-warni, atau emoji.
- Tanpa skor kesehatan buatan atau warna panik yang memicu ketakutan pengguna.
- Hirarki visual dibangun murni dari **tipografi**, **ruang kosong**, dan **garis pemisah tipis `1 px`**.

---

## 2. Design Tokens (Kompatibel macOS 13 Ventura)

### 2.1 Warna (100% Native System Colors — Adaptif Light & Dark Mode)
| Peran | Mapping SwiftUI / AppKit | Aturan Pakai |
| :--- | :--- | :--- |
| **Window Background** | `Color(nsColor: .windowBackgroundColor)` | Latar belakang utama panel konten |
| **Surface / Baris Terkelompok** | `Color(nsColor: .controlBackgroundColor)` | Latar grup tabel/grid dengan border `1 px`, tanpa drop shadow |
| **Garis Pemisah / Border** | `Color(nsColor: .separatorColor)` | `Divider`, garis grid, dan outline container tipis |
| **Teks Utama** | `Color.primary` | Judul, label aktif, dan nilai utama |
| **Teks Sekunder** | `Color.secondary` | Label meta, deskripsi, dan section header |
| **Teks Redup** | `Color(nsColor: .tertiaryLabelColor)` | Nomor versi dan keterangan minor |
| **Aksi Utama (Primary Button)** | Monokrom kontras tinggi (hitam di Light, putih di Dark) | Satu tombol utama per layar (`Scan`, `Move to Trash`, `Refresh`) |
| **Status: Baik / Aktif** | `Color.green` | Teks pendek eksplisit (`Verified`, `Active`, `Nominal`) |
| **Status: Peringatan** | `Color.orange` | Kesehatan `< 85%` atau ruang bebas `< 20%` (lebih terbaca dibanding kuning di Light Mode) |
| **Status: Kritis** | `Color.red` | Kesehatan `< 80%`, `media_errors > 0`, `SMART Failing`, atau ruang bebas `< 10%` |
| **Status: Netral / Terlindungi** | `Color.secondary` | Teks polos `Protected` atau `Running`, bukan badge berwarna |

### 2.2 Tipografi & Angka
- **Antarmuka:** `SF Pro` bawaan sistem.
- **Angka, kapasitas, siklus, Watt, path:** `SF Mono` atau `.monospacedDigit()` agar kolom tidak bergeser saat nilai berubah.

| Elemen | Ukuran & Bobot | Catatan |
| :--- | :--- | :--- |
| Judul Tab | `20 pt`, Semibold | Tanpa ikon di sebelah judul |
| Hero Metric (Overview) | `26 pt`, Medium, monospaced digit | Angka besar bersih, satuan kecil `12 pt` muted di samping |
| Section Header | `11 pt`, Semibold, UPPERCASE, tracking `+0.6` | `Color.secondary` |
| Label Baris / Isi | `13 pt`, Regular | Rata kiri |
| Nilai / Path Teknis | `12 pt`, Regular/Medium, `SF Mono` | Path panjang pakai `.truncationMode(.middle)` + `.help(fullPath)` |
| Caption / Peringatan Baris | `11 pt`, Regular | `Color.secondary` |

### 2.3 Grid, Spacing & Bentuk
- **Ukuran jendela:** Default `920 x 620`, minimum `800 x 540`.
- **Grid kelipatan 4 px:** Padding konten `24 px` horizontal × `20 px` vertikal, jarak antar section `24 px`, jarak antar baris `8 px` atau `12 px`.
- **Radius sudut tegas:** `6 px` untuk tombol dan container border, `2 px` untuk bar indikator datar (hindari sudut bulat besar `16–24 px`).
- **Satuan konsisten:**
  - Disk, SSD, cache, snapshot, Boot Camp: `ByteCountFormatter` `.file` (**base-10**).
  - RAM & Swap: `ByteCountFormatter` `.memory` (**base-2**).

---

## 3. Shell Navigasi & Komponen `SharedUI`

### 3.1 Shell (`NavigationSplitView` 2 Kolom)
- **Sidebar kiri (lebar tetap `~192 px`):**
  - Header ringkas: wordmark teks `SysPane` (`13 pt` Semibold) dan nomor versi redup.
  - 5 menu navigasi datar dengan SF Symbols monokrom (`13 pt`, bobot `.regular`):
    1. `Overview` (`square.grid.2x2`)
    2. `Cleaner` (`trash`)
    3. `Storage & SSD` (`internaldrive`)
    4. `Battery` (`battery.100`)
    5. `System & Startup` (`cpu`)
  - Footer terpisah `Divider`: indikator teks `FDA: Active` atau `FDA: Limited` plus tautan teks `Settings`.
- **Area Banner (kondisional):** Strip datar satu baris dengan border `1 px` tepat di atas konten — hanya muncul saat ada kondisi yang perlu ditindaklanjuti (`AppTranslocation`, `FDA Limited` di tab Cleaner, atau error akses disk).

### 3.2 Komponen Bersama (Tanpa API macOS 14+)
- `SectionHeader`: label uppercase + slot teks/aksi di kanan.
- `MetricRow`: pasangan label kiri dan nilai kanan monospaced (tinggi minimum `28 px`).
- `FlatBar`: track datar `4 px` (khusus bar kapasitas APFS `8 px`), tanpa animasi memantul.
- `InlineBanner`: strip teks satu baris + tombol teks kecil opsional.
- `EmptyStateBlock`: pengganti `ContentUnavailableView` (ikon monokrom `24 pt`, judul `14 pt`, deskripsi `12 pt` redup).

---

## 4. Rancangan Tata Letak per Tab

### 4.1 Overview
- **Grid `2 x 2` datar** (dipisahkan garis tipis, bukan kartu berbayang): `SSD Free`, `SSD Health`, `Battery`, dan `RAM & Swap`. Masing-masing memuat label uppercase, angka hero, bar datar `4 px`, dan satu baris detail nyata (`Purgeable`, `Cycle Count`, `Swap Used`). Pada Mac desktop, sel `Battery` menampilkan teks netral `No internal battery detected`.
- **Tabel `System State` (2 kolom):** `Thermal State`, `Spotlight Indexing`, `Boot Volume`, dan `Architecture`.
- **Tombol kanan atas:** `Refresh`.

### 4.2 Cleaner
- **Baris aksi atas:** tombol utama `Scan` (berubah menjadi `Cancel` saat scan aktif), ringkasan `Selected: X.X GB · N items`, dan tombol `Move to Trash` (aktif hanya saat ada item terpilih, diikuti konfirmasi native berisi total item dan byte).
- **Daftar 3 kelompok collapsible** (baris tabel datar, bukan card per item):
  1. `Tier 1 — Safe`: checkbox terbuka setelah scan selesai; subfolder aplikasi aktif otomatis dikunci dengan teks redup `Running`.
  2. `Tier 2 — Re-downloadable`: default tidak dicentang; setiap baris menyertakan subteks dampak satu baris.
  3. `Tier 3 — Protected`: tanpa checkbox, label kanan `Protected` (folder cloud, audio/DAW, Boot Camp, Custom Exclusions).
- **Baris bawah ringkas:** tautan `Manage Exclusions` dan `Open Audit Log`. Hasil pembersihan tampil inline (`Moved X items (Y GB) to Trash · Z skipped`) dengan daftar expandable bila ada file terkunci.

### 4.3 Storage & SSD
- **APFS Volume Bar (`8 px`)** dengan tiga segmen datar (`Used`, `Purgeable`, `Free`), diikuti tabel key-value (`Total`, `Available (Important)`, `Free`, `Purgeable`, `Boot Disk`).
- **SMART Health:** kanan header menampilkan sumber data aktif (`OS Diskutil`, `Native NVMe`, atau `smartctl`). Jika data NVMe tersedia, tampilkan grid 2 kolom (`Health %`, `Available Spare`, `Data Written`, `Temperature`, `Power-On Hours`, `Media Errors`). Bila hanya tersedia `diskutil`, tampilkan `Verified` / `Failing` tanpa memaksa instalasi Homebrew.
- **Dua daftar read-only:** `APFS Local Snapshots` dan `Boot Camp Partition` (muncul hanya jika partisi terdeteksi).

### 4.4 Battery
- Mac desktop tanpa baterai: satu `EmptyStateBlock` terpusat.
- Laptop/baterai terdeteksi: baris atas menampilkan `Health %`, `Cycle Count`, dan status pengisian (`Charging` / `Discharging` / `AC Connected`) dengan bar datar `4 px`, diikuti tabel spesifikasi monospaced (`Current Max / Design mAh`, `Voltage`, `Amperage`, `Power Draw`, `Adapter Rated`, `Time Estimate`, serta `Temperature` setelah PoC Phase 0 terverifikasi).

### 4.5 System & Startup
- **Memory & Swap:** bar datar tersegmentasi monokrom (`Active`, `Wired`, `Compressed`, `Free`) disertai tabel `GiB` dan `Swap Used`.
- **LaunchAgents & Daemons (read-only):** tabel datar dengan kolom `Label`, `Scope` (`User` / `System` / `Daemon`), `State` (`Loaded` / `Idle`), dan aksi teks ringan `Reveal` / `Inspect` (membuka sheet isi `.plist` dalam `SF Mono`).
- **Quick Actions & Support:** baris tombol sekunder datar untuk `Flush DNS Cache` (keterangan kecil `Requires admin password`), `Restart Finder`, `Copy Diagnostic Info`, dan `Check for Updates`.

---

## 5. Arah Ikon Aplikasi (`AppIcon.icns`)
- Hindari ilustrasi sapu, roket, speedometer, atau perisai.
- Squircle standar macOS berwarna arang gelap (`#141416`) dengan border hairline tipis (atau `#F5F5F7` untuk varian terang).
- Simbol tunggal di tengah: **skema jendela 2 kolom asimetris** (sidebar sempit + panel inspeksi terbagi garis tipis) dalam satu warna kontras tinggi — merujuk langsung ke nama **SysPane**.
- Pastikan tetap terbaca tajam di ukuran `16 x 16` dan `32 x 32 px` saat dirender dengan `iconutil`.

---

## 6. Aksesibilitas & Perilaku Detail
- **Tidak hanya mengandalkan warna:** setiap status peringatan/kritis wajib berpasangan dengan kata eksplisit (`Fair`, `Low`, `Critical`, `Failing`).
- **Navigasi keyboard penuh:** `Cmd+1` sampai `Cmd+5` untuk pindah tab, `Cmd+R` untuk refresh, panah dan `Space` untuk memilih item di tab Cleaner.
- **Hormati preferensi sistem:** dukung *Increase Contrast* dan *Reduce Motion* macOS; transisi bar dan panel cukup instan atau linear singkat (`150 ms`).
- **Uji resize ketat:** seluruh path dan tabel tetap rapi di ukuran minimum `800 x 540` tanpa teks terpotong atau horizontal scroll tersembunyi.