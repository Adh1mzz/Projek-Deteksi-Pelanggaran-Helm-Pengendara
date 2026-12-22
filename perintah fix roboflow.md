# Upgrade Dataset & Perbaikan Akurasi Deteksi (Aman, Minim Risiko Error)

Proyek: Deteksi Helm & Plat Nomor (CekHelm)

## 0. PRINSIP KERJA WAJIB (baca dan patuhi sebelum eksekusi apa pun)

- **JANGAN mengubah struktur/alur kode asli yang sudah berjalan.** Semua perubahan di
  bagian 4 adalah perubahan KECIL dan SPESIFIK (beberapa baris saja per file), bukan
  penulisan ulang fungsi, bukan perubahan signature fungsi, bukan restrukturisasi folder.
- **JANGAN ubah** `backend/app/schemas.py`, format respons API, nama fungsi publik, atau
  endpoint di `backend/app/routers/` — Flutter app dan Telegram bot bergantung pada
  kontrak ini, mengubahnya akan membuat app lama error meski backend "berhasil" diupdate.
- **JANGAN hapus** fallback `yolo11n.pt` di `config.py` atau mekanisme auto-promote
  model di `training/train_yolo.py` (model baru hanya dipakai jika benar-benar lebih
  baik dari yang lama) — ini sudah berfungsi sebagai jaring pengaman, pertahankan.
- **Commit git terpisah untuk setiap langkah** (dataset, lalu tiap perubahan kode di
  bagian 4, lalu retraining) supaya gampang di-revert kalau satu langkah bikin error.
- Jalankan `training/test_inference.py` dan `training/evaluate.py` yang SUDAH ADA untuk
  verifikasi di setiap langkah — jangan menulis ulang script test dari nol.
- Jangan deploy ke production sebelum semua kriteria di bagian 6 lulus di split test baru.

## 1. RINGKASAN BUKTI & AKAR MASALAH (angka pasti dari audit sebelumnya)

- Model saat ini (`best.pt`) dilatih dengan `epochs=20`, `imgsz=416` — padahal
  `training/train_yolo.py` sendiri punya default `epochs=100`, `imgsz=640` yang tidak dipakai.
- Confusion matrix (val & test) membuktikan **43% kasus background diprediksi sebagai
  "rider"** — akar masalah pejalan kaki ikut terdeteksi sebagai pengendara.
- Confusion matrix test split: **22% kasus with_helmet asli diprediksi without_helmet**
  (val: 8%) — model dasar sudah bias sebelum pipeline ikut menambah bias lewat
  ambang asimetris (`helmet_min_conf=0.35` vs `without_helmet_min_conf=0.45`) dan
  tie-break +0.08 ke `with_helmet` di `filter_and_dedup_detections()`.
- Recall `number_plate` cuma 67% bahkan di split validasi — akar masalah plat tak
  terbaca ada di TAHAP DETEKSI kotak plat, bukan di `ocr.py`/`plate_region.py` (keduanya
  sudah baik: regex TNKB, koreksi karakter ambigu, dan peta kode wilayah sudah lengkap
  dan benar — tidak perlu dirombak).
- Dataset latih cuma 124 gambar, sumber Kaggle India, tanpa foto pejalan kaki/lalu
  lintas padat/format plat Indonesia.

## 2. DATASET TAMBAHAN DARI ROBOFLOW

Semua dataset di 2.1–2.3 bisa dipetakan LANGSUNG ke skema 6 kelas yang SUDAH ADA
(`0=rider, 1=with_helmet, 2=without_helmet, 3=number_plate, 4=motorcycle, 5=spion`) — **data.yaml dihapus ganti baru sesuaikan dengan dataset baru strukturnya** untuk bagian ini.

### 2.1 Prioritas utama (cocok persis skema 4 kelas)

- **OnlyTusik — Helmet, Rider, ANPR Detection**
  https://universe.roboflow.com/onlytusik/helmet-rider-anpr-detection
  8.078 gambar, kelas identik: `rider, number plate, with helmet, without helmet`.
  Ini kontributor data terbesar dan paling aman untuk digabung.
- **Zulfikar Hidayat — Helm Detection** (link yang sudah Anda temukan sendiri)
  https://universe.roboflow.com/zulfikar-hidayat/helm-detection-1oatw
  1.737 gambar, sudah memuat plat Indonesia asli (lihat nama filenya, format "E xxxx xx").

### 2.2 Pelengkap variasi (hati-hati, skema kelas sedikit beda)

