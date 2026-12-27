import asyncio
import numpy as np
from fastapi import FastAPI, File, HTTPException, UploadFile, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

from app.config import settings
from app.services.audio_utils import compute_rms, is_silent, load_audio_bytes, slice_windows
from app.services.face_detector import face_detector
from app.services.forensics import scan_c2pa_and_provenance
from app.services.image_detector import predict_image_bytes
from app.services.history_db import (
    get_media_logs_and_summary,
    get_scan_history,
    get_windows_media_registry_snapshot,
    init_db,
    log_media_access,
    save_scan,
)
from app.services.risk_fusion import SlidingWindowSmoother, fuse_risk
from app.services.scam_analyzer import analyze_scam_text
from app.services.spoof_detector import spoof_detector
from app.services.transcriber import transcriber

app = FastAPI(title="VeriCall API", version="1.0.0")
init_db()


class MediaAccessLogRequest(BaseModel):
    device: str
    app_name: str
    duration_seconds: float = 0.0
    is_allowed: bool = True
    started_at: str | None = None
    ended_at: str | None = None

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


def _score_audio_windows(audio: np.ndarray, sr: int) -> tuple[float, dict]:
    """Run overlapping window spoof detection and return (blended_prob, peak_result)."""
    windows = slice_windows(audio, sr=sr)
    window_results: list[dict] = []
    window_probs: list[float] = []
    for win in windows:
        if is_silent(win):
            continue
        pred = spoof_detector.predict(win, sr=sr)
        window_results.append(pred)
        window_probs.append(pred["fake_probability"])

    if not window_results:
        return 0.0, {"fake_probability": 0.0, "signals": [], "model_scores": {}, "agreement": "", "mode": "silent"}

    # Use 75th-percentile blend when there are >= 3 windows so ONE noisy cough/glitch
    # chunk in a real video call doesn't condemn the entire call as FAKE.
    if len(window_probs) >= 3:
        p75 = float(np.percentile(window_probs, 75))
        mean_prob = sum(window_probs) / len(window_probs)
        sorted_idx = sorted(range(len(window_probs)), key=lambda i: window_probs[i])
        rep_idx = sorted_idx[int(0.75 * (len(sorted_idx) - 1))]
        peak = window_results[rep_idx]
        blended = (0.60 * p75 + 0.40 * mean_prob) if p75 >= 0.55 else mean_prob
    else:
        peak_idx = max(range(len(window_probs)), key=lambda i: window_probs[i])
        peak = window_results[peak_idx]
        mean_prob = sum(window_probs) / len(window_probs)
        max_prob = window_probs[peak_idx]
        blended = (0.50 * max_prob + 0.50 * mean_prob) if max_prob >= 0.65 else mean_prob
    return blended, peak


def _run_audio_analysis(raw: bytes, filename: str | None) -> dict:
    audio, sr = load_audio_bytes(raw)
    if is_silent(audio):
        return fuse_risk(0.0, 0.0, voice_signals=["Audio appears silent"], transcript="")
    smoothed_voice, peak = _score_audio_windows(audio, sr=sr)
    stt = transcriber.transcribe(audio)
    scam = analyze_scam_text(stt["text"])
    result = fuse_risk(
        voice_fake_prob=smoothed_voice,
        scam_prob=scam["scam_probability"],
        voice_signals=peak.get("signals", []),
        matched_phrases=scam["matched_phrases"],
        transcript=stt["text"],
        model_scores=peak.get("model_scores", {}),
        agreement=peak.get("agreement", ""),
        voice_agreement=peak.get("agreement", ""),
        voice_model_scores=peak.get("model_scores", {}),
        audio_mode=peak.get("mode", "unknown"),
    )
    result["filename"] = filename
    result["language"] = stt.get("language", "unknown")
    save_scan(result)
    return result


