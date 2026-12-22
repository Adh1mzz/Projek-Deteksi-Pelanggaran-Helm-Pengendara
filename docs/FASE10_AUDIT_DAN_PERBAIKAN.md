# Laporan Audit & Perbaikan Akurasi Deteksi — Fase 10 (CekHelm)

Tanggal: 22 Desember 2026  
Dasar: `Prompt_Perbaikan_Akurasi_Deteksi_CekHelm_Fase10.pdf` + audit kode langsung & baseline `training/weights/best.pt`.

> **Catatan Kejujuran Evaluasi**: Perbaikan kode inferensi (10.C) dan bug label `Boncengan` sudah diterapkan dan diuji unit. Namun, akar masalah utama — **ekspansi dataset Indonesia 500–1.000 foto, pelabelan kelas negatif/pejalan kaki/`motorcycle`/`spion`, pelatihan ulang pada `imgsz=640`, dan uji lapangan 45 foto dengan ground truth manusia** — **belum** selesai dan tetap wajib dikerjakan secara terpisah (tidak ada metrik akurasi/mAP fiktif yang diklaim di laporan ini).

---

## 10.A — Reproduksi Baseline & Audit Akar Masalah Bernomor

### Reproduksi Bukti 1 (Baseline `training/weights/best.pt`)
*Catatan: file yang dilampirkan adalah tangkapan layar Bot Telegram (`media_1797911530676_1f37a4e5.jpg`, `634×2000 px`), bukan file foto jalan raya asli yang berdiri sendiri. Potongan foto atas berukuran `330×500 px` dijalankan langsung dengan `best.pt` (`conf=0.25`). File foto asli Bukti 2 tidak tersedia sebagai lampiran terpisah, sehingga reproduksi mentah Bukti 2 ditandai **menunggu file foto asli**.*

Kelas model saat ini: `{0: 'rider', 1: 'with_helmet', 2: 'without_helmet', 3: 'number_plate'}` (`nc: 4`).

| `imgsz` | Kelas | Conf | Bbox `[x1, y1, x2, y2]` | Catatan Pengamatan |
|---:|---|---:|---|---|
| 416 | `rider` | 0.7960 | `[78.9, 128.0, 154.3, 292.0]` | Motor 1 depan (`h/w = 2.18`) |
| 416 | `rider` | 0.7550 | `[187.8, 33.3, 331.6, 303.4]` | Area campuran mobil + 2 motor |
| 416 | `rider` | 0.7438 | `[0.0, 113.5, 48.9, 257.8]` | **False positive pejalan kaki** di trotoar kiri (`h/w = 2.95`) |
| 416 | `without_helmet` | 0.6144 | `[11.8, 110.5, 30.7, 137.8]` | Kepala pejalan kaki kiri |
| 416 | `number_plate` | 0.6014 | `[103.9, 199.4, 135.5, 209.7]` | Plat sangat kecil (`31.6 × 10.3 px`) |
| 416 | `number_plate` | 0.4277 | `[225.1, 197.3, 254.1, 209.6]` | Plat sangat kecil (`29.0 × 12.3 px`) |
| 416 | `rider` | 0.2995 | `[37.3, 26.3, 80.8, 114.0]` | Motor belakang (gagal lolos `rider_min_conf=0.40`) |
| **640** | `rider` | **0.9012** | `[78.4, 116.4, 158.2, 294.1]` | Naik dari `0.7960` |
| **640** | `without_helmet` | **0.8557** | `[12.5, 111.2, 30.8, 136.8]` | Masih menempel di pejalan kaki (butuh 10.B) |
| **640** | `rider` | **0.8146** | `[37.0, 27.4, 80.6, 113.2]` | Motor belakang kini lolos threshold |
| **640** | `number_plate` | **0.7228** | `[105.2, 200.8, 132.4, 209.5]` | Naik dari `0.6014` |
| **640** | `rider` | 0.6883 | `[0.0, 108.2, 42.5, 266.9]` | **Pejalan kaki** (`h/w = 3.73`) — tertangkap filter rasio aspek `>3.05` |
| **640** | `with_helmet` | 0.5719 | `[355.9, 2.9, 446.1, 57.4]` | False positive area kaca mobil/belakang (butuh negatif mobil 10.B) |
| **640** | `with_helmet` | 0.4849 | `[225.1, 99.5, 246.7, 121.3]` | Helm yang sebelumnya tidak terdeteksi di `416` |
| **640** | `number_plate` | 0.4238 | `[270.3, 249.2, 304.6, 260.1]` | Plat ke-3 yang sebelumnya tidak terdeteksi di `416` |

