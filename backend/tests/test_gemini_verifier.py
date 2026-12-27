"""Unit test untuk verifikator hybrid Gemini Vision (6 metrik foto)."""

import json
import sys
from pathlib import Path
from unittest.mock import MagicMock, patch

BACKEND_DIR = Path(__file__).resolve().parent.parent
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from app.config import settings
from app.gemini_verifier import (
    _needs_verification,
    _parse_gemini_payload,
    verify_with_gemini,
    verify_with_gemini_detailed,
)
from app.main import _summarize_detections
from app.schemas import BoundingBox, DetectionItem


def _det(label: str, conf: float = 0.85, x1: float = 10, y1: float = 10, x2: float = 90, y2: float = 120) -> DetectionItem:
    return DetectionItem(
        label=label,
        confidence=conf,
        bbox=BoundingBox(x1=x1, y1=y1, x2=x2, y2=y2),
    )


def test_skip_when_api_key_empty():
    with patch.object(settings, "gemini_api_key", ""):
        res = verify_with_gemini_detailed(
            b"fake-jpg",
            "unknown",
            [],
            [],
        )
        assert res is None


def test_triggers_on_rider_helmet_count_mismatch():
    # Kasus seperti screenshot user: 5 pengendara vs 2 pakai helm + 1 tanpa helm
    dets = [
        _det("rider", 0.90),
        _det("rider", 0.88),
        _det("rider", 0.85),
        _det("rider", 0.82),
        _det("rider", 0.80),
        _det("with_helmet", 0.91),
        _det("with_helmet", 0.89),
        _det("without_helmet", 0.87),
    ]
    assert _needs_verification("without_helmet", [], dets) is True


def test_does_not_trigger_when_all_confident_and_consistent():
    dets = [
        _det("rider", 0.92),
        _det("with_helmet", 0.91),
    ]
    with patch.object(settings, "gemini_verify_always", False):
        assert _needs_verification("with_helmet", [], dets) is False


def test_parse_gemini_payload_sanitizes_and_computes_all_6_metrics():
    parsed = {
        "rider_count": 3,
        "with_helmet_count": 2,
        "without_helmet_count": 1,
        "vehicle_count": 2,
        "is_pillion": True,
        "pillion_count": 1,
        "mirror_count": 4,
        "violation_count": 0,  # sengaja 0 -> harus dikoreksi minimal = without_helmet_count (1)
        "helmet_status": "with_helmet",  # sengaja inkonsisten -> harus dikoreksi ke without_helmet
        "plate_text": "n 1234 ab",
    }
    res = _parse_gemini_payload(parsed, "unknown", [])
    assert res.helmet_status == "without_helmet"
    assert res.plate_numbers == ["N 1234 AB"]
    assert res.counts == {
        "rider_count": 3,
        "vehicle_count": 2,
        "helmet_count": 2,
        "without_helmet_count": 1,
        "is_pillion": True,
        "pillion_count": 1,
        "mirror_count": 4,
        "mirror_status": "Lengkap (4 Spion)",
        "violations_count": 1,
    }


def test_verify_with_gemini_detailed_and_summarize_override():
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
                                    "rider_count": 4,
                                    "with_helmet_count": 3,
                                    "without_helmet_count": 1,
                                    "vehicle_count": 3,
                                    "is_pillion": True,
                                    "pillion_count": 1,
                                    "mirror_count": 5,
                                    "violation_count": 1,
                                    "helmet_status": "without_helmet",
                                    "plate_text": "B 5678 XYZ",
                                }
                            )
                        }
                    ]
                }
            }
        ]
    }
    dets = [_det("rider", 0.85), _det("with_helmet", 0.52)]
    with patch.object(settings, "gemini_api_key", "dummy-key-test"), patch(
        "app.gemini_verifier.httpx.post",
        return_value=fake_resp,
    ):
        res = verify_with_gemini_detailed(b"jpeg", "with_helmet", [], dets)
        assert res is not None
        summary = _summarize_detections(
            dets,
            res.plate_numbers,
            res.helmet_status,
            gemini_result=res,
        )
        assert summary["rider_count"] == 4
        assert summary["helmet_count"] == 3
        assert summary["without_helmet_count"] == 1
        assert summary["is_pillion"] is True
        assert summary["pillion_count"] == 1
        assert summary["mirror_count"] == 5
        assert summary["mirror_status"] == "Tidak Lengkap (5 Spion)"
        assert summary["violations_count"] == 1
        assert summary["helmet_status"] == "without_helmet"
        assert summary["plate_number"] == "B 5678 XYZ"


def test_verify_with_gemini_fallback_on_network_error():
    dets = [_det("rider", 0.85)]
    with patch.object(settings, "gemini_api_key", "dummy-key-test"), patch(
        "app.gemini_verifier.httpx.post",
        side_effect=RuntimeError("timeout"),
    ):
        assert verify_with_gemini(b"jpeg", "unknown", [], dets) is None
