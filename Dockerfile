# syntax=docker/dockerfile:1
ARG ROCM_IMAGE=rocm/pytorch:rocm7.2.4_ubuntu24.04_py3.12_pytorch_release_2.9.1
FROM ${ROCM_IMAGE}

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    python3.12 python3.12-venv python3.12-dev python-is-python3 \
    git curl wget ca-certificates procps unzip patch nano less ninja-build \
    build-essential cmake pkg-config libgomp1 ffmpeg sox libsox-fmt-all libsndfile1 espeak-ng \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/amd-trainer
# Use the PyTorch already supplied by the AMD image. Constrain it during
# Qwen installation so pip cannot replace it with a different build.
RUN python3 -c 'import sys, torch; from importlib.metadata import version; from pathlib import Path; assert torch.version.hip; Path("rocm-python").write_text(sys.executable); Path("rocm-constraints.txt").write_text("torch==" + version("torch") + "\n")' \
    && python3 -m pip install --no-cache-dir -c rocm-constraints.txt \
        'qwen-tts==0.1.1' soundfile 'huggingface_hub[hf_xet]<1' \
    && python3 -c 'import torch; import qwen_tts; assert torch.version.hip'

# Speech QA uses CTranslate2 and CPU ONNX. It has its own interpreter so
# its dependencies cannot change the ROCm PyTorch environment.
RUN /usr/bin/python3.12 -m venv /opt/trainer-qa \
    && /opt/trainer-qa/bin/python -m pip install --no-cache-dir \
        --index-url https://download.pytorch.org/whl/cpu 'torch==2.9.1' 'torchaudio==2.9.1' \
    && /opt/trainer-qa/bin/python -m pip install --no-cache-dir \
        'fastapi==0.115.6' 'python-multipart==0.0.9' 'piper-phonemize-cross==1.2.1' \
        'faster-whisper>=1,<2' 'av>=11,<19' 'silero-vad>=5,<7' 'onnxruntime>=1.18,<1.27'

ARG TRAINER_REVISION=cae1e8f96756953374c9b71a16988160d6e5c9d7
COPY patches/rocm.patch /opt/amd-trainer/rocm.patch
RUN git init -q /opt/trainer \
    && git -C /opt/trainer fetch -q --depth=1 https://github.com/TaterTotterson/microWakeWord-Trainer-Nvidia-Docker.git "${TRAINER_REVISION}" \
    && git -C /opt/trainer checkout -q --detach FETCH_HEAD \
    && git -C /opt/trainer apply /opt/amd-trainer/rocm.patch

COPY patches/web-ui.patch /opt/amd-trainer/web-ui.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/web-ui.patch \
    && apt-get update && apt-get install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/* \
    && /opt/trainer-qa/bin/python -m pip install --no-cache-dir \
        'uvicorn[standard]==0.30.6' 'onnx-asr[hub]>=0.12.0,<1' 'onnxruntime>=1.18,<1.27'

COPY trainer.py /opt/amd-trainer/trainer.py
COPY LICENSE /opt/amd-trainer/LICENSE
ENV PYTHONUNBUFFERED=1 DATA_DIR=/data REC_VENV_DIR=/opt/trainer-qa
WORKDIR /data
EXPOSE 8789
ENTRYPOINT ["/opt/trainer-qa/bin/python", "/opt/amd-trainer/trainer.py"]
CMD ["serve"]