### Daftar Audit Akar Masalah Bernomor

| # | Berkas | Baris/Fungsi | Masalah Utama | Dampak |
|---|---|---|---|---|
| 1 | `backend/app/config.py` | `helmet_min_conf`, `without_helmet_min_conf` | `0.35` vs `0.45` (bias ke `with_helmet`) | Bukti 2: pelanggaran lemah lebih mudah terbuang dibanding patuh |
| 2 | `backend/app/config.py` & `training/runs/.../args.yaml` | `inference_imgsz` | Default `416 px` | Bukti 1: objek kecil (plat, helm jauh, motor belakang) hilang |
| 3 | `backend/app/detector.py` | `filter_and_dedup_detections()` | Tie-break `+0.08` ke `with_helmet` | Bukti 2: konflik kepala condong memenangkan `with_helmet` |
| 4 | `backend/app/detector.py` | `verify_open_face_helmet_crop()` | `lap_var < 680 OR specular >= 42` aktif otomatis | Risiko mengubah topi kain/jilbab menjadi `with_helmet` |
| 5 | `backend/app/detector.py` | `filter_and_dedup_detections()` | Tidak ada verifikasi geometri `rider` maupun cross-check `motorcycle` | Bukti 1: pejalan kaki dihitung sebagai `Pengendara` |
| 6 | `backend/app/detector.py` | `detect_rearview_mirrors()` | Skip diam-diam bila `rw < 70`, `rh < 90`, atau `bg_med < 85` | Bukti 1: spion selalu `0` pada foto padat/agak gelap |
| 7 | `backend/app/ocr.py` | `preprocess()` | Upscale hanya `w < 200`, tanpa padding/deskew/sharpen | Plat miring/kecil sulit terbaca EasyOCR |
| 8 | `telegram_bot/annotator.py` | `format_detection_summary()` & `format_detection_rich_html()` | Selalu melabeli rider `idx >= 2` sebagai `Boncengan #...` | Bukti 1: status `Boncengan: Tidak`, tapi tabel menulis `Boncengan #1/#2` |
| 9 | `dataset/data.yaml` & `dataset/README.md` | Dataset | Hanya 124 gambar asal India, `nc: 4`, tanpa pejalan kaki/`motorcycle`/`spion`, path hardcoded `D:\Downloads\...` | Akar penyebab utama kesalahan pada Bukti 1 & 2 |

---

## 10.C — Mitigasi Pipeline Inferensi yang Sudah Diterapkan

