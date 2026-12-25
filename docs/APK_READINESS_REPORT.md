# Laporan Kesiapan APK MotoCheck

Laporan ini membedakan pemeriksaan yang benar-benar tervalidasi dari item yang masih memerlukan build/perangkat Android.

## Ringkasan

| Area | Status | Bukti |
|---|---|---|
| Identitas MotoCheck | **Diperbarui** | Label Android dan package aplikasi telah dialihkan ke MotoCheck; package Kotlin saat ini `id.motocheck.mobile`. |
| Dataset/model | **Terdata & Terlatih** | Dataset 6 kelas (`dataset/data_colab.yaml`) berisi 14.381 train, 2.696 valid, dan 900 test (total 17.977). Model YOLO11s 100 epoch tersedia pada `motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt`. |
| Evaluasi YOLO/TFLite/OCR | **YOLO & TFLite Selesai (Colab); OCR Menunggu Label** | `evaluate.py`, smoke-test `test_inference.py` (`fixtures_preview/`), dan ekspor `best_candidate.tflite` berhasil pada Google Colab GPU/Linux x86_64 (`imgsz=640`). Template OCR dibuat tetapi ground-truth plat belum dilabeli. |
| Android resources | **Tervalidasi parsial** | XML resources dapat diparse dan resource PNG tersedia; proses Gradle belum dapat dijalankan karena Java/JAVA_HOME tidak tersedia pada terminal pemeriksaan. |
| Flutter analyze/build | **Belum tervalidasi lengkap** | Pemeriksaan proses sebelumnya tidak selesai dalam batas tunggu; belum ada bukti build APK final dari sesi ini. |
| APK release | **BLOCKED** | Belum ada bukti APK release terbit dan tersign dari pemeriksaan ini. |

## Dataset dan Model

Lokasi dataset:

```text
Helm Detection.v1i.yolov11/
├── data.yaml
├── train/images
├── train/labels
├── valid/images
├── valid/labels
├── test/images
└── test/labels
```

Jumlah pasangan gambar/label (`dataset/data_colab.yaml`):

| Split | Gambar | Label |
|---|---:|---:|
| Train | 14.381 | 14.381 |
| Valid | 2.696 | 2.696 |
| Test | 900 | 900 |
| **Total** | **17.977** | **17.977** |

Model utama:

```text
Helm Detection.v1i.yolov11/motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt
```

Fallback backend yang dikonfigurasi:

```text
backend/yolo11s.pt
```

Metadata training tersimpan pada `Helm Detection.v1i.yolov11/motocheck_training_best/EVALUATION_REPORT.md` dan mencatat:

- model: `YOLO11s`
- epoch dikonfigurasi & tercatat: `100` pada `training_plots_and_logs/yolo11s_6cls/results.csv`
- imgsz: `640`
- ekspor TFLite/LiteRT: `best_candidate.tflite` (Google Colab Linux x86_64)

Nilai run training epoch 100 (`results.csv`):

| Precision | Recall | mAP@0.50 | mAP@0.50:0.95 |
|---:|---:|---:|---:|
| 0.90865 | 0.85856 | 0.91830 | 0.68989 |

Ini merupakan metrik run training/validasi tersimpan Ultralytics, bukan tabel evaluasi independen final per kelas pada split test.

## Evaluasi YOLO, Inferensi, & TFLite

Evaluasi `evaluate.py`, smoke-test `test_inference.py`, dan ekspor `export_tflite.py` telah dijalankan di Google Colab (`imgsz=640`, GPU CUDA / Linux x86_64):

```bash
cd "Helm Detection.v1i.yolov11"
python evaluate.py \
  --data ../dataset/data_colab.yaml \
  --weights "motocheck_training_best/training_plots_and_logs/yolo11s_6cls/weights/best.pt" \
  --imgsz 640
```

Status sesi evaluasi:

- `evaluate.py` selesai dijalankan pada resolusi `640` dengan GPU CUDA Google Colab.
- Smoke-test inferensi (`test_inference.py`, `imgsz=640`) berhasil menghasilkan gambar beranotasi pada `fixtures_preview/`.
- Ekspor TFLite/LiteRT berhasil menghasilkan `best_candidate.tflite`.

## Evaluasi OCR

Template evaluasi OCR tersedia pada:

```text
Helm Detection.v1i.yolov11/motocheck_training_best/evaluation_ocr/ocr_labels.csv
```

Status:

- File CSV sudah berisi **171** baris gambar uji, namun `0` baris memiliki nilai `plate_ground_truth` (masih kosong).
- Exact Match dan CER belum dapat dihitung sebelum kolom `plate_ground_truth` diisi.
- Jalankan `python evaluate_ocr.py --labels motocheck_training_best/evaluation_ocr/ocr_labels.csv` setelah pengisian ground-truth selesai.

## Android Resources dan Identitas

Pemeriksaan resource yang telah dilakukan:

- Semua XML Android resource dapat diparse sebagai XML.
- VS Code Problems tidak melaporkan error pada folder resource saat pemeriksaan.
- `mipmap-*` dan drawable foreground telah diregenerate dari aset MotoCheck.
- Splash/launcher XML telah diarahkan ke aset baru.
- Android Manifest memakai label MotoCheck.

Belum tervalidasi:

- `:app:processDebugResources` Gradle gagal mencapai Android toolchain karena `JAVA_HOME/java` tidak tersedia pada terminal pemeriksaan.
- Signing release dan sertifikat APK final belum diverifikasi.
- Perangkat/emulator belum terbukti menjalankan aplikasi.

## Status Build APK

Status saat ini: **BLOCKED**, bukan PASS.

Blokir yang perlu ditutup:

1. Sediakan JDK dan set `JAVA_HOME`.
2. Sediakan Android SDK/Platform Tools yang dikenali Flutter.
3. Pastikan `flutter pub get` dan `flutter analyze` selesai.
4. Siapkan URL backend HTTPS release dan signing `key.properties`.
5. Jalankan debug dan release build.
6. Verifikasi package, label, minimum SDK, dan sertifikat APK.

Contoh build setelah environment tersedia:

```bash
cd flutter_app
flutter clean
flutter pub get
flutter build apk --release --dart-define-from-file=dart_defines.release.json
```

Verifikasi paket/sertifikat setelah APK ada:

```bash
aapt dump badging build/app/outputs/flutter-apk/app-release.apk
apksigner verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk
```

## Checklist Perangkat

- [ ] Splash dan ikon launcher MotoCheck muncul dengan benar.
- [ ] Login dan sesi tersimpan.
- [ ] Deteksi foto menghasilkan bbox dan status helm.
- [ ] OCR plat dan koreksi manual berfungsi.
- [ ] Riwayat dan ekspor CSV berfungsi.
- [ ] Backend HTTPS rilis dapat dijangkau.
- [ ] APK terpasang dan dibuka pada Android fisik/emulator.

## Kesimpulan

Perubahan identitas MotoCheck, dataset 6 kelas, model baru, dan script evaluasi dasar sudah diterapkan pada repository. Status kelayakan APK masih **BELUM final** sampai toolchain Android tersedia, Flutter build selesai, evaluasi model independen menghasilkan metrik, OCR memiliki ground-truth, dan APK release diverifikasi pada perangkat.
