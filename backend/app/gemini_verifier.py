"""Verifikator hybrid opsional menggunakan Gemini Vision API.

Memverifikasi status helm, plat nomor, serta ke-6 metrik hitungan foto
(Pengendara, Pakai Helm, Tanpa Helm, Boncengan, Spion, Pelanggaran) secara
defensif. Jika GEMINI_API_KEY kosong, gagal jaringan, timeout, atau respons
tidak valid, sistem otomatis memakai hasil murni YOLOv11 + OCR.
"""

import base64
from dataclasses import dataclass
import json
import logging
from typing import Any, Dict, List, Optional, Tuple

import httpx

from app.config import settings
from app.schemas import DetectionItem

logger = logging.getLogger(__name__)

_PROMPT = (
    "Anda adalah auditor keselamatan lalu lintas Indonesia yang sangat teliti. "
    "Analisis foto pengendara SEPEDA MOTOR ini secara akurat. "
    "ATURAN WAJIB:\n"
    "1. Hitung HANYA orang yang benar-benar berada di atas sepeda motor (pengemudi maupun pembonceng). "
    "ABAIKAN pejalan kaki, orang di trotoar, penumpang mobil, pesepeda, patung, atau bayangan.\n"
    "2. Helm yang sah adalah helm pelindung kepala sepeda motor (full-face atau half-face/open-face). "
    "Topi, peci, kupluk, hoodie, atau jilbab BUKAN helm -> hitung sebagai tanpa helm.\n"
    "3. vehicle_count = jumlah unit sepeda motor berbeda yang terlihat jelas memiliki pengendara.\n"
    "4. Jika satu motor dinaiki lebih dari 1 orang, is_pillion = true dan pillion_count = jumlah penumpang tambahan (total rider - total motor).\n"
    "5. mirror_count = jumlah kaca spion sepeda motor yang benar-benar terlihat jelas.\n"
    "6. violation_count = jumlah pelanggaran (pengendara/pembonceng yang tidak memakai helm).\n"
    "7. Jika ada plat nomor sepeda motor Indonesia yang terbaca, tulis rapi (contoh: 'N 1234 AB'); jika tidak terbaca, tulis string kosong.\n"
    "Balas HANYA JSON valid tanpa markdown dengan skema persis:\n"
    "{"
    '"rider_count": 0, '
    '"with_helmet_count": 0, '
    '"without_helmet_count": 0, '
    '"vehicle_count": 0, '
    '"is_pillion": false, '
    '"pillion_count": 0, '
    '"mirror_count": 0, '
    '"violation_count": 0, '
    '"helmet_status": "with_helmet" | "without_helmet" | "unknown", '
    '"plate_text": ""'
    "}"
)


@dataclass
class GeminiVerificationResult:
    helmet_status: str
    plate_numbers: List[str]
    counts: Optional[Dict[str, Any]] = None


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

    # Jika YOLO tidak mendeteksi pengendara sama sekali (sudut sulit/jauh)
    if rider_count == 0:
        return True
    # Jika jumlah helm terdeteksi tidak cocok dengan jumlah pengendara (mis. 5 pengendara vs 2+1 helm)
    if (with_helmet_count + without_helmet_count) != rider_count:
        return True
    if any(
        d.label in ("with_helmet", "without_helmet") and d.confidence < 0.65
        for d in detections
    ):
        return True
    has_plate_box = any(d.label == "number_plate" for d in detections)
    return has_plate_box and not plate_numbers


