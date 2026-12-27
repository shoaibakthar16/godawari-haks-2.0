import tempfile
from typing import Any
import numpy as np
from app.config import settings


class FaceDeepfakeDetector:
    """OpenCV + MediaPipe face cropper feeding a 3-model ViT deepfake face ensemble."""

    def __init__(self) -> None:
        self._pipelines: list[tuple[str, Any]] = []
        self._smaug: Any = None
        self._loaded = False
        self._face_cascade: Any = None

    def _load_smaug(self) -> None:
        if not settings.enable_smaug:
            return
        try:
            import sys
            from huggingface_hub import snapshot_download

            repo_dir = snapshot_download("abacusai/Smaug-AI-Image-Detector")
            if repo_dir not in sys.path:
                sys.path.insert(0, repo_dir)
            from smaug_image_detect import SmaugImageDetect  # type: ignore

            device = "cuda" if settings.device == "cuda" else "cpu"
            self._smaug = SmaugImageDetect.from_pretrained(repo_dir, device=device)
            print(f"[face_detector] Loaded abacusai/Smaug-AI-Image-Detector on {device}")
        except Exception as exc:
            print(f"[face_detector] Failed to load abacusai/Smaug-AI-Image-Detector: {exc}")
            self._smaug = None

    def predict_smaug(self, pil_img: Any, crops: int = 3) -> float | None:
        """Run Smaug AI-Image-Detector on a PIL RGB image (returns 0.0-1.0 fake prob)."""
        self._lazy_load()
        if self._smaug is None:
            return None
        try:
            prob = float(self._smaug(pil_img, crops=crops))
            return round(min(1.0, max(0.0, prob)), 4)
        except Exception as exc:
            print(f"[face_detector] Smaug inference error: {exc}")
            return None

    def _lazy_load(self) -> None:
        if self._loaded:
            return
        self._loaded = True
        if not settings.enable_ml_models:
            return
        try:
            import torch
            from transformers import pipeline

            device_idx = 0 if settings.device == "cuda" else -1
            dtype = torch.float16 if (settings.device == "cuda" and settings.use_fp16) else torch.float32
            for model_id in settings.face_models:
                try:
                    clf = pipeline(
                        "image-classification",
                        model=model_id,
                        device=device_idx,
                        dtype=dtype,
                    )
                    self._pipelines.append((model_id, clf))
                except Exception as exc:
                    print(f"[face_detector] Failed to load {model_id}: {exc}")
                    continue
        except Exception as exc:
            print(f"[face_detector] Initialization error: {exc}")
            self._pipelines = []
        self._load_smaug()

    @property
    def loaded_models(self) -> list[str]:
        names = [name for name, _ in self._pipelines]
        if self._smaug is not None:
            names.insert(0, "abacusai/Smaug-AI-Image-Detector")
        return names

    def _extract_fake_score(self, outputs: list[dict[str, Any]]) -> float:
        for item in outputs:
            label = str(item.get("label", "")).lower()
            if any(k in label for k in ("fake", "deepfake", "artificial", "ai", "spoof")):
                return float(item.get("score", 0.0))
        for item in outputs:
            label = str(item.get("label", "")).lower()
            if any(k in label for k in ("real", "human", "realism")):
                return float(1.0 - item.get("score", 0.0))
        return 0.5

    def _get_face_cascade(self) -> Any:
        if self._face_cascade is not None:
            return self._face_cascade
        try:
            import cv2
            cascade_path = cv2.data.haarcascades + "haarcascade_frontalface_default.xml"
            clf = cv2.CascadeClassifier(cascade_path)
            if not clf.empty():
                self._face_cascade = clf
        except Exception as exc:
            print(f"[face_detector] Haar cascade unavailable: {exc}")
        return self._face_cascade

    def _crop_face(self, frame_bgr: np.ndarray) -> np.ndarray:
        """Crop the largest detected frontal face using bundled OpenCV Haar cascade."""
        import cv2
        rgb = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2RGB)
        cascade = self._get_face_cascade()
        if cascade is not None:
            try:
                gray = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2GRAY)
                faces = cascade.detectMultiScale(
                    gray,
                    scaleFactor=1.15,
                    minNeighbors=6,
                    minSize=(80, 80),
                )
                if len(faces) > 0:
                    # Pick largest frontal face with modest context margin
                    x, y, fw, fh = max(faces, key=lambda b: b[2] * b[3])
                    h, w, _ = frame_bgr.shape
                    mx = int(fw * 0.20)
                    my = int(fh * 0.25)
                    x1 = max(0, x - mx)
                    y1 = max(0, y - my)
                    x2 = min(w, x + fw + mx)
                    y2 = min(h, y + fh + my)
                    if x2 > x1 and y2 > y1:
                        return rgb[y1:y2, x1:x2]
            except Exception:
                pass
        return rgb

    def predict_video_bytes(
        self, data: bytes, max_frames: int = settings.max_video_frames
    ) -> dict[str, Any]:
        self._lazy_load()
        if not self._pipelines and self._smaug is None:
            return {
                "face_fake_probability": None,
                "faces_checked": 0,
                "mode": "unavailable",
                "models": [],
                "model_scores": {},
                "signals": [],
            }

        try:
            import cv2
            from PIL import Image

            with tempfile.NamedTemporaryFile(suffix=".mp4", delete=True) as tmp:
                tmp.write(data)
                tmp.flush()
                cap = cv2.VideoCapture(tmp.name)
                total = int(cap.get(cv2.CAP_PROP_FRAME_COUNT)) or 1
                step = max(1, total // max_frames)
                per_model_acc: dict[str, list[float]] = {name: [] for name, _ in self._pipelines}
                frame_scores: list[float] = []
                frame_sharpness: list[float] = []
                temporal_diffs: list[float] = []
                prev_gray_small: np.ndarray | None = None
                idx = 0
                while cap.isOpened() and len(frame_scores) < max_frames:
                    ret, frame = cap.read()
                    if not ret:
                        break
                    if idx % step == 0:
                        gray_small = cv2.resize(cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY), (160, 160))
                        sharp = float(cv2.Laplacian(gray_small, cv2.CV_64F).var())
                        # Track frame-to-frame luminance jitter for temporal consistency
                        if prev_gray_small is not None:
                            diff = cv2.absdiff(gray_small, prev_gray_small)
                            temporal_diffs.append(float(np.std(diff)) / 255.0)
                        prev_gray_small = gray_small

                        face_rgb = self._crop_face(frame)
                        pil_img = Image.fromarray(face_rgb)
                        per_frame: list[float] = []
                        if self._smaug is not None:
                            smaug_score = self.predict_smaug(pil_img, crops=1)
                            if smaug_score is not None:
                                per_model_acc.setdefault("abacusai/Smaug-AI-Image-Detector", []).append(smaug_score)
                                per_frame.append(smaug_score)
                        for name, clf in self._pipelines:
                            score = self._extract_fake_score(clf(pil_img))
                            per_model_acc[name].append(score)
                            per_frame.append(score)
                        if per_frame:
                            # Median suppresses a single outlier model (helps both fake Flow videos & real photos!)
                            frame_scores.append(float(np.median(per_frame)))
                            frame_sharpness.append(sharp)
                    idx += 1
                cap.release()
        except Exception as exc:
            print(f"[face_detector] Video analysis error: {exc}")
            return {
                "face_fake_probability": None,
                "faces_checked": 0,
                "mode": "error",
                "models": self.loaded_models,
                "model_scores": {},
                "agreement": "",
                "signals": [],
            }

        if not frame_scores:
            return {
                "face_fake_probability": None,
                "faces_checked": 0,
                "mode": "no_frames",
                "models": self.loaded_models,
                "model_scores": {},
                "signals": [],
            }

        model_scores = {
            name: round(float(np.median(scores)), 4)
            for name, scores in per_model_acc.items()
            if scores
        }
        # Filter out severely blurred frames when enough sharp frames exist
        filtered_scores = frame_scores
        if len(frame_scores) >= 4 and len(frame_sharpness) == len(frame_scores):
            median_sharp = float(np.median(frame_sharpness))
            sharp_scores = [
                s for s, sh in zip(frame_scores, frame_sharpness)
                if sh >= max(15.0, median_sharp * 0.35)
            ]
            if len(sharp_scores) >= 3:
                filtered_scores = sharp_scores

        # Give Smaug primary weight on video frames when loaded (much lower FPR on real videos)
        if "abacusai/Smaug-AI-Image-Detector" in model_scores:
            smaug_med = model_scores["abacusai/Smaug-AI-Image-Detector"]
            others = [v for k, v in model_scores.items() if k != "abacusai/Smaug-AI-Image-Detector"]
            other_med = float(np.median(others)) if others else smaug_med
            avg_fake = 0.65 * smaug_med + 0.35 * other_med
            if smaug_med >= 0.75:
                avg_fake = max(avg_fake, 0.75)
            elif smaug_med < 0.30 and other_med < 0.85:
                avg_fake = min(avg_fake, 0.32)
        else:
            avg_fake = float(np.median(filtered_scores))
        values = list(model_scores.values())
        fake_votes = sum(1 for v in values if v >= 0.55)
        total = len(values)
        if total == 0:
            agreement = ""
        elif fake_votes >= max(1, (total // 2) + 1):
            agreement = f"{fake_votes}/{total} face models flagged FAKE"
        else:
            agreement = f"{total - fake_votes}/{total} face models voted REAL"

        signals = []
        if avg_fake >= 0.7:
            signals.append(f"Face-swap or AI facial artifacts detected ({len(filtered_scores)} sharp frames)")
        elif avg_fake >= 0.45:
            signals.append(f"Moderate facial anomaly across {len(filtered_scores)} frames")

        temporal_flicker = float(np.std(temporal_diffs)) if len(temporal_diffs) >= 3 else 0.0
        if temporal_flicker >= 0.09:
            signals.append(f"Temporal frame jitter detected (flicker={temporal_flicker:.2f})")

        return {
            "face_fake_probability": round(avg_fake, 4),
            "faces_checked": len(frame_scores),
            "mode": "ensemble",
            "models": self.loaded_models,
            "model_scores": model_scores,
            "agreement": agreement,
            "temporal_flicker": round(temporal_flicker, 4),
            "signals": signals,
        }


face_detector = FaceDeepfakeDetector()
