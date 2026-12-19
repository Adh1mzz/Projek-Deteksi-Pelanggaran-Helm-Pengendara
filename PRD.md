# Product Requirements Document (PRD)
## CekHelm: Deteksi Pelanggaran Helm dan Plat Nomor Pengendara Motor Berbasis YOLOv11n

---

## 1. Latar Belakang dan Tujuan

Pengendara sepeda motor tanpa helm masih sering ditemui di jalan raya, kampus, kawasan industri, dan komplek perumahan. Pencatatan manual memakan waktu, rawan salah, dan menyulitkan dokumentasi bukti foto beserta nomor plat.

CekHelm memakai deteksi objek YOLOv11n dan OCR untuk memeriksa status helm sekaligus membaca plat nomor TNKB Indonesia dari satu foto. Sistem terdiri dari satu backend FastAPI yang dipakai bersama oleh aplikasi mobile Flutter dan bot Telegram:

1. Backend REST API (FastAPI) menjalankan model YOLOv11n, EasyOCR, autentikasi (JWT, Google OAuth 2.0, Apple Sign-In), manajemen profil, dan penyimpanan riwayat SQLite.
2. Aplikasi mobile Flutter (Android & iOS) dipakai petugas di lapangan dengan mode terang/gelap, login Google/Apple/Email, manajemen profil, pemeriksaan foto, koreksi plat TNKB, riwayat, dan ekspor CSV.
3. Bot Telegram menerima foto langsung dari chat untuk pelaporan atau pengujian cepat tanpa memasang aplikasi tambahan.

---

## 2. Target Pengguna

| Segmen pengguna | Kebutuhan utama | Klien |
| --- | --- | --- |
| Petugas lapangan dan keamanan (kampus, kawasan tertutup, Dishub) | Memotret pelanggar saat patroli, melihat status helm dan plat TNKB, mengoreksi OCR, dan mengekspor riwayat | Aplikasi Flutter (Android & iOS) |
| Admin atau operator pemantau | Menguji atau menerima foto laporan pelanggaran lewat pesan instan | Bot Telegram |
| Pengembang dan kebutuhan akademik | Menguji akurasi model YOLOv11n dan OCR end-to-end | Aplikasi Flutter dan Bot Telegram |

---

## 3. Alur Pengguna

### 3.1 Aplikasi Mobile Flutter (Android & iOS, Portrait)

1. Splash Screen memeriksa sesi token di `flutter_secure_storage`, lalu mengarahkan pengguna ke Beranda atau Halaman Masuk.
2. Halaman Masuk (`LoginScreen`) dan Daftar (`RegisterScreen`) mendukung Email dan Kata Sandi (termasuk reset kata sandi), Google (`google_sign_in`), serta Apple (`sign_in_with_apple` di iOS). Pendaftaran meminta Nama Lengkap, NIP/ID Petugas, No. HP, Email, Lokasi/Pos Tugas, dan Kata Sandi.
3. Navigasi utama memiliki 4 tab:
   - Beranda menampilkan sapaan, foto profil, ringkasan hari ini (total diperiksa, memakai helm, tanpa helm), tombol cepat kamera/galeri, dan 4 pemeriksaan terbaru.
   - Deteksi menampilkan pratinjau foto 4:3, tombol Ambil Foto dan Pilih Galeri, overlay bounding box yang bisa dimatikan, tampilan layar penuh (`pinch-to-zoom`), kartu status helm, dan kartu plat TNKB dengan wilayah otomatis, tombol Salin, dan Ubah Plat (`PATCH`).
   - Riwayat menyediakan pencarian plat/lokasi, filter status (Semua, Patuh, Pelanggaran), pull-to-refresh, detail modal, hapus dengan konfirmasi, dan ekspor CSV (`share_plus`).
   - Profil memuat Lihat Profil, Ubah Profil (termasuk ganti foto), pilihan Mode Terang/Gelap, Bantuan dan Tentang Aplikasi, serta Keluar Akun.

### 3.2 Bot Telegram

1. Pengguna mengirim foto pengendara motor di chat Telegram.
2. Bot mengunduh foto dan meneruskannya ke `POST /detect` dengan header `X-API-Key`.
3. Backend menjalankan YOLOv11n dan EasyOCR lalu mengembalikan respons JSON.
4. Bot menggambar bounding box pada foto dan membalas dengan teks ringkasan beserta foto beranotasi.

---

## 4. Lingkup Fitur

Backend (`backend/`):
- Autentikasi: `POST /api/v1/auth/register`, `login`, `refresh`, `google` (verifikasi `google.oauth2.id_token`), `apple` (JWKS Apple), dan `forgot-password`.
- Profil: `GET /api/v1/profile`, `PUT /api/v1/profile`, dan `POST /api/v1/profile/avatar` (upload multipart ke `backend/uploads/avatars/`).
- Deteksi dan riwayat mobile: `POST /api/v1/detect` (JWT Bearer, simpan gambar ke `backend/uploads/detections/` dan riwayat ke SQLite), `GET /api/v1/history`, `PATCH /api/v1/history/{id}`, `DELETE /api/v1/history/{id}`, dan `GET /api/v1/stats/summary`.
- Kompatibilitas bot Telegram: `GET /health` dan `POST /detect` (`X-API-Key`).
- Gambar unggahan disajikan lewat `StaticFiles` di `/uploads`.