| Parameter / Fungsi | Sebelum | Sesudah | Berkas |
|---|---|---|---|
| `helmet_min_conf` / `without_helmet_min_conf` | `0.35` / `0.45` | `0.40` / `0.40` (netral) | `backend/app/config.py` |
| `inference_imgsz` | `416` | `640` (floor `640` di `detect()`) | `backend/app/config.py`, `backend/app/detector.py` |
| Tie-break kepala bertumpuk | `+0.08` ke `with_helmet` | Netral (`d.confidence` murni) | `backend/app/detector.py` |
| `verify_open_face_helmet_crop()` | Selalu aktif, `smooth OR glossy` | Default nonaktif (`enable_open_face_helmet_override=False`); syarat kilau spekular diperketat (`AND`, `>= 48.0`) | `backend/app/config.py`, `backend/app/detector.py` |
| Verifikasi `rider` | Tidak ada | Jika kelas `motorcycle` ada: wajib overlap ≥ 0.30. Jika belum ada: filter konservatif `h/w > 3.05 && w < 90` | `backend/app/detector.py` |
| `detect_rearview_mirrors()` | Skip `rw<70`/`rh<90`/`bg_med<85` | Normalisasi CLAHE, guard `rw<45`/`rh<60`/`bg_med<45` (sementara sebelum kelas `spion`) | `backend/app/detector.py` |
| `PlateOCRService.preprocess()` | Upscale `w<200` + CLAHE | Upscale `w<320` atau `h<64`, padding `6 px`, deskew `1–25°`, CLAHE + unsharp mask | `backend/app/ocr.py` |
| Label rincian pengendara Bot | `Boncengan #1/#2` meski multi-motor | `Pengendara #1/#2/#3` saat `not (is_pillion and vehicle_count <= 1)` | `telegram_bot/annotator.py` |

*Catatan kompatibilitas: `dataset/data.yaml` **tidak** diubah (`nc: 4`) agar bobot `training/weights/best.pt` yang ada tetap dapat dimuat tanpa error.*

---

## 10.B — Rencana Ekspansi Dataset & Retraining (Belum Dikerjakan — Wajib Tim/Lapangan)

1. Kumpulkan **500–1.000 foto lapangan Indonesia** (siang, sore, malam lampu jalan, hujan/motion blur, TNKB putih-hitam & hitam-putih, boncengan campuran helm/non-helm).
2. Tambahkan **contoh negatif wajib**: pejalan kaki dekat jalan, mobil, lalu lintas padat (>5 kendaraan), topi kain, jilbab, payung, dan helm proyek.
3. Seimbangkan anotasi agar `with_helmet` tidak tertinggal jauh dari `without_helmet`, `rider`, dan `number_plate`.
4. Skema kelas target masa depan (setelah anotasi baru siap, **bukan** menimpa `best.pt` lama):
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
5. Latih ulang YOLOv11-Nano pada `imgsz=640`, dokumentasikan perbandingan mAP50, mAP50-95, precision, recall sebelum vs sesudah di `training/runs/`.
6. Hapus/pensiunkan heuristik rasio aspek pejalan kaki dan OpenCV `detect_rearview_mirrors()` setelah model 6-kelas aktif.

---

## 10.D & 10.E — Status Protokol Uji & Definition of Done

| Kriteria | Status | Keterangan |
|---|---|---|
| Tes unit otomatis backend & Fase 10 | Dijalankan (lihat hasil akhir) | Memvalidasi ambang netral, tie-break netral, filter pejalan kaki, verifikasi `motorcycle`, guard specular, CLAHE spion, OCR deskew |
| Tes unit Bot Telegram (`Boncengan` vs multi-motor) | Dijalankan (lihat hasil akhir) | Memvalidasi label `Pengendara #1..N` |
| 45 foto uji (15 Sepi, 15 Sedang + Bukti 2, 15 Ramai + Bukti 1) | **Menunggu** | Membutuhkan pengumpulan foto asli & ground truth manusia |
| 0% false-positive pejalan kaki pada seluruh set uji | **Menunggu 10.B** | Filter rasio aspek baru menangani kasus tegak ekstrem (`h/w > 3.05`) |
| Bukti 2 wajib `Tanpa Helm` | **Menunggu file asli + 10.B** | Bias `+0.08`, ambang `0.35/0.45`, dan override open-face sudah diperbaiki |
| Bukti 1 deteksi spion & OCR plat terbaca manusia | **Menunggu 10.B** | `imgsz=640` memulihkan plat ke-3 & menaikkan conf plat utama (`0.60→0.72`), namun plat `31×10 px` pada screenshot terkompresi tetap butuh model + resolusi foto asli |
| Selisih precision/recall `with_helmet` vs `without_helmet` ≤ 5% | **Menunggu 10.B & 10.D** | Belum dapat diukur tanpa set uji ground truth |
