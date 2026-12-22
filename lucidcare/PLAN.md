# LucidCare — Rencana Pengembangan (6 Tahapan)

**Lokasi Project:** `/home/anzu/Documents/Coding Project/lucidcare`
**Arsitektur:** Modul Quickshell terisolasi mengikuti pola resmi aplikasi Lucid (`lucidprint` / `lucidlumen`):
- Entrypoint: `care.qml` (di-symlink ke `~/.config/quickshell/care.qml`)
- Modul QML & Backend: `lucidcare/` (di-symlink ke `~/.config/quickshell/lucidcare`)
- Integrasi UI native: `import qs`, `import qs.lucidui`, `import qs.lucidicons` (`Theme.*`, komponen Material 3 Expressive, warna otomatis sinkron dengan palette Lucid)
- Backend Daemon: `lucidcare/cared.py` via JSON-lines (`stdin`/`stdout`) agar QML tetap ringan dan polling hanya berjalan saat jendela terbuka
- App ID Wayland: `lucid.care` (mendukung single-instance IPC & `.desktop` entry)

---

## Tahap 1 — Fondasi Project, Integrasi Lucid & Kerangka UI
**Tujuan:** Menyiapkan struktur kode, symlink ke `~/.config/quickshell`, launcher IPC, dan jendela utama 4 tab yang menyatu penuh dengan tema Lucid.

**Deliverables:**
1. Struktur folder & symlink:
   - `/home/anzu/Documents/Coding Project/lucidcare/care.qml` -> `~/.config/quickshell/care.qml`
   - `/home/anzu/Documents/Coding Project/lucidcare/lucidcare` -> `~/.config/quickshell/lucidcare`
2. Skrip launcher `lucidcare/care`:
   - Set `QS_APP_ID=lucid.care`
   - Single-instance via `qs ipc -p ... call -- care open`
   - Dukungan flag: `care [overview|btrfs|system|cleaner]`, `--dev` (hot-reload), `--install` (buat `.desktop`), `--quit`
3. Ikon vektor `lucidcare/care.svg` (gaya minimalis Lucid).
4. `lucidcare/CareApp.qml`: `Scope` pengelola proses `cared.py`, antrean request JSON-lines, IPC handler, dan timer auto-exit saat idle.
5. `lucidcare/CareWindow.qml`: `FloatingWindow` dengan header, navigasi `Tabs` 4 halaman (**Overview**, **Btrfs**, **System**, **Cleaner**), transisi halus `Theme.easeEmphasizedDecel`, tombol refresh, dan toast notifikasi.
6. Placeholder untuk 4 halaman di `lucidcare/pages/`.

**Kriteria Selesai:**
- `CARE_DEV=1 ./lucidcare/care` membuka jendela LucidCare dengan warna/font/radius identik dengan Lucid.
- Pindah antar 4 tab mulus, 0 QML error, dan menjalankan `./lucidcare/care` lagi memfokuskan jendela yang sudah ada.

---

## Tahap 2 — Backend Daemon (`cared.py`) & Tab 1: Overview + Hybrid GPU Monitor
**Tujuan:** Membangun daemon Python ringan dan halaman Overview untuk memantau CPU, RAM, Zram, baterai/daya, serta Hybrid GPU (Intel Iris Xe + NVIDIA GTX 1650).

**Deliverables:**
1. `lucidcare/cared.py` (core JSON-lines server):
   - Arsitektur request/response `{id, op, ...}` + push telemetry interval terkendali (pause otomatis saat jendela ditutup).
   - Collector sistem: CPU usage & suhu (`hwmon`), RAM & Zram (`/proc/meminfo`, `zramctl`), uptime, kernel, dan status daya/baterai (`/sys/class/power_supply`).
   - Collector Hybrid GPU: deteksi Intel iGPU & NVIDIA dGPU (P-state `P0`–`P8`, Watt, suhu, VRAM, serta daftar proses aktif di NVIDIA; aman terhadap runtime PM D3cold agar tidak memicu wakeup palsu).
   - Collector ringkasan cepat (*Health Summary*: jumlah failed units, `.pacnew`, pending updates, penggunaan disk `/`).
2. `lucidcare/components/MetricCard.qml` & `GpuPanel.qml` memakai `lucidui` (`LinearProgress`, `CircularProgress`, `Chip`, `Badge`).
3. `lucidcare/pages/OverviewPage.qml`: ringkasan kesehatan sistem, metrik hardware real-time, panel GPU NVIDIA + daftar proses dGPU, dan info scheduler aktif (`sched_ext` / `ananicy-cpp`).

**Kriteria Selesai:**
- Data CPU/RAM/Zram/GPU akurat sesuai `free -h` dan `nvidia-smi`.
- Beban CPU `cared.py` tetap sangat rendah (< 1–2%) dan berhenti polling saat jendela ditutup.

---

## Tahap 3 — Tab 2: Btrfs & Snapper Manager
**Tujuan:** Mengelola snapshot Btrfs/Snapper dan memantau sinkronisasi bootloader Limine langsung dari LucidCare.

**Deliverables:**
1. Endpoint `cared.py` untuk Btrfs & Snapper:
   - Status kapasitas disk & pemakaian Btrfs (`df`, subvolume info).
   - Daftar snapshot Snapper (`snapper --jsonout list` atau parser kolom standar) beserta tipe (`pre`/`post`/`single`), tanggal, dan deskripsi.
   - Status `limine-snapper-sync.service`, `snapper-timeline.timer`, dan `snapper-cleanup.timer`.
   - Aksi terproteksi (`pkexec`): buat snapshot manual baru, hapus snapshot terpilih, dan pemicu sync `limine-snapper-sync`.
