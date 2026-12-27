"""Unit test untuk Precision Grounded Gemini Box Auditor & Verifikator Hybrid."""

import json
import sys
from pathlib import Path
from unittest.mock import MagicMock, patch

import cv2
import numpy as np

BACKEND_DIR = Path(__file__).resolve().parent.parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from app.config import settings
from app.gemini_box_auditor import (
    clean_tnkb_text,
    parse_audit_json,
    reconcile_detections_with_audit,
)
from app.gemini_verifier import (
    _needs_verification,
    _parse_legacy_counts_payload,
    verify_with_gemini,
    verify_with_gemini_detailed,
)
from app.main import _summarize_detections
from app.schemas import BoundingBox, DetectionItem


def _make_jpeg_bytes(w: int = 1280, h: int = 720) -> bytes:
    img = np.full((h, w, 3), 180, dtype=np.uint8)
    ok, buf = cv2.imencode(".jpg", img)
    assert ok
    return buf.tobytes()


def _det(
    label: str,
    conf: float = 0.85,
    x1: float = 10,
    y1: float = 10,
    x2: float = 90,
    y2: float = 120,
    plate_text: str = None,
) -> DetectionItem:
    return DetectionItem(
        label=label,
        confidence=conf,
        bbox=BoundingBox(x1=x1, y1=y1, x2=x2, y2=y2),
        plate_text=plate_text,
    )


def test_clean_tnkb_text_filters_garbage_ocr():
    assert clean_tnkb_text("A 3276 EZ") == "A 3276 EZ"
    assert clean_tnkb_text("n 1234 ab") == "N 1234 AB"
    assert clean_tnkb_text("II 5") == ""
    assert clean_tnkb_text("1234") == ""
    assert clean_tnkb_text("") == ""


def test_skip_when_api_key_empty():
    with patch.object(settings, "gemini_api_key", ""):
        res = verify_with_gemini_detailed(_make_jpeg_bytes(), "unknown", [], [])
        assert res is None


def test_triggers_when_verify_always_or_mismatch():
    dets = [_det("rider", 0.92), _det("with_helmet", 0.91)]
    with patch.object(settings, "gemini_verify_always", True):
        assert _needs_verification("with_helmet", [], dets) is True
    with patch.object(settings, "gemini_verify_always", False):
        assert _needs_verification("with_helmet", [], dets) is False


def test_strict_whitelist_purges_police_and_bad_spion_and_bad_ocr():
    # Simulasi YOLO menyertakan polisi berdiri di kanan + spion OpenCV nyasar + OCR 'II 5'
    yolo_dets = [
        _det("rider", 0.95, 20, 110, 320, 520),
        _det("with_helmet", 0.90, 150, 115, 230, 190),
        _det("number_plate", 0.85, 35, 330, 125, 365, plate_text="II 5"),
        _det("rider", 0.92, 1020, 50, 1210, 710),         # POLISI BERDIRI
        _det("with_helmet", 0.88, 1040, 55, 1160, 140),   # TOPI POLISI
        _det("spion", 0.72, 1000, 260, 1040, 290),        # SPION PALSU DI POLISI
    ]

    raw_audit = {
        "ignored_non_riders": ["Polisi lalu lintas berdiri kanan"],
        "motorcycles": [
            {
                "position": "kiri depan, Scoopy merah",
                "rider_box_2d": [155, 16, 720, 250],
                "occupants": [
                    {"role": "driver", "wearing_helmet": True, "headgear_desc": "helm putih", "head_box_2d": [160, 120, 260, 180]},
                    {"role": "passenger", "wearing_helmet": True, "headgear_desc": "helm hitam", "head_box_2d": [185, 175, 275, 225]},
                ],
                "mirror_boxes_2d": [[300, 60, 345, 92], [305, 160, 345, 195]],
                "visible_mirrors": 2,
                "plate_box_2d": [460, 28, 505, 98],
                "plate_text": "A 1376 SB",
            }
        ],
    }

    audit = parse_audit_json(raw_audit)
    assert audit is not None
    cleaned, plates, status, counts = reconcile_detections_with_audit(
        yolo_dets, ["II 5"], {}, audit, 1280, 720
    )

    # Semua kotak di sisi kanan (polisi/topi/spion palsu) HARUS 0!
    assert all(d.bbox.x1 < 500 for d in cleaned)
    assert sum(1 for d in cleaned if d.label == "rider") == 1
    assert sum(1 for d in cleaned if d.label == "with_helmet") == 2
    assert sum(1 for d in cleaned if d.label == "spion") == 2
    assert sum(1 for d in cleaned if d.label == "number_plate") == 1
    plate_det = next(d for d in cleaned if d.label == "number_plate")
    assert plate_det.plate_text == "A 1376 SB"
    assert plates == ["A 1376 SB"]
    assert status == "with_helmet"
    assert counts["rider_count"] == 2
    assert counts["vehicle_count"] == 1
    assert counts["helmet_count"] == 2
    assert counts["without_helmet_count"] == 0
    assert counts["is_pillion"] is True
    assert counts["pillion_count"] == 1
    assert counts["mirror_count"] == 2
    assert counts["violations_count"] == 0