def _parse_gemini_payload(
    parsed: Dict[str, Any],
    fallback_status: str,
    plate_numbers: List[str],
) -> GeminiVerificationResult:
    has_counts = any(
        k in parsed
        for k in ("rider_count", "with_helmet_count", "without_helmet_count")
    )

    new_plates = list(plate_numbers)
    plate_text = str(parsed.get("plate_text", "")).strip().upper()
    if plate_text and not new_plates:
        new_plates.append(plate_text)

    if not has_counts:
        new_status = str(parsed.get("helmet_status", fallback_status)).strip()
        if new_status not in ("with_helmet", "without_helmet", "unknown"):
            new_status = fallback_status
        return GeminiVerificationResult(
            helmet_status=new_status,
            plate_numbers=new_plates,
            counts=None,
        )

    with_helmet_count = _sanitize_int(parsed.get("with_helmet_count"), 0)
    without_helmet_count = _sanitize_int(parsed.get("without_helmet_count"), 0)
    head_total = with_helmet_count + without_helmet_count
    rider_count = max(_sanitize_int(parsed.get("rider_count"), head_total), head_total)

    vehicle_count = _sanitize_int(
        parsed.get("vehicle_count"),
        1 if rider_count > 0 else 0,
    )
    if rider_count > 0 and vehicle_count == 0:
        vehicle_count = 1
    if vehicle_count > rider_count:
        vehicle_count = rider_count

    raw_pillion = _sanitize_int(parsed.get("pillion_count"), 0)
    derived_pillion = max(0, rider_count - vehicle_count) if vehicle_count > 0 else 0
    is_pillion = bool(parsed.get("is_pillion", False)) or raw_pillion > 0 or derived_pillion > 0
    pillion_count = max(raw_pillion, derived_pillion)
    if is_pillion and pillion_count == 0:
        pillion_count = 1
    if not is_pillion:
        pillion_count = 0

    mirror_count = _sanitize_int(parsed.get("mirror_count"), 0)
    violation_count = _sanitize_int(parsed.get("violation_count"), without_helmet_count)
    if without_helmet_count > 0:
        violation_count = max(violation_count, without_helmet_count)

    # Konsistensi status helm keseluruhan
    if without_helmet_count > 0:
        new_status = "without_helmet"
    elif with_helmet_count > 0:
        new_status = "with_helmet"
    else:
        raw_status = str(parsed.get("helmet_status", fallback_status)).strip()
        new_status = (
            raw_status
            if raw_status in ("with_helmet", "without_helmet", "unknown")
            else fallback_status
        )

    counts = {
        "rider_count": rider_count,
        "vehicle_count": vehicle_count,
        "helmet_count": with_helmet_count,
        "without_helmet_count": without_helmet_count,
        "is_pillion": is_pillion,
        "pillion_count": pillion_count,
        "mirror_count": mirror_count,
        "mirror_status": _build_mirror_status(mirror_count, vehicle_count),
        "violations_count": violation_count,
    }

    return GeminiVerificationResult(
        helmet_status=new_status,
        plate_numbers=new_plates,
        counts=counts,
    )


def verify_with_gemini_detailed(
    image_bytes: bytes,
    helmet_status: str,
    plate_numbers: List[str],
    detections: List[DetectionItem],
) -> Optional[GeminiVerificationResult]:
    """Verifikasi status helm, plat nomor, dan ke-6 metrik hitungan foto via Gemini Vision."""
    api_key = settings.gemini_api_key.strip()
    if not api_key or not _needs_verification(helmet_status, plate_numbers, detections):
        return None

    url = (
        f"https://generativelanguage.googleapis.com/v1beta/models/"
        f"{settings.gemini_model}:generateContent?key={api_key}"
    )
    payload = {
        "contents": [
            {
                "parts": [
                    {"text": _PROMPT},
                    {
                        "inline_data": {
                            "mime_type": "image/jpeg",
                            "data": base64.b64encode(image_bytes).decode("ascii"),
                        }
                    },
                ]
            }
        ],
        "generationConfig": {
            "responseMimeType": "application/json",
            "temperature": 0.1,
        },
    }

    try:
        resp = httpx.post(url, json=payload, timeout=10.0)
        resp.raise_for_status()
        data = resp.json()
        text = (
            data.get("candidates", [{}])[0]
            .get("content", {})
            .get("parts", [{}])[0]
            .get("text", "")
        )
        parsed = json.loads(text)
        if not isinstance(parsed, dict):
            return None
        return _parse_gemini_payload(parsed, helmet_status, plate_numbers)
    except Exception as exc:
        logger.warning("Gemini hybrid verification skipped: %s", exc)
        return None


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
