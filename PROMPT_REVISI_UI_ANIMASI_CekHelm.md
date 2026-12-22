# Prompt Template: Revisi UI, Animasi Lottie, Logo, & Penyelarasan Tema — CekHelm

Gunakan prompt ini untuk mengulang atau mereplikasi paket pembaruan UI, animasi, ikon, dan transisi layar pada proyek Flutter serupa.

---

## Prompt Utama (Siap Pakai)

> Kerjakan hanya pembaruan tampilan dan animasi di `flutter_app/`. Gunakan prinsip anti-slop UI (fokus satu elemen utama, tanpa efek memantul berlebihan, tanpa emoji dekoratif, tanpa mengubah logika bisnis, endpoint API, state management, atau folder backend).
>
> Baca dulu file terkait (`pubspec.yaml`, `lib/core/theme/app_theme.dart`, `lib/screens/`, `lib/widgets/`, dan `test/`), lalu kerjakan berurutan:

### 1. Dependensi & Aset Logo / Animasi
- Tambahkan dependensi di `flutter_app/pubspec.yaml`:
  - `curved_labeled_navigation_bar: ^2.0.6`
  - `lottie: ^3.1.2`
- Siapkan aset logo di `flutter_app/assets/icons/`:
  - `app_icon.png` (1024×1024) dan `web/app_icon.png` + `web/favicon.png`.
  - `app_icon_foreground.png` (logo diskalakan ~72% di tengah kanvas 1024×1024 berlatar `#0B0F19` agar sudut bingkai tidak terpotong mask bulat adaptive icon Android).
  - `logo-helm2.png` (PNG transparan khusus header Login).
  - `helmet.svg` (cadangan ikon vektor `HelmetIcon`).
- Gunakan `cop-motorcycle2.json` (Lottie 25 fps, 300×300) sebagai ilustrasi pengendara di `assets/icons/`, dan hapus SVG animasi lama (`cop-motorcycle.svg`) agar tidak memunculkan peringatan `unhandled element <animate/>` dari `flutter_svg`.
- Konfigurasi `flutter_launcher_icons` di `pubspec.yaml`:
  - `adaptive_icon_background: "#0B0F19"`
  - `adaptive_icon_foreground: "assets/icons/app_icon_foreground.png"`
- Ubah warna latar splash native Android (`colors.xml`, `drawable/launch_background.xml`, `drawable-v21/launch_background.xml`) dari `#1E3A8A` menjadi `#0B0F19`.
- Jalankan `flutter pub get` dan `dart run flutter_launcher_icons`.

### 2. Penyelarasan Palet Warna Tema (`lib/core/theme/app_theme.dart`)
Selaraskan token `AppColors` dengan identitas logo baru (Deep Charcoal Slate & Signal Emerald):
- `navy`: `#0B0F19`
- `primaryBlue`: `#059669`
- `primaryBlueDark`: `#34D399`
- `accentIndigo`: `#10B981`
- `accentViolet`: `#0F766E`
- `lightBackground`: `#F4F7F6`, `lightSurfaceSubtle`: `#ECF2F0`
- `darkBackground`: `#070B12`, `darkSurface`: `#0E161B`, `darkSurfaceElevated`: `#152229`, `darkBorder`: `#1F3338`
- `heroLightGradient`: `[#0B0F19, #064E3B, #047857]`
- `heroDarkGradient`: `[#0B0F19, #064E3B, #0F2F28]`
- Tambahkan `pageTransitionsTheme` pada `lightTheme` dan `darkTheme` (`FadeUpwardsPageTransitionsBuilder` untuk Android dan iOS).

### 3. Widget Ilustrasi Pengendara Lottie (`lib/widgets/animated_rider_illustration.dart`)
- Gunakan `Lottie.asset('assets/icons/cop-motorcycle2.json')` dengan `AnimationController` sendiri.
- Ukuran default `width: 248`, `height: 176`.
- Bungkus `Lottie.asset` dengan `AnimatedOpacity` (220 ms, `Curves.easeOut`) yang berubah dari `0 → 1` saat `onLoaded` terpanggil agar ilustrasi tidak muncul mendadak.
- Dukung parameter `idleCycles`:
  - `null` → loop terus-menerus (untuk Splash Screen).
  - Angka (misal `3`) → berhenti setelah sejumlah siklus (untuk Login Screen, wajib agar `pumpAndSettle()` pada `flutter test` tidak timeout).
- Bungkus seluruh widget dengan `RepaintBoundary`, dispose controller, dan hormati `MediaQuery.disableAnimationsOf(context)`.

### 4. Animasi Splash Screen (`lib/screens/splash_screen.dart`)
- Koreografi waktu:
  - `0–700 ms`: pengendara meluncur dari luar kiri ke tengah (`Curves.easeOutCubic`).
  - `1000–1400 ms`: judul `CekHelm` fade + naik tipis.
  - `1350–1750 ms`: subjudul `Pencatatan Kepatuhan Helm & Plat Nomor` menyusul.
  - `3100 ms+`: setelah `checkSavedSession()` (yang dijalankan paralel via `Future.wait`) selesai, pengendara melaju keluar ke kanan (`650 ms`, `Curves.easeInOutCubic`) sambil teks memudar.
  - Pindah ke Login/Home dengan `PageRouteBuilder` fade halus (`450 ms`, `Curves.easeOutCubic`).
- Pastikan jalur `isReleaseBaseUrlMissing` tetap langsung dan tidak ada timer menggantung saat dispose.

