"""Modul pendukung grounding presisi & rekonsiliasi bounding box untuk Gemini Vision.

Bertugas:
1. Menyiapkan foto bersih beresolusi optimal (<= 1280px) untuk analisis mendalam Gemini Vision.
2. Mem-parsing hasil inventaris terstruktur per sepeda motor (`motorcycles[]`) termasuk:
   - `rider_box_2d` (kotak kendaraan + pengendara)
   - `occupants[].head_box_2d` (kotak kepala/helm tiap pengemudi, pembonceng, & anak di depan)
   - `mirror_boxes_2d` (kotak kaca spion asli di stang, menggantikan heuristik OpenCV yang melenceng)
   - `plate_box_2d` & `plate_text` (plat TNKB Indonesia tervalidasi, menyaring OCR sampah seperti "II 5")
3. Membangun ulang daftar `DetectionItem` final secara ketat (strict whitelist dari motor terverifikasi),
   sehingga 0 kotak nyasar di polisi berdiri/pejalan kaki, 0 spion melenceng ke lengan/bahu, dan
   kotak visual, daftar Ringkasan Per Pengendara, serta 6 kartu statistik 100% sinkron.
"""

from dataclasses import dataclass, field
import re
from typing import Any, Dict, List, Optional, Tuple

import cv2
import numpy as np

from app.schemas import BoundingBox, DetectionItem

_VALID_TNKB_RE = re.compile(r"^[A-Z]{1,2}\s?\d{1,4}(\s?[A-Z]{1,3})?$")

_AUDITABLE_LABELS = {"rider", "with_helmet", "without_helmet", "number_plate"}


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
    mirror_boxes_2d: List[List[float]] = field(default_factory=list)
    visible_mirrors: int = 0
    plate_box_2d: Optional[List[float]] = None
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
    min_px: float = 6.0,
) -> Optional[BoundingBox]:
    """Konversi [ymin, xmin, ymax, xmax] skala 0..1000 milik Gemini menjadi BoundingBox piksel."""
    if not isinstance(box_2d, (list, tuple)) or len(box_2d) != 4 or img_w <= 0 or img_h <= 0:
        return None
    try:
        ymin, xmin, ymax, xmax = [float(v) for v in box_2d]
    except (TypeError, ValueError):
        return None

    if max(abs(ymin), abs(xmin), abs(ymax), abs(xmax)) <= 1.0:
        ymin, xmin, ymax, xmax = ymin * 1000.0, xmin * 1000.0, ymax * 1000.0, xmax * 1000.0

    x1 = _clamp(xmin / 1000.0 * img_w, 0.0, float(img_w))
    y1 = _clamp(ymin / 1000.0 * img_h, 0.0, float(img_h))
    x2 = _clamp(xmax / 1000.0 * img_w, 0.0, float(img_w))
    y2 = _clamp(ymax / 1000.0 * img_h, 0.0, float(img_h))
    if (x2 - x1) < min_px or (y2 - y1) < min_px:
        return None
    return BoundingBox(
        x1=round(x1, 2),
        y1=round(y1, 2),
        x2=round(x2, 2),
        y2=round(y2, 2),
    )


def clean_tnkb_text(raw_text: str) -> str:
    """Bersihkan dan validasi format plat nomor Indonesia (buang OCR rusak seperti 'II 5')."""
    txt = re.sub(r"[^A-Z0-9 ]+", " ", (raw_text or "").upper())
    txt = re.sub(r"\s+", " ", txt).strip()
    if not txt:
        return ""
    if _VALID_TNKB_RE.match(txt):
        # Tolak pola angka sangat pendek tanpa kode wilayah yang sah (mis. 'I 5')
        digits = re.sub(r"\D", "", txt)
        if len(digits) >= 2:
            return txt
    return ""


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
    ok, buf = cv2.imencode(".jpg", resized, [int(cv2.IMWRITE_JPEG_QUALITY), 90])
    return (buf.tobytes() if ok else image_bytes), orig_w, orig_h


