"""Modul pendukung visual prompting (Set-of-Mark) & rekonsiliasi bounding box untuk Gemini Vision.

Bertugas:
1. Menggambar kotak kandidat YOLOv11 bernomor (#1, #2, ...) di atas salinan foto agar Gemini
   dapat mengaudit setiap kotak satu per satu (menghapus polisi berdiri/pejalan kaki/false positive,
   memperbaiki label helm yang tertukar, dan menangkap pengendara yang terlewat).
2. Merekonsiliasi hasil audit per-sepeda-motor Gemini ke dalam daftar DetectionItem final
   sehingga kotak visual di foto, daftar Ringkasan Per Pengendara, dan ke-6 angka metrik
   100% konsisten tanpa kontradiksi.
"""

from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Tuple

import cv2
import numpy as np

from app.schemas import BoundingBox, DetectionItem

_AUDITABLE_LABELS = {"rider", "with_helmet", "without_helmet", "number_plate"}

_LABEL_COLORS_BGR = {
    "rider": (0, 165, 255),          # Oranye
    "with_helmet": (60, 180, 75),    # Hijau
    "without_helmet": (40, 40, 235), # Merah
    "number_plate": (235, 180, 40),  # Biru muda
}


@dataclass
class BoxAuditEntry:
    box_id: int
    verdict: str  # "keep" | "reject" | "flip_to_with_helmet" | "flip_to_without_helmet"
    reason: str = ""


@dataclass
class GroundedOccupant:
    role: str
    wearing_helmet: bool
    headgear_desc: str = ""
    head_box_2d: Optional[List[float]] = None  # [ymin, xmin, ymax, xmax] 0..1000


@dataclass
class GroundedMotorcycle:
    position: str
    rider_box_2d: Optional[List[float]] = None  # [ymin, xmin, ymax, xmax] 0..1000
    occupants: List[GroundedOccupant] = field(default_factory=list)
    visible_mirrors: int = 0
    plate_text: str = ""


@dataclass
class GeminiAuditPayload:
    motorcycles: List[GroundedMotorcycle] = field(default_factory=list)
    box_audits: List[BoxAuditEntry] = field(default_factory=list)
    ignored_non_riders: List[str] = field(default_factory=list)
    plate_text: str = ""


def _clamp(val: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, val))


def _box_iou(a: BoundingBox, b: BoundingBox) -> float:
    ix1 = max(a.x1, b.x1)
    iy1 = max(a.y1, b.y1)
    ix2 = min(a.x2, b.x2)
    iy2 = min(a.y2, b.y2)
    inter = max(0.0, ix2 - ix1) * max(0.0, iy2 - iy1)
    if inter <= 0.0:
        return 0.0
    area_a = max(1e-6, (a.x2 - a.x1) * (a.y2 - a.y1))
    area_b = max(1e-6, (b.x2 - b.x1) * (b.y2 - b.y1))
    union = area_a + area_b - inter
    return inter / union if union > 0.0 else 0.0


def _center_inside(inner: BoundingBox, outer: BoundingBox, pad_ratio: float = 0.08) -> bool:
    cx = (inner.x1 + inner.x2) / 2.0
    cy = (inner.y1 + inner.y2) / 2.0
    ow = max(1.0, outer.x2 - outer.x1)
    oh = max(1.0, outer.y2 - outer.y1)
    return (
        (outer.x1 - pad_ratio * ow) <= cx <= (outer.x2 + pad_ratio * ow)
        and (outer.y1 - pad_ratio * oh) <= cy <= (outer.y2 + pad_ratio * oh)
    )


