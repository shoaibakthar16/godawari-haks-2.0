"""Evaluate VeriCall audio pipeline on eval/data/real and eval/data/fake clips."""
from pathlib import Path
from sklearn.metrics import accuracy_score, classification_report, confusion_matrix

from app.services.audio_utils import load_audio_bytes
from app.services.spoof_detector import spoof_detector


def run_benchmark(data_dir: Path = Path("eval/data"), threshold: float = 0.5) -> None:
    real_dir = data_dir / "real"
    fake_dir = data_dir / "fake"
    if not real_dir.exists() or not fake_dir.exists():
        print("Create eval/data/real and eval/data/fake with .wav/.mp3 clips, then re-run.")
        return

    y_true: list[int] = []
    y_pred: list[int] = []

    for label, folder in ((0, real_dir), (1, fake_dir)):
        for path in sorted(folder.glob("*")):
            if path.suffix.lower() not in (".wav", ".mp3", ".m4a", ".flac", ".ogg"):
                continue
            audio, sr = load_audio_bytes(path.read_bytes())
            res = spoof_detector.predict(audio, sr=sr)
            prob = res["fake_probability"]
            pred = 1 if prob >= threshold else 0
            y_true.append(label)
            y_pred.append(pred)
            print(f"{path.name:30s} true={'FAKE' if label else 'REAL':4s} prob={prob:.3f} pred={'FAKE' if pred else 'REAL'}")

    if not y_true:
        print("No audio clips found.")
        return

    print(f"\nAccuracy: {accuracy_score(y_true, y_pred) * 100:.2f}%")
    print("Confusion Matrix:\n", confusion_matrix(y_true, y_pred))
    print("\nReport:\n", classification_report(y_true, y_pred, target_names=["REAL", "FAKE"]))


if __name__ == "__main__":
    run_benchmark()
