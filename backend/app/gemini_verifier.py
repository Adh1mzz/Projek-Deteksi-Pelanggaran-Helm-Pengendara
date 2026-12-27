"""Verifikator hybrid opsional menggunakan Gemini Vision API."""

import base64
import json
import logging
from typing import List, Optional, Tuple

import httpx

from app.config import settings
from app.schemas import DetectionItem

logger = logging.getLogger(__name__)

_PROMPT = (
    "Analisis foto lalu lintas pengendara sepeda motor ini. "
    "Balas HANYA JSON valid dengan skema: "
    '{"helmet_status": "with_helmet" | "without_helmet" | "unknown", '
    '"plate_text": "string kosong jika tidak terbaca"}. '
    "Gunakan 'without_helmet' hanya jika pengendara/penumpang motor jelas tidak memakai helm "
    "(topi atau jilbab bukan helm)."
)


def _needs_verification(
    helmet_status: str,
    plate_numbers: List[str],
    detections: List[DetectionItem],
) -> bool:
    if helmet_status == "unknown":
        return True
    if any(
        d.label in ("with_helmet", "without_helmet") and d.confidence < 0.60
        for d in detections
    ):
        return True
    has_plate_box = any(d.label == "number_plate" for d in detections)
    return has_plate_box and not plate_numbers


def verify_with_gemini(
    image_bytes: bytes,
    helmet_status: str,
    plate_numbers: List[str],
    detections: List[DetectionItem],
) -> Optional[Tuple[str, List[str]]]:
    """Verifikasi status helm & plat nomor secara selektif via Gemini API."""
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
        resp = httpx.post(url, json=payload, timeout=6.0)
        resp.raise_for_status()
        data = resp.json()
        text = (
            data.get("candidates", [{}])[0]
            .get("content", {})
            .get("parts", [{}])[0]
            .get("text", "")
        )
        parsed = json.loads(text)
        new_status = parsed.get("helmet_status", helmet_status)
        if new_status not in ("with_helmet", "without_helmet", "unknown"):
            new_status = helmet_status

        new_plates = list(plate_numbers)
        plate_text = str(parsed.get("plate_text", "")).strip().upper()
        if plate_text and not new_plates:
            new_plates.append(plate_text)

        return new_status, new_plates
    except Exception as exc:
        logger.warning("Gemini hybrid verification skipped: %s", exc)
        return None
