"""Unit test untuk Set-of-Mark Gemini Box Auditor & Verifikator Hybrid."""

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
    parse_audit_json,
    reconcile_detections_with_audit,
    render_som_image,
)
from app.gemini_verifier import (
    _needs_verification,
    _parse_legacy_counts_payload,
    verify_with_gemini,
    verify_with_gemini_detailed,
)
from app.main import _summarize_detections
from app.schemas import BoundingBox, DetectionItem


def _make_jpeg_bytes(w: int = 640, h: int = 400) -> bytes:
    img = np.full((h, w, 3), 180, dtype=np.uint8)
    ok, buf = cv2.imencode(".jpg", img)
    assert ok
    return buf.tobytes()


def _det(label: str, conf: float = 0.85, x1: float = 10, y1: float = 10, x2: float = 90, y2: float = 120) -> DetectionItem:
    return DetectionItem(
        label=label,
        confidence=conf,
        bbox=BoundingBox(x1=x1, y1=y1, x2=x2, y2=y2),
    )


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

    mismatch = [_det("rider", 0.90), _det("rider", 0.88), _det("with_helmet", 0.91)]
    with patch.object(settings, "gemini_verify_always", False):
        assert _needs_verification("with_helmet", [], mismatch) is True


def test_som_reconcile_purges_standing_police_and_flips_wrong_helmet():
    # Simulasi Foto 1/2:
    # - Rider #1 (kiri, valid pakai helm)
    # - Rider #2 (tengah, YOLO salah label without_helmet padahal pakai helm)
    # - Rider #3 (kanan, POLISI BERDIRI pakai pet -> YOLO salah deteksi rider + with_helmet + spion!)
    dets = [
        _det("rider", 0.95, 20, 80, 180, 320),          # #1
        _det("with_helmet", 0.90, 70, 85, 130, 140),    # #2
        _det("rider", 0.89, 220, 80, 360, 320),         # #3
        _det("without_helmet", 0.78, 270, 85, 320, 135),# #4 (salah -> flip ke with_helmet)
        _det("rider", 0.91, 480, 40, 620, 390),         # #5 (POLISI BERDIRI -> reject!)
        _det("with_helmet", 0.82, 510, 45, 580, 110),   # #6 (topi polisi -> ikut terhapus!)
        _det("spion", 0.70, 500, 160, 520, 180),        # spion di dalam kotak polisi -> ikut terhapus!
    ]
    som_bytes, id_map, legend, w, h = render_som_image(_make_jpeg_bytes(640, 400), dets)
    assert som_bytes is not None
    assert len(id_map) == 6
    assert "#5: label=rider" in legend

    raw_audit = {
        "ignored_non_riders": ["Polisi lalu lintas berdiri di sisi kanan memakai topi pet"],
        "motorcycles": [
            {
                "position": "kiri",
                "rider_box_2d": [200, 31, 800, 281],
                "occupants": [
                    {"role": "driver", "wearing_helmet": True, "headgear_desc": "helm putih", "head_box_2d": [212, 109, 350, 203]}
                ],
                "visible_mirrors": 2,
                "plate_text": "N 1234 AB",
            },
            {
                "position": "tengah",
                "rider_box_2d": [200, 343, 800, 562],
                "occupants": [
                    {"role": "driver", "wearing_helmet": True, "headgear_desc": "helm hitam", "head_box_2d": [212, 421, 337, 500]}
                ],
                "visible_mirrors": 2,
                "plate_text": "",
            },
        ],
        "box_audits": [
            {"id": 1, "verdict": "keep", "reason": "pengendara valid"},
            {"id": 2, "verdict": "keep", "reason": "helm valid"},
            {"id": 3, "verdict": "keep", "reason": "pengendara valid"},
            {"id": 4, "verdict": "flip_to_with_helmet", "reason": "memakai helm hitam"},
            {"id": 5, "verdict": "reject", "reason": "polisi berdiri"},
            {"id": 6, "verdict": "reject", "reason": "topi polisi bukan helm"},
        ],
        "plate_text": "N 1234 AB",
    }

    audit = parse_audit_json(raw_audit)
    assert audit is not None
    cleaned, plates, status, counts = reconcile_detections_with_audit(
        dets, [], id_map, audit, w, h
    )

    # Polisi + topi polisi + spion di tubuh polisi HARUS hilang 100%!
    assert all(d.bbox.x1 < 450 for d in cleaned)
    assert sum(1 for d in cleaned if d.label == "rider") == 2
    assert sum(1 for d in cleaned if d.label == "with_helmet") == 2
    assert sum(1 for d in cleaned if d.label == "without_helmet") == 0
    assert status == "with_helmet"
    assert plates == ["N 1234 AB"]
    assert counts["rider_count"] == 2
    assert counts["vehicle_count"] == 2
    assert counts["helmet_count"] == 2
    assert counts["without_helmet_count"] == 0
    assert counts["mirror_count"] == 4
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
                                            "visible_mirrors": 1,
                                            "plate_text": "B 5678 XYZ",
                                        }
                                    ],
                                    "box_audits": [],
                                }
                            )
                        }
                    ]
                }
            }
        ]
    }
    dets = [_det("rider", 0.85, 128, 60, 384, 340)]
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