def build_yolo_hint_legend(
    detections: List[DetectionItem],
    img_w: int,
    img_h: int,
) -> Tuple[Dict[int, int], str]:
    """Bangun teks referensi ringan kotak YOLO (tanpa mengotori gambar yang dikirim ke Gemini)."""
    id_to_det_idx: Dict[int, int] = {}
    lines: List[str] = []
    if img_w <= 0 or img_h <= 0:
        return id_to_det_idx, ""
    next_id = 1
    for idx, det in enumerate(detections):
        if det.label not in _AUDITABLE_LABELS:
            continue
        id_to_det_idx[next_id] = idx
        b = det.bbox
        ymin_n = int(round(b.y1 / img_h * 1000))
        xmin_n = int(round(b.x1 / img_w * 1000))
        ymax_n = int(round(b.y2 / img_h * 1000))
        xmax_n = int(round(b.x2 / img_w * 1000))
        lines.append(
            f"- #{next_id}: {det.label} (conf={det.confidence:.2f}, box=[{ymin_n},{xmin_n},{ymax_n},{xmax_n}])"
        )
        next_id += 1
    return id_to_det_idx, "\n".join(lines)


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
    """Parse JSON terstruktur per-motor dari Gemini secara defensif."""
    if not isinstance(raw, dict):
        return None

    motos_raw = raw.get("motorcycles")
    if not isinstance(motos_raw, list):
        return None

    motorcycles: List[GroundedMotorcycle] = []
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
                    wearing_bool = wearing.strip().lower() in (
                        "true",
                        "yes",
                        "ya",
                        "1",
                        "with_helmet",
                    )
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
            continue

        raw_mirrors = m.get("mirror_boxes_2d")
        mirror_boxes: List[List[float]] = []
        if isinstance(raw_mirrors, list):
            for mb in raw_mirrors[:2]:  # Maksimal 2 spion per unit sepeda motor
                if isinstance(mb, list) and len(mb) == 4:
                    mirror_boxes.append(mb)

        rb = m.get("rider_box_2d")
        pb = m.get("plate_box_2d")
        vis_m = _sanitize_int(m.get("visible_mirrors"), len(mirror_boxes), max_val=2)
        if mirror_boxes:
            vis_m = max(vis_m, len(mirror_boxes))

        motorcycles.append(
            GroundedMotorcycle(
                position=str(m.get("position", "")).strip(),
                rider_box_2d=rb if isinstance(rb, list) and len(rb) == 4 else None,
                occupants=occ_list,
                mirror_boxes_2d=mirror_boxes,
                visible_mirrors=min(2, vis_m),
                plate_box_2d=pb if isinstance(pb, list) and len(pb) == 4 else None,
                plate_text=clean_tnkb_text(str(m.get("plate_text", ""))),
            )
        )

    ignored_raw = raw.get("ignored_non_riders")
    ignored = (
        [str(x).strip() for x in ignored_raw if str(x).strip()]
        if isinstance(ignored_raw, list)
        else []
    )
    top_plate = clean_tnkb_text(str(raw.get("plate_text", "")))

    return GeminiAuditPayload(
        motorcycles=motorcycles,
        box_audits=[],
        ignored_non_riders=ignored,
        plate_text=top_plate,
    )


def _dedup_boxes(items: List[DetectionItem], iou_thresh: float) -> List[DetectionItem]:
    kept: List[DetectionItem] = []
    for cand in sorted(items, key=lambda d: d.confidence, reverse=True):
        if any(_box_iou(cand.bbox, k.bbox) >= iou_thresh for k in kept):
            continue
        kept.append(cand)
    return kept