- **ExamExam376 — merged** https://universe.roboflow.com/examexam376/merged-spedo
  2.392 gambar, kelas: `helmet, bike, rider, number_plate`. CATATAN: tidak ada kelas
  `without_helmet` terpisah di dataset ini — pakai hanya untuk menambah variasi
  `rider`/`number_plate`, jangan dipakai untuk melatih pembeda helm/tanpa helm.

### 2.3 Contoh negatif anti-pejalan-kaki (PENTING — cara aman tanpa kelas baru)

- **123 — pedestrian** https://universe.roboflow.com/123-tfy4o/pedestrian-qkzio
  565 gambar, kelas `bicycle, motorcycle, pedestrians`.
  **Cara pakai yang aman**: masukkan gambar-gambar pejalan kakinya ke folder training
  SEBAGAI GAMBAR BACKGROUND KOSONG (file label .txt kosong, TANPA anotasi "rider" sama
  sekali) — bukan menambah kelas baru "pedestrian" ke data.yaml. Model akan belajar
  bahwa pola visual orang berjalan kaki BUKAN "rider", tanpa butuh kelas baru dan tanpa
  menyentuh kode apa pun. Ini cara paling rendah risiko untuk menurunkan angka 43% di atas.

### 2.4 Plat nomor Indonesia tambahan (opsional, pelengkap)

- https://universe.roboflow.com/arkhsat-project/plat-nomor-ms8om-cnumy
- https://universe.roboflow.com/umsida/plat-nomor-ilft7
- https://universe.roboflow.com/institut-teknologi-sumatera-di1xu/plat-nomor-kendaraan-indonesia
- (Dicoba juga `eka-ml/plat-nomor-indonesia-qmrvv` dan `datasets-pygag/train-set-fei78`
  tapi keduanya sekarang berisi 0 gambar di Roboflow — jangan dipakai.)

### 2.5 Spion/mirror — OPSIONAL, boleh dilewati dulu di eksekusi ini

Tidak ada dataset spion motor yang benar-benar bagus di Roboflow Universe. Opsi
terdekat yang ada adalah dataset mobil, bukan motor:

- https://universe.roboflow.com/mximos-workspace/side-mirror (3.717–11.136 gambar,
  kelas "Side-Mirror perfect/broken") — ini spion MOBIL untuk deteksi kerusakan,
  bentuknya beda dari spion setang motor, transfer learning-nya tidak dijamin bagus.
  Catatan penting: `detector.py` baris 95–97 SUDAH otomatis mengenali label
  `"mirror"`, `"rearview_mirror"`, atau `"spion"` dari model tanpa perlu kode tambahan
  apa pun. Jadi KALAU suatu saat kelas spion ditambahkan ke data.yaml (nc 4→5) dan
  dilatih, **tidak ada satu baris kode pun yang perlu diubah** — tapi karena datasetnya
  belum meyakinkan, sarankan ini jadi fase terpisah nanti, bukan bagian wajib fase ini.

### 2.6 Boncengan — TIDAK perlu dataset atau kelas baru

Deteksi boncengan sudah ditangani oleh logika hitung jumlah kepala (`with_helmet`/
`without_helmet`) per kotak `rider` di `association.py` (fungsi `associate_riders`).
Menambah data di 2.1–2.2 otomatis memperkuat ini juga — tidak ada yang perlu disentuh.

## 3. CARA MENGGABUNGKAN DATASET (tanpa mengubah struktur data.yaml)

1. Unduh tiap dataset di 2.1–2.4 dalam format "YOLOv11" dari Roboflow.
2. Cocokkan index kelas tiap dataset ke urutan yang SUDAH ADA di `dataset/data.yaml`
   (`0=rider, 1=with_helmet, 2=without_helmet, 3=number_plate, 4=motorcycle, 5=spion`) — edit file label .txt
   hasil unduhan bila urutan index berbeda, JANGAN ubah urutan di data.yaml itu sendiri.
3. Gambar dari 2.3 (pedestrian) masuk dengan file label .txt KOSONG (background negatif).
4. Gabungkan semua ke `dataset/processed/{train,valid,test}/images` dan `labels/` sesuai
   split yang sudah ada, jaga proporsi train/valid/test seperti semula (±80/15/5%).
5. `nc` dan `names` di `data.yaml` berubah jadi 6 kelas karena pembaruan dataset.

## 4. PERBAIKAN KODE — HANYA PERUBAHAN KECIL, TIDAK MENGUBAH ALUR

Setiap poin di bawah adalah perubahan beberapa baris saja di dalam fungsi yang sudah
ada — bukan menulis ulang fungsi, bukan mengubah signature, bukan memindahkan logika.

