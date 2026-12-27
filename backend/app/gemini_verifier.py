"""Verifikator hybrid presisi tinggi berbasis Gemini Vision (Single-Pass Grounded Audit).

Mengirim foto asli bersih beresolusi optimal ke `gemini-3-flash-preview` (dengan
`thinkingBudget` terukur + fallback otomatis `gemini-3.5-flash-lite`) untuk:
- Mengabaikan total polisi lalu lintas, petugas Dishub/Satpol PP, dan pejalan kaki berdiri.
- Mendata setiap sepeda motor aktif dari baris depan hingga baris belakang beserta seluruh
  pengemudi, pembonceng belakang, dan anak kecil di depan.
- Menentukan koordinat ketat kepala/helm, kaca spion stang asli, dan plat TNKB valid.
- Merekonsiliasi kotak visual, daftar Ringkasan Per Pengendara, dan 6 metrik secara 100% sinkron.
"""

import base64
from dataclasses import dataclass
import json
import logging
from typing import Any, Dict, List, Optional, Tuple

import httpx

from app.config import settings
from app.gemini_box_auditor import (
    build_yolo_hint_legend,
    parse_audit_json,
    prepare_clean_jpeg,
    reconcile_detections_with_audit,
)
from app.schemas import DetectionItem

logger = logging.getLogger(__name__)

_GROUNDED_PROMPT = """Analisis foto lalu lintas Indonesia ini dengan SANGAT TELITI untuk deteksi pelanggaran pengendara sepeda motor.

ATURAN KETAT:
1. HANYA hitung orang yang benar-benar sedang DUDUK / NAIK di atas SEPEDA MOTOR aktif.
   ABAIKAN TOTAL (masukkan ke `ignored_non_riders` dan JANGAN masukkan ke `motorcycles`):
   - Polisi lalu lintas, petugas Dishub/Satpol PP, juru parkir, pejalan kaki yang BERDIRI di jalan/trotoar/dekat mobil.
   - Penumpang mobil, pesepeda, atau orang sangat jauh/buram yang tidak terlihat jelas motornya.
   - Topi pet polisi, topi baseball, peci, kupluk, hoodie, atau jilbab BUKAN helm motor!
2. Periksa foto sistematis dari KIRI ke KANAN, BARISAN DEPAN hingga BARISAN BELAKANG (jangan lewatkan motor baris kedua!).
3. Untuk SETIAP sepeda motor aktif, daftarkan:
   - `position`: lokasi singkat (mis. "kiri depan, Scoopy merah").
   - `rider_box_2d`: kotak ketat `[ymin, xmin, ymax, xmax]` (skala integer 0..1000) melingkupi motor + seluruh pengendaranya.
   - `occupants`: SEMUA orang di atas motor tersebut — pengemudi (`driver`), pembonceng belakang (`passenger`), MAUPUN anak kecil yang duduk/berdiri di depan (`passenger`)!
     * Untuk tiap orang: `role`, `wearing_helmet` (`true` jika memakai helm motor termasuk helm anak; `false` jika kepala telanjang/rambut/topi/peci/jilbab), `headgear_desc`, dan `head_box_2d` `[ymin, xmin, ymax, xmax]` HANYA pas di bagian kepala/helmnya (bukan seluruh badan!).
   - `mirror_boxes_2d`: list kotak ketat `[ymin, xmin, ymax, xmax]` HANYA untuk setiap kaca spion stang motor tersebut yang benar-benar terlihat jelas (maksimal 2 kotak per motor: kiri & kanan stang — JANGAN menandai bahu/lengan/latar belakang!).
   - `visible_mirrors`: jumlah spion terlihat (0, 1, atau 2).
   - `plate_box_2d`: kotak ketat `[ymin, xmin, ymax, xmax]` tepat di plat nomor depan/belakang motor tersebut jika terlihat (atau `null`).
   - `plate_text`: teks plat nomor Indonesia jika terbaca jelas (format mis. `"A 3276 EZ"` atau `"N 1234 AB"`), kosongkan `""` jika buram/tidak terbaca.

Balas HANYA JSON valid tanpa markdown dengan skema persis berikut:
{
  "ignored_non_riders": ["deskripsi orang berdiri/polisi/pejalan kaki yang diabaikan"],
  "motorcycles": [
    {
      "position": "kiri depan, Scoopy merah",
      "rider_box_2d": [160, 10, 720, 250],
      "occupants": [
        {
          "role": "driver",
          "wearing_helmet": true,
          "headgear_desc": "helm putih",
          "head_box_2d": [165, 110, 260, 180]
        }
      ],
      "mirror_boxes_2d": [[310, 60, 355, 95]],
      "visible_mirrors": 1,
      "plate_box_2d": [465, 25, 510, 95],
      "plate_text": "A 1376 SB"
    }
  ]
}"""


