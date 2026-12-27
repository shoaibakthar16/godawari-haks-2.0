# One-command GPU Pro setup for NVIDIA CUDA 12.x machines (Windows)
Write-Host "Installing CUDA-enabled PyTorch..."
pip install --upgrade torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu124

Write-Host "Installing VeriCall GPU Pro dependencies..."
pip install --upgrade -r "$PSScriptRoot\..\requirements.txt"

Write-Host "Verifying CUDA availability..."
python -c "import torch; print('CUDA available:', torch.cuda.is_available(), torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'CPU')"

Write-Host "Start the GPU server with:"
Write-Host "  python -m uvicorn app.main:app --host 0.0.0.0 --port 8000"
