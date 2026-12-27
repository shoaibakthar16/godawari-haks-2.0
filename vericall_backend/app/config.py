import os
from dataclasses import dataclass

try:
    import torch
    DEFAULT_DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
    HAS_CUDA = torch.cuda.is_available()
except Exception:
    DEFAULT_DEVICE = "cpu"
    HAS_CUDA = False


@dataclass(frozen=True)
class Settings:
    sample_rate: int = 16000
    chunk_seconds: float = 3.0
    stride_seconds: float = 1.5
    silence_rms_threshold: float = 0.001

    device: str = os.getenv("VERICALL_DEVICE", DEFAULT_DEVICE)
    use_fp16: bool = os.getenv("VERICALL_FP16", "1" if HAS_CUDA else "0") == "1"
    enable_ml_models: bool = os.getenv("VERICALL_ENABLE_ML", "1") == "1"
    enable_aasist4: bool = os.getenv("VERICALL_ENABLE_AASIST4", "1") == "1"
    enable_smaug: bool = os.getenv("VERICALL_ENABLE_SMAUG", "1") == "1"

    # 3-Model Voice Deepfake Ensemble (Hugging Face)
    audio_models: tuple[str, ...] = (
        "MelodyMachine/Deepfake-audio-detection-V2",
        "mo-thecreator/Deepfake-audio-detection",
        "Hemgg/Deepfake-audio-detection",
    )

    # 3-Model Face & AI-Image Ensemble (verified transformers.pipeline compatible)
    face_models: tuple[str, ...] = (
        "prithivMLmods/Deep-Fake-Detector-v2-Model",
        "dima806/deepfake_vs_real_image_detection",
        "Organika/sdxl-detector",
    )

    # Faster-Whisper Speech-to-Text (large-v3-turbo on CUDA, base on CPU)
    whisper_model: str = os.getenv(
        "VERICALL_WHISPER_MODEL",
        "large-v3-turbo" if HAS_CUDA else "base",
    )
    whisper_compute_type: str = os.getenv(
        "VERICALL_WHISPER_COMPUTE",
        "float16" if HAS_CUDA else "int8",
    )
    whisper_beam_size: int = 5 if HAS_CUDA else 1

    # Video frame sampling
    max_video_frames: int = 20 if HAS_CUDA else 8

    # Risk & verdict thresholds (0-100)
    medium_threshold: int = 35
    high_threshold: int = 70
    override_prob_threshold: float = 0.85

    # Sliding-window smoother size
    smoother_window: int = 5


settings = Settings()
