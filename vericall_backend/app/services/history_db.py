"""Persistent SQLite storage for scan history and Camera/Mic access logs."""
from __future__ import annotations

import json
import sqlite3
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DB_PATH = Path(__file__).resolve().parent.parent.parent / "data" / "vericall_history.db"
_DB_INITIALIZED = False


def _connect() -> sqlite3.Connection:
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(DB_PATH), timeout=10.0)
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    global _DB_INITIALIZED
    with _connect() as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS scan_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                filename TEXT,
                risk_score INTEGER NOT NULL,
                risk_level TEXT NOT NULL,
                verdict TEXT NOT NULL,
                confidence_percent INTEGER NOT NULL,
                voice_fake_probability REAL NOT NULL,
                face_fake_probability REAL,
                scam_probability REAL NOT NULL,
                transcript TEXT,
                agreement TEXT,
                reasons_json TEXT,
                created_at TEXT NOT NULL
            )
            """
        )
        # Safe additive migrations for full scan metadata
        existing_cols = {
            row[1] for row in conn.execute("PRAGMA table_info(scan_history)").fetchall()
        }
        for col_name, col_type in (
            ("voice_verdict", "TEXT"),
            ("face_verdict", "TEXT"),
            ("voice_agreement", "TEXT"),
            ("face_agreement", "TEXT"),
            ("model_scores_json", "TEXT"),
            ("voice_model_scores_json", "TEXT"),
            ("face_model_scores_json", "TEXT"),
            ("exif_flags_json", "TEXT"),
            ("ela_score", "REAL"),
        ):
            if col_name not in existing_cols:
                conn.execute(f"ALTER TABLE scan_history ADD COLUMN {col_name} {col_type}")
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS media_access_logs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                device TEXT NOT NULL,
                app_name TEXT NOT NULL,
                started_at TEXT NOT NULL,
                ended_at TEXT,
                duration_seconds REAL DEFAULT 0,
                is_allowed INTEGER DEFAULT 1
            )
            """
        )
        conn.commit()
    _DB_INITIALIZED = True


def _ensure_db() -> None:
    if not _DB_INITIALIZED:
        init_db()


def _utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def save_scan(result: dict[str, Any]) -> int:
    _ensure_db()
    with _connect() as conn:
        cur = conn.execute(
            """
            INSERT INTO scan_history (
                filename, risk_score, risk_level, verdict, confidence_percent,
                voice_fake_probability, face_fake_probability, scam_probability,
                transcript, agreement, reasons_json, created_at,
                voice_verdict, face_verdict, voice_agreement, face_agreement,
                model_scores_json, voice_model_scores_json, face_model_scores_json,
                exif_flags_json, ela_score
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                result.get("filename"),
                int(result.get("risk_score", 0)),
                result.get("risk_level", "LOW"),
                result.get("verdict", "REAL"),
                int(result.get("confidence_percent", 50)),
                float(result.get("voice_fake_probability", 0.0)),
                result.get("face_fake_probability"),
                float(result.get("scam_probability", 0.0)),
                result.get("transcript", ""),
                result.get("agreement", ""),
                json.dumps(result.get("reasons", [])),
                _utc_now(),
                result.get("voice_verdict"),
                result.get("face_verdict"),
                result.get("voice_agreement", ""),
                result.get("face_agreement", ""),
                json.dumps(result.get("model_scores", {})),
                json.dumps(result.get("voice_model_scores", {})),
                json.dumps(result.get("face_model_scores", {})),
                json.dumps(result.get("exif_flags", [])),
                result.get("ela_score"),
            ),
        )
        conn.commit()
        return int(cur.lastrowid)


def get_scan_history(limit: int = 50) -> list[dict[str, Any]]:
    _ensure_db()
    with _connect() as conn:
        rows = conn.execute(
            "SELECT * FROM scan_history ORDER BY id DESC LIMIT ?", (limit,)
        ).fetchall()
    items = []
    for r in rows:
        item = dict(r)
        item["reasons"] = json.loads(item.pop("reasons_json") or "[]")
        item["model_scores"] = json.loads(item.pop("model_scores_json", None) or "{}")
        item["voice_model_scores"] = json.loads(item.pop("voice_model_scores_json", None) or "{}")
        item["face_model_scores"] = json.loads(item.pop("face_model_scores_json", None) or "{}")
        item["exif_flags"] = json.loads(item.pop("exif_flags_json", None) or "[]")
        items.append(item)
    return items


def log_media_access(
    device: str,
    app_name: str,
    duration_seconds: float = 0.0,
    is_allowed: bool = True,
    started_at: str | None = None,
    ended_at: str | None = None,
) -> int:
    _ensure_db()
    with _connect() as conn:
        cur = conn.execute(
            """
            INSERT INTO media_access_logs
                (device, app_name, started_at, ended_at, duration_seconds, is_allowed)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (
                device,
                app_name,
                started_at or _utc_now(),
                ended_at,
                round(float(duration_seconds), 2),
                1 if is_allowed else 0,
            ),
        )
        conn.commit()
        return int(cur.lastrowid)