Aplikasi mobile (`flutter_app/`):
- Khusus Android (`minSdk 23`, `targetSdk/compileSdk 35`) dan iOS dengan orientasi portrait serta izin kamera dan galeri.
- Mendukung Mode Terang dan Gelap tanpa layout Web/desktop dan tanpa pengaturan API key di UI.

Bot Telegram (`telegram_bot/`):
- Menerima foto, memanggil `POST /detect`, dan membalas ringkasan beserta gambar beranotasi.

---

## 5. Batasan Sistem

1. Sudut pandang foto perlu jelas memperlihatkan sepeda motor dan pengendaranya.
2. Motion blur, resolusi rendah, atau silau ekstrem menurunkan akurasi deteksi helm dan OCR plat.
3. Aplikasi mobile dan bot Telegram membutuhkan koneksi jaringan ke backend FastAPI.
4. Petugas dapat mengoreksi hasil OCR plat kotor atau miring melalui fitur Ubah Plat.
5. Model dilatih dengan dataset publik Kaggle (`aneesarom/rider-with-helmet-without-helmet-number-plate`).
6. Kuantisasi dan ekspor TFLite berada di folder `training/`, sedangkan inferensi produksi saat ini tetap berjalan di server FastAPI.

---

## 6. Arsitektur Sistem

```
+---------------------------+          +-----------------------+
|  Aplikasi Mobile Flutter  |          |     Bot Telegram      |
|  (Android & iOS Portrait) |          | (python-telegram-bot) |
+-------------+-------------+          +-----------+-----------+
              |                                    |
              |  JWT Bearer (/api/v1/*)            |  HTTP POST /detect
              |  Auth, Profile, Detect,            |  Header: X-API-Key
              |  History, Stats                    |  Body: image file
              +-----------------+------------------+
                                |
                                v
                  +-------------+-------------+
                  |     Backend REST API      |
                  |   (Python / FastAPI v2)   |
                  +------+-------------+------+
                         |             |
           +-------------+             +-------------+
           v                                         v
+----------+----------+                   +----------+----------+
|  Model Deteksi      |                   |  SQLite & Uploads   |
|  YOLOv11n (best.pt) | ---> EasyOCR      | (Users, History,    |
+---------------------+                   |  Avatars, Photos)   |
                                          +---------------------+
```

---

## 7. Teknologi

| Komponen | Teknologi / Library | Peran |
| --- | --- | --- |
| Dataset | Kaggle (`aneesarom/rider-with-helmet-without-helmet-number-plate`) | Data latih, validasi, dan uji untuk `rider`, `with_helmet`, `without_helmet`, dan `number_plate` |
| Model deteksi | Python, Ultralytics YOLOv11 (`yolo11n.pt` -> `best.pt`) | Deteksi pengendara, status helm, dan area plat nomor |
| OCR | EasyOCR, OpenCV, Pillow | Pembacaan karakter pada crop `number_plate` |
| Backend API | Python, FastAPI, Uvicorn, SQLite, `PyJWT`, `bcrypt`, `google-auth` | REST API deteksi, autentikasi, profil, riwayat, dan statistik |
| Aplikasi mobile | Flutter (Android & iOS), `provider`, `image_picker`, `flutter_secure_storage`, `google_sign_in`, `sign_in_with_apple`, `share_plus` | Aplikasi lapangan (10 layar, Mode Terang/Gelap, TNKB, ekspor CSV) |
| Bot Telegram | Python, `python-telegram-bot`, `httpx`, Pillow | Menerima foto, memanggil `POST /detect`, mengirim balik foto beranotasi |

---

## 8. Keamanan

- Endpoint `/api/v1/*` dilindungi JWT Bearer (`access_token` dan `refresh_token`), kata sandi di-hash dengan `bcrypt`, serta token Google/Apple diverifikasi di server.
- Kredensial (`JWT_SECRET_KEY`, `GOOGLE_WEB_CLIENT_ID`, `API_KEY`, `TELEGRAM_BOT_TOKEN`) hanya disimpan di `.env` dan tidak di-commit ke Git.
- Endpoint `POST /detect` memeriksa header `X-API-Key`.
- Upload dibatasi hanya `.jpg`, `.jpeg`, `.png`, `.webp` dengan ukuran maksimal 10 MB dan validasi gambar lewat Pillow.

---

## 9. Metrik Keberhasilan

| Kategori | Metrik | Target minimum (MVP) |
| --- | --- | --- |
| Akurasi deteksi helm | `mAP@0.5` pada `with_helmet` dan `without_helmet` | >= 75% |
| Akurasi deteksi plat | `mAP@0.5` pada `number_plate` | >= 75% |
| Keterbacaan OCR plat | Persentase plat terbaca benar atau mendekati benar pada foto jelas | >= 60% |
| Latensi end-to-end | Waktu dari unggah foto sampai respons JSON di jaringan lokal | <= 3–5 detik (CPU) atau <= 1–2 detik (GPU) |
| Konsistensi multi-klien | Kesamaan hasil antara Flutter dan bot Telegram untuk foto yang sama | 100% (memakai backend dan model yang sama) |
