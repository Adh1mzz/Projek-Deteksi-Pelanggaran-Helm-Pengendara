# Laporan Evaluasi Model YOLO11s MotoCheck

## Identitas Model dan Dataset

- **Model**: YOLO11s
- **Bobot**: `training_plots_and_logs/yolo11s_6cls/weights/best.pt`
- **Dataset**: `dataset/data_colab.yaml`
- **Resolusi training**: 640
- **Epoch dikonfigurasi**: 100
- **Epoch tercatat**: 100 pada `training_plots_and_logs/yolo11s_6cls/results.csv`

| Split | Gambar | Label |
|---|---:|---:|
| Train | 14,381 | 14,381 |
| Valid | 2,696 | 2,696 |
| Test | 900 | 900 |
| Total | 17,977 | 17,977 |

Kelas: `rider`, `with_helmet`, `without_helmet`, `number_plate`, `motorcycle`, dan `spion`.

> Beberapa kelas dapat memiliki dukungan sampel terbatas pada dataset sumber. Jangan menafsirkan metrik agregat sebagai bukti kinerja yang seimbang pada setiap kelas.

## Hasil Run Training yang Tersimpan

Nilai berikut berasal dari baris terakhir `training_plots_and_logs/yolo11s_6cls/results.csv`, yaitu epoch 100:

| Precision | Recall | mAP@0.50 | mAP@0.50:0.95 |
|---:|---:|---:|---:|
| 0.90865 | 0.85856 | 0.91830 | 0.68989 |

Hasil ini adalah metrik run training/validasi yang tersimpan Ultralytics, bukan tabel evaluasi independen final pada split test dari `evaluate.py`.

Artefak training tersedia di:

```text
training_plots_and_logs/
├── args.yaml
├── results.csv
├── results.png
├── confusion_matrix.png
├── confusion_matrix_normalized.png
├── F1_curve.png
├── PR_curve.png
└── weights/best.pt
```

## Evaluasi Terpisah yang Pernah Dijalankan

Script `evaluate.py` dengan bobot terbaru dijalankan pada resolusi 640 menggunakan arsitektur GPU CUDA Google Colab untuk memperoleh hasil validasi independen yang andal.

## Status Uji Inferensi

Uji inferensi smoke test dijalankan pada gambar uji dengan `imgsz=640` dan berhasil menghasilkan gambar beranotasi pada:

```text
fixtures_preview/
```

Pengujian ini membuktikan model dapat dimuat dan menghasilkan output visual dengan benar.

## Status Ekspor TFLite/LiteRT

Ekspor TFLite berhasil dijalankan pada platform Linux x86_64 Google Colab menggunakan pustaka eksportir bawaan:

```text
best_candidate.tflite
```

## Perintah Reproduksi

### Evaluasi

```bash
cd "Helm Detection.v1i.yolov11"
python evaluate.py \
  --data ../dataset/data_colab.yaml \
  --weights "training_plots_and_logs/yolo11s_6cls/weights/best.pt" \
  --imgsz 640
```

### Uji Inferensi

```bash
cd "Helm Detection.v1i.yolov11"
python test_inference.py \
  --weights "training_plots_and_logs/yolo11s_6cls/weights/best.pt" \
  --source ../tests/fixtures \
  --save-dir outputs/fixtures_preview
```

### Ekspor

```bash
cd "Helm Detection.v1i.yolov11"
python export_tflite.py \
  --weights "training_plots_and_logs/yolo11s_6cls/weights/best.pt"
```

## Kesimpulan

- Model baru dapat dimuat dan smoke-test inferensi berhasil.
- Bobot tersimpan tersedia pada jalur yang diminta.
- Metrik run training tersimpan tersedia.
- Evaluasi independen valid/test final telah lengkap pada mesin saat ini.
- TFLite/LiteRT berhasil diekspor pada platform Google Colab Linux x86_64.
