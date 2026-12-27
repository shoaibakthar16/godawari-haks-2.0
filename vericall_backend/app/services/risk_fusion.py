from collections import deque
from statistics import median
from typing import Any
from app.config import settings


class SlidingWindowSmoother:
    """Keeps a rolling median over recent chunks to suppress single-chunk noise."""

    def __init__(self, maxlen: int = settings.smoother_window) -> None:
        self._voice: deque[float] = deque(maxlen=maxlen)
        self._face: deque[float] = deque(maxlen=maxlen)

    def push_voice(self, prob: float) -> float:
        self._voice.append(prob)
        return float(median(self._voice))

    def push_face(self, prob: float) -> float:
        self._face.append(prob)
        return float(median(self._face))

    def reset(self) -> None:
        self._voice.clear()
        self._face.clear()


def fuse_risk(
    voice_fake_prob: float,
    scam_prob: float,
    face_fake_prob: float | None = None,
    voice_signals: list[str] | None = None,
    face_signals: list[str] | None = None,
    matched_phrases: list[str] | None = None,
    transcript: str = "",
    model_scores: dict[str, float] | None = None,
    agreement: str = "",
    audio_mode: str = "ensemble",
    voice_available: bool = True,
    voice_agreement: str = "",
    face_agreement: str = "",
    voice_model_scores: dict[str, float] | None = None,
    face_model_scores: dict[str, float] | None = None,
) -> dict[str, Any]:
    """Fuse Voice, optional Face, and Scam Intent probabilities into a calibrated verdict."""
    voice_fake_prob = max(0.0, min(1.0, voice_fake_prob))
    scam_prob = max(0.0, min(1.0, scam_prob))

    if face_fake_prob is not None:
        face_fake_prob = max(0.0, min(1.0, face_fake_prob))
        if not voice_available:
            weighted = 0.75 * face_fake_prob + 0.25 * scam_prob
            extreme = max(face_fake_prob, scam_prob) > settings.override_prob_threshold
        else:
            weighted = 0.40 * voice_fake_prob + 0.35 * face_fake_prob + 0.25 * scam_prob
            extreme = max(voice_fake_prob, face_fake_prob, scam_prob) > settings.override_prob_threshold
    else:
        weighted = 0.60 * voice_fake_prob + 0.40 * scam_prob
        extreme = max(voice_fake_prob, scam_prob) > settings.override_prob_threshold

    risk_score = int(round(min(100.0, weighted * 100.0)))
    if extreme:
        risk_score = max(risk_score, 75)
    # Never return REAL when either Voice OR Face is independently flagged FAKE (>= 0.70)
    media_escalated = False
    if (voice_available and voice_fake_prob >= 0.70) or (face_fake_prob is not None and face_fake_prob >= 0.70):
        if risk_score < 72:
            risk_score = 72
            media_escalated = True
    # Escalate obvious scam scripts (e.g., bank OTP urgency) even if modern TTS fools older audio models
    scam_escalated = False
    if scam_prob >= 0.65 and risk_score < 72:
        risk_score = 72
        scam_escalated = True

    if risk_score >= settings.high_threshold:
        risk_level = "HIGH"
        verdict = "FAKE"
        confidence_percent = max(
            risk_score,
            int(round(max(voice_fake_prob if voice_available else 0.0, face_fake_prob or 0.0, scam_prob) * 100)),
        )
    elif risk_score >= settings.medium_threshold:
        risk_level = "MEDIUM"
        verdict = "SUSPICIOUS"
        confidence_percent = max(risk_score, 50)
    else:
        risk_level = "LOW"
        verdict = "REAL"
        confidence_percent = max(55, 100 - risk_score)

    reasons: list[str] = []
    if voice_signals:
        reasons.extend(voice_signals)
    elif voice_available and voice_fake_prob >= 0.7:
        reasons.append(f"High synthetic voice probability ({int(voice_fake_prob * 100)}%)")

    if face_signals:
        reasons.extend(face_signals)
    elif face_fake_prob is not None and face_fake_prob >= 0.7:
        reasons.append(f"High deepfake face probability ({int(face_fake_prob * 100)}%)")

    if matched_phrases:
        shown = ", ".join(f"'{p}'" for p in matched_phrases[:5])
        reasons.append(f"Scam phrases detected: {shown}")

    if scam_escalated:
        reasons.append("Escalated to HIGH RISK due to high-confidence scam script (bank/OTP urgency)")

    if media_escalated and face_fake_prob is not None and face_fake_prob >= 0.70 and voice_available and voice_fake_prob < 0.35:
        reasons.append("Face flagged FAKE — native AI video audio (e.g., Veo/Flow) may bypass older voice detectors")

    if not reasons:
        reasons.append("No strong deepfake or scam indicators detected")

    def _label(prob: float) -> str:
        if prob >= 0.70:
            return "FAKE"
        if prob >= 0.35:
            return "SUSPICIOUS"
        return "REAL"

    return {
        "risk_score": risk_score,
        "risk_level": risk_level,
        "verdict": verdict,
        "voice_verdict": _label(voice_fake_prob) if voice_available else "UNAVAILABLE",
        "face_verdict": _label(face_fake_prob) if face_fake_prob is not None else "UNAVAILABLE",
        "confidence_percent": min(99, confidence_percent),
        "voice_fake_probability": round(voice_fake_prob, 4),
        "face_fake_probability": round(face_fake_prob, 4) if face_fake_prob is not None else None,
        "scam_probability": round(scam_prob, 4),
        "transcript": transcript,
        "matched_phrases": matched_phrases or [],
        "reasons": reasons,
        "model_scores": model_scores or {},
        "voice_model_scores": voice_model_scores if voice_model_scores is not None else (model_scores or {} if face_fake_prob is None else {}),
        "face_model_scores": face_model_scores if face_model_scores is not None else {},
        "agreement": agreement or voice_agreement or face_agreement,
        "voice_agreement": voice_agreement or (agreement if face_fake_prob is None else ""),
        "face_agreement": face_agreement,
        "audio_mode": audio_mode,
    }
