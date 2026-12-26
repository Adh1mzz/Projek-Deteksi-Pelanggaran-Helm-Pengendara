"""Training dan evaluasi YOLOv11s untuk dataset Helm Detection.v1i.yolov11."""

import argparse
import shutil
from pathlib import Path

import yaml

from ultralytics import YOLO

HERE = Path(__file__).resolve().parent
DEFAULT_DATA_YAML = HERE / "data.yaml"
DEFAULT_RUNS_DIR = HERE / "training_plots_and_logs"
PROJECT_ROOT = HERE.parent


def resolve_model_path(model: str) -> str:
    model_path = Path(model).expanduser()
    if model_path.is_absolute():
        if not model_path.exists():
            raise FileNotFoundError(f"Model tidak ditemukan: {model_path}")
        return str(model_path)

    candidates = (
        HERE / model_path,
        PROJECT_ROOT / model_path,
        PROJECT_ROOT / "backend" / model_path,
    )
    for candidate in candidates:
        if candidate.exists():
            return str(candidate.resolve())
    return model


def validate_dataset(data_path: Path) -> dict:
    if not data_path.exists():
        raise FileNotFoundError(f"data.yaml tidak ditemukan di {data_path}")

    dataset = yaml.safe_load(data_path.read_text(encoding="utf-8")) or {}
    if int(dataset.get("nc", 0)) != 6:
        raise ValueError("Dataset harus memiliki nc=6 untuk skema MotoCheck.")

    names = dataset.get("names")
    if names is None:
        raise ValueError("data.yaml tidak memiliki field names.")

    dataset_root = data_path.parent if data_path.parent else HERE
    for split in ("train", "val", "test"):
        rel = dataset.get(split)
        if not rel:
            raise ValueError(f"data.yaml tidak memiliki konfigurasi split '{split}'.")
        split_dir = (dataset_root / rel).resolve()
        if not split_dir.is_dir():
            raise FileNotFoundError(f"Folder {split} tidak ditemukan: {split_dir}")

    return dataset


def resolve_save_dir(results: object, fallback: Path) -> Path:
    save_dir = getattr(results, "save_dir", None)
    return Path(save_dir).resolve() if save_dir else fallback.resolve()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Train YOLOv11s pada Helm Detection.v1i.yolov11")
    parser.add_argument("--data", type=Path, default=DEFAULT_DATA_YAML, help="Path ke data.yaml")
    parser.add_argument("--model", type=str, default="yolo11s.pt", help="Model dasar YOLOv11")
    parser.add_argument("--epochs", type=int, default=50, help="Jumlah epoch training")
    parser.add_argument("--imgsz", type=int, default=640, help="Resolusi input")
    parser.add_argument("--batch", type=int, default=16, help="Ukuran batch")
    parser.add_argument("--patience", type=int, default=25, help="Early stopping patience")
    parser.add_argument("--seed", type=int, default=42, help="Seed reproduksibilitas")
    parser.add_argument("--device", type=str, default="", help="'' (auto), '0' (GPU), atau 'cpu'")
    parser.add_argument("--name", type=str, default="yolo11s_6cls", help="Nama folder eksperimen")
    parser.add_argument("--resume", action="store_true", help="Lanjutkan dari weights/last.pt")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    args.data = args.data.resolve()
    validate_dataset(args.data)
    DEFAULT_RUNS_DIR.mkdir(parents=True, exist_ok=True)

    if args.resume:
        last_pt = DEFAULT_RUNS_DIR / args.name / "weights" / "last.pt"
        if not last_pt.exists():
            raise FileNotFoundError(f"Checkpoint resume tidak ditemukan: {last_pt}")
        model = YOLO(str(last_pt))
        results = model.train(resume=True)
    else:
        model = YOLO(resolve_model_path(args.model))
        train_kwargs = {
            "data": str(args.data),
            "epochs": args.epochs,
            "imgsz": args.imgsz,
            "batch": args.batch,
            "patience": args.patience,
            "seed": args.seed,
            "plots": True,
            "project": str(DEFAULT_RUNS_DIR),
            "name": args.name,
            "exist_ok": True,
        }
        if args.device:
            train_kwargs["device"] = args.device
        results = model.train(**train_kwargs)

    save_dir = resolve_save_dir(results, DEFAULT_RUNS_DIR / args.name)
    best_pt = save_dir / "weights" / "best.pt"
    eval_model = YOLO(str(best_pt)) if best_pt.exists() else model
    if best_pt.exists():
        final_pt = HERE / "training_plots_and_logs" / args.name / "weights" / "best.pt"
        final_pt.parent.mkdir(parents=True, exist_ok=True)
        if best_pt.resolve() != final_pt.resolve():
            shutil.copy2(best_pt, final_pt)
        print(f"[OK] Bobot akhir disalin ke: {final_pt}")

    print("\n[INFO] Evaluasi split VALID...")
    val_metrics = eval_model.val(
        data=str(args.data),
        split="val",
        imgsz=args.imgsz,
        plots=True,
        project=str(save_dir),
        name="eval_valid",
        exist_ok=True,
    )
    print(
        f"  VALID -> P={val_metrics.box.mp:.4f} R={val_metrics.box.mr:.4f} "
        f"mAP50={val_metrics.box.map50:.4f} mAP50-95={val_metrics.box.map:.4f}"
    )

    print("\n[INFO] Evaluasi split TEST...")
    test_metrics = eval_model.val(
        data=str(args.data),
        split="test",
        imgsz=args.imgsz,
        plots=True,
        project=str(save_dir),
        name="eval_test",
        exist_ok=True,
    )
    print(
        f"  TEST  -> P={test_metrics.box.mp:.4f} R={test_metrics.box.mr:.4f} "
        f"mAP50={test_metrics.box.map50:.4f} mAP50-95={test_metrics.box.map:.4f}"
    )
    print(f"\n[OK] Seluruh hasil training & evaluasi tersimpan di: {save_dir}")


if __name__ == "__main__":
    main()
