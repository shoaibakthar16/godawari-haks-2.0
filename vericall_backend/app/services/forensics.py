"""Lightweight CPU-only forensic signals for VeriCall (zero extra GPU cost).

Provides:
1. C2PA / JUMBF / XMP / SynthID AI-provenance byte scanning (images & videos)
2. 2D FFT high-frequency spectral artifact scoring (images)
3. Acoustic prosody & exact-zero digital-silence scoring (audio)
"""
from __future__ import annotations

import numpy as np
from PIL import Image

# Only flag *explicit* AI-generation markers — never generic camera C2PA
# (to avoid false positives on real Pixel/Leica/Sony/Adobe-edited photos).
AI_PROVENANCE_MARKERS: tuple[tuple[bytes, str], ...] = (
    (b"trainedalgorithmicmedia", "C2PA trainedAlgorithmicMedia"),
    (b"compositewithTrainedalgorithmicmedia".lower(), "C2PA composite AI media"),
    (b"synthid", "Google SynthID"),
    (b"google generative ai", "Google Generative AI"),
    (b"made with google ai", "Google AI"),
    (b"midjourney", "Midjourney"),
    (b"stable diffusion", "Stable Diffusion"),
    (b"automatic1111", "Automatic1111"),
    (b"comfyui", "ComfyUI"),
    (b"dall-e", "DALL-E"),
    (b"adobe firefly", "Adobe Firefly"),
    (b"openai.sora", "OpenAI Sora"),
    (b"google.imagen", "Google Imagen"),
    (b"google.veo", "Google Veo"),
    (b"ideogram", "Ideogram"),
    (b"leonardo.ai", "Leonardo AI"),
)


def scan_c2pa_and_provenance(data: bytes, edge_bytes: int = 2 * 1024 * 1024) -> list[str]:
    """Scan raw image/video bytes for explicit AI-generation provenance tags.

    For large videos, scans the first 2 MB and last 2 MB where MP4/MOV/JPEG/PNG
    metadata atoms (XMP, JUMBF/C2PA, udta, meta) are stored.
    """
    if not data:
        return []
    if len(data) <= edge_bytes * 2:
        sample = data.lower()
    else:
        sample = (data[:edge_bytes] + b"\x00" + data[-edge_bytes:]).lower()

    has_c2pa_container = b"c2pa" in sample or b"jumb" in sample
    flags: list[str] = []
    for needle, label in AI_PROVENANCE_MARKERS:
        if needle in sample:
            if label.startswith("C2PA ") and not has_c2pa_container:
                continue
            flags.append(f"AI provenance marker detected: {label}")
    return sorted(set(flags))


def compute_fft_ai_score(img_rgb: Image.Image) -> float:
    """Estimate diffusion/GAN high-frequency spectral anomaly (0.0 - 1.0).

    Used ONLY as a supporting tie-breaker, never as a solo FAKE trigger.
    """
    try:
        gray = np.asarray(img_rgb.convert("L").resize((256, 256)), dtype=np.float32)
        if gray.size == 0:
            return 0.0
        gray = gray - float(np.mean(gray))
        fft_mag = np.abs(np.fft.fftshift(np.fft.fft2(gray)))
        log_mag = np.log1p(fft_mag)

        h, w = log_mag.shape
        cy, cx = h // 2, w // 2
        yy, xx = np.ogrid[:h, :w]
        dist = np.sqrt((yy - cy) ** 2 + (xx - cx) ** 2)

        mid_mask = (dist >= 20) & (dist < 64)
        high_mask = dist >= 80
        mid_energy = float(np.mean(log_mag[mid_mask])) if np.any(mid_mask) else 1.0
        high_energy = float(np.mean(log_mag[high_mask])) if np.any(high_mask) else 0.0
        ratio = high_energy / max(mid_energy, 1e-6)

        # Typical natural compressed photos fall around 0.55 - 0.80; strong
        # upsampler/checkerboard artifacts push ratio higher.
        score = (ratio - 0.72) / 0.28
        return round(float(min(1.0, max(0.0, score))), 4)
    except Exception:
        return 0.0


def compute_audio_prosody_signals(audio: np.ndarray, sr: int = 16000) -> tuple[float, list[str]]:
    """Return a small supporting TTS-indicator boost (0.0 - 0.18) and reasons."""
    if audio.size < int(sr * 0.5):
        return 0.0, []

    hop = max(160, int(sr * 0.02))  # 20 ms windows
    n_frames = audio.size // hop
    if n_frames < 10:
        return 0.0, []

    framed = audio[: n_frames * hop].reshape(n_frames, hop)
    rms = np.sqrt(np.mean(np.square(framed), axis=1))
    peak = float(np.max(rms)) if rms.size else 0.0
    if peak < 1e-5:
        return 0.0, []

    boost = 0.0
    reasons: list[str] = []

    # Real VoIP calls (Zoom/Meet/WhatsApp) use noise gates that create exact-zero
    # silence between sentences. Only add a small supporting boost (+0.06 max)
    # when BOTH extreme digital silence AND an unnaturally flat energy envelope appear.
    exact_zero_ratio = float(np.mean(rms < 1e-6))
    has_zero_gaps = 0.15 <= exact_zero_ratio <= 0.75

    active = rms[rms > peak * 0.12]
    is_flat_env = False
    if active.size >= 8:
        cv = float(np.std(active) / max(float(np.mean(active)), 1e-6))
        is_flat_env = cv < 0.22

    if has_zero_gaps and is_flat_env:
        boost = 0.06
        reasons.append("Exact-zero digital silence combined with flat speech envelope (supporting TTS cue)")

    return round(boost, 4), reasons
