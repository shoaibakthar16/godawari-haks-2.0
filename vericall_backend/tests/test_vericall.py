import io
import os
import numpy as np
import soundfile as sf
from fastapi.testclient import TestClient

os.environ["VERICALL_ENABLE_ML"] = "0"

from app.main import app  # noqa: E402
from app.services.risk_fusion import SlidingWindowSmoother, fuse_risk  # noqa: E402
from app.services.scam_analyzer import analyze_scam_text  # noqa: E402

client = TestClient(app)


def test_health():
    res = client.get("/health")
    assert res.status_code == 200
    assert res.json()["status"] == "ok"


def test_scam_analyzer_flags_otp_and_urgency():
    res = analyze_scam_text("Urgent! Your account blocked. Share the OTP immediately via eSewa.")
    assert res["scam_probability"] >= 0.7
    assert "otp" in res["matched_phrases"]
    assert "urgent" in res["matched_phrases"]


def test_scam_analyzer_clean_message():
    res = analyze_scam_text("Hey, are we still meeting for coffee at 5 pm?")
    assert res["scam_probability"] == 0.0
    assert res["matched_phrases"] == []


def test_risk_fusion_override_high():
    verdict = fuse_risk(voice_fake_prob=0.92, scam_prob=0.0)
    assert verdict["risk_level"] == "HIGH"
    assert verdict["risk_score"] >= 75


def test_risk_fusion_multimodal_low():
    verdict = fuse_risk(voice_fake_prob=0.1, face_fake_prob=0.12, scam_prob=0.0)
    assert verdict["risk_level"] == "LOW"
    assert verdict["risk_score"] < 35


def test_sliding_window_smoother():
    s = SlidingWindowSmoother(maxlen=3)
    assert s.push_voice(0.1) == 0.1
    assert abs(s.push_voice(0.9) - 0.5) < 1e-6
    assert s.push_voice(0.2) == 0.2


def test_analyze_audio_endpoint():
    sr = 16000
    t = np.linspace(0, 1.0, sr, endpoint=False)
    tone = (0.3 * np.sin(2 * np.pi * 440 * t)).astype(np.float32)
    buf = io.BytesIO()
    sf.write(buf, tone, sr, format="WAV")
    buf.seek(0)
    res = client.post("/analyze", files={"file": ("test.wav", buf.read(), "audio/wav")})
    assert res.status_code == 200
    data = res.json()
    assert "risk_score" in data
    assert data["risk_level"] in ("LOW", "MEDIUM", "HIGH")


def test_risk_fusion_voice_unavailable_keeps_face_signal():
    verdict = fuse_risk(
        voice_fake_prob=0.0,
        scam_prob=0.0,
        face_fake_prob=0.77,
        voice_available=False,
        face_agreement="2/3 face models flagged FAKE",
        face_model_scores={"m1": 0.77, "m2": 1.0, "m3": 0.0},
    )
    assert verdict["voice_verdict"] == "UNAVAILABLE"
    assert verdict["face_verdict"] == "FAKE"
    assert verdict["risk_level"] == "HIGH"
    assert verdict["face_agreement"] == "2/3 face models flagged FAKE"
    assert len(verdict["face_model_scores"]) == 3


def test_risk_fusion_separates_voice_and_face_agreements():
    verdict = fuse_risk(
        voice_fake_prob=0.01,
        scam_prob=0.0,
        face_fake_prob=0.77,
        voice_available=True,
        voice_agreement="3/3 models voted REAL",
        face_agreement="2/3 face models flagged FAKE",
        voice_model_scores={"a1": 0.0, "a2": 0.0, "a3": 0.08},
        face_model_scores={"f1": 0.77, "f2": 1.0, "f3": 0.0},
    )
    assert verdict["voice_verdict"] == "REAL"
    assert verdict["face_verdict"] == "FAKE"
    assert verdict["voice_agreement"] == "3/3 models voted REAL"
    assert verdict["face_agreement"] == "2/3 face models flagged FAKE"
    assert verdict["risk_score"] >= 72
    assert verdict["risk_level"] == "HIGH"


def test_forensics_c2pa_and_provenance():
    from app.services.forensics import scan_c2pa_and_provenance

    assert scan_c2pa_and_provenance(b"plain photo bytes") == []
    # Generic C2PA without AI action should NOT trigger a false positive
    assert scan_c2pa_and_provenance(b"jumb c2pa Leica camera capture") == []
    # Explicit AI C2PA marker must flag
    flags = scan_c2pa_and_provenance(b"jumb c2pa trainedAlgorithmicMedia")
    assert any("trainedAlgorithmicMedia" in f for f in flags)
    # Explicit SynthID marker must flag
    flags2 = scan_c2pa_and_provenance(b"meta SynthID watermark header")
    assert any("SynthID" in f for f in flags2)


def test_forensics_fft_and_prosody():
    from PIL import Image
    from app.services.forensics import compute_audio_prosody_signals, compute_fft_ai_score

    arr = np.random.randint(0, 255, (128, 128, 3), dtype=np.uint8)
    score = compute_fft_ai_score(Image.fromarray(arr))
    assert 0.0 <= score <= 1.0

    sr = 16000
    t = np.linspace(0, 0.8, int(sr * 0.8), endpoint=False)
    # Pure sine wave has flat energy envelope + exact-zero silence gaps
    speech = (0.4 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
    silence = np.zeros(int(sr * 0.4), dtype=np.float32)
    audio = np.concatenate([speech, silence, speech])
    boost, reasons = compute_audio_prosody_signals(audio, sr=sr)
    assert 0.0 < boost <= 0.06
    assert reasons

    # Natural speech-like modulated envelope + VoIP zero-silence should NOT boost
    mod = (0.2 + 0.8 * np.abs(np.sin(2 * np.pi * 3.5 * t))).astype(np.float32)
    real_speech = (mod * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
    real_audio = np.concatenate([real_speech, silence, real_speech])
    real_boost, real_reasons = compute_audio_prosody_signals(real_audio, sr=sr)
    assert real_boost == 0.0
    assert real_reasons == []
