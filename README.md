# CekHelm: Deteksi Pelanggaran Helm dan Plat Nomor Pengendara Motor Berbasis YOLOv11n

CekHelm mencatat kepatuhan helm pengendara sepeda motor dan membaca plat nomor TNKB Indonesia dari foto. Satu backend FastAPI melayani dua klien, yaitu aplikasi mobile Flutter dan bot Telegram.

1. **Backend REST API (`backend/`, FastAPI v2).** Menjalankan deteksi objek YOLOv11n (`training/weights/best.pt`), asosiasi pengendara-helm-plat, pembacaan teks plat dengan EasyOCR, pemetaan wilayah TNKB, autentikasi (Email/Password, Google OAuth 2.0, Apple Sign-In), rotasi refresh token, rate limit, dan riwayat SQLite.
2. **Aplikasi Mobile Flutter (`flutter_app/`, Android & iOS).** Antarmuka portrait dengan 4 tab (Beranda, Deteksi, Riwayat, Profil), kartu plat TNKB, ringkasan multi-pengendara, koreksi plat manual, ekspor CSV, dan Mode Terang/Gelap. Rilis APK tersedia di [GitHub Releases](https://github.com/Adh1mzz/Projek-Deteksi-Pelanggaran-Helm-Pengendara/releases).
3. **Bot Telegram (`telegram_bot/`).** Menerima foto dari chat, mengirimkannya ke endpoint `POST /detect` pada backend, membalas dengan ringkasan dan gambar beranotasi, serta mendukung penautan akun lewat OTP (`/hubungkan`).

---

## Tangkapan Layar

- `[screenshot: Halaman Masuk dan Reset Kata Sandi 2 Langkah CekHelm]`
- `[screenshot: Beranda dan Ringkasan Kepatuhan Harian]`
- `[screenshot: Deteksi Foto, Bounding Box Pengendara, dan Kartu Plat TNKB]`
- `[screenshot: Bot Telegram @DeteksiPelanggaran_bot Membalas Gambar Beranotasi]`

---

## Metrik Evaluasi Model YOLOv11n (`training/weights/best.pt`)

Evaluasi dijalankan pada `imgsz=416`. Detail lengkap ada di [`training/EVALUATION.md`](training/EVALUATION.md).

| Split | Kelas | Precision | Recall | mAP@0.50 | mAP@0.50:0.95 |
| --- | --- | ---: | ---: | ---: | ---: |
| `valid` (24 gambar) | Semua (mean) | 0.9705 | 0.8733 | 0.9526 | 0.7507 |
| `test` (14 gambar) | Semua (mean) | 0.9173 | 0.8770 | 0.9249 | 0.7072 |
| `test` (14 gambar) | `rider` | 0.8745 | 0.8824 | 0.9236 | 0.8196 |
| `test` (14 gambar) | `with_helmet` | 0.8549 | 0.6560 | 0.7947 | 0.5701 |
| `test` (14 gambar) | `without_helmet` | 1.0000 | 0.9886 | 1.0000 | 0.8164 |
| `test` (14 gambar) | `number_plate` | 0.9401 | 0.9811 | 0.9814 | 0.6225 |

---

## Keterbatasan

1. Ukuran dataset masih kecil (124 gambar total, 14 gambar test). Nilai mAP belum tentu mencerminkan kondisi lapangan seperti hujan, malam hari, atau kemacetan di Indonesia (lihat [`dataset/README.md`](dataset/README.md)).
2. Data latih Kaggle didominasi plat non-Indonesia. Petugas tetap perlu mengoreksi hasil OCR TNKB secara manual saat tingkat kepercayaan rendah.
3. Inferensi model dan OCR berjalan di server FastAPI (`API_BASE_URL` HTTPS pada build release), bukan secara offline di dalam APK. Skrip ekspor TFLite tersedia di `training/`, tetapi belum menjadi jalur inferensi utama aplikasi mobile.

---

## Struktur Direktori

```
├── PRD.md                              # Dokumen Product Requirements
├── SECURITY.md                         # Kebijakan & kontrol keamanan
├── DECISIONS.md                        # Catatan keputusan teknis & laporan audit
├── .dockerignore & docker-compose.yml  # Orkestrasi Docker (backend + bot)
├── .github/workflows/ci.yml            # Pipeline GitHub Actions (backend + flutter)
├── dataset/                            # Skrip unduh, persiapan dataset & statistik
├── training/                           # Training YOLOv11, evaluasi split & OCR, ekspor TFLite
├── backend/                            # Backend REST API FastAPI v2 + Dockerfile
├── flutter_app/                        # Aplikasi Mobile Flutter (Android & iOS)
├── telegram_bot/                       # Bot Telegram (python-telegram-bot)
├── docs/                               # Laporan kesiapan APK (APK_READINESS_REPORT.md)
└── integration_tests/                  # Uji integrasi E2E mock & benchmark_real.py
```

---

## Panduan Instalasi dan Menjalankan

### A. Menjalankan dengan Docker

1. Siapkan file konfigurasi lokal (tidak di-commit ke Git):
   - `backend/.env`: isi minimal `API_KEY`, `JWT_SECRET_KEY` (>= 32 karakter), `GOOGLE_WEB_CLIENT_ID`, `CORS_ALLOW_ORIGINS`, dan konfigurasi SMTP jika memakai reset sandi email.
   - `telegram_bot/.env`: isi `TELEGRAM_BOT_TOKEN`, `BACKEND_API_KEY` (sama dengan `API_KEY`), `BACKEND_BASE_URL`, dan `APP_DOWNLOAD_URL`.
2. Jalankan backend dan bot:
   ```bash
   docker compose up -d --build
   ```
3. Cek status layanan di `GET http://127.0.0.1:8000/health`.

### B. Menjalankan Backend Secara Lokal

```bash
pip install -r backend/requirements.txt
cd backend
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Dokumentasi Swagger tersedia di `http://127.0.0.1:8000/docs`.

### C. Menjalankan dan Membangun Aplikasi Flutter

1. Pasang dependensi:
   ```bash
   cd flutter_app
   flutter pub get
   ```
2. Mode pengembangan lokal:
   ```bash
   flutter run \
     --dart-define=API_BASE_URL=http://<IP_PC_ANDA>:8000 \
     --dart-define=GOOGLE_WEB_CLIENT_ID=<WEB_CLIENT_ID>.apps.googleusercontent.com
   ```
3. Build APK release dengan `dart_defines.release.json` berisi `API_BASE_URL` HTTPS publik dan `key.properties` untuk signing (lihat [`flutter_app/dart_defines.example.json`](flutter_app/dart_defines.example.json) dan [`docs/APK_READINESS_REPORT.md`](docs/APK_READINESS_REPORT.md)):
   ```bash
   cp dart_defines.example.json dart_defines.release.json
   flutter build apk --release --dart-define-from-file=dart_defines.release.json
   ```
   Jangan menaruh `API_KEY` backend atau token bot di `dart_defines.release.json`.

### D. Mengaktifkan Login Google

Ikuti [`GOOGLE_LOGIN_SETUP.md`](GOOGLE_LOGIN_SETUP.md) untuk membuat Android OAuth Client ID dengan package `id.cekhelm.mobile` dan SHA-1 keystore agar terhindar dari `ApiException: 10`.

### E. Menjalankan Bot Telegram Secara Lokal

```bash
pip install -r telegram_bot/requirements.txt
python telegram_bot/bot.py
```

---

## Pengujian dan Benchmark

- Backend FastAPI: `cd backend && python -m pytest tests -v`
- Bot Telegram: `cd telegram_bot && python -m pytest tests -v`
- Flutter: `cd flutter_app && flutter analyze && flutter test`
- E2E mock test: `python integration_tests/test_e2e.py` (lihat [`integration_tests/test_report.md`](integration_tests/test_report.md))
- Benchmark latensi manual: `python integration_tests/benchmark_real.py --limit 5`

---

## Keamanan dan Lisensi

- Daftar kontrol keamanan dan pelaporan kerentanan ada di [`SECURITY.md`](SECURITY.md).
- Pemilik repositori belum menetapkan lisensi perangkat lunak. Hubungi pemilik repo sebelum penggunaan komersial atau distribusi ulang.