def test_verify_with_gemini_detailed_end_to_end_and_fallback():
    fake_resp = MagicMock()
    fake_resp.raise_for_status.return_value = None
    fake_resp.json.return_value = {
        "candidates": [
            {
                "content": {
                    "parts": [
                        {
                            "text": json.dumps(
                                {
                                    "ignored_non_riders": ["pejalan kaki di trotoar"],
                                    "motorcycles": [
                                        {
                                            "position": "tengah",
                                            "rider_box_2d": [150, 200, 850, 600],
                                            "occupants": [
                                                {
                                                    "role": "driver",
                                                    "wearing_helmet": False,
                                                    "headgear_desc": "tanpa helm",
                                                    "head_box_2d": [180, 350, 320, 460],
                                                }
                                            ],
                                            "mirror_boxes_2d": [[340, 280, 390, 320]],
                                            "visible_mirrors": 1,
                                            "plate_box_2d": [600, 360, 660, 440],
                                            "plate_text": "B 5678 XYZ",
                                        }
                                    ],
                                }
                            )
                        }
                    ]
                }
            }
        ]
    }
    dets = [_det("rider", 0.85, 256, 108, 768, 612)]
    with patch.object(settings, "gemini_api_key", "dummy-key-test"), patch(
        "app.gemini_verifier.httpx.post",
        return_value=fake_resp,
    ):
        res = verify_with_gemini_detailed(_make_jpeg_bytes(), "unknown", [], dets)
        assert res is not None
        assert res.updated_detections is not None
        summary = _summarize_detections(
            res.updated_detections,
            res.plate_numbers,
            res.helmet_status,
            gemini_result=res,
        )
        assert summary["rider_count"] == 1
        assert summary["without_helmet_count"] == 1
        assert summary["violations_count"] == 1
        assert summary["mirror_count"] == 1
        assert summary["helmet_status"] == "without_helmet"
        assert summary["plate_number"] == "B 5678 XYZ"
        assert len(summary["riders"]) == 1


def test_legacy_parser_and_network_fallback():
    legacy = _parse_legacy_counts_payload(
        {"rider_count": 2, "with_helmet_count": 1, "without_helmet_count": 1, "mirror_count": 2},
        "unknown",
        [],
    )
    assert legacy.helmet_status == "without_helmet"
    assert legacy.counts["violations_count"] == 1

    with patch.object(settings, "gemini_api_key", "dummy-key-test"), patch(
        "app.gemini_verifier.httpx.post",
        side_effect=RuntimeError("timeout"),
    ):
        assert verify_with_gemini(_make_jpeg_bytes(), "unknown", [], [_det("rider")]) is None