a. **`backend/app/config.py`** — ubah 3 nilai angka saja:

- `inference_imgsz`: 416 → 640
- `helmet_min_conf`: 0.35 → 0.40
- `without_helmet_min_conf`: 0.45 → 0.40
  (sekarang sama-sama 0.40, tidak ada kelas yang lebih mudah lolos dari kelas lain)

b. **`backend/app/detector.py`, fungsi `filter_and_dedup_detections()`** — hapus bagian
`+ (0.08 if d.label == "with_helmet" else 0.0)` pada baris `sorted(heads, key=...)`,
ganti jadi `sorted(heads, key=lambda d: d.confidence, reverse=True)` saja. Hanya
baris ini yang berubah, sisa fungsi (dedup, suppression) tetap sama persis.

c. **`backend/app/detector.py`, fungsi `detect_rearview_mirrors()`** — longgarkan dua
angka ambang yang terbukti membuatnya gagal di lalu lintas padat:

- `if bg_med < 85.0: continue` → turunkan ke `60.0`
- `if rw < 70 or rh < 90: continue` → turunkan ke `50` dan `65`
  Tidak ada logika baru, hanya angka ambang yang dilonggarkan.

d. **`backend/app/ocr.py`, method `preprocess()`** — tambahkan langkah deskew SEBELUM
baris CLAHE (`clahe.apply(gray)`), pakai `cv2.minAreaRect` pada kontur terbesar untuk
mendeteksi sudut kemiringan lalu `cv2.warpAffine` untuk meluruskannya. Naikkan juga
ambang upscale dari `200.0` menjadi `320.0` pada baris `scale = 200.0 / max(w, 1)`.
Signature method, nama method, dan cara pemanggilannya di `read_plate_detailed()`
TIDAK berubah sama sekali.

## 5. RETRAINING (pakai script yang sudah ada, jangan buat script baru)

```
python training/train_yolo.py --epochs 150 --imgsz 640 --patience 30
```

`train_yolo.py` sudah otomatis membandingkan mAP@0.50:0.95 model baru vs `best.pt`
lama dan HANYA mempromosikan model baru bila benar-benar lebih unggul — JANGAN ubah
logika promosi ini. Simpan `args.yaml`, `results.csv`, dan confusion matrix dari run
baru untuk dibandingkan dengan baseline lama.

## 6. PENGUJIAN & KRITERIA PENERIMAAN TERUKUR

1. Backup `training/weights/best.pt` lama sebelum apa pun dijalankan.
2. Jalankan model LAMA pada dua foto bukti (lampirkan sebagai
   `tests/fixtures/bukti1.jpg` dan `bukti2.jpg`), simpan hasilnya sebagai
   `tests/fixtures/baseline_before.json`.
3. Setelah langkah 2–5 selesai, jalankan `training/evaluate.py` dan bandingkan:
   - Prediksi background→rider: dari 43% menjadi 0% pada set uji berisi pejalan kaki.
   - Konfusi with_helmet↔without_helmet: dari 22%/8% menjadi di bawah 5% kedua arah.
   - Recall number_plate: dari 67% menjadi minimal 85%.
4. Jalankan model BARU pada dua foto bukti yang sama:
   - Bukti 1 WAJIB: 0 pejalan kaki terdeteksi sebagai pengendara, minimal 1 spion per
     motor yang spionnya terlihat jelas (jika 2.5 dikerjakan), plat terbaca pada motor
     yang platnya terlihat jelas oleh manusia.
   - Bukti 2 WAJIB: pengendara bertopi (tanpa helm) berubah menjadi "Tanpa Helm".
5. Jangan promosikan/deploy model baru bila ada kriteria di atas yang belum lulus —
   perbaiki dataset/parameter lalu ulangi langkah 5, bukan mengubah struktur kode lagi.

## 7. HAL YANG DILARANG DIUBAH (ulangi dari bagian 0, ditegaskan)

- `backend/app/schemas.py` dan format respons API
- Endpoint/route di `backend/app/routers/`
- Nama & signature fungsi publik di `detector.py`, `association.py`, `ocr.py`
- Fallback `yolo11n.pt` di `config.py`
- Mekanisme auto-promote model di `training/train_yolo.py`

## 8. LAPORAN AKHIR

Setelah semua langkah selesai dan lulus kriteria bagian 6, tulis ringkasan di
`docs/HASIL_AKHIR_FIX.md`: tabel baseline vs hasil akhir untuk semua angka di bagian 6,
daftar commit git per langkah, dan status lulus/tidak tiap kriteria penerimaan.