def reconcile_detections_with_audit(
    detections: List[DetectionItem],
    plate_numbers: List[str],
    id_to_det_idx: Dict[int, int],
    audit: GeminiAuditPayload,
    img_w: int,
    img_h: int,
) -> Tuple[List[DetectionItem], List[str], str, Dict[str, Any]]:
    """
    Rekonsiliasi STRICT WHITELIST berbasis daftar `audit.motorcycles`:
    - HANYA membangun kotak untuk sepeda motor, kepala/helm, spion stang, dan plat nomor
      yang terverifikasi oleh Gemini (menghapus 100% kotak nyasar di polisi berdiri,
      pejalan kaki, maupun spion OpenCV palsu di lengan/bahu).
    - Memanfaatkan kotak plat YOLO yang ketat bila berada di dalam motor terverifikasi,
      serta memprioritaskan teks TNKB valid (menghapus hasil OCR sampah seperti 'II 5').
    - Menghitung seluruh 6 metrik secara deterministik dari `audit.motorcycles`.
    """
    yolo_plates = [d for d in detections if d.label == "number_plate"]
    yolo_riders = [d for d in detections if d.label == "rider"]

    final_riders: List[DetectionItem] = []
    final_heads: List[DetectionItem] = []
    final_mirrors: List[DetectionItem] = []
    final_plates: List[DetectionItem] = []
    used_yolo_plate_idx = set()

    for moto in audit.motorcycles:
        # 1. Kotak Pengendara + Motor (`rider`)
        rbox = _norm_1000_to_pixel_bbox(moto.rider_box_2d, img_w, img_h, min_px=16.0)
        if rbox is not None:
            # Jika ada kotak YOLO rider yang sangat berimpit (IoU >= 0.55), pakai batas gabungan yang ketat
            best_yr: Optional[DetectionItem] = None
            best_iou = 0.0
            for yr in yolo_riders:
                iou = _box_iou(rbox, yr.bbox)
                if iou > best_iou:
                    best_iou = iou
                    best_yr = yr
            chosen_rbox = best_yr.bbox if (best_yr is not None and best_iou >= 0.60) else rbox
            final_riders.append(
                DetectionItem(
                    label="rider",
                    confidence=0.94,
                    bbox=chosen_rbox,
                    plate_text=None,
                )
            )
        else:
            chosen_rbox = None

        # 2. Kotak Kepala / Helm (`with_helmet` / `without_helmet`) — 1 kotak presisi per orang!
        for occ in moto.occupants:
            target_lbl = "with_helmet" if occ.wearing_helmet else "without_helmet"
            hbox = _norm_1000_to_pixel_bbox(occ.head_box_2d, img_w, img_h, min_px=8.0)
            if hbox is None:
                continue
            # Pastikan kotak kepala tetap ketat di zona kepala (tidak memanjang ke badan)
            if chosen_rbox is not None:
                r_h = max(1.0, chosen_rbox.y2 - chosen_rbox.y1)
                h_h = max(1.0, hbox.y2 - hbox.y1)
                if h_h > 0.50 * r_h:
                    hbox = BoundingBox(
                        x1=hbox.x1,
                        y1=hbox.y1,
                        x2=hbox.x2,
                        y2=round(hbox.y1 + 0.36 * h_h, 2),
                    )
            final_heads.append(
                DetectionItem(
                    label=target_lbl,
                    confidence=0.94,
                    bbox=hbox,
                    plate_text=None,
                )
            )

        # 3. Kotak Spion Stang Asli (`spion`) — HANYA dari koordinat grounded Gemini (bukan OpenCV blob!)
        for mb in moto.mirror_boxes_2d:
            mbox = _norm_1000_to_pixel_bbox(mb, img_w, img_h, min_px=6.0)
            if mbox is None:
                continue
            # Filter keamanan geometri: spion harus berukuran ringkas (<= 14% lebar/tinggi gambar)
            if (mbox.x2 - mbox.x1) > 0.14 * img_w or (mbox.y2 - mbox.y1) > 0.14 * img_h:
                continue
            final_mirrors.append(
                DetectionItem(
                    label="spion",
                    confidence=0.90,
                    bbox=mbox,
                    plate_text=None,
                )
            )

        # 4. Kotak Plat Nomor + Teks TNKB Tervalidasi (`number_plate`)
        pbox = _norm_1000_to_pixel_bbox(moto.plate_box_2d, img_w, img_h, min_px=8.0)
        matched_yp_idx: Optional[int] = None
        if chosen_rbox is not None or pbox is not None:
            best_score = 0.0
            for yp_i, yp in enumerate(yolo_plates):
                if yp_i in used_yolo_plate_idx:
                    continue
                score = 0.0
                if pbox is not None:
                    score = _box_iou(pbox, yp.bbox) + (0.35 if _center_inside(yp.bbox, pbox, 0.35) else 0.0)
                elif chosen_rbox is not None and _center_inside(yp.bbox, chosen_rbox, 0.05):
                    score = 0.50
                if score > best_score and score >= 0.20:
                    best_score = score
                    matched_yp_idx = yp_i

        chosen_pbox: Optional[BoundingBox] = None
        ocr_plate_clean = ""
        if matched_yp_idx is not None:
            used_yolo_plate_idx.add(matched_yp_idx)
            chosen_pbox = yolo_plates[matched_yp_idx].bbox
            ocr_plate_clean = clean_tnkb_text(yolo_plates[matched_yp_idx].plate_text or "")
        elif pbox is not None:
            chosen_pbox = pbox

        # Prioritaskan teks TNKB bersih dari Gemini; jika kosong pakai OCR valid (bukan sampah seperti 'II 5')
        best_plate_text = moto.plate_text or ocr_plate_clean
        if chosen_pbox is not None:
            final_plates.append(
                DetectionItem(
                    label="number_plate",
                    confidence=0.91,
                    bbox=chosen_pbox,
                    plate_text=best_plate_text or None,
                )
            )

    final_riders = _dedup_boxes(final_riders, 0.65)
    final_heads = _dedup_boxes(final_heads, 0.55)
    final_mirrors = _dedup_boxes(final_mirrors, 0.45)
    final_plates = _dedup_boxes(final_plates, 0.50)

    cleaned = final_riders + final_heads + final_plates + final_mirrors

    # 5. Hitung seluruh 6 metrik secara deterministik dari `audit.motorcycles`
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

    mirror_count = len(final_mirrors) if final_mirrors else sum(m.visible_mirrors for m in audit.motorcycles)
    violations_count = without_helmet_count

    if without_helmet_count > 0:
        helmet_status = "without_helmet"
    elif with_helmet_count > 0:
        helmet_status = "with_helmet"
    else:
        helmet_status = "unknown"

    # Kumpulkan daftar plat nomor bersih terverifikasi
    merged_plates: List[str] = []
    seen_norm = set()
    candidates = (
        [p.plate_text for p in final_plates if p.plate_text]
        + [m.plate_text for m in audit.motorcycles if m.plate_text]
        + ([audit.plate_text] if audit.plate_text else [])
        + [clean_tnkb_text(p) for p in plate_numbers]
    )
    for cand in candidates:
        clean_p = clean_tnkb_text(cand)
        norm_p = clean_p.replace(" ", "")
        if clean_p and norm_p not in seen_norm:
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
