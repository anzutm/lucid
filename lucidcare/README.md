# LucidCare

**LucidCare** adalah modul **Quickshell** native untuk **CachyOS + Hyprland + Lucid** yang menggabungkan monitoring hardware/Hybrid GPU, manajemen snapshot Btrfs/Snapper, audit kesehatan sistem + resolver `.pacnew`, dan pembersih penyimpanan aman dalam satu jendela yang menyatu dengan tema Material 3 Expressive Lucid (`qs.lucidui` & `Theme`).

---

## Fitur Utama

1. **Overview & Hybrid GPU Monitor (`overview`)**
   - Status kesehatan sistem (*Healthy / Attention / Critical*) + chip pintasan cepat.
   - Metrik real-time: **CPU** (usage, frekuensi, suhu `coretemp`), **RAM & Zram** (`zstd`, rasio kompresi), **Storage (`/`)** + suhu NVMe, serta **Daya & Sensor**.
   - **Hybrid Graphics Panel:** memantau clock **Intel Iris Xe** dan **NVIDIA dGPU** (P-state `P0`–`P8`, Watt, suhu, VRAM, dan daftar proses aktif di dGPU) dengan perlindungan `D3cold` agar tidak membangunkan dGPU yang sedang tidur.
2. **Btrfs & Snapper Manager (`btrfs`)**
   - Alokasi `btrfs filesystem df /` (*Data*, *Metadata DUP*, *System*, *GlobalReserve*) dan daftar seluruh subvolume terpasang.
   - Status `limine-snapper-sync.service`, `snapper-timeline.timer`, `snapper-cleanup.timer`, dan tombol sinkronisasi Limine.
   - Daftar snapshot Snapper dengan pencarian, tombol **Izinkan Akses Tanpa Password (1x)** (`ALLOW_GROUPS=wheel SYNC_ACL=yes`), serta buat & hapus snapshot via `pkexec`.
3. **System Health, Packages & `.pacnew` Resolver (`system`)**
   - Deteksi unit `systemctl --failed` (system & user) + tombol restart per unit.
   - Cek pending updates (`checkupdates`), tombol update cepat di terminal (`pacman -Syu` / `paru -Syu`), dan pembersih paket orphan.
   - Info scheduler (`sched_ext` / `ananicy-cpp`).
   - Scanner `.pacnew` & `.pacsave` di `/etc` lengkap dengan statistik `+baris / -baris`, tombol **Diff (Meld)**, **Merge (Terminal)**, **Pacdiff Interaktif**, dan hapus terkonfirmasi.
   - Ringkasan `journalctl -b -p err` terkelompok + filter toggle *noise* ACPI BIOS.
4. **Storage Analyzer & Safe Cleaner (`cleaner`)**
   - Pemindaian & preview rincian target untuk Pacman cache (`paccache -rk2`), cache regenerable Lucid, backup config lama, journal logs (`vacuum-time=14d`), cache build `paru`, dan Trash.
   - Konfirmasi eksplisit sebelum menghapus apa pun & batch `pkexec` sekali prompt.
   - Grafik 8 folder terbesar di `/home` dengan tombol buka langsung di file manager.
5. **Apps (`apps`)**
   - Daftar paket pacman yang dipasang explicit, aplikasi Flatpak, dan launcher manual di `~/.local/share/applications` yang menunjuk ke program lokal. Tersedia nama, ikon launcher, versi bila diketahui, sumber, ukuran, pencarian, filter GUI, dan urutan nama, ukuran, atau pemasangan terbaru. Aplikasi manual memakai tanggal pembuatan launcher sebagai perkiraan jika tersedia.
   - Riwayat install, hapus, dan upgrade dari `/var/log/pacman.log` serta `flatpak history`, diurutkan menurut waktu termasuk zona waktunya.
   - Detail paket memuat sumber, tanggal pemasangan bila tersedia, deskripsi, dan launcher. Sebelum uninstall paket terkelola, LucidCare menampilkan daftar paket yang akan dihapus. Autentikasi memakai dialog polkit bila perlu, lalu daftar diperbarui setelah selesai. Instalasi manual mandiri di `~/.local/bin` atau AppImage di `~/Applications` dapat dihapus dengan memindahkan launcher, program, dan ikon miliknya ke Trash setelah meninjau daftar berkas. Pengaturan dan data login tetap tersimpan. Launcher manual lain menyediakan tombol lokasi, dan peringatan ditampilkan bila arsitektur binari berbeda. Paket foreign ditampilkan sebagai `AUR` karena pacman tidak membedakan paket AUR dari paket lokal.
   - Subhalaman Startup memakai sumber yang sama dengan Lucid Settings: aplikasi Hyprland yang dibuka saat login dan entri XDG autostart. Aplikasi bisa ditambahkan dari daftar terpasang, dimatikan, diaktifkan, atau dihapus dari startup. Entri XDG sistem dinonaktifkan lewat salinan pengguna tanpa mengubah berkas sistem. Status XDG global ditampilkan dan bisa diatur bila sesi desktop tidak menjalankannya sendiri. Perubahan startup berlaku saat login berikutnya.

   - Aplikasi bawaan menampilkan handler desktop untuk format umum dan tautan. Pilihan yang didukung ditentukan oleh GIO. Perubahan disimpan untuk jenis yang dipilih di profil pengguna.

