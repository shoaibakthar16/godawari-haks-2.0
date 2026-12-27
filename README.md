# DeepShield

**AI Deepfake, Scam Call & Real-Time Device Privacy Guard**  
Built for **Godawari Hacks 2.0**

DeepShield is a Windows desktop security suite combining a **9-model multi-modal AI ensemble** on serverless NVIDIA T4 GPUs (Modal.com) with a **100% local real-time Windows Privacy Guard** for camera, microphone, and location access.

## Features
- **Deepfake Voice Detection:** 4-model ensemble led by **`lab260/AASIST4`** (W2V-BERT 2.0 + 8-branch graph attention) + 3 Wav2Vec2 classifiers.
- **Deepfake Face & AI Image Detection:** 4-model ensemble led by **`abacusai/Smaug-AI-Image-Detector`** (EmbeddingGemma-2, Apache 2.0) + `prithivMLmods`, `dima806`, and `Organika/sdxl-detector`.
- **Scam Call Intent Detection:** **`faster-whisper` (`large-v3-turbo`, FP16 CUDA)** + weighted scam keyword analyzer (OTP, urgency, bank, eSewa, Khalti, IME Pay).
- **Zero-GPU Forensics:** C2PA / JUMBF / XMP / SynthID provenance scanning, JPEG ELA, 2D FFT spectral check, Laplacian sharpness filtering, temporal frame flicker, and VoIP-safe audio prosody.
- **Real-Time Windows Privacy Guard:** Live Camera (`FrameServer`), Microphone (WASAPI Core Audio via `pycaw`), and Location monitoring with native Windows popups, system tray support, and SQLite Access Logs.

## Project Structure
- `vericall_app/` — Flutter Windows desktop & Web application (branded **DeepShield**)
- `vericall_backend/` — FastAPI backend, Modal.com GPU deployment (`modal_app.py`), unit tests, and forensics pipeline
- `start_vericall.bat` — Quick local launcher

## Quick Start

### Backend (Modal.com Serverless T4 GPU)
```bash
cd vericall_backend
pip install -r requirements.txt modal
modal deploy modal_app.py
```

### Run Backend Tests
```bash
cd vericall_backend
python -m pytest tests/ -q
```

### Frontend (Flutter Windows)
```bash
cd vericall_app
flutter pub get
flutter build windows --release
```

## Live Verified Benchmarks (Modal T4 GPU)
| Test Sample | Verdict | Key Evidence |
| :--- | :--- | :--- |
| Google Flow / Veo Fake Video | **FAKE · HIGH (`92%`)** | `AASIST4: 99.1%` · `Smaug: 100%` |
| AI-Generated Portrait | **FAKE · HIGH (`88%`)** | `Smaug: 99.98%` + C2PA / SynthID |
| Real Portrait Photo | **REAL · LOW (`74%`)** | `Smaug: 0.26%` |
| Real Screen Recording | **REAL · LOW (`0%`)** | `Smaug: 0%` · `3/4` face models REAL |