@dataclass
class GeminiVerificationResult:
    helmet_status: str
    plate_numbers: List[str]
    counts: Optional[Dict[str, Any]] = None
    updated_detections: Optional[List[DetectionItem]] = None
    ignored_non_riders: Optional[List[str]] = None
    model_used: str = ""


def _needs_verification(
    helmet_status: str,
    plate_numbers: List[str],
    detections: List[DetectionItem],
) -> bool:
    if settings.gemini_verify_always:
        return True
    if helmet_status == "unknown":
        return True

    rider_count = sum(1 for d in detections if d.label == "rider")
    with_helmet_count = sum(1 for d in detections if d.label == "with_helmet")
    without_helmet_count = sum(1 for d in detections if d.label == "without_helmet")

    if rider_count == 0:
        return True
    if (with_helmet_count + without_helmet_count) != rider_count:
        return True
    if any(
        d.label in ("with_helmet", "without_helmet") and d.confidence < 0.65
        for d in detections
    ):
        return True
    has_plate_box = any(d.label == "number_plate" for d in detections)
    return has_plate_box and not plate_numbers


def _strip_json_fences(text: str) -> str:
    cleaned = text.strip()
    if cleaned.startswith("```"):
        lines = cleaned.splitlines()
        if lines and lines[0].startswith("```"):
            lines = lines[1:]
        if lines and lines[-1].strip().startswith("```"):
            lines = lines[:-1]
        cleaned = "\n".join(lines).strip()
    return cleaned


def _call_gemini_endpoint(
    api_key: str,
    model_name: str,
    parts: List[Dict[str, Any]],
    *,
    thinking_budget: Optional[int] = None,
    timeout_sec: float = 22.0,
) -> Dict[str, Any]:
    url = (
        f"https://generativelanguage.googleapis.com/v1beta/models/"
        f"{model_name}:generateContent?key={api_key}"
    )
    gen_cfg: Dict[str, Any] = {
        "responseMimeType": "application/json",
        "temperature": 0.0,
    }
    if thinking_budget is not None and "lite" not in model_name.lower():
        gen_cfg["thinkingConfig"] = {"thinkingBudget": int(thinking_budget)}

    payload: Dict[str, Any] = {
        "contents": [{"parts": parts}],
        "generationConfig": gen_cfg,
    }
    resp = httpx.post(url, json=payload, timeout=timeout_sec)
    resp.raise_for_status()
    data = resp.json()
    text = (
        data.get("candidates", [{}])[0]
        .get("content", {})
        .get("parts", [{}])[0]
        .get("text", "")
    )
    parsed = json.loads(_strip_json_fences(text))
    if not isinstance(parsed, dict):
        raise ValueError("Respons JSON Gemini bukan objek dict.")
    return parsed


def _parse_legacy_counts_payload(
    parsed: Dict[str, Any],
    fallback_status: str,
    plate_numbers: List[str],
) -> GeminiVerificationResult:
    """Fallback parser bila respons tidak memakai skema per-motor."""
    new_plates = list(plate_numbers)
    plate_text = str(parsed.get("plate_text", "")).strip().upper()
    if plate_text and not new_plates:
        new_plates.append(plate_text)

    if not any(k in parsed for k in ("rider_count", "with_helmet_count", "without_helmet_count")):
        new_status = str(parsed.get("helmet_status", fallback_status)).strip()
        if new_status not in ("with_helmet", "without_helmet", "unknown"):
            new_status = fallback_status
        return GeminiVerificationResult(
            helmet_status=new_status,
            plate_numbers=new_plates,
            counts=None,
        )

    def _clamp_int(val: Any, default: int = 0) -> int:
        try:
            return max(0, min(50, int(round(float(val)))))
        except (TypeError, ValueError):
            return default

    wh = _clamp_int(parsed.get("with_helmet_count"), 0)
    woh = _clamp_int(parsed.get("without_helmet_count"), 0)
    rc = max(_clamp_int(parsed.get("rider_count"), wh + woh), wh + woh)
    vc = _clamp_int(parsed.get("vehicle_count"), 1 if rc > 0 else 0)
    if rc > 0 and vc == 0:
        vc = 1
    if vc > rc:
        vc = rc
    pc = max(_clamp_int(parsed.get("pillion_count"), 0), max(0, rc - vc) if vc > 0 else 0)
    is_p = bool(parsed.get("is_pillion", False)) or pc > 0
    if is_p and pc == 0:
        pc = 1
    if not is_p:
        pc = 0
    mc = _clamp_int(parsed.get("mirror_count"), 0)
    v_cnt = max(_clamp_int(parsed.get("violation_count"), woh), woh)
    exp_m = max(1, vc) * 2
    m_status = (
        "Tidak Terdeteksi"
        if mc <= 0
        else (f"Lengkap ({mc} Spion)" if mc >= exp_m else f"Tidak Lengkap ({mc} Spion)")
    )
    status = "without_helmet" if woh > 0 else ("with_helmet" if wh > 0 else fallback_status)

    return GeminiVerificationResult(
        helmet_status=status,
        plate_numbers=new_plates,
        counts={
            "rider_count": rc,
            "vehicle_count": vc,
            "helmet_count": wh,
            "without_helmet_count": woh,
            "is_pillion": is_p,
            "pillion_count": pc,
            "mirror_count": mc,
            "mirror_status": m_status,
            "violations_count": v_cnt,
        },
    )


