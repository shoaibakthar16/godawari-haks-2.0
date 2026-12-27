"""Background live call monitor for VeriCall (Windows).

Watches Windows Registry camera/microphone activity. Whenever a call app is
active (Zoom, Meet, Teams, WhatsApp Web, etc.), captures speaker audio via
WASAPI loopback in 3-second chunks and sends them to the VeriCall backend
WebSocket (/ws/stream) for real-time deepfake & scam risk scoring.

Optional dependencies (install when ready):
    pip install soundcard mss websocket-client
"""
from __future__ import annotations

import argparse
import io
import json
import sys
import time
import winreg
from pathlib import Path

import numpy as np
import soundfile as sf

SAMPLE_RATE = 16000
CHUNK_SECONDS = 3.0
WS_URL = "ws://127.0.0.1:8000/ws/stream"
POLL_INTERVAL = 2.0


def find_active_app(device: str) -> str | None:
    """Return executable name currently using 'webcam' or 'microphone', or None."""
    base_path = (
        rf"SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager"
        rf"\ConsentStore\{device}\NonPackaged"
    )
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, base_path) as root:
            idx = 0
            while True:
                try:
                    sub_name = winreg.EnumKey(root, idx)
                except OSError:
                    break
                idx += 1
                try:
                    with winreg.OpenKey(root, sub_name) as sub:
                        start, _ = winreg.QueryValueEx(sub, "LastUsedTimeStart")
                        try:
                            stop, _ = winreg.QueryValueEx(sub, "LastUsedTimeStop")
                        except FileNotFoundError:
                            stop = 0
                        if start and start > 0 and (stop is None or stop == 0):
                            cleaned = sub_name.replace("#", "\\")
                            return Path(cleaned).name
                except OSError:
                    continue
    except OSError:
        return None
    return None


def capture_loopback_chunk(seconds: float = CHUNK_SECONDS, sr: int = SAMPLE_RATE) -> bytes | None:
    """Capture system speaker audio (loopback) as WAV bytes using soundcard."""
    try:
        import soundcard as sc

        speaker = sc.default_speaker()
        with sc.get_microphone(id=str(speaker.name), include_loopback=True).recorder(
            samplerate=sr, channels=1
        ) as mic:
            data = mic.record(numframes=int(sr * seconds))
        audio = np.squeeze(data).astype(np.float32)
        buf = io.BytesIO()
        sf.write(buf, audio, sr, format="WAV")
        return buf.getvalue()
    except Exception as exc:
        print(f"[live_monitor] Loopback audio unavailable: {exc}")
        return None


def send_chunk_ws(wav_bytes: bytes, ws_url: str = WS_URL) -> dict | None:
    try:
        from websocket import create_connection

        ws = create_connection(ws_url, timeout=15)
        ws.send_binary(wav_bytes)
        reply = ws.recv()
        ws.close()
        return json.loads(reply)
    except Exception as exc:
        print(f"[live_monitor] Backend WS error: {exc}")
        return None


def run_monitor(ws_url: str = WS_URL, once: bool = False) -> None:
    print(f"[live_monitor] Watching Camera, Microphone & Location -> {ws_url}")
    print("[live_monitor] Press Ctrl+C to stop.")
    try:
        while True:
            cam_app = find_active_app("webcam")
            mic_app = find_active_app("microphone")
            loc_app = find_active_app("location")

            if loc_app:
                print(f"[ALERT] Location accessed by: {loc_app}")

            if cam_app or mic_app:
                print(
                    f"[ACTIVE] Camera={cam_app or 'idle'} | Mic={mic_app or 'idle'} | Loc={loc_app or 'idle'} "
                    "-> capturing 3s call chunk..."
                )
                wav_bytes = capture_loopback_chunk()
                if wav_bytes:
                    verdict = send_chunk_ws(wav_bytes, ws_url)
                    if verdict:
                        print(
                            f"  Risk: {verdict.get('risk_score')}/100 "
                            f"({verdict.get('risk_level')}) | "
                            f"Reasons: {', '.join(verdict.get('reasons', []))}"
                        )
            elif not loc_app:
                print("[IDLE] No active camera/mic/location access detected.", end="\r", flush=True)

            if once:
                print()
                return
            time.sleep(POLL_INTERVAL)
    except KeyboardInterrupt:
        print("\n[live_monitor] Stopped.")


def main() -> int:
    parser = argparse.ArgumentParser(description="VeriCall background live call monitor")
    parser.add_argument("--ws-url", default=WS_URL, help="Backend WebSocket URL")
    parser.add_argument("--once", action="store_true", help="Run a single check and exit")
    args = parser.parse_args()
    run_monitor(ws_url=args.ws_url, once=args.once)
    return 0


if __name__ == "__main__":
    sys.exit(main())