def _norm_1000_to_pixel_bbox(
    box_2d: Optional[List[float]],
    img_w: int,
    img_h: int,
) -> Optional[BoundingBox]:
    """Konversi [ymin, xmin, ymax, xmax] skala 0..1000 milik Gemini menjadi BoundingBox piksel."""
    if not isinstance(box_2d, (list, tuple)) or len(box_2d) != 4:
        return None
    try:
        ymin, xmin, ymax, xmax = [float(v) for v in box_2d]
    except (TypeError, ValueError):
        return None

    # Normalisasi otomatis jika model kadang mengembalikan skala 0..1
    if max(abs(ymin), abs(xmin), abs(ymax), abs(xmax)) <= 1.0:
        ymin, xmin, ymax, xmax = ymin * 1000.0, xmin * 1000.0, ymax * 1000.0, xmax * 1000.0

    x1 = _clamp(xmin / 1000.0 * img_w, 0.0, float(img_w))
    y1 = _clamp(ymin / 1000.0 * img_h, 0.0, float(img_h))
    x2 = _clamp(xmax / 1000.0 * img_w, 0.0, float(img_w))
    y2 = _clamp(ymax / 1000.0 * img_h, 0.0, float(img_h))
    if (x2 - x1) < 8.0 or (y2 - y1) < 8.0:
        return None
    return BoundingBox(
        x1=round(x1, 2),
        y1=round(y1, 2),
        x2=round(x2, 2),
        y2=round(y2, 2),
    )


def prepare_clean_jpeg(image_bytes: bytes, max_side: int = 1280) -> Tuple[bytes, int, int]:
    """Encode ulang gambar bersih dengan ukuran optimal untuk kecepatan & ketajaman Gemini Vision."""
    np_arr = np.frombuffer(image_bytes, np.uint8)
    img = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
    if img is None:
        return image_bytes, 0, 0
    orig_h, orig_w = img.shape[:2]
    scale = min(1.0, float(max_side) / float(max(orig_w, orig_h, 1)))
    if scale < 1.0:
        resized = cv2.resize(
            img,
            (max(1, int(orig_w * scale)), max(1, int(orig_h * scale))),
            interpolation=cv2.INTER_AREA,
        )
    else:
        resized = img
    ok, buf = cv2.imencode(".jpg", resized, [int(cv2.IMWRITE_JPEG_QUALITY), 88])
    return (buf.tobytes() if ok else image_bytes), orig_w, orig_h


def render_som_image(
    image_bytes: bytes,
    detections: List[DetectionItem],
    max_side: int = 1280,
) -> Tuple[Optional[bytes], Dict[int, int], str, int, int]:
    """
    Gambar kotak Set-of-Mark bernomor (#1, #2, ...) pada salinan foto.

    Mengembalikan:
      - som_jpeg_bytes: bytes JPEG beranotasi (atau None jika gambar tidak valid / tidak ada kotak)
      - id_to_det_idx: pemetaan box_id (1-based) -> indeks di list `detections`
      - legend_text: ringkasan teks tiap ID kotak dalam skala [ymin, xmin, ymax, xmax] 0..1000
      - orig_w, orig_h: dimensi asli foto
    """
    np_arr = np.frombuffer(image_bytes, np.uint8)
    img = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
    if img is None:
        return None, {}, "", 0, 0

    orig_h, orig_w = img.shape[:2]
    scale = min(1.0, float(max_side) / float(max(orig_w, orig_h, 1)))
    canvas = (
        cv2.resize(
            img,
            (max(1, int(orig_w * scale)), max(1, int(orig_h * scale))),
            interpolation=cv2.INTER_AREA,
        )
        if scale < 1.0
        else img.copy()
    )

    id_to_det_idx: Dict[int, int] = {}
    legend_lines: List[str] = []
    next_id = 1

    for idx, det in enumerate(detections):
        if det.label not in _AUDITABLE_LABELS:
            continue
        box_id = next_id
        next_id += 1
        id_to_det_idx[box_id] = idx

        b = det.bbox
        x1 = int(round(b.x1 * scale))
        y1 = int(round(b.y1 * scale))
        x2 = int(round(b.x2 * scale))
        y2 = int(round(b.y2 * scale))
        color = _LABEL_COLORS_BGR.get(det.label, (255, 255, 255))

        cv2.rectangle(canvas, (x1, y1), (x2, y2), color, 2)
        tag = f"#{box_id}:{det.label}"
        (tw, th), _ = cv2.getTextSize(tag, cv2.FONT_HERSHEY_SIMPLEX, 0.45, 1)
        ty = max(th + 6, y1)
        cv2.rectangle(canvas, (x1, ty - th - 6), (x1 + tw + 6, ty), color, -1)
        cv2.putText(
            canvas,
            tag,
            (x1 + 3, ty - 4),
            cv2.FONT_HERSHEY_SIMPLEX,
            0.45,
            (255, 255, 255),
            1,
            cv2.LINE_AA,
        )

        ymin_n = int(round(b.y1 / max(1, orig_h) * 1000))
        xmin_n = int(round(b.x1 / max(1, orig_w) * 1000))
        ymax_n = int(round(b.y2 / max(1, orig_h) * 1000))
        xmax_n = int(round(b.x2 / max(1, orig_w) * 1000))
        legend_lines.append(
            f"- #{box_id}: label={det.label}, conf={det.confidence:.2f}, "
            f"box_2d=[{ymin_n},{xmin_n},{ymax_n},{xmax_n}]"
        )

    if not id_to_det_idx:
        return None, {}, "", orig_w, orig_h

    ok, buf = cv2.imencode(".jpg", canvas, [int(cv2.IMWRITE_JPEG_QUALITY), 85])
    if not ok:
        return None, id_to_det_idx, "\n".join(legend_lines), orig_w, orig_h
    return buf.tobytes(), id_to_det_idx, "\n".join(legend_lines), orig_w, orig_h


