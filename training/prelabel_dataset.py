"""Auto-label awal dataset baru memakai training/weights/best.pt (4 kelas lama -> YOLO .txt).

Hasil .txt dapat langsung diimpor ke Roboflow atau CVAT untuk koreksi manual
serta penambahan kotak kelas 4 (motorcycle) dan 5 (spion).

Contoh pakai:
    python training/prelabel_dataset.py --images dataset/raw_v2/images --out dataset/raw_v2/labels
"""

import argparse
from pathlib import Path

from ultralytics import YOLO

IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}


def prelabel_directory(
    images_dir: Path,
    out_dir: Path,
    weights_path: Path,
    conf: float = 0.35,
    imgsz: int = 640,
) -> tuple[int, int]:
    if not weights_path.exists():
        raise FileNotFoundError(f"Bobot model tidak ditemukan: {weights_path}")
    if not images_dir.exists():
        raise FileNotFoundError(f"Folder gambar tidak ditemukan: {images_dir}")

    out_dir.mkdir(parents=True, exist_ok=True)
    model = YOLO(str(weights_path))
    images = sorted(p for p in images_dir.iterdir() if p.suffix.lower() in IMAGE_EXTS)

    total_boxes = 0
    for img_path in images:
        results = model.predict(source=str(img_path), conf=conf, imgsz=imgsz, verbose=False)
        lines: list[str] = []
        if results and results[0].boxes is not None:
            for box in results[0].boxes:
                if len(box.cls) == 0 or len(box.xywhn) == 0:
                    continue
                cls_id = int(box.cls[0])
                # Hanya salin 4 kelas lama (0: rider, 1: with_helmet, 2: without_helmet, 3: number_plate)
                if cls_id not in (0, 1, 2, 3):
                    continue
                xc, yc, bw, bh = [float(v) for v in box.xywhn[0].tolist()]
                lines.append(f"{cls_id} {xc:.6f} {yc:.6f} {bw:.6f} {bh:.6f}")
                total_boxes += 1

        label_path = out_dir / f"{img_path.stem}.txt"
        label_path.write_text("\n".join(lines) + ("\n" if lines else ""), encoding="utf-8")

    return len(images), total_boxes


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description="Pre-label dataset baru memakai best.pt lama")
    parser.add_argument("--images", type=Path, required=True, help="Folder gambar sumber")
    parser.add_argument("--out", type=Path, required=True, help="Folder output label .txt YOLO")
    parser.add_argument(
        "--weights",
        type=Path,
        default=root / "training" / "weights" / "best.pt",
        help="Path bobot model lama",
    )
    parser.add_argument("--conf", type=float, default=0.35, help="Ambang confidence")
    parser.add_argument("--imgsz", type=int, default=640, help="Resolusi inferensi")
    args = parser.parse_args()

    img_count, box_count = prelabel_directory(
        images_dir=args.images,
        out_dir=args.out,
        weights_path=args.weights,
        conf=args.conf,
        imgsz=args.imgsz,
    )
    print(f"Selesai: {img_count} gambar diproses, {box_count} kotak awal ditulis ke {args.out}")


if __name__ == "__main__":
    main()
