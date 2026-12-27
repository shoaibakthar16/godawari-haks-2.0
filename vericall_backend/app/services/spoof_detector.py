from typing import Any
import numpy as np
from app.config import settings
from app.services.forensics import compute_audio_prosody_signals


def _agreement_summary(model_scores: dict[str, float], threshold: float = 0.55) -> tuple[str, str]:
    if not model_scores:
        return "0/0 models", "UNKNOWN"
    fake_votes = sum(1 for v in model_scores.values() if v >= threshold)
    total = len(model_scores)
    if fake_votes >= max(1, (total // 2) + 1):
        verdict = "FAKE" if (sum(model_scores.values()) / total) >= 0.65 else "SUSPICIOUS"
        return f"{fake_votes}/{total} models flagged FAKE", verdict
    real_votes = total - fake_votes
    return f"{real_votes}/{total} models voted REAL", "REAL"


class SpoofDetector:
    """3-model Hugging Face deepfake audio ensemble with FP16 CUDA & acoustic fallback."""

    def __init__(self) -> None:
        self._pipelines: list[tuple[str, Any]] = []
        self._aasist4: Any = None
        self._loaded = False

    def _load_aasist4(self) -> None:
        if not settings.enable_aasist4:
            return
        try:
            import sys
            from huggingface_hub import snapshot_download

            repo_dir = snapshot_download("lab260/AASIST4")
            if repo_dir not in sys.path:
                sys.path.insert(0, repo_dir)
            from model import AASIST4  # type: ignore

            device = "cuda" if settings.device == "cuda" else "cpu"
            self._aasist4 = AASIST4.from_pretrained(repo_dir).eval().to(device)
            print(f"[spoof_detector] Loaded lab260/AASIST4 on {device} (threshold={self._aasist4.threshold})")
        except Exception as exc:
            print(f"[spoof_detector] Failed to load lab260/AASIST4: {exc}")
            self._aasist4 = None

    def _score_aasist4(self, audio: np.ndarray, sr: int) -> float | None:
        if self._aasist4 is None:
            return None
        import os
        import tempfile
        import soundfile as sf

        tmp_path = None
        try:
            with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
                tmp_path = tmp.name
            sf.write(tmp_path, audio.astype(np.float32), sr, format="WAV")
            logits = self._aasist4.score([tmp_path], window="all", batch_size=1)
            logit = float(logits[0])
            thr = float(getattr(self._aasist4, "threshold", 0.0))
            # AASIST4 returns bona fide logit (higher = MORE genuine).
            # Convert to fake probability centered at model.threshold.
            fake_prob = float(1.0 / (1.0 + np.exp(np.clip(logit - thr, -20.0, 20.0))))
            print(f"[spoof_detector] lab260/AASIST4: logit={logit:.4f} thr={thr:.4f} -> fake_score={fake_prob:.4f}")
            return round(fake_prob, 4)
        except Exception as exc:
            print(f"[spoof_detector] lab260/AASIST4 inference error: {exc}")
            return None
        finally:
            if tmp_path and os.path.exists(tmp_path):
                try:
                    os.remove(tmp_path)
                except OSError:
                    pass

    def _lazy_load(self) -> None:
        if self._loaded:
            return
        self._loaded = True
        if not settings.enable_ml_models:
            return
        try:
            import torch
            from transformers import pipeline

            device_idx = 0 if settings.device == "cuda" else -1
            dtype = torch.float16 if (settings.device == "cuda" and settings.use_fp16) else torch.float32
            for model_id in settings.audio_models:
                try:
                    clf = pipeline(
                        "audio-classification",
                        model=model_id,
                        device=device_idx,
                        dtype=dtype,
                    )
                    self._pipelines.append((model_id, clf))
                except Exception as exc:
                    print(f"[spoof_detector] Failed to load {model_id}: {exc}")
                    continue
        except Exception as exc:
            print(f"[spoof_detector] Initialization error: {exc}")
            self._pipelines = []
        self._load_aasist4()

    @property
    def loaded_models(self) -> list[str]:
        names = [name for name, _ in self._pipelines]
        if self._aasist4 is not None:
            names.insert(0, "lab260/AASIST4")
        return names

    def _extract_fake_score(self, outputs: list[dict[str, Any]]) -> float:
        fake_labels = ("fake", "spoof", "synthetic", "ai", "generated", "deepfake", "label_1")
        for item in outputs:
            label = str(item.get("label", "")).lower()
            if any(k in label for k in fake_labels):
                return float(item.get("score", 0.0))
        for item in outputs:
            label = str(item.get("label", "")).lower()
            if any(k in label for k in ("real", "bonafide", "human", "label_0")):
                return float(1.0 - item.get("score", 0.0))
        return 0.5

    def _heuristic_score(self, audio: np.ndarray) -> tuple[float, list[str]]:
        if audio.size < 400:
            return 0.0, []
        zcr = np.abs(np.diff(np.sign(audio))).mean()
        spectrum = np.abs(np.fft.rfft(audio))
        eps = 1e-10
        geo_mean = np.exp(np.mean(np.log(spectrum + eps)))
        arith_mean = np.mean(spectrum) + eps
        spectral_flatness = float(geo_mean / arith_mean)

        score = 0.0
        signals = []
        if spectral_flatness > 0.35:
            score += 0.35
            signals.append("Unusually flat spectral profile (heuristic)")
        if zcr < 0.015 or zcr > 0.25:
            score += 0.25
            signals.append("Abnormal zero-crossing rate (heuristic)")
        return min(1.0, score), signals

    def predict(self, audio: np.ndarray, sr: int = settings.sample_rate) -> dict[str, Any]:
        self._lazy_load()
        if not self._pipelines and self._aasist4 is None:
            h_score, signals = self._heuristic_score(audio)
            return {
                "fake_probability": round(h_score, 4),
                "confidence": 0.45,
                "mode": "heuristic_fallback",
                "models": [],
                "model_scores": {},
                "agreement": "Heuristic fallback (install torch/transformers for AI ensemble)",
                "verdict": "SUSPICIOUS" if h_score >= 0.35 else "REAL",
                "signals": signals,
            }

        model_scores: dict[str, float] = {}
        aasist_score = self._score_aasist4(audio, sr=sr)
        if aasist_score is not None:
            model_scores["lab260/AASIST4"] = aasist_score
        for name, clf in self._pipelines:
            try:
                out = clf({"array": audio, "sampling_rate": sr})
                score = round(self._extract_fake_score(out), 4)
                model_scores[name] = score
                print(f"[spoof_detector] {name}: raw={out} -> fake_score={score}")
            except Exception as exc:
                print(f"[spoof_detector] inference error on {name}: {exc}")
                continue

        if not model_scores:
            h_score, signals = self._heuristic_score(audio)
            return {
                "fake_probability": round(h_score, 4),
                "confidence": 0.45,
                "mode": "heuristic_fallback",
                "models": [],
                "model_scores": {},
                "agreement": "Heuristic fallback (model inference failed)",
                "verdict": "SUSPICIOUS" if h_score >= 0.35 else "REAL",
                "signals": signals,
            }

        values = list(model_scores.values())
        mean_fake = float(np.mean(values))
        median_fake = float(np.median(values))
        max_fake = float(np.max(values))
        fake_votes = sum(1 for v in values if v >= 0.55)
        # Consensus-first blend: prevents 1 noisy/fooled audio model from marking
        # a real compressed VoIP call as FAKE, while still catching real TTS when
        # >= 2 models agree or 1 model is strongly confident (>= 0.90) with support.
        # AASIST4 (W2V-BERT 2.0 + 8-branch graph attention) is dramatically stronger
        # than legacy Wav2Vec2 models on modern TTS (ElevenLabs/Veo/Flow). Give it
        # primary weight when loaded so fooled legacy models can't bury it.
        if "lab260/AASIST4" in model_scores:
            a_score = model_scores["lab260/AASIST4"]
            legacy = [v for k, v in model_scores.items() if k != "lab260/AASIST4"]
            legacy_med = float(np.median(legacy)) if legacy else a_score
            avg_fake = 0.72 * a_score + 0.28 * legacy_med
            if a_score >= 0.85:
                avg_fake = max(avg_fake, 0.78)
        elif fake_votes >= max(2, (len(values) // 2) + 1):
            avg_fake = max(median_fake, 0.60 * max_fake + 0.40 * mean_fake)
        elif max_fake >= 0.90 and mean_fake >= 0.45:
            avg_fake = 0.50 * max_fake + 0.50 * mean_fake
        else:
            avg_fake = median_fake

        # Consensus boost when all loaded models strongly agree
        if len(values) >= 2 and all(v >= 0.75 for v in values):
            avg_fake = min(0.99, avg_fake + 0.06)
        elif len(values) >= 2 and all(v <= 0.25 for v in values):
            avg_fake = max(0.01, avg_fake - 0.06)

        prosody_boost, prosody_reasons = compute_audio_prosody_signals(audio, sr=sr)
        # Apply prosody boost only when at least 1 model is suspicious (>= 0.45)
        if prosody_boost > 0 and max_fake >= 0.45:
            avg_fake = min(0.99, avg_fake + prosody_boost)

        agreement, verdict = _agreement_summary(model_scores)
        if avg_fake >= 0.65:
            verdict = "FAKE"
        elif avg_fake >= 0.35 and verdict == "REAL":
            verdict = "SUSPICIOUS"

        signals = []
        if avg_fake >= 0.65:
            signals.append(f"Synthetic/vocoder voice artifacts detected ({agreement})")
        elif avg_fake >= 0.35:
            signals.append(f"Suspicious voice-clone indicators / model disagreement ({agreement})")
        else:
            signals.append(f"Natural human voice characteristics ({agreement})")
        if prosody_boost > 0 and max_fake >= 0.45:
            signals.extend(prosody_reasons)

        return {
            "fake_probability": round(avg_fake, 4),
            "confidence": round(min(0.99, 0.78 + 0.07 * len(model_scores)), 4),
            "mode": "ensemble",
            "models": list(model_scores.keys()),
            "model_scores": model_scores,
            "agreement": agreement,
            "verdict": verdict,
            "signals": signals,
        }


spoof_detector = SpoofDetector()