def get_media_logs_and_summary(limit: int = 100) -> dict[str, Any]:
    _ensure_db()
    with _connect() as conn:
        logs = [
            dict(r)
            for r in conn.execute(
                "SELECT * FROM media_access_logs ORDER BY id DESC LIMIT ?", (limit,)
            ).fetchall()
        ]
        summary = [
            dict(r)
            for r in conn.execute(
                """
                SELECT
                    app_name,
                    device,
                    COUNT(*) AS access_count,
                    ROUND(SUM(duration_seconds), 1) AS total_duration_seconds,
                    MAX(started_at) AS last_accessed_at,
                    MIN(is_allowed) AS is_allowed
                FROM media_access_logs
                GROUP BY app_name, device
                ORDER BY last_accessed_at DESC
                """
            ).fetchall()
        ]
    return {"logs": logs, "summary": summary}


import threading

_COM_LOCK = threading.Lock()
_COM_INIT_LOCAL = threading.local()


def get_live_wasapi_mic_apps() -> list[dict[str, str]]:
    """Detect live active microphone capture sessions via Windows Core Audio (WASAPI)."""
    active: list[dict[str, str]] = []
    if not _COM_LOCK.acquire(timeout=1.0):
        return active
    try:
        import comtypes
        import psutil
        from pycaw.pycaw import AudioUtilities, IAudioSessionControl2, IAudioSessionManager2

        if not getattr(_COM_INIT_LOCAL, "ready", False):
            try:
                comtypes.CoInitialize()
            except Exception:
                pass
            _COM_INIT_LOCAL.ready = True

        mic = AudioUtilities.GetMicrophone()
        if mic is None:
            return active
        mgr = mic.Activate(IAudioSessionManager2._iid_, comtypes.CLSCTX_ALL, None).QueryInterface(
            IAudioSessionManager2
        )
        enum = mgr.GetSessionEnumerator()
        count = enum.GetCount()
        seen: set[str] = set()
        for i in range(count):
            ctrl = enum.GetSession(i)
            state = ctrl.GetState()  # 1 == AudioSessionStateActive
            if state != 1:
                continue
            ctrl2 = ctrl.QueryInterface(IAudioSessionControl2)
            pid = ctrl2.GetProcessId()
            if pid <= 0:
                continue
            try:
                name = psutil.Process(pid).name()
            except Exception:
                name = f"pid:{pid}"
            if name.lower() in seen:
                continue
            seen.add(name.lower())
            active.append({
                "device": "Microphone",
                "app_name": name,
                "started_at": _utc_now(),
            })
    except Exception:
        return active
    finally:
        _COM_LOCK.release()
    return active


_SNAPSHOT_CACHE: dict[str, Any] = {"ts": 0.0, "data": None}