---

## Cara Menjalankan

Aplikasi sudah terpasang di launcher (`lucidlens` / `luciddocks`) sebagai **LucidCare**, dan juga tersedia via CLI (`lucidcare` di `~/.local/bin/lucidcare`):

```bash
lucidcare                    # Buka LucidCare (tab Ringkasan)
lucidcare btrfs              # Langsung ke tab Btrfs & Snapper
lucidcare system             # Langsung ke tab System & .pacnew
lucidcare cleaner            # Langsung ke tab Storage & Cleaner
lucidcare apps               # Langsung ke tab Apps
lucidcare --check            # Audit kesehatan cepat 1x (output JSON)
lucidcare --check --notify   # Audit cepat + kirim notifikasi jika ada masalah
lucidcare --dev overview     # Mode development dengan hot-reload & log terminal
lucidcare --install          # Install ulang lucid.care.desktop
lucidcare --quit             # Matikan instance yang sedang berjalan
```

## Shortcut Keyboard di Dalam Jendela
- `Ctrl+1` / `Ctrl+2` / `Ctrl+3` / `Ctrl+4` / `Ctrl+5` — pindah ke tab *Ringkasan* / *Btrfs* / *Sistem* / *Pembersih* / *Apps*
- `Ctrl+Tab` / `Ctrl+Shift+Tab` — berpindah tab berurutan
- `F5` atau `Ctrl+R` — segarkan data tab aktif
- `Ctrl+W` atau `Ctrl+Q` — tutup jendela (instance otomatis keluar setelah 5 menit idle; polling daemon langsung berhenti begitu jendela ditutup)
- `Esc` — tutup dialog modal aktif

---

## Arsitektur & File

```text
/home/anzu/Documents/Coding Project/lucidcare/
├── care.qml                         # Entrypoint Quickshell (symlink → ~/.config/quickshell/care.qml)
├── PLAN.md                          # Rencana pengembangan 6 tahapan
├── README.md
└── lucidcare/                       # Modul QML & Backend (symlink → ~/.config/quickshell/lucidcare)
    ├── care                         # Skrip launcher IPC single-instance (QS_APP_ID=lucid.care)
    ├── care.svg                     # Ikon aplikasi
    ├── cared.py                     # Daemon backend Python JSON-lines
    ├── apps.py                      # Inventaris paket & riwayat
    ├── CareApp.qml                  # Koordinator proses daemon, state, IPC & idle timer
    ├── CareWindow.qml               # Jendela FloatingWindow native Lucid
    ├── pages/
    │   ├── OverviewPage.qml
    │   ├── BtrfsPage.qml
    │   ├── SystemPage.qml
    │   ├── CleanerPage.qml
    │   ├── AppsPage.qml
    │   └── StartupPage.qml
    └── components/
        ├── MetricCard.qml
        ├── GpuPanel.qml
        ├── SnapshotRow.qml
        ├── CreateSnapshotDialog.qml
        ├── ConfirmActionDialog.qml
        ├── PacnewRow.qml
        ├── JournalSummaryCard.qml
        └── CleanupItemRow.qml
```

Integrasi tambahan:
- Desktop entry: `~/.local/share/applications/lucid.care.desktop`
- Hyprland rule: `float-lucid-care` (`float`, `1080x740`, `center`) di `~/.config/hypr/modules/user.lua`
