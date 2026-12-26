"""Uji inferensi YOLOv11s pada gambar/folder khusus dataset Helm Detection.v1i.yolov11."""

import argparse
from pathlib import Path
from typing import Any

import cv2
from ultralytics import YOLO

HERE = Path(__file__).resolve().parent
DEFAULT_WEIGHTS = HERE / "motocheck_training_best" / "training_plots_and_logs" / "yolo11s_6cls" / "weights" / "best.pt"
DEFAULT_SOURCE = HERE / "test" / "images"
DEFAULT_OUT_DIR = HERE / "outputs" / "test_inference"
IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}

CLASS_COLORS = {
    "with_helmet": (0, 200, 0),
    "without_helmet": (0, 0, 255),
    "number_plate": (255, 190, 0),
    "motorcycle": (255, 140, 0),
    "rider": (160, 90, 255),
    "spion": (0, 220, 220),
}


def collect_images(source: Path) -> list[Path]:
    if source.is_file():
        return [source]
    if source.is_dir():
        return sorted(p for p in source.iterdir() if p.is_file() and p.suffix.lower() in IMAGE_EXTS)
    raise FileNotFoundError(f"Source tidak ditemukan: {source}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Uji inferensi model Helm Detection.v1i.yolov11")
    parser.add_argument("--weights", type=Path, default=DEFAULT_WEIGHTS, help="Path ke best.pt")
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE, help="File atau folder gambar")
    parser.add_argument("--conf", type=float, default=0.35, help="Ambang confidence")
    parser.add_argument("--imgsz", type=int, default=640, help="Resolusi inferensi")
    parser.add_argument("--limit", type=int, default=20, help="Maksimal gambar yang diproses")
    parser.add_argument("--save-dir", type=Path, default=DEFAULT_OUT_DIR, help="Folder output")
    args = parser.parse_args()

    if not args.weights.exists():
        raise FileNotFoundError(
            f"Bobot model tidak ditemukan di {args.weights}. Jalankan training atau gunakan --weights."
        )

    images = collect_images(args.source)[: max(1, args.limit)]
    if not images:
        print(f"[WARN] Tidak ada gambar di {args.source}")
        return

    args.save_dir.mkdir(parents=True, exist_ok=True)
    model = YOLO(str(args.weights))

    for img_path in images:
        img = cv2.imread(str(img_path))
        if img is None:
            continue
        preds = model.predict(source=img, conf=args.conf, imgsz=args.imgsz, verbose=False)
        if not preds:
            continue
        res: Any = preds[0]
        names = res.names if isinstance(res.names, dict) else {}
        boxes: Any = res.boxes
        if boxes is not None:
            for cls_val, conf_val, coords in zip(
                boxes.cls.tolist(), boxes.conf.tolist(), boxes.xyxy.tolist()
            ):
                cls_id = int(cls_val)
                label = str(names.get(cls_id, cls_id))
                conf = float(conf_val)
                x1, y1, x2, y2 = map(int, coords)
                color = CLASS_COLORS.get(label, (200, 200, 200))
                cv2.rectangle(img, (x1, y1), (x2, y2), color, 2)
                cv2.putText(
                    img,
                    f"{label} {conf:.2f}",
                    (x1, max(20, y1 - 8)),
                    cv2.FONT_HERSHEY_SIMPLEX,
                    0.55,
                    color,
                    2,
                    cv2.LINE_AA,
                )
        out_path = args.save_dir / f"pred_{img_path.name}"
        cv2.imwrite(str(out_path), img)
        print(f"[OK] {img_path.name} -> {out_path}")


if __name__ == "__main__":
    main()
