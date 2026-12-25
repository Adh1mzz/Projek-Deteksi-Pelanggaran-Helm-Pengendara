# Deteksi Pelanggaran Penggunaan Helm dan Pengenalan Plat Nomor Sepeda Motor Berbasis YOLOv11-Small dan EasyOCR Terintegrasi Aplikasi Mobile dan Bot Telegram (MotoCheck : Android/iOS + Bot Telegram).

MotoCheck adalah aplikasi Android/iOS dan bot Telegram untuk mendeteksi pengendara, helm, ketidakhadiran helm, plat nomor, sepeda motor, dan spion menggunakan (**YOLOv11-Small + EasyOCR plat**). 
Dengan arsitektur **Single Backend, Multi Client**.

## Komponen

1. **Backend FastAPI**: menjalankan model deteksi objek **YOLOv11s** (`Helm Detection.v1i.yolov11/motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt`), asosiasi pengendara, helm, dan plat nomor, OCR TNKB berbasis EasyOCR, pemetaan wilayah plat, autentikasi (Email/Password, Google OAuth 2.0, Apple Sign-In), rotasi refresh token, rate limit, dan riwayat SQLite.
2. **Aplikasi Mobile Flutter (`flutter_app/`, khusus Android & iOS)**: antarmuka portrait untuk penggunaan lapangan dengan 4 tab (Beranda, Deteksi, Riwayat, Profil), kartu plat TNKB, ringkasan multi-pengendara, koreksi plat manual, ekspor CSV, dan Mode Terang/Gelap.
   - Unduh rilis APK resmi: [GitHub Release](https://github.com/Adh1mzz/Projek-Deteksi-Pelanggaran-Helm-Pengendara/releases)
3. **Bot Telegram (`telegram_bot/`)**: menerima foto dari chat Telegram, memanggil endpoint `POST /detect` pada backend yang sama, membalas ringkasan dan gambar beranotasi, serta mendukung penautan akun via OTP (`/hubungkan`).

## Dataset MotoCheck

Dataset training 6 kelas mengacu pada `dataset/data_colab.yaml` (dengan aset lokal di `Helm Detection.v1i.yolov11/`):

| Split | Gambar | Label |
|---|---:|---:|
| Train | 14.381 | 14.381 |
| Valid | 2.696 | 2.696 |
| Test | 900 | 900 |
| **Total** | **17.977** | **17.977** |

Dataset memakai 6 kelas kanonik:

| ID | Kelas |
|---|---|
| 0 | `rider` |
| 1 | `with_helmet` |
| 2 | `without_helmet` |
| 3 | `number_plate` |
| 4 | `motorcycle` |
| 5 | `spion` |

Catatan: metadata dataset menyatakan kelas `rider`, `spion`, dan beberapa kelas lain belum sepenuhnya tersedia secara independen pada dataset sumber. Evaluasi model aktual tetap harus dibaca berdasarkan metrik yang dihasilkan oleh script.

## Model Terlatih

Model utama yang digunakan backend:

```text
Helm Detection.v1i.yolov11/motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt
```

Ringkasan training yang tercatat pada `Helm Detection.v1i.yolov11/motocheck_training_best/EVALUATION_REPORT.md`:

- Arsitektur: YOLO11s
- Epoch dikonfigurasi & tercatat: 100 (`training_plots_and_logs/yolo11s_6cls/results.csv`)
- Resolusi training: 640
- Dataset: `dataset/data_colab.yaml`
- Ekspor TFLite/LiteRT: `best_candidate.tflite` (berhasil pada Google Colab Linux x86_64)

Nilai baris terakhir `results.csv` (epoch 100):

| Epoch | Precision | Recall | mAP@0.50 | mAP@0.50:0.95 |
|---|---:|---:|---:|---:|
| 100 | 0.90865 | 0.85856 | 0.91830 | 0.68989 |

Nilai ini merupakan metrik run training/validasi yang tersimpan Ultralytics, bukan tabel evaluasi independen final pada split test dari `evaluate.py`.

## Evaluasi YOLO, Smoke Test, & Ekspor

Script evaluasi dijalankan pada resolusi `640` menggunakan GPU CUDA Google Colab:

```bash
cd "Helm Detection.v1i.yolov11"
python evaluate.py \
  --data ../dataset/data_colab.yaml \
  --weights "motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt" \
  --imgsz 640
```

Uji inferensi smoke test (`imgsz=640`) berhasil menghasilkan gambar beranotasi pada `fixtures_preview/`:

```bash
cd "Helm Detection.v1i.yolov11"
python test_inference.py \
  --weights "motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt" \
  --source ../tests/fixtures \
  --save-dir outputs/fixtures_preview
```

Ekspor TFLite (`best_candidate.tflite`):

```bash
cd "Helm Detection.v1i.yolov11"
python export_tflite.py \
  --weights "motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt"
```

## Evaluasi OCR

OCR dievaluasi melalui `evaluate_ocr.py`:

```bash
cd "Helm Detection.v1i.yolov11"
python evaluate_ocr.py --init-template
# Isi plate_ground_truth pada ocr_labels.csv
python evaluate_ocr.py
```

CSV saat ini merupakan template OCR dan kolom `plate_ground_truth` perlu dilabeli manual. Karena ground-truth plat belum tersedia, exact-match dan CER OCR belum dapat dinilai dan tidak boleh dilaporkan sebagai hasil.

## Menjalankan Backend

```bash
cd backend
python -m pip install -r requirements.txt
python -m uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

Konfigurasi model utama dibaca dari `MODEL_WEIGHTS_PATH`. Contoh:

```env
MODEL_WEIGHTS_PATH=../Helm Detection.v1i.yolov11/motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt
FALLBACK_MODEL=yolo11s.pt
```

Swagger: `http://127.0.0.1:8000/docs`.

## Menjalankan dengan Docker

Docker Compose mencakup backend dan bot Telegram:

```bash
docker compose up -d --build
```

Siapkan `backend/.env` dan `telegram_bot/.env` secara lokal. Jangan commit credential.

## Menjalankan Flutter

```bash
cd flutter_app
flutter pub get
flutter run --dart-define-from-file=dart_defines.example.json
```

Untuk build rilis Android, gunakan konfigurasi HTTPS publik dan signing release:

```bash
cd flutter_app
flutter build apk --release --dart-define-from-file=dart_defines.release.json
```

Lihat `docs/APK_READINESS_REPORT.md` untuk status aktual kelayakan APK.

## Bot Telegram

```bash
cd telegram_bot
python -m pip install -r requirements.txt
python bot.py
```

## Pengujian

- Backend: `cd backend && python -m pytest tests -v`
- Bot: `cd telegram_bot && python -m pytest tests -v`
- Flutter: `cd flutter_app && flutter analyze && flutter test`
- OCR template: `cd "Helm Detection.v1i.yolov11" && python evaluate_ocr.py --init-template`

## Struktur Direktori

```text
Helm Detection.v1i.yolov11/  Dataset, model training, dan evaluasi
backend/                     FastAPI, YOLO, OCR, autentikasi
flutter_app/                 Klien Flutter Android/iOS
telegram_bot/                Klien Telegram
docs/                        Dokumen kesiapan dan laporan proyek
integration_tests/           Pengujian integrasi dan benchmark
```

## Keamanan

Lihat `SECURITY.md`. Lisensi perangkat lunak belum ditetapkan oleh pemilik repositori; minta izin pemilik sebelum penggunaan komersial atau distribusi ulang.
