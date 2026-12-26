"""Ekspor model YOLOv11s hasil training Helm Detection.v1i.yolov11 ke TFLite atau ONNX."""

import argparse
import sys
from pathlib import Path

from ultralytics import YOLO

HERE = Path(__file__).resolve().parent
DEFAULT_WEIGHTS = HERE / "training_plots_and_logs" / "yolo11s_6cls" / "weights" / "best.pt"
DEFAULT_EXPORT_DIR = HERE / "exports"


def main() -> None:
    parser = argparse.ArgumentParser(description="Ekspor best.pt ke TFLite atau ONNX")
    parser.add_argument("--weights", type=Path, default=DEFAULT_WEIGHTS)
    parser.add_argument("--format", type=str, default="tflite", choices=["tflite", "onnx"])
    parser.add_argument("--imgsz", type=int, default=640)
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_EXPORT_DIR)
    args = parser.parse_args()

    if not args.weights.exists():
        raise FileNotFoundError(f"Bobot model tidak ditemukan: {args.weights}")
    if args.format == "tflite" and sys.platform == "win32":
        raise RuntimeError(
            "Ekspor LiteRT/TFLite Ultralytics tidak didukung langsung pada Windows "
            "oleh versi Ultralytics saat ini. Jalankan pada Linux x86_64 atau macOS "
            "atau ekspor ONNX sebagai format alternatif."
        )

    args.out_dir.mkdir(parents=True, exist_ok=True)
    model = YOLO(str(args.weights))
    exported = model.export(format=args.format, imgsz=args.imgsz)
    exported_path = Path(exported)
    if exported_path.exists():
        target = args.out_dir / exported_path.name
        target.unlink(missing_ok=True)
        exported_path.replace(target)
        print(f"[OK] Model diekspor ke: {target}")
    else:
        print(f"[WARN] Ultralytics melaporkan output {exported}, tetapi file tidak ditemukan.")


if __name__ == "__main__":
    main()
