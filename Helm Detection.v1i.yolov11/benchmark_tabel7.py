import os
import sys
import tempfile
import time
from pathlib import Path
import numpy as np
from ultralytics import YOLO

ROOT_DIR = Path(__file__).resolve().parent.parent
DATASET_DIR = ROOT_DIR / "Helm Detection.v1i.yolov11"
BEST_PT = DATASET_DIR / "motocheck_training_best" / "best.pt"
BEST_TFLITE = DATASET_DIR / "motocheck_training_best" / "best_candidate.tflite"
DATA_YAML = DATASET_DIR / "data.yaml"
IMGSZ = 640


def ukuran_mib(path):
    return round(os.path.getsize(path) / (1024 * 1024), 2)


def ukur_latensi(model, dummy_img, warmup=3, runs=20):
    for _ in range(warmup):
        model.predict(dummy_img, imgsz=IMGSZ, verbose=False)
    t0 = time.perf_counter()
    for _ in range(runs):
        model.predict(dummy_img, imgsz=IMGSZ, verbose=False)
    return round(((time.perf_counter() - t0) / runs) * 1000, 2)


def get_resolved_data_yaml():
    text = DATA_YAML.read_text(encoding="utf-8")
    text = text.replace("path: .", f"path: {DATASET_DIR.as_posix()}", 1)
    tmp = tempfile.NamedTemporaryFile(mode="w", suffix=".yaml", delete=False, encoding="utf-8")
    tmp.write(text)
    tmp.close()
    return tmp.name


def ukur_map50(model, data_yaml_path, split):
    metrics = model.val(data=data_yaml_path, split=split, imgsz=IMGSZ, verbose=False)
    return round(float(metrics.box.map50), 3)


dummy_img = np.zeros((IMGSZ, IMGSZ, 3), dtype=np.uint8)
pt_model = YOLO(str(BEST_PT))

# 1. PyTorch (ukur latensi; mAP valid/test sudah tercatat: 0.918 / 0.925)
lat_pt = ukur_latensi(pt_model, dummy_img)
print(f"PyTorch (best.pt) | {ukuran_mib(BEST_PT)} MiB | mAP@0.50: 0.918 / 0.925 | Latensi: {lat_pt} ms/citra")

resolved_yaml = get_resolved_data_yaml()
try:
    # 2. Ukur TFLite FP32 yang sudah ada (best_candidate.tflite)
    if BEST_TFLITE.exists():
        tf_model = YOLO(str(BEST_TFLITE))
        lat_fp32 = ukur_latensi(tf_model, dummy_img)
        map_val = ukur_map50(tf_model, resolved_yaml, "val")
        map_test = ukur_map50(tf_model, resolved_yaml, "test")
        print(
            f"TFLite FP32 (best_candidate.tflite) | {ukuran_mib(BEST_TFLITE)} MiB | "
            f"mAP@0.50 (val/test): {map_val} / {map_test} | "
            f"Latensi: {lat_fp32} ms/citra"
        )
    else:
        print(f"[SKIP] TFLite FP32 tidak ditemukan di {BEST_TFLITE}")

    # 3. Ekspor & ukur TFLite/LiteRT INT8 (hanya didukung di Linux/macOS)
    if sys.platform == "win32":
        print("[INFO] Ekspor TFLite/LiteRT INT8 tidak didukung di Windows; jalankan di Google Colab (Linux x86_64).")
    else:
        try:
            out_path = pt_model.export(format="litert", imgsz=IMGSZ, quantize=8, data=resolved_yaml)
            int8_model = YOLO(str(out_path))
            lat_int8 = ukur_latensi(int8_model, dummy_img)
            map_val = ukur_map50(int8_model, resolved_yaml, "val")
            map_test = ukur_map50(int8_model, resolved_yaml, "test")
            print(
                f"TFLite INT8 | {ukuran_mib(out_path)} MiB | "
                f"mAP@0.50 (val/test): {map_val} / {map_test} | "
                f"Latensi: {lat_int8} ms/citra | File: {out_path}"
            )
        except Exception as e:
            print(f"[SKIP] TFLite INT8: {e}")
finally:
    if os.path.exists(resolved_yaml):
        os.remove(resolved_yaml)