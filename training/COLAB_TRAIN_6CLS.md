# Panduan Retraining YOLOv11-Nano 6 Kelas (Google Colab / Kaggle T4 GPU)

Panduan ini menyiapkan model baru untuk **Fase 10.B** tanpa menimpa `training/weights/best.pt` lama sebelum model baru benar-benar lebih baik.

## 1. Skema Kelas Standar (`dataset/data_v2_6cls.yaml`)
```yaml
nc: 6
names:
  0: rider
  1: with_helmet
  2: without_helmet
  3: number_plate
  4: motorcycle
  5: spion
```

## 2. Sumber Dataset Roboflow yang Direkomendasikan
Gabungkan dataset berikut lalu petakan ulang indeks kelas ke skema 6 kelas di atas:
1. **OnlyTusik — Helmet, Rider, ANPR Detection** (`8.078` gambar):
   `https://universe.roboflow.com/onlytusik/helmet-rider-anpr-detection`
2. **Zulfikar Hidayat — Helm Detection** (`1.737` gambar, plat Indonesia):
   `https://universe.roboflow.com/zulfikar-hidayat/helm-detection-1oatw`
   - Gabungkan `Helmet`, `With Helmet`, `helm` → `with_helmet` (`1`)
   - Gabungkan `No Helmet`, `Without Helmet`, `rider_no_helmet` → `without_helmet` (`2`)
   - Gabungkan `new license plate`, `plat nomor`, `plate` → `number_plate` (`3`)
   - Gabungkan `motor`, `motorcycle` → `motorcycle` (`4`)
3. **ExamExam376 — merged** (`2.392` gambar, khusus tambahan `rider` & `number_plate`):
   `https://universe.roboflow.com/examexam376/merged-spedo`
4. **123 — pedestrian** (`565` gambar, **contoh negatif wajib**):
   `https://universe.roboflow.com/123-tfy4o/pedestrian-qkzio`
   - Masukkan gambar pejalan kaki dengan file label `.txt` **kosong** (background negatif, tanpa kotak `rider`) agar model berhenti melabeli pejalan kaki sebagai pengendara.
5. Tambahkan foto lokal Indonesia berisi topi kain, jilbab, payung, helm proyek (beri label `without_helmet` atau background negatif), serta seimbangkan jumlah anotasi **`with_helmet` vs `without_helmet`**.

## 3. Auto-Label Awal (Opsional, Menghemat Waktu)
Jika Anda punya foto lokal mentah tanpa label:
```bash
python training/prelabel_dataset.py --images dataset/raw_v2/images --out dataset/raw_v2/labels
```
Impor hasil `.txt` ke Roboflow/CVAT, koreksi kotak yang salah, lalu tambahkan kotak kelas `4: motorcycle` dan `5: spion` (jika tersedia).

## 4. Perintah Training di Google Colab / Kaggle (T4 GPU Gratis)
```bash
pip install ultralytics
yolo detect train \
  model=yolo11n.pt \
  data=data_v2_6cls.yaml \
  imgsz=640 \
  epochs=100 \
  batch=16 \
  patience=25 \
  device=0 \
  name=cekhelm_yolo11n_6cls_640
```

Atau memakai skrip repositori yang sudah memiliki mekanisme **auto-promote** aman:
```bash
python training/train_yolo.py --epochs 100 --imgsz 640 --patience 25
```

## 5. Evaluasi & Aktivasi Model Baru
1. Backup `training/weights/best.pt` lama sebelum menggantinya.
2. Evaluasi di split `test` baru (`training/evaluate.py`): pastikan false-positive pejalan kaki → `rider` mendekati `0%`, konfusi `with_helmet` ↔ `without_helmet` di bawah `5%`, dan recall `number_plate` meningkat dibanding baseline lama.
3. Setelah lulus, salin `best.pt` baru ke `training/weights/best.pt`. `backend/app/detector.py` sudah otomatis mengenali kelas `motorcycle` (verifikasi overlap pengendara–motor) dan `spion` bawaan model tanpa perlu mengubah kode backend.
