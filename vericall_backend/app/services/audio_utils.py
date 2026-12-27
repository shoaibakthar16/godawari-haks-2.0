import io
import numpy as np
import soundfile as sf
from app.config import settings


def load_audio_bytes(data: bytes, target_sr: int = settings.sample_rate) -> tuple[np.ndarray, int]:
    """Decode audio bytes into a normalized 16 kHz mono float32 numpy array."""
    import os
    import subprocess
    import tempfile

    try:
        audio, sr = sf.read(io.BytesIO(data), dtype="float32", always_2d=False)
    except Exception:
        # Try librosa if installed
        try:
            import librosa
            audio, sr = librosa.load(io.BytesIO(data), sr=target_sr, mono=True)
            return normalize_audio(audio), target_sr
        except Exception:
            # Fallback: decode via ffmpeg (supports .mpeg, .mp3, .mp4, .m4a, .webm)
            with tempfile.NamedTemporaryFile(suffix=".input", delete=False) as src:
                src.write(data)
                src_path = src.name
            wav_path = src_path + ".wav"
            try:
                subprocess.run(
                    ["ffmpeg", "-y", "-i", src_path, "-ac", "1", "-ar", str(target_sr), wav_path],
                    check=True,
                    timeout=60,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                audio, sr = sf.read(wav_path, dtype="float32", always_2d=False)
                return normalize_audio(audio.astype(np.float32)), sr
            finally:
                for p in (src_path, wav_path):
                    if os.path.exists(p):
                        os.remove(p)

    if audio.ndim > 1:
        audio = np.mean(audio, axis=1)

    if sr != target_sr:
        try:
            import librosa
            audio = librosa.resample(audio, orig_sr=sr, target_sr=target_sr)
        except Exception:
            # Simple linear resampling fallback if librosa is not installed
            duration = audio.shape[0] / float(sr)
            target_len = max(1, int(round(duration * target_sr)))
            x_old = np.linspace(0.0, 1.0, num=audio.shape[0], endpoint=False)
            x_new = np.linspace(0.0, 1.0, num=target_len, endpoint=False)
            audio = np.interp(x_new, x_old, audio).astype(np.float32)
        sr = target_sr

    return normalize_audio(audio.astype(np.float32)), sr


def normalize_audio(audio: np.ndarray) -> np.ndarray:
    if audio.size == 0:
        return audio
    peak = float(np.max(np.abs(audio)))
    if peak > 1e-6:
        audio = audio / peak * 0.95
    return audio


def compute_rms(audio: np.ndarray) -> float:
    if audio.size == 0:
        return 0.0
    return float(np.sqrt(np.mean(np.square(audio))))


def is_silent(audio: np.ndarray, threshold: float = settings.silence_rms_threshold) -> bool:
    return compute_rms(audio) < threshold


def slice_windows(
    audio: np.ndarray,
    sr: int = settings.sample_rate,
    chunk_seconds: float = settings.chunk_seconds,
    stride_seconds: float = settings.stride_seconds,
) -> list[np.ndarray]:
    chunk_len = int(sr * chunk_seconds)
    stride_len = int(sr * stride_seconds)
    if audio.size <= chunk_len:
        return [audio]
    windows = []
    for start in range(0, audio.size - chunk_len + 1, stride_len):
        windows.append(audio[start : start + chunk_len])
    return windows or [audio]
