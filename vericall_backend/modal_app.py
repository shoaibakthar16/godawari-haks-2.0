"""Modal.com serverless GPU deployment for VeriCall (T4 16 GB VRAM).

Deploy:
    pip install modal
    modal setup
    modal deploy modal_app.py

Notes:
- Keep min_containers=0 during normal testing (pay only when scanning).
- Change min_containers=1 during live judging for instant, zero-cold-start responses.
"""
import modal

app = modal.App("vericall-api")

# Persistent cache so Hugging Face ensembles & Whisper download only once
hf_cache = modal.Volume.from_name("vericall-hf-cache", create_if_missing=True)

image = (
    modal.Image.debian_slim(python_version="3.12")
    .apt_install("ffmpeg", "libgl1", "libglib2.0-0", "libsndfile1")
    .pip_install(
        "fastapi>=0.115.0",
        "uvicorn[standard]>=0.32.0",
        "python-multipart>=0.0.12",
        "numpy>=1.26.0",
        "librosa>=0.10.2",
        "soundfile>=0.12.1",
        "faster-whisper>=1.1.0",
        "nvidia-cublas-cu12",
        "nvidia-cudnn-cu12",
        "torch>=2.4.0",
        "torchaudio>=2.4.0",
        "torchvision>=0.19.0",
        "transformers>=4.45.0",
        "huggingface_hub>=0.26.0",
        "safetensors>=0.4.5",
        "sentence-transformers>=3.3.0",
        "opencv-python-headless>=4.10.0",
        "pillow>=10.4.0",
        "scikit-learn>=1.5.0",
        "pydantic>=2.9.0",
    )
    .env(
        {
            "VERICALL_DEVICE": "cuda",
            "VERICALL_FP16": "1",
            "VERICALL_WHISPER_MODEL": "large-v3-turbo",
            "VERICALL_WHISPER_COMPUTE": "float16",
            "HF_HOME": "/root/.cache/huggingface",
        }
    )
    .add_local_dir("app", remote_path="/root/app")
)


@app.function(
    image=image,
    gpu="T4",
    cpu=2.0,
    memory=16384,
    volumes={"/root/.cache/huggingface": hf_cache},
    scaledown_window=300,
    min_containers=0,  # Set to 1 during live judging for zero cold starts
    timeout=600,
)
@modal.asgi_app()
def fastapi_app():
    from app.main import app as vericall_fastapi
    return vericall_fastapi