2. `lucidcare/components/SnapshotRow.qml` & `CreateSnapshotDialog.qml`.
3. `lucidcare/pages/BtrfsPage.qml`: bar penggunaan disk, kartu status Snapper/Limine, tombol "+ Snapshot Baru", dan daftar snapshot dengan tombol hapus berkonfirmasi.

**Kriteria Selesai:**
- Semua snapshot Snapper tampil rapi dan akurat.
- Pembuatan dan penghapusan snapshot tes via UI berjalan sukses melalui autentikasi `hyprpolkitagent` (`pkexec`).

---

## Tahap 4 — Tab 3: System Health, Packages & `.pacnew` Resolver
**Tujuan:** Menyatukan semua kebutuhan maintenance CachyOS/Arch: audit systemd, ringkasan error log, update/orphan paket, dan manajemen file `.pacnew`.

**Deliverables:**
1. Endpoint `cared.py` untuk System Health:
   - Daftar unit gagal (`systemctl --failed` & `systemctl --user --failed`) + aksi restart unit.
   - Ringkasan error `journalctl -b -p err` yang dikelompokkan berdasarkan pola pesan (agar spam berulang seperti ACPI tidak membanjiri layar).
   - Cek pending updates (`checkupdates`), jumlah & daftar orphan packages (`pacman -Qdtq`).
   - Scanner file `.pacnew` & `.pacsave` di `/etc`.
   - Deteksi status `sched_ext` (`scx`) / `ananicy-cpp`.
2. Aksi cepat:
   - Tombol buka diff `.pacnew` di `meld` (atau terminal `pacdiff`) langsung dari baris item.
   - Tombol jalankan update sistem di terminal (`alacritty` / terminal default) dan bersihkan orphan packages.
3. `lucidcare/components/PacnewRow.qml`, `JournalSummaryCard.qml`, dan `lucidcare/pages/SystemPage.qml`.

**Kriteria Selesai:**
- Semua file `.pacnew` di `/etc` terdeteksi dan tombol diff membuka perbandingan dengan benar.
- Pending updates, orphan packages, dan error log terkelompok rapi.

---

## Tahap 5 — Tab 4: Storage Analyzer & Safe Cleaner
**Tujuan:** Memberi visibilitas ruang disk (partisi 97 GB) dan pembersihan aman dengan estimasi ruang yang bisa dihemat sebelum eksekusi.

**Deliverables:**
1. Endpoint `cared.py` untuk scan & clean aman:
   - Estimasi ukuran & potensi penghematan:
     - Pacman cache (`/var/cache/pacman/pkg`, preview `paccache -dk2`).
     - Cache Lucid (`~/.cache/lucid` dirinci per kategori) & Quickshell.
     - Backup config lama (`~/.config/hypr.backup-*`, `~/.config/quickshell.backup-*`, `*.bak*`).
     - Systemd journal (`journalctl --disk-usage`) & Trash pengguna.
   - Scan cepat top folder terbesar di `/home`.
   - Eksekusi pembersihan hanya pada item yang dicentang + konfirmasi eksplisit (`paccache -rk2`, `journalctl --vacuum-time=14d`, hapus Trash / backup terpilih).
2. `lucidcare/components/CleanupItemRow.qml`, `ConfirmDialog.qml`, dan `lucidcare/pages/CleanerPage.qml`.

**Kriteria Selesai:**
- Ukuran cache/backup cocok dengan `du -sh`.
- Semua aksi pembersihan menampilkan preview & konfirmasi sebelum menghapus apa pun, lalu otomatis memperbarui statistik disk.

---

## Tahap 6 — Integrasi Desktop Penuh, Optimasi & Polishing Lucid
**Tujuan:** Menyelesaikan integrasi dengan Hyprland & Lucid ecosystem, memastikan efisiensi resource, dan merapikan dokumentasi.

**Deliverables:**
1. Desktop & Hyprland integration:
   - Install `lucid.care.desktop` via `./lucidcare/care --install` agar muncul di `lucidlens` dan bisa di-pin ke `luciddocks`.
   - Tambah rule Hyprland opsional untuk `appId` `lucid.care` (ukuran awal proporsional, glass/blur konsisten dengan app Lucid lain).
2. Polishing & QoL:
   - Mode `--check` ringan opsional (notifikasi desktop jika ada failed unit atau `.pacnew` baru).
   - Keyboard shortcuts di dalam jendela (`Ctrl+1..4` pindah tab, `Ctrl+R` / `F5` refresh, `Esc` tutup dialog).
   - Audit akhir: 0 QML warnings, idle auto-quit bekerja normal, cek konsumsi RAM/CPU.
3. Update `README.md` dengan panduan instalasi, shortcut, dan struktur kode.

**Kriteria Selesai:**
- LucidCare dapat diluncurkan langsung dari `lucidlens` / dock, merespons cepat, stabil, dan bebas warning/memory leak.

---

## Tambahan — Startup pada Apps

1. Gunakan singleton `Startup` dan `Prefs` milik Lucid Settings agar daftar dan sakelar tetap sinkron.
2. Tampilkan aplikasi login Hyprland dan entri XDG autostart beserta status, pencarian, dan sumbernya.
3. Sediakan tambah aplikasi, hidup/matikan, serta hapus dari startup dengan konfirmasi. Penghapusan startup tidak menghapus paket.
4. Tampilkan status pengaktifan XDG global dan gunakan mekanisme `startuptool.py` yang sudah membatasi perubahan pada konfigurasi pengguna.
5. Verifikasi LucidCare terbuka tanpa error QML dan bahwa konfigurasi startup aktif tidak berubah selama pemeriksaan.
