# Laporan Evaluasi Model YOLO11s MotoCheck

## Identitas Model dan Dataset

- **Model**: YOLO11s
- **Bobot**: `runs_motocheck/yolo11s_6cls/weights/best.pt`
- **Dataset**: `Helm Detection.v1i.yolov11/data.yaml`
- **Resolusi training**: 640
- **Epoch dikonfigurasi**: 50
- **Epoch tercatat**: 46 pada `runs_motocheck/yolo11s_6cls/results.csv`

| Split | Gambar | Label |
|---|---:|---:|
| Train | 3.660 | 3.660 |
| Valid | 346 | 346 |
| Test | 171 | 171 |
| Total | 4.177 | 4.177 |

Kelas: `rider`, `with_helmet`, `without_helmet`, `number_plate`, `motorcycle`, dan `spion`.

> Beberapa kelas dapat memiliki dukungan sampel terbatas pada dataset sumber. Jangan menafsirkan metrik agregat sebagai bukti kinerja yang seimbang pada setiap kelas.

## Hasil Run Training yang Tersimpan

Nilai berikut berasal dari baris terakhir `runs_motocheck/yolo11s_6cls/results.csv`, yaitu epoch 46:

| Precision | Recall | mAP@0.50 | mAP@0.50:0.95 |
|---:|---:|---:|---:|
| 0.79115 | 0.81126 | 0.80091 | 0.53577 |

Hasil ini adalah metrik run training/validasi yang tersimpan Ultralytics, bukan tabel evaluasi independen final pada split test dari `evaluate.py`.

Artefak training tersedia di:

```text
runs_motocheck/yolo11s_6cls/
├── args.yaml
├── results.csv
├── results.svg
├── confusion_matrix.svg
├── confusion_matrix_normalized.svg
├── BoxPR_curve.svg
├── BoxF1_curve.svg
└── weights/best.pt
```

## Evaluasi Terpisah yang Pernah Dijalankan

Script `evaluate.py` dengan bobot terbaru pernah dijalankan pada resolusi 640 dan 320 pada mesin CPU Celeron. Proses mencapai pemindaian dataset valid (346 gambar) dan menghasilkan batch visual, tetapi tidak mencapai tabel ringkasan final dalam batas waktu yang tersedia. Karena itu:

- Tidak ada Precision/Recall/mAP per kelas yang dapat dipercaya sebagai hasil evaluasi final dari proses tersebut.
- Tidak ada nilai split test final yang sah dari proses tersebut.
- Artefak visual parsial tidak boleh dicampur dengan metrik training sebagai metrik evaluasi independen.

Artefak parsial sebelumnya berada di bawah `runs/detect/`.

## Status Uji Inferensi

Uji inferensi smoke test dijalankan pada 5 gambar test dengan `imgsz=640` dan berhasil menghasilkan 5 gambar beranotasi:

```text
outputs/test_inference/pred_*.jpg
```

Pengujian ini membuktikan model dapat dimuat dan menghasilkan output visual; bukan pengganti evaluasi metrik pada seluruh split.

## Status Ekspor TFLite/LiteRT

Ekspor TFLite/LiteRT dicoba pada Windows dengan Ultralytics 8.4.239. Ekspor gagal dengan:

```text
LiteRT export only supported on Linux x86 and macOS
```

Tidak ada file TFLite yang dinyatakan berhasil. Jalankan ekspor pada Linux x86_64 atau macOS, atau gunakan ONNX sebagai format alternatif bila didukung alur aplikasi.

Ekspor ONNX alternatif berhasil pada Windows setelah dependency `onnx`, `onnxruntime`, dan `onnxslim` dipasang:

```text
exports/best.onnx
```

## Perintah Reproduksi

### Evaluasi

```bash
cd "Helm Detection.v1i.yolov11"
python evaluate.py \
  --data data.yaml \
  --weights "runs_motocheck/yolo11s_6cls/weights/best.pt" \
  --imgsz 640 \
  --out-dir runs/motocheck_evaluate
```

### Uji Inferensi

```bash
cd "Helm Detection.v1i.yolov11"
python test_inference.py \
  --weights "runs_motocheck/yolo11s_6cls/weights/best.pt" \
  --source test/images \
  --limit 20 \
  --imgsz 640 \
  --save-dir outputs/test_inference
```

### Ekspor

Linux x86_64/macOS:

```bash
cd "Helm Detection.v1i.yolov11"
python export_tflite.py \
  --weights "runs_motocheck/yolo11s_6cls/weights/best.pt" \
  --format tflite \
  --imgsz 640 \
  --out-dir exports
```

## Kesimpulan

- Model baru dapat dimuat dan smoke-test inferensi berhasil.
- Bobot tersimpan tersedia pada jalur yang diminta.
- Metrik run training tersimpan tersedia.
- Evaluasi independen valid/test final belum lengkap pada mesin saat ini.
- TFLite/LiteRT belum diekspor karena platform Windows tidak didukung oleh toolchain Ultralytics saat ini.