def _sanitize_int(value: Any, default: int = 0, max_val: int = 50) -> int:
    try:
        n = int(round(float(value)))
    except (TypeError, ValueError):
        return default
    return max(0, min(max_val, n))


def _build_mirror_status(mirror_count: int, vehicle_count: int) -> str:
    expected_mirrors = max(1, vehicle_count) * 2
    if mirror_count <= 0:
        return "Tidak Terdeteksi"
    if mirror_count >= expected_mirrors:
        return f"Lengkap ({mirror_count} Spion)"
    return f"Tidak Lengkap ({mirror_count} Spion)"


def parse_audit_json(raw: Dict[str, Any]) -> Optional[GeminiAuditPayload]:
    """Parse JSON terstruktur dari Gemini secara defensif."""
    if not isinstance(raw, dict):
        return None

    motos_raw = raw.get("motorcycles")
    audits_raw = raw.get("box_audits")
    if not isinstance(motos_raw, list) and not isinstance(audits_raw, list):
        return None

    motorcycles: List[GroundedMotorcycle] = []
    if isinstance(motos_raw, list):
        for m in motos_raw:
            if not isinstance(m, dict):
                continue
            occ_list: List[GroundedOccupant] = []
            raw_occs = m.get("occupants")
            if isinstance(raw_occs, list):
                for occ in raw_occs:
                    if not isinstance(occ, dict):
                        continue
                    wearing = occ.get("wearing_helmet")
                    if isinstance(wearing, str):
                        wearing_bool = wearing.strip().lower() in ("true", "yes", "ya", "1", "with_helmet")
                    else:
                        wearing_bool = bool(wearing)
                    hb = occ.get("head_box_2d")
                    occ_list.append(
                        GroundedOccupant(
                            role=str(occ.get("role", "driver")).strip().lower() or "driver",
                            wearing_helmet=wearing_bool,
                            headgear_desc=str(occ.get("headgear_desc", "")).strip(),
                            head_box_2d=hb if isinstance(hb, list) and len(hb) == 4 else None,
                        )
                    )
            if not occ_list:
                # Motor kosong / terparkir tanpa pengendara tidak dihitung sebagai pengendara aktif
                continue
            rb = m.get("rider_box_2d")
            motorcycles.append(
                GroundedMotorcycle(
                    position=str(m.get("position", "")).strip(),
                    rider_box_2d=rb if isinstance(rb, list) and len(rb) == 4 else None,
                    occupants=occ_list,
                    visible_mirrors=_sanitize_int(m.get("visible_mirrors"), 0, max_val=2),
                    plate_text=str(m.get("plate_text", "")).strip().upper(),
                )
            )

    box_audits: List[BoxAuditEntry] = []
    if isinstance(audits_raw, list):
        for entry in audits_raw:
            if not isinstance(entry, dict):
                continue
            try:
                bid = int(entry.get("id"))
            except (TypeError, ValueError):
                continue
            verdict = str(entry.get("verdict", "keep")).strip().lower()
            if verdict not in (
                "keep",
                "reject",
                "flip_to_with_helmet",
                "flip_to_without_helmet",
            ):
                verdict = "keep"
            box_audits.append(
                BoxAuditEntry(
                    box_id=bid,
                    verdict=verdict,
                    reason=str(entry.get("reason", "")).strip(),
                )
            )

    ignored_raw = raw.get("ignored_non_riders")
    ignored = (
        [str(x).strip() for x in ignored_raw if str(x).strip()]
        if isinstance(ignored_raw, list)
        else []
    )
    top_plate = str(raw.get("plate_text", "")).strip().upper()

    return GeminiAuditPayload(
        motorcycles=motorcycles,
        box_audits=box_audits,
        ignored_non_riders=ignored,
        plate_text=top_plate,
    )


