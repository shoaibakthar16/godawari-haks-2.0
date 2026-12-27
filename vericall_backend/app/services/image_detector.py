"""AI-generated / deepfake image detector reusing VeriCall's 3-model ViT ensemble
plus EXIF/PNG metadata forensics and Error Level Analysis (ELA).
"""
from __future__ import annotations

import io
from typing import Any

import numpy as np
from PIL import Image, ImageChops

from app.services.face_detector import face_detector
from app.services.forensics import compute_fft_ai_score, scan_c2pa_and_provenance

AI_GENERATOR_KEYWORDS = (
    "midjourney",
    "stable diffusion",
    "automatic1111",
    "comfyui",
    "dall-e",
    "dalle",
    "firefly",
    "flux",
    "novelai",
    "invokeai",
    "leonardo",
    "ideogram",
    "imagen",
    "ai generated",
    "synthid",
)


def _check_metadata(img: Image.Image) -> list[str]:
    flags: list[str] = []
    chunks: list[str] = []

    try:
        for k, v in (img.info or {}).items():
            chunks.append(f"{k}: {v}")
    except Exception:
        pass

    try:
        exif = img.getexif()
        if exif:
            for tag_id, val in exif.items():
                chunks.append(f"{tag_id}: {val}")
    except Exception:
        pass

    blob = " ".join(chunks).lower()
    for kw in AI_GENERATOR_KEYWORDS:
        if kw in blob:
            flags.append(f"AI generator metadata tag detected: '{kw}'")
    return sorted(set(flags))


def _compute_ela_score(img_rgb: Image.Image, quality: int = 90) -> float:
    """Compute normalized JPEG Error Level Analysis score (0.0 - 1.0)."""
    try:
        buf = io.BytesIO()
        img_rgb.save(buf, format="JPEG", quality=quality)
        buf.seek(0)
        recompressed = Image.open(buf).convert("RGB")
        diff = ImageChops.difference(img_rgb, recompressed)
        arr = np.asarray(diff, dtype=np.float32)
        # Typical unedited photo mean diff is small (< 4); strong edits/splicing raise variance/mean
        mean_diff = float(np.mean(arr))
        p99 = float(np.percentile(arr, 99))
        score = min(1.0, max(0.0, (mean_diff / 18.0) * 0.5 + (p99 / 90.0) * 0.5))
        return round(score, 4)
    except Exception:
        return 0.0


def predict_image_bytes(data: bytes) -> dict[str, Any]:
    """Run metadata forensics, ELA, and the 3-model ViT ensemble on raw image bytes."""
    img = Image.open(io.BytesIO(data))
    exif_flags = sorted(set(_check_metadata(img) + scan_c2pa_and_provenance(data)))
    img_rgb = img.convert("RGB")
    ela_score = _compute_ela_score(img_rgb)
    fft_score = compute_fft_ai_score(img_rgb)

    face_detector._lazy_load()
    model_scores: dict[str, float] = {}
    smaug_score = face_detector.predict_smaug(img_rgb, crops=3)
    if smaug_score is not None:
        model_scores["abacusai/Smaug-AI-Image-Detector"] = smaug_score
    for name, clf in face_detector._pipelines:
        try:
            out = clf(img_rgb)
            score = round(face_detector._extract_fake_score(out), 4)
            model_scores[name] = score
        except Exception as exc:
            print(f"[image_detector] inference error on {name}: {exc}")
            continue

    signals: list[str] = list(exif_flags)
    if ela_score >= 0.55:
        signals.append(f"Elevated JPEG manipulation/ELA score ({int(ela_score * 100)}%)")

    if model_scores:
        values = list(model_scores.values())
        mean_fake = float(np.mean(values))
        max_fake = float(np.max(values))
        fake_votes = sum(1 for v in values if v >= 0.55)
        total = len(values)
        agreement = (
            f"{fake_votes}/{total} models flagged FAKE"
            if fake_votes >= max(1, (total // 2) + 1)
            else f"{total - fake_votes}/{total} models voted REAL"
        )
        # Balanced consensus voting: when Smaug (EmbeddingGemma-2, ~1.4-3% real FPR)
        # is loaded, trust it as primary signal to prevent noisy ViTs from falsely
        # flagging real edited/compressed photos as FAKE.
        smaug_val = model_scores.get("abacusai/Smaug-AI-Image-Detector")
        if exif_flags:
            blended = max(mean_fake, 0.88)
            verdict = "FAKE"
            signals.append("AI generator metadata tag confirmed")
        elif smaug_val is not None:
            others = [v for k, v in model_scores.items() if k != "abacusai/Smaug-AI-Image-Detector"]
            other_med = float(np.median(others)) if others else smaug_val
            blended = 0.70 * smaug_val + 0.30 * other_med
            if smaug_val >= 0.70:
                blended = max(blended, 0.75)
                verdict = "FAKE"
                signals.append(f"Smaug AI detector flagged AI-generated ({int(smaug_val * 100)}%)")
            elif smaug_val >= 0.40:
                verdict = "SUSPICIOUS"
                signals.append(f"Smaug flagged possible AI content ({int(smaug_val * 100)}%)")
            else:
                verdict = "REAL"
                blended = min(blended, 0.30)
                signals.append(f"Smaug verified natural photograph ({int((1.0 - smaug_val) * 100)}% real)")
        elif fake_votes >= max(2, (total // 2) + 1):
            blended = max(mean_fake, 0.70 * max_fake + 0.30 * mean_fake)
            verdict = "FAKE" if blended >= 0.65 else "SUSPICIOUS"
            signals.append(f"AI-generated image confirmed ({agreement})")
        elif max_fake >= 0.92:
            blended = 0.75 * max_fake + 0.25 * mean_fake
            verdict = "FAKE"
            signals.append(f"Very strong AI artifact detected ({int(max_fake * 100)}% peak)")
        elif max_fake >= 0.60:
            # Single-model disagreement: mark SUSPICIOUS instead of falsely calling real edited photos FAKE
            blended = min(0.62, 0.50 * max_fake + 0.50 * mean_fake)
            if fft_score >= 0.65:
                blended = min(0.68, blended + 0.05)
                signals.append(f"Elevated FFT high-frequency spectral artifact ({int(fft_score * 100)}%)")
            verdict = "SUSPICIOUS"
            signals.append(f"Mixed model signals — review recommended ({agreement})")
        else:
            blended = mean_fake
            verdict = "REAL"
            signals.append(f"Natural photographic characteristics ({agreement})")
        mode = "ensemble"
    else:
        blended = 0.85 if exif_flags else (ela_score * 0.5)
        agreement = "Forensics fallback (vision models not loaded)"
        mode = "forensics_fallback"
        verdict = "FAKE" if blended >= 0.70 else ("SUSPICIOUS" if blended >= 0.35 else "REAL")

    return {
        "image_fake_probability": round(min(1.0, max(0.0, blended)), 4),
        "verdict": verdict,
        "model_scores": model_scores,
        "agreement": agreement,
        "exif_flags": exif_flags,
        "ela_score": ela_score,
        "fft_score": fft_score,
        "mode": mode,
        "signals": signals,
        "width": img_rgb.width,
        "height": img_rgb.height,
    }