def _run_video_analysis(raw: bytes, filename: str | None) -> dict:
    face_res = face_detector.predict_video_bytes(raw)
    provenance_flags = scan_c2pa_and_provenance(raw)
    face_signals = list(face_res.get("signals", []))
    face_prob = face_res.get("face_fake_probability")
    if provenance_flags:
        face_signals = provenance_flags + face_signals
        face_prob = max(face_prob or 0.0, 0.90)

    voice_prob = 0.0
    voice_available = False
    voice_signals: list[str] = []
    voice_model_scores: dict[str, float] = {}
    voice_agreement = ""
    audio_mode = "unavailable"
    transcript = ""
    scam = {"scam_probability": 0.0, "matched_phrases": []}

    try:
        audio, sr = load_audio_bytes(raw)
        if not is_silent(audio):
            voice_prob, peak = _score_audio_windows(audio, sr=sr)
            voice_available = True
            voice_signals = peak.get("signals", [])
            voice_model_scores = peak.get("model_scores", {})
            voice_agreement = peak.get("agreement", "")
            audio_mode = peak.get("mode", "ensemble")
            stt = transcriber.transcribe(audio)
            transcript = stt["text"]
            scam = analyze_scam_text(transcript)
        else:
            audio_mode = "silent"
            rms_val = compute_rms(audio)
            print(f"[analyze-video] Audio track treated as silent for '{filename}': size={audio.size}, rms={rms_val:.6f}")
            voice_signals = ["Audio track appears silent"]
    except Exception as exc:
        print(f"[analyze-video] Audio pipeline error for '{filename}': {exc}")
        voice_signals = [f"Audio track could not be analyzed: {exc}"]

    face_model_scores = face_res.get("model_scores", {})
    face_agreement = face_res.get("agreement", "")
    merged_scores: dict[str, float] = {}
    merged_scores.update(voice_model_scores)
    merged_scores.update(face_model_scores)

    result = fuse_risk(
        voice_fake_prob=voice_prob,
        scam_prob=scam["scam_probability"],
        face_fake_prob=face_prob,
        voice_signals=voice_signals,
        face_signals=face_signals,
        matched_phrases=scam["matched_phrases"],
        transcript=transcript,
        model_scores=merged_scores,
        agreement=face_agreement if (face_prob or 0.0) >= 0.55 else voice_agreement or face_agreement,
        voice_available=voice_available,
        voice_agreement=voice_agreement,
        face_agreement=face_agreement,
        voice_model_scores=voice_model_scores,
        face_model_scores=face_model_scores,
        audio_mode=audio_mode,
    )
    result["filename"] = filename
    result["faces_checked"] = face_res.get("faces_checked", 0)
    save_scan(result)
    return result


@app.get("/health")
def health() -> dict:
    return {
        "status": "ok",
        "device": settings.device,
        "ml_enabled": settings.enable_ml_models,
        "audio_models_loaded": spoof_detector.loaded_models,
        "face_models_loaded": face_detector.loaded_models,
        "whisper_ready": transcriber.is_ready,
    }


@app.get("/history")
def scan_history(limit: int = 50) -> dict:
    return {"items": get_scan_history(limit=limit)}


@app.get("/privacy/live")
def privacy_live() -> dict:
    snap = get_windows_media_registry_snapshot()
    return {
        "active": snap["active"],
        "recent_registry_history": snap["history"][:30],
    }


@app.get("/privacy/logs")
def privacy_logs(limit: int = 100) -> dict:
    data = get_media_logs_and_summary(limit=limit)
    snap = get_windows_media_registry_snapshot()
    return {
        "active": snap["active"],
        "logs": data["logs"],
        "summary": data["summary"],
        "windows_history": snap["history"][:50],
    }


@app.post("/privacy/logs")
def create_privacy_log(payload: MediaAccessLogRequest) -> dict:
    row_id = log_media_access(
        device=payload.device,
        app_name=payload.app_name,
        duration_seconds=payload.duration_seconds,
        is_allowed=payload.is_allowed,
        started_at=payload.started_at,
        ended_at=payload.ended_at,
    )
    return {"id": row_id, "status": "logged"}


