"""Diagnostic script to inspect raw id2label and scores from all 3 audio models."""
from __future__ import annotations

import sys
from pathlib import Path

from app.config import settings
from app.services.audio_utils import load_audio_bytes


def audit(file_path: str) -> None:
    path = Path(file_path)
    if not path.exists():
        print(f"File not found: {path}")
        return

    from transformers import pipeline
    import torch

    audio, sr = load_audio_bytes(path.read_bytes())
    device_idx = 0 if settings.device == "cuda" else -1
    dtype = torch.float16 if (settings.device == "cuda" and settings.use_fp16) else torch.float32

    print(f"\nAuditing: {path.name} ({len(audio)/sr:.2f}s @ {sr}Hz) on {settings.device}")
    print("-" * 70)
    for model_id in settings.audio_models:
        try:
            clf = pipeline("audio-classification", model=model_id, device=device_idx, dtype=dtype)
            id2label = getattr(clf.model.config, "id2label", {})
            out = clf({"array": audio, "sampling_rate": sr})
            print(f"\nModel: {model_id}")
            print(f"  id2label: {id2label}")
            print(f"  raw output: {out}")
        except Exception as exc:
            print(f"\nModel: {model_id} -> ERROR: {exc}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: python -m scripts.audit_audio_models <path-to-audio-file>")
        sys.exit(1)
    audit(sys.argv[1])