### 5. Redesign Header & Animasi Login (`lib/screens/login_screen.dart`)
- Header gradien melengkung di bagian atas (`heroLightGradient` / `heroDarkGradient`, radius bawah `28`, tinggi 32% layar clamp `190–280`, menutupi status bar dengan `SystemUiOverlayStyle.light`).
- **Sisi kiri header**:
  - Ganti ikon `HelmetIcon` lama dengan `Image.asset('assets/icons/logo-helm2.png', width: 64, height: 64)`.
  - Teks **`CekHelm`** diberi variasi gradien selaras tema via `ShaderMask` (`#F8FAFC → #A7F3D0 → #34D399`).
  - Tambahkan keterangan singkat di bawah judul: `Deteksi helm & plat nomor`.
- **Sisi kanan header**:
  - Tampilkan `AnimatedRiderIllustration(width: 224, height: 168, idleCycles: 3)` dengan `Alignment.centerRight` agar sejajar dengan logo kiri.
  - Masuk secara halus dengan kombinasi `fade` (`300–780 ms`) + slide `Curves.easeOutQuart` (`320–1350 ms`).
- Form di bawah tetap di dalam `SingleChildScrollView`, muncul bertahap (selisih `70 ms`), dan tombol `Masuk` memakai `AnimatedSwitcher` 200 ms tanpa berubah ukuran.
- **Transisi login berhasil → Dashboard (`_goToDashboard()`)**:
  - Gunakan `PageRouteBuilder` (`520 ms`, `Curves.easeInOutCubic`) dengan kombinasi `FadeTransition` + `SlideTransition` (`Offset(0, 0.035) → Offset.zero`) + `ScaleTransition` (`0.985 → 1.0`).
  - Terapkan pada semua jalur sukses login: Email/Admin, Google, Apple, dan auto-login setelah reset kata sandi.

### 6. Navigasi Melengkung & Animasi Halaman Utama
- **`lib/screens/main_navigation_screen.dart`**:
  - Ganti navbar lama dengan `CurvedNavigationBar` (`Beranda`, `Deteksi`, `Riwayat`, `Profil`), ikon Lucide ukuran `22`, `animationCurve: Curves.easeInOutCubic`, `animationDuration: 350 ms`, `backgroundColor: Colors.transparent`.
  - Tangani safe area bawah tanpa menutup lekukan transparan (tambahkan strip warna bar di bawah `CurvedNavigationBar` hanya sebesar `bottomInset`).
  - Pertahankan perpindahan tab `AnimatedSwitcher` 300 ms dan sinkronisasi tab saat tombol cepat kamera/galeri ditekan.
- **`lib/screens/home_screen.dart`, `history_screen.dart`, `profile_screen.dart`**:
  - Tambahkan animasi masuk sekali jalan (`TweenAnimationBuilder`, fade + naik 12 px) yang tidak berulang saat scroll, refresh, atau rebuild provider.

### 7. Penggantian Emoji Verifikasi ke Ikon Lucide (`lib/screens/profile_screen.dart`)
- Tambahkan parameter opsional `icon` dan `iconColor` pada `_HeroBadgeChip`.
- Ubah chip **`Administrator`** agar memakai `LucideIcons.badgeCheck` warna `#6EE7B7` menggantikan emoji `✅`.
- Pada dialog **Hubungkan & Verifikasi Telegram**, ganti tombol `Cek Status ✅` menjadi `FilledButton.icon` dengan `LucideIcons.badgeCheck` (`size: 17`).

### 8. Verifikasi Wajib
```powershell
cd flutter_app
flutter pub get
flutter analyze
flutter test
```
- Syarat lulus: `0 error`, `0 warning`, seluruh tes lulus (termasuk mode gelap dan alur login/reset sandi).
- Cek `git status` agar tidak ada file di folder terlarang atau secret/keystore yang berubah.
- Sebelum membuat tag rilis, cek `git ls-remote --tags origin` — jika tag versi sudah ada, berhenti dan tanyakan versi baru (misalnya `v1.0.4`).

---

## Ringkasan File yang Dimodifikasi
| File | Tujuan Perubahan |
| :--- | :--- |
| `flutter_app/pubspec.yaml` | Tambah `curved_labeled_navigation_bar` & `lottie`, set config icon `#0B0F19` |
| `flutter_app/assets/icons/cop-motorcycle2.json` | Aset animasi Lottie pengendara (pengganti `cop-motorcycle.svg`) |
| `flutter_app/assets/icons/logo-helm2.png` | Logo transparan header Login |
| `flutter_app/assets/icons/app_icon*.png` | Ikon aplikasi & foreground adaptive icon Android |
| `flutter_app/android/app/src/main/res/...` | Warna splash native & mipmap launcher `#0B0F19` |
| `flutter_app/lib/core/theme/app_theme.dart` | Palet warna logo baru & `pageTransitionsTheme` |
| `flutter_app/lib/widgets/animated_rider_illustration.dart` | Widget Lottie dengan `idleCycles` & `AnimatedOpacity` |
| `flutter_app/lib/screens/splash_screen.dart` | Koreografi Splash + exit & fade halus ke Login |
| `flutter_app/lib/screens/login_screen.dart` | Header logo baru, wordmark gradien, motor sejajar, & transisi smooth ke Dashboard |
| `flutter_app/lib/screens/main_navigation_screen.dart` | `CurvedNavigationBar` responsif safe area |
| `flutter_app/lib/screens/home_screen.dart` | Animasi masuk bertahap sekali jalan |
| `flutter_app/lib/screens/history_screen.dart` | Animasi masuk kartu daftar sekali jalan |
| `flutter_app/lib/screens/profile_screen.dart` | Animasi kartu header + ganti emoji `Administrator` & `Cek Status` ke `LucideIcons.badgeCheck` |