@app.post("/analyze")
async def analyze_audio(file: UploadFile = File(...)) -> dict:
    raw = await file.read()
    if not raw:
        raise HTTPException(status_code=400, detail="Empty audio file")

    try:
        return await asyncio.to_thread(_run_audio_analysis, raw, file.filename)
    except Exception as exc:
        raise HTTPException(
            status_code=422,
            detail=f"Could not decode '{file.filename}'. Install librosa or ffmpeg for this format. ({exc})",
        )


@app.post("/analyze-video")
async def analyze_video(file: UploadFile = File(...)) -> dict:
    raw = await file.read()
    if not raw:
        raise HTTPException(status_code=400, detail="Empty video file")

    return await asyncio.to_thread(_run_video_analysis, raw, file.filename)


@app.post("/analyze-image")
async def analyze_image(file: UploadFile = File(...)) -> dict:
    raw = await file.read()
    if not raw:
        raise HTTPException(status_code=400, detail="Empty image file")
    try:
        img_res = await asyncio.to_thread(predict_image_bytes, raw)
    except Exception as exc:
        raise HTTPException(
            status_code=422,
            detail=f"Could not decode image '{file.filename}': {exc}",
        )

    fake_prob = img_res["image_fake_probability"]
    risk_score = int(round(min(100.0, fake_prob * 100.0)))
    if risk_score >= 65 or img_res["verdict"] == "FAKE":
        risk_level = "HIGH"
        verdict = "FAKE"
        confidence_percent = max(risk_score, 75)
    elif risk_score >= settings.medium_threshold:
        risk_level = "MEDIUM"
        verdict = "SUSPICIOUS"
        confidence_percent = max(risk_score, 50)
    else:
        risk_level = "LOW"
        verdict = "REAL"
        confidence_percent = max(55, 100 - risk_score)

    result = {
        "risk_score": risk_score,
        "risk_level": risk_level,
        "verdict": verdict,
        "voice_verdict": "UNAVAILABLE",
        "face_verdict": img_res["verdict"],
        "confidence_percent": min(99, confidence_percent),
        "voice_fake_probability": 0.0,
        "face_fake_probability": fake_prob,
        "scam_probability": 0.0,
        "transcript": "",
        "matched_phrases": [],
        "reasons": img_res["signals"] or ["No strong AI-generation or tampering indicators detected"],
        "model_scores": img_res["model_scores"],
        "voice_model_scores": {},
        "face_model_scores": img_res["model_scores"],
        "agreement": img_res["agreement"],
        "voice_agreement": "",
        "face_agreement": img_res["agreement"],
        "audio_mode": img_res["mode"],
        "exif_flags": img_res["exif_flags"],
        "ela_score": img_res["ela_score"],
        "width": img_res["width"],
        "height": img_res["height"],
        "filename": file.filename,
    }
    save_scan(result)
    return result


@app.websocket("/ws/stream")
async def ws_stream(websocket: WebSocket) -> None:
    await websocket.accept()
    smoother = SlidingWindowSmoother()
    try:
        while True:
            data = await websocket.receive_bytes()
            if not data:
                continue
            try:
                audio, sr = await asyncio.to_thread(load_audio_bytes, data)
            except Exception:
                # Fallback: interpret as raw 16-bit PCM mono 16 kHz
                audio = np.frombuffer(data, dtype=np.int16).astype(np.float32) / 32768.0
                sr = settings.sample_rate

            if is_silent(audio):
                await websocket.send_json(
                    fuse_risk(0.0, 0.0, voice_signals=["Listening (silent chunk)"], transcript="")
                )
                continue

            spoof = await asyncio.to_thread(spoof_detector.predict, audio, sr)
            smoothed_voice = smoother.push_voice(spoof["fake_probability"])
            stt = await asyncio.to_thread(transcriber.transcribe, audio)
            scam = analyze_scam_text(stt["text"])
            verdict = fuse_risk(
                voice_fake_prob=smoothed_voice,
                scam_prob=scam["scam_probability"],
                voice_signals=spoof.get("signals", []),
                matched_phrases=scam["matched_phrases"],
                transcript=stt["text"],
            )
            await websocket.send_json(verdict)
    except WebSocketDisconnect:
        return