def verify_with_gemini_detailed(
    image_bytes: bytes,
    helmet_status: str,
    plate_numbers: List[str],
    detections: List[DetectionItem],
) -> Optional[GeminiVerificationResult]:
    """Analisis mendalam foto bersih via Gemini Vision + rekonsiliasi ketat kotak & 6 metrik."""
    api_key = settings.gemini_api_key.strip()
    if not api_key or not _needs_verification(helmet_status, plate_numbers, detections):
        return None

    clean_jpeg, img_w, img_h = prepare_clean_jpeg(image_bytes)
    id_to_det_idx, _ = build_yolo_hint_legend(detections, img_w, img_h)

    parts: List[Dict[str, Any]] = [
        {"text": _GROUNDED_PROMPT},
        {
            "inline_data": {
                "mime_type": "image/jpeg",
                "data": base64.b64encode(clean_jpeg).decode("ascii"),
            }
        },
    ]

    candidate_models = [settings.gemini_model.strip()]
    fb_model = getattr(settings, "gemini_fallback_model", "gemini-3.5-flash-lite").strip()
    if fb_model and fb_model not in candidate_models:
        candidate_models.append(fb_model)

    thinking_budget = getattr(settings, "gemini_thinking_budget", 512)
    parsed: Optional[Dict[str, Any]] = None
    used_model = ""

    for idx, model_name in enumerate(candidate_models):
        if not model_name:
            continue
        try:
            parsed = _call_gemini_endpoint(
                api_key=api_key,
                model_name=model_name,
                parts=parts,
                thinking_budget=thinking_budget if idx == 0 else None,
                timeout_sec=22.0 if idx == 0 else 12.0,
            )
            used_model = model_name
            break
        except Exception as exc:
            logger.warning(
                "Gemini hybrid verification (%s) failed: %s",
                model_name,
                type(exc).__name__,
            )

    if parsed is None:
        return None

    audit = parse_audit_json(parsed)
    if audit is not None:
        updated_dets, merged_plates, new_status, counts = reconcile_detections_with_audit(
            detections=detections,
            plate_numbers=plate_numbers,
            id_to_det_idx=id_to_det_idx,
            audit=audit,
            img_w=img_w,
            img_h=img_h,
        )
        return GeminiVerificationResult(
            helmet_status=new_status,
            plate_numbers=merged_plates,
            counts=counts,
            updated_detections=updated_dets,
            ignored_non_riders=audit.ignored_non_riders,
            model_used=used_model,
        )

    legacy = _parse_legacy_counts_payload(parsed, helmet_status, plate_numbers)
    legacy.model_used = used_model
    return legacy


def verify_with_gemini(
    image_bytes: bytes,
    helmet_status: str,
    plate_numbers: List[str],
    detections: List[DetectionItem],
) -> Optional[Tuple[str, List[str]]]:
    """Wrapper kompatibilitas mengembalikan (helmet_status, plate_numbers)."""
    res = verify_with_gemini_detailed(
        image_bytes,
        helmet_status,
        plate_numbers,
        detections,
    )
    if res is None:
        return None
    return res.helmet_status, res.plate_numbers
