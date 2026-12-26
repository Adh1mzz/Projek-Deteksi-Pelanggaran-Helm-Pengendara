"""Evaluasi lengkap split valid & test (confusion matrix, PR/F1 curve, metrik per kelas)."""

import argparse
import importlib
from pathlib import Path

try:
    YOLO = importlib.import_module("ultralytics").YOLO
except ModuleNotFoundError as exc:
    raise ModuleNotFoundError(
        "Paket 'ultralytics' tidak ditemukan. Instal dengan: pip install ultralytics"
    ) from exc

HERE = Path(__file__).resolve().parent
DEFAULT_DATA_YAML = HERE / "data.yaml"
DEFAULT_WEIGHTS = HERE / "training_plots_and_logs" / "yolo11s_6cls" / "weights" / "best.pt"
DEFAULT_EVAL_DIR = HERE / "runs" / "helmet_yolo11s"


def main() -> None:
    parser = argparse.ArgumentParser(description="Evaluasi YOLOv11s pada split valid & test")
    parser.add_argument("--data", type=Path, default=DEFAULT_DATA_YAML)
    parser.add_argument("--weights", type=Path, default=DEFAULT_WEIGHTS)
    parser.add_argument("--imgsz", type=int, default=640)
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_EVAL_DIR)
    args = parser.parse_args()

    if not args.weights.exists():
        raise FileNotFoundError(f"Weights tidak ditemukan: {args.weights}")
    if not args.data.exists():
        raise FileNotFoundError(f"Dataset YAML tidak ditemukan: {args.data}")

    model = YOLO(str(args.weights))
    for split in ("val", "test"):
        metrics = model.val(
            data=str(args.data),
            split=split,
            imgsz=args.imgsz,
            plots=True,
            project=str(args.out_dir),
            name=f"eval_{split}",
            exist_ok=True,
        )
        print(f"\n=== SPLIT: {split.upper()} ===")
        print(f"  Precision : {metrics.box.mp:.4f}")
        print(f"  Recall    : {metrics.box.mr:.4f}")
        print(f"  mAP@0.50  : {metrics.box.map50:.4f}")
        print(f"  mAP@50-95 : {metrics.box.map:.4f}")


if __name__ == "__main__":
    main()
