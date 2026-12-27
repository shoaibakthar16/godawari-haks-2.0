from typing import Any
import numpy as np
from app.config import settings


class Transcriber:
    """Speech-to-text using faster-whisper (large-v3-turbo FP16 on CUDA, base int8 on CPU)."""

    def __init__(self) -> None:
        self._model: Any = None
        self._loaded = False

    def _lazy_load(self) -> None:
        if self._loaded:
            return
        self._loaded = True
        if not settings.enable_ml_models:
            return
        try:
            from faster_whisper import WhisperModel
            self._model = WhisperModel(
                settings.whisper_model,
                device=settings.device,
                compute_type=settings.whisper_compute_type,
            )
        except Exception as exc:
            print(f"[transcriber] Failed to load whisper model '{settings.whisper_model}': {exc}")
            self._model = None

    @property
    def is_ready(self) -> bool:
        return self._model is not None

    def transcribe(self, audio: np.ndarray) -> dict[str, Any]:
        self._lazy_load()
        if self._model is None or audio.size == 0:
            return {"text": "", "language": "unknown", "available": False}
        try:
            segments, info = self._model.transcribe(
                audio,
                beam_size=settings.whisper_beam_size,
                vad_filter=True,
            )
            text = " ".join(seg.text.strip() for seg in segments).strip()
            return {
                "text": text,
                "language": getattr(info, "language", "en"),
                "available": True,
            }
        except Exception as exc:
            print(f"[transcriber] Transcription error: {exc}")
            return {"text": "", "language": "unknown", "available": False}


transcriber = Transcriber()