def get_live_camera_apps(active_mic_apps: list[dict[str, str]]) -> list[dict[str, str]]:
    """Fast non-blocking check for live camera usage via Windows FrameServer service."""
    try:
        import psutil
        if psutil.win_service_get("FrameServer").status() == "running":
            if active_mic_apps:
                return [
                    {
                        "device": "Camera",
                        "app_name": a["app_name"],
                        "started_at": _utc_now(),
                    }
                    for a in active_mic_apps
                ]
            return [
                {
                    "device": "Camera",
                    "app_name": "Windows Camera (FrameServer)",
                    "started_at": _utc_now(),
                }
            ]
    except Exception:
        return []
    return []


def get_windows_media_registry_snapshot() -> dict[str, Any]:
    """Read Windows Registry + live WASAPI mic + FrameServer camera status (2s cache)."""
    import time
    now = time.monotonic()
    if _SNAPSHOT_CACHE["data"] is not None and (now - _SNAPSHOT_CACHE["ts"]) < 2.0:
        return _SNAPSHOT_CACHE["data"]

    mic_active = list(get_live_wasapi_mic_apps())
    cam_active = get_live_camera_apps(mic_active)
    active: list[dict[str, str]] = mic_active + cam_active
    seen_active: set[tuple[str, str]] = {(a["device"], a["app_name"].lower()) for a in active}
    history: list[dict[str, Any]] = []
    try:
        import winreg
    except ImportError:
        return {"active": active, "history": history}

    def _filetime_to_iso(ft: int | None) -> str | None:
        if not ft or ft <= 0:
            return None
        try:
            # Windows FILETIME: 100-ns intervals since 1601-01-01
            ts = (ft - 116444736000000000) / 10_000_000
            return datetime.fromtimestamp(ts, tz=timezone.utc).isoformat()
        except Exception:
            return None

    for dev_key, label in (
        ("webcam", "Camera"),
        ("microphone", "Microphone"),
        ("location", "Location"),
    ):
        for suffix in (r"\NonPackaged", ""):
            base_path = (
                rf"SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager"
                rf"\ConsentStore\{dev_key}{suffix}"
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
                        if sub_name == "NonPackaged":
                            continue
                        try:
                            with winreg.OpenKey(root, sub_name) as sub:
                                start_ft, _ = winreg.QueryValueEx(sub, "LastUsedTimeStart")
                                try:
                                    stop_ft, _ = winreg.QueryValueEx(sub, "LastUsedTimeStop")
                                except FileNotFoundError:
                                    stop_ft = 0
                                cleaned = sub_name.replace("#", "\\")
                                app_name = Path(cleaned).name
                                is_active = bool(start_ft and start_ft > 0 and (not stop_ft or stop_ft == 0))
                                started_iso = _filetime_to_iso(start_ft)
                                stopped_iso = _filetime_to_iso(stop_ft)
                                duration = 0.0
                                if start_ft and stop_ft and stop_ft > start_ft:
                                    duration = round((stop_ft - start_ft) / 10_000_000, 1)
                                if is_active and (label, app_name.lower()) not in seen_active:
                                    seen_active.add((label, app_name.lower()))
                                    active.append({
                                        "device": label,
                                        "app_name": app_name,
                                        "started_at": started_iso or _utc_now(),
                                    })
                                if start_ft and start_ft > 0:
                                    history.append({
                                        "device": label,
                                        "app_name": app_name,
                                        "started_at": started_iso,
                                        "ended_at": stopped_iso,
                                        "duration_seconds": duration,
                                        "is_active": is_active,
                                    })
                        except OSError:
                            continue
            except OSError:
                continue

    history.sort(key=lambda x: x.get("started_at") or "", reverse=True)
    result = {"active": active, "history": history}
    _SNAPSHOT_CACHE["ts"] = now
    _SNAPSHOT_CACHE["data"] = result
    return result
