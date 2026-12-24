# Laporan Kesiapan APK MotoCheck

Laporan ini membedakan pemeriksaan yang benar-benar tervalidasi dari item yang masih memerlukan build/perangkat Android.

## Ringkasan

| Area | Status | Bukti |
|---|---|---|
| Identitas MotoCheck | **Diperbarui** | Label Android dan package aplikasi telah dialihkan ke MotoCheck; package Kotlin saat ini `id.motocheck.mobile`. |
| Dataset/model | **Terdata** | Dataset 6 kelas berisi 3.660 train, 346 valid, dan 171 test. Model terlatih tersedia pada `runs_motocheck/yolo11s_6cls/weights/best.pt`. |
| Script evaluasi YOLO/OCR | **Sebagian lulus** | CLI dan default bobot diperbarui. Proses YOLO CPU belum selesai dalam batas waktu; OCR template dibuat tetapi ground-truth plat belum dilabeli. |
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

Jumlah pasangan gambar/label:

| Split | Gambar | Label |
|---|---:|---:|
| Train | 3.660 | 3.660 |
| Valid | 346 | 346 |
| Test | 171 | 171 |

Model utama:

```text
Helm Detection.v1i.yolov11/runs_motocheck/yolo11s_6cls/weights/best.pt
```

Fallback backend yang dikonfigurasi:

```text
backend/yolo11s.pt
```

Metadata training tersimpan pada `runs_motocheck/yolo11s_6cls/args.yaml` dan mencatat:

- model: `yolo11s.pt`
- epoch: 50 dikonfigurasi
- batch: 16
- imgsz: 640
- deterministic: true
- hasil run: 46 baris epoch tercatat pada `results.csv`

Nilai run training epoch 46:

| Precision | Recall | mAP50 | mAP50-95 |
|---:|---:|---:|---:|
| 0.79115 | 0.81126 | 0.80091 | 0.53577 |

Ini hanya metrik run training tersimpan. Bukan metrik evaluasi independen final pada split test.

## Evaluasi YOLO

Script `Helm Detection.v1i.yolov11/evaluate.py` sudah mengarah ke `best.pt` baru sebagai default.

Perintah:

```bash
cd "Helm Detection.v1i.yolov11"
python evaluate.py --data data.yaml --weights "runs_motocheck/yolo11s_6cls/weights/best.pt" --imgsz 640 --out-dir runs/motocheck_evaluate
```

Status sesi ini:

- Script dapat dimulai dan memuat model YOLO11s.
- Dataset valid dapat dipindai.
- Evaluasi CPU pada mesin Celeron tidak selesai dalam batas waktu dan dihentikan sebelum tabel ringkasan final.
- Karena itu, tidak ada Precision/Recall/mAP final independen yang boleh dinyatakan sebagai hasil sah pada laporan ini.

Untuk laporan final, jalankan pada mesin dengan CPU/GPU memadai dan simpan tabel serta artefak output sebelum menandai evaluasi PASS.

## Evaluasi OCR

Script `evaluate_ocr.py` juga sudah mengarah ke model baru. Template `ocr_labels.csv` telah dibuat untuk 171 gambar test.

Status:

- Ground-truth `plate_ground_truth` masih kosong.
- Exact Match dan CER belum dapat dihitung.
- Script berjalan dan memberi pesan yang tepat bahwa label ground-truth harus diisi.

Jangan melaporkan akurasi OCR hingga CSV memiliki ground-truth yang tervalidasi untuk subset yang cukup.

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