def reconcile_detections_with_audit(
    detections: List[DetectionItem],
    plate_numbers: List[str],
    id_to_det_idx: Dict[int, int],
    audit: GeminiAuditPayload,
    img_w: int,
    img_h: int,
) -> Tuple[List[DetectionItem], List[str], str, Dict[str, Any]]:
    """
    Rekonsiliasi kotak deteksi YOLOv11 dengan hasil audit Gemini Vision:
    1. Hapus seluruh kotak YOLO yang ditolak (polisi berdiri, pejalan kaki, false positive)
       beserta kotak helm/spion yang berada di dalam kotak rider yang ditolak.
    2. Koreksi label kotak kepala yang tertukar (flip_to_with_helmet / flip_to_without_helmet).
    3. Sinkronkan kotak rider & kepala dari daftar `motorcycles` Gemini agar pengendara
       yang terlewat YOLO ikut tergambar, dan status kotak 100% cocok dengan hitungan.
    4. Hitung seluruh 6 metrik secara deterministik dari `audit.motorcycles`.
    """
    verdict_by_det_idx: Dict[int, str] = {}
    for entry in audit.box_audits:
        det_idx = id_to_det_idx.get(entry.box_id)
        if det_idx is not None:
            verdict_by_det_idx[det_idx] = entry.verdict

    # 1. Kumpulkan kotak rider yang ditolak (mis. polisi / pejalan kaki)
    rejected_rider_boxes: List[BoundingBox] = []
    for idx, det in enumerate(detections):
        if det.label == "rider" and verdict_by_det_idx.get(idx) == "reject":
            rejected_rider_boxes.append(det.bbox)

    # 2. Saring & koreksi deteksi YOLO yang ada
    cleaned: List[DetectionItem] = []
    for idx, det in enumerate(detections):
        verdict = verdict_by_det_idx.get(idx, "keep")
        if verdict == "reject":
            continue

        # Jika deteksi helm/spion/plat berada di dalam kotak rider yang ditolak (polisi/pejalan kaki), hapus juga!
        if det.label in ("with_helmet", "without_helmet", "spion"):
            if any(_center_inside(det.bbox, rb, pad_ratio=0.10) for rb in rejected_rider_boxes):
                continue

        if det.label in ("with_helmet", "without_helmet"):
            if verdict == "flip_to_with_helmet":
                det = det.model_copy(update={"label": "with_helmet"})
            elif verdict == "flip_to_without_helmet":
                det = det.model_copy(update={"label": "without_helmet"})

        cleaned.append(det)

    # 3. Sinkronkan kotak grounded dari daftar `motorcycles` Gemini
    if img_w > 0 and img_h > 0 and audit.motorcycles:
        kept_riders = [d for d in cleaned if d.label == "rider"]
        kept_heads = [d for d in cleaned if d.label in ("with_helmet", "without_helmet")]
        kept_others = [d for d in cleaned if d.label not in ("rider", "with_helmet", "without_helmet")]

        # Hapus kotak kepala "yatim" yang tidak cocok dengan motor mana pun jika Gemini punya koordinat grounded
        grounded_rider_boxes: List[BoundingBox] = []
        for moto in audit.motorcycles:
            rbox = _norm_1000_to_pixel_bbox(moto.rider_box_2d, img_w, img_h)
            if rbox is not None:
                grounded_rider_boxes.append(rbox)
                if not any(_box_iou(rbox, kr.bbox) >= 0.25 or _center_inside(rbox, kr.bbox, 0.15) for kr in kept_riders):
                    kept_riders.append(
                        DetectionItem(
                            label="rider",
                            confidence=0.92,
                            bbox=rbox,
                            plate_text=None,
                        )
                    )

            for occ in moto.occupants:
                target_lbl = "with_helmet" if occ.wearing_helmet else "without_helmet"
                hbox = _norm_1000_to_pixel_bbox(occ.head_box_2d, img_w, img_h)
                if hbox is None:
                    continue

                # Jika Gemini mengembalikan kotak kepala terlalu memanjang ke badan, rapikan ke zona kepala atas
                if rbox is not None:
                    r_h = max(1.0, rbox.y2 - rbox.y1)
                    h_h = max(1.0, hbox.y2 - hbox.y1)
                    if h_h > 0.55 * r_h:
                        hbox = BoundingBox(
                            x1=hbox.x1,
                            y1=hbox.y1,
                            x2=hbox.x2,
                            y2=round(hbox.y1 + 0.36 * h_h, 2),
                        )

                matched_idx: Optional[int] = None
                best_score = 0.0
                for h_i, kh in enumerate(kept_heads):
                    iou = _box_iou(hbox, kh.bbox)
                    inside = _center_inside(hbox, kh.bbox, 0.25) or _center_inside(kh.bbox, hbox, 0.25)
                    score = iou + (0.35 if inside else 0.0)
                    if score > best_score and (iou >= 0.15 or inside):
                        best_score = score
                        matched_idx = h_i

                if matched_idx is not None:
                    # Selaraskan label kotak kepala YOLO yang cocok agar visual 100% cocok dengan kartu hasil
                    if kept_heads[matched_idx].label != target_lbl:
                        kept_heads[matched_idx] = kept_heads[matched_idx].model_copy(
                            update={"label": target_lbl}
                        )
                else:
                    kept_heads.append(
                        DetectionItem(
                            label=target_lbl,
                            confidence=0.92,
                            bbox=hbox,
                            plate_text=None,
                        )
                    )

        # Jika Gemini menyatakan 0 pelanggaran (without_helmet == 0), pastikan tidak ada kotak merah yatim tersisa
        total_without_gemini = sum(
            1 for m in audit.motorcycles for o in m.occupants if not o.wearing_helmet
        )
        if total_without_gemini == 0:
            kept_heads = [h for h in kept_heads if h.label != "without_helmet"]

        cleaned = kept_riders + kept_heads + kept_others

    # 4. Hitung seluruh 6 metrik secara deterministik dari `audit.motorcycles`
    vehicle_count = len(audit.motorcycles)
    rider_count = sum(len(m.occupants) for m in audit.motorcycles)
    with_helmet_count = sum(
        1 for m in audit.motorcycles for o in m.occupants if o.wearing_helmet
    )
    without_helmet_count = sum(
        1 for m in audit.motorcycles for o in m.occupants if not o.wearing_helmet
    )
    pillion_count = sum(max(0, len(m.occupants) - 1) for m in audit.motorcycles)
    is_pillion = pillion_count > 0

    gemini_mirrors = sum(m.visible_mirrors for m in audit.motorcycles)
    yolo_mirrors = sum(1 for d in cleaned if d.label == "spion")
    mirror_count = gemini_mirrors if gemini_mirrors > 0 else yolo_mirrors
    violations_count = without_helmet_count

    if without_helmet_count > 0:
        helmet_status = "without_helmet"
    elif with_helmet_count > 0:
        helmet_status = "with_helmet"
    else:
        helmet_status = "unknown"

    # Kumpulkan plat nomor terverifikasi (gabungkan OCR + Gemini tanpa duplikasi)
    merged_plates: List[str] = list(plate_numbers)
    seen_norm = {p.replace(" ", "").upper() for p in merged_plates if p.strip()}
    for cand_plate in [m.plate_text for m in audit.motorcycles] + [audit.plate_text]:
        clean_p = cand_plate.strip().upper()
        norm_p = clean_p.replace(" ", "")
        if len(norm_p) >= 4 and norm_p not in seen_norm:
            seen_norm.add(norm_p)
            merged_plates.append(clean_p)

    counts = {
        "rider_count": rider_count,
        "vehicle_count": vehicle_count,
        "helmet_count": with_helmet_count,
        "without_helmet_count": without_helmet_count,
        "is_pillion": is_pillion,
        "pillion_count": pillion_count,
        "mirror_count": mirror_count,
        "mirror_status": _build_mirror_status(mirror_count, vehicle_count),
        "violations_count": violations_count,
    }

    return cleaned, merged_plates, helmet_status, counts
