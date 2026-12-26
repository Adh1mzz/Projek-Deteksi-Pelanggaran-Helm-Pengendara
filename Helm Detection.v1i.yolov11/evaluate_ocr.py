"""Evaluasi akurasi OCR TNKB (Exact Match & CER) khusus dataset Helm Detection.v1i.yolov11."""

import argparse
import csv
import sys
from pathlib import Path
from typing import Dict

import cv2
from ultralytics import YOLO

HERE = Path(__file__).resolve().parent
ROOT_DIR = HERE.parent
sys.path.insert(0, str(ROOT_DIR / "backend"))

from app.ocr import PlateOCRService, normalize_and_validate_tnkb  # noqa: E402  # type: ignore[import-not-found]

DEFAULT_TEST_IMAGES = HERE / "test" / "images"
DEFAULT_WEIGHTS = HERE / "training_plots_and_logs" / "yolo11s_6cls" / "weights" / "best.pt"
DEFAULT_LABELS_CSV = HERE / "ocr_labels.csv"


def levenshtein_distance(a: str, b: str) -> int:
    if a == b:
        return 0
    if not a:
        return len(b)
    if not b:
        return len(a)
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, start=1):
        curr = [i]
        for j, cb in enumerate(b, start=1):
            cost = 0 if ca == cb else 1
            curr.append(min(curr[-1] + 1, prev[j] + 1, prev[j - 1] + cost))
        prev = curr
    return prev[-1]


def generate_template_csv(images_dir: Path, csv_path: Path) -> None:
    imgs = sorted(p for p in images_dir.iterdir() if p.is_file()) if images_dir.exists() else []
    with open(csv_path, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["image", "plate_ground_truth"])
        for img in imgs:
            writer.writerow([img.name, ""])
    print(f"[OK] Template OCR CSV dibuat ({len(imgs)} gambar) di: {csv_path}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Evaluasi OCR plat nomor pada split test")
    parser.add_argument("--images", type=Path, default=DEFAULT_TEST_IMAGES)
    parser.add_argument("--weights", type=Path, default=DEFAULT_WEIGHTS)
    parser.add_argument("--labels", type=Path, default=DEFAULT_LABELS_CSV)
    parser.add_argument("--imgsz", type=int, default=640)
    parser.add_argument("--init-template", action="store_true", help="Buat ulang template ocr_labels.csv")
    args = parser.parse_args()

    if args.init_template or not args.labels.exists():
        generate_template_csv(args.images, args.labels)
        if args.init_template:
            return

    ground_truths: Dict[str, str] = {}
    with open(args.labels, "r", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            img_name = (row.get("image") or "").strip()
            gt = (row.get("plate_ground_truth") or "").strip()
            if img_name and gt:
                norm_gt, _ = normalize_and_validate_tnkb(gt)
                ground_truths[img_name] = norm_gt

    if not ground_truths:
        print(
            "[INFO] Kolom 'plate_ground_truth' di ocr_labels.csv masih kosong. "
            "Isi ground truth plat secara manual terlebih dahulu."
        )
        return

    if not args.weights.exists():
        raise FileNotFoundError(f"Bobot model tidak ditemukan: {args.weights}")
    if not args.images.exists():
        raise FileNotFoundError(f"Folder gambar test tidak ditemukan: {args.images}")

    model = YOLO(str(args.weights))
    ocr = PlateOCRService(["en"])

    exact_matches = 0
    total_chars = 0
    total_edits = 0
    evaluated = 0

    for img_name, gt_plate in ground_truths.items():
        img = cv2.imread(str(args.images / img_name))
        if img is None:
            continue

        preds = model.predict(source=img, conf=0.25, imgsz=args.imgsz, verbose=False)
        if not preds:
            continue
        res = preds[0]
        names = res.names if isinstance(res.names, dict) else {}
        h, w = img.shape[:2]

        best_pred = ""
        best_conf = -1.0
        if res.boxes is not None:
            for i in range(len(res.boxes)):
                lbl = str(names.get(int(res.boxes.cls[i]), ""))
                conf = float(res.boxes.conf[i])
                if lbl == "number_plate" and conf > best_conf:
                    x1, y1, x2, y2 = [int(v) for v in res.boxes.xyxy[i].tolist()]
                    crop = img[max(0, y1):min(h, y2), max(0, x1):min(w, x2)]
                    best_pred = ocr.read_plate(crop)
                    best_conf = conf

        evaluated += 1
        if best_pred == gt_plate:
            exact_matches += 1
        edits = levenshtein_distance(gt_plate.replace(" ", ""), best_pred.replace(" ", ""))
        total_edits += edits
        total_chars += max(len(gt_plate.replace(" ", "")), 1)
        print(f"  - {img_name}: GT='{gt_plate}' | Pred='{best_pred}' | edits={edits}")

    if evaluated == 0:
        print("[WARN] Tidak ada gambar yang berhasil dievaluasi.")
        return

    print(f"\n=== HASIL EVALUASI OCR ({evaluated} gambar) ===")
    print(f"  Exact Match : {exact_matches}/{evaluated} ({exact_matches / evaluated * 100:.2f}%)")
    print(f"  CER         : {total_edits / max(total_chars, 1):.4f}")


if __name__ == "__main__":
    main()
