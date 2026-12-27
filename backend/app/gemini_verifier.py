"""Verifikator hybrid berbasis Gemini Vision + Set-of-Mark Visual Auditing.

Memverifikasi setiap kotak kandidat YOLOv11 (menghapus false positive seperti polisi berdiri,
petugas lalu lintas, dan pejalan kaki), memperbaiki label helm/tanpa-helm yang tertukar,
menangkap pembonceng/anak kecil tanpa helm yang terlewat, serta menyelaraskan kotak visual,
ringkasan per pengendara, dan ke-6 angka statistik secara 100% konsisten.
"""

import base64
from dataclasses import dataclass
import json
import logging
from typing import Any, Dict, List, Optional, Tuple

import httpx

from app.config import settings
from app.gemini_box_auditor import (
    parse_audit_json,
    prepare_clean_jpeg,
    reconcile_detections_with_audit,
    render_som_image,
)
from app.schemas import DetectionItem

logger = logging.getLogger(__name__)

_AUDIT_PROMPT_TEMPLATE = """Anda adalah AUDITOR KESELAMATAN LALU LINTAS INDONESIA yang sangat teliti dan kritis.
Anda diberi {image_desc}.

TUGAS UTAMA — ANALISIS MENDALAM PER SEPEDA MOTOR:
1. IDENTIFIKASI & ABAIKAN BUKAN PENGENDARA (`ignored_non_riders`):
   - Polisi lalu lintas, petugas Dishub/Satpol PP, juru parkir, pejalan kaki yang BERDIRI di jalan/trotoar, penumpang mobil, atau pesepeda BUKAN pengendara sepeda motor!
   - Topi polisi / pet dinas / topi baseball / peci / kupluk / jilbab / kerudung / rambut BUKAN helm motor!
   - Orang yang berdiri memakai topi polisi atau seragam dinas WAJIB masuk `ignored_non_riders` dan setiap kotak YOLO yang mengenai mereka WAJIB diberi verdict `"reject"`.

2. DAFTARKAN SETIAP SEPEDA MOTOR AKTIF (`motorcycles`):
   - Periksa foto secara menyeluruh dari KIRI ke KANAN, dari BARISAN DEPAN hingga BARISAN BELAKANG (JANGAN hanya terpaku pada kotak YOLO karena YOLO sering melewatkan motor baris kedua dan pembonceng!).
   - Hanya masukkan sepeda motor yang sedang dinaiki orang (pengemudi duduk di jok motor).
   - Untuk SETIAP sepeda motor, hitung SEMUA orang di atas motor tersebut (`occupants`) — jangan sampai ada yang terlewat:
     * `driver` (pengemudi)
     * `passenger` (pembonceng di belakang MAUPUN anak kecil yang duduk/berdiri di depan jok!)
   - Periksa kepala tiap orang dengan sangat jeli:
     * `wearing_helmet: true` HANYA jika jelas memakai helm motor (full-face / half-face / open-face).
     * `wearing_helmet: false` jika kepala telanjang, rambut terlihat, anak kecil tanpa helm, hanya memakai topi/peci/jilbab/hoodie.
   - Berikan koordinat `rider_box_2d` (kotak badan + motor) dan `head_box_2d` (kotak kepala tiap orang) dalam format `[ymin, xmin, ymax, xmax]` skala integer `0` sampai `1000`.
   - Hitung `visible_mirrors` (`0`, `1`, atau `2`) kaca spion yang benar-benar terlihat pada motor tersebut.
   - Baca `plate_text` jika plat nomor motor terbaca jelas (mis. `"N 1234 AB"`), kosongkan `""` jika buram/tidak terbaca.

3. AUDIT SETIAP KOTAK KANDIDAT YOLO (`box_audits`):
{yolo_legend}
   - Untuk setiap `#ID` kotak di atas, tentukan `verdict`:
     * `"reject"` → jika kotak mengenai polisi/petugas berdiri, pejalan kaki, mobil, objek latar belakang, atau duplikat parah.
     * `"flip_to_with_helmet"` → jika kotak berlabel `without_helmet` padahal orang di atas motor itu JELAS memakai helm motor.
     * `"flip_to_without_helmet"` → jika kotak berlabel `with_helmet` padahal orang di atas motor itu TIDAK memakai helm (hanya topi/jilbab/rambut/anak kecil tanpa helm).
     * `"keep"` → jika kotak benar dan labelnya tepat.

BALAS HANYA JSON VALID TANPA MARKDOWN dengan skema persis berikut:
{{
  "ignored_non_riders": ["deskripsi singkat orang berdiri/polisi/pejalan kaki yang diabaikan"],
  "motorcycles": [
    {{
      "position": "kiri depan, motor merah",
      "rider_box_2d": [150, 50, 720, 260],
      "occupants": [
        {{
          "role": "driver",
          "wearing_helmet": true,
          "headgear_desc": "helm putih",
          "head_box_2d": [160, 110, 240, 180]
        }}
      ],
      "visible_mirrors": 2,
      "plate_text": ""
    }}
  ],
  "box_audits": [
    {{"id": 1, "verdict": "keep", "reason": "pengendara motor valid"}}
  ],
  "plate_text": ""
}}"""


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
    timeout_sec: float = 18.0,
) -> Dict[str, Any]:
    url = (
        f"https://generativelanguage.googleapis.com/v1beta/models/"
        f"{model_name}:generateContent?key={api_key}"
    )
    payload: Dict[str, Any] = {
        "contents": [{"parts": parts}],
        "generationConfig": {
            "responseMimeType": "application/json",
            "temperature": 0.1,
        },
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
    """Fallback parser bila respons tidak memakai skema per-motor (untuk kompatibilitas)."""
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
    """Audit kotak YOLO + hitung per-motor + status helm + plat nomor via Gemini Vision."""
    api_key = settings.gemini_api_key.strip()
    if not api_key or not _needs_verification(helmet_status, plate_numbers, detections):
        return None

    clean_jpeg, orig_w, orig_h = prepare_clean_jpeg(image_bytes)
    som_jpeg, id_to_det_idx, legend_text, som_w, som_h = render_som_image(
        image_bytes,
        detections,
    )
    img_w = orig_w or som_w
    img_h = orig_h or som_h

    if som_jpeg is not None and legend_text:
        image_desc = (
            "2 gambar: (1) FOTO ASLI BERSIH untuk melihat detail kepala/helm/motor, dan "
            "(2) FOTO KANDIDAT YOLO bernomor (#1, #2, ...) untuk diaudit kotaknya"
        )
        yolo_section = f"Daftar kotak kandidat YOLO pada gambar ke-2:\n{legend_text}"
    else:
        image_desc = "1 FOTO ASLI lalu lintas (belum ada kotak kandidat YOLO)"
        yolo_section = "(Tidak ada kotak kandidat YOLO — kembalikan `box_audits`: [])"

    prompt = _AUDIT_PROMPT_TEMPLATE.format(
        image_desc=image_desc,
        yolo_legend=yolo_section,
    )

    parts: List[Dict[str, Any]] = [
        {"text": prompt},
        {
            "inline_data": {
                "mime_type": "image/jpeg",
                "data": base64.b64encode(clean_jpeg).decode("ascii"),
            }
        },
    ]
    if som_jpeg is not None:
        parts.append(
            {
                "inline_data": {
                    "mime_type": "image/jpeg",
                    "data": base64.b64encode(som_jpeg).decode("ascii"),
                }
            }
        )

    candidate_models = [settings.gemini_model.strip()]
    fb_model = getattr(settings, "gemini_fallback_model", "gemini-3.1-flash-lite").strip()
    if fb_model and fb_model not in candidate_models:
        candidate_models.append(fb_model)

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
                timeout_sec=14.0 if idx == 0 else 10.0,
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
