# syntax=docker/dockerfile:1
ARG ROCM_IMAGE=rocm/pytorch:rocm10.2.0_ubuntu24.04_py3.12_pytorch_release_2.15.0
FROM ${ROCM_IMAGE}

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    python3.12 python3.12-venv python3.12-dev python-is-python3 \
    git curl wget ca-certificates procps unzip patch nano less ninja-build \
    build-essential cmake pkg-config libgomp1 ffmpeg sox libsox-fmt-all libsndfile1 espeak-ng perl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/amd-trainer
# Inherit AMD's PyTorch in a dedicated environment so installing Qwen stays
# separate from the base image's system packages. Pin the inherited build.
RUN python3 -m venv --system-site-packages /opt/trainer-rocm \
    && /opt/trainer-rocm/bin/python -c 'import sys, torch; from importlib.metadata import version; from pathlib import Path; assert torch.version.hip; Path("rocm-python").write_text(sys.executable); Path("rocm-constraints.txt").write_text("torch==" + version("torch") + "\n")' \
    && /opt/trainer-rocm/bin/python -m pip install --no-cache-dir -c rocm-constraints.txt \
        'qwen-tts==0.1.1' soundfile 'huggingface_hub[hf_xet]<1' \
    && /opt/trainer-rocm/bin/python -c 'import torch; import qwen_tts; assert torch.version.hip'

# The recorder and CPU clip QA share an interpreter isolated from ROCm PyTorch.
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

COPY patches/community-publication.patch /opt/amd-trainer/community-publication.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/community-publication.patch

COPY patches/web-ui.patch /opt/amd-trainer/web-ui.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/web-ui.patch \
    && apt-get update && apt-get install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/* \
    && /opt/trainer-qa/bin/python -m pip install --no-cache-dir \
        'uvicorn[standard]==0.30.6' 'onnx-asr[hub]>=0.12.0,<1' 'onnxruntime>=1.18,<1.27'

COPY patches/training-progress.patch /opt/amd-trainer/training-progress.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/training-progress.patch

COPY patches/wake-quality.patch /opt/amd-trainer/wake-quality.patch
COPY patches/openwakeword-quality.patch /opt/trainer/openwakeword-quality.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/wake-quality.patch

COPY patches/version-history.patch /opt/amd-trainer/version-history.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/version-history.patch

# Share the speech QA update while the upstream Trainer revision is pinned.
COPY patches/kaldi-tts-qa.patch /opt/amd-trainer/kaldi-tts-qa.patch
RUN if ! git -C /opt/trainer apply --reverse --check /opt/amd-trainer/kaldi-tts-qa.patch 2>/dev/null; then \
      git -C /opt/trainer apply /opt/amd-trainer/kaldi-tts-qa.patch; \
    fi

COPY patches/tts-and-verifier-recovery.patch /opt/amd-trainer/tts-and-verifier-recovery.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/tts-and-verifier-recovery.patch

COPY patches/community-quality.patch /opt/amd-trainer/community-quality.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/community-quality.patch

COPY patches/kaldi-repeat-only.patch /opt/amd-trainer/kaldi-repeat-only.patch
RUN git -C /opt/trainer apply /opt/amd-trainer/kaldi-repeat-only.patch

# Use the AMD release version in both the served bundle and frontend rebuilds.
COPY VERSION /opt/trainer/VERSION
RUN python3 - <<'PYTHON'
import json
from pathlib import Path

trainer = Path("/opt/trainer")
version = (trainer / "VERSION").read_text(encoding="utf-8").strip()
bundle = trainer / "static/ui/trainer-ui.js"
source = bundle.read_text(encoding="utf-8")
placeholder = '"__AMD_TRAINER_VERSION__"'
if not version or source.count(placeholder) != 1:
    raise SystemExit("Unable to set the AMD Trainer version badge.")
bundle.write_text(source.replace(placeholder, json.dumps(f"v{version}")), encoding="utf-8")
PYTHON

# train_wake_word launches this upstream shell script directly.
RUN chmod a+x /opt/trainer/cli/wake_word_sample_trainer

# Bake the upstream trainer's pinned MicroWakeWord source and the validation
# patch into the image. Existing editable checkouts in /data stay intact.
COPY patches/microwakeword-validation.patch /opt/amd-trainer/microwakeword-validation.patch
RUN revision="$(cat /opt/trainer/cli/microwakeword_revision)" \
    && git init -q /opt/trainer-microwakeword \
    && git -C /opt/trainer-microwakeword fetch -q --depth=1 https://github.com/TaterTotterson/micro-wake-word.git "${revision}" \
    && git -C /opt/trainer-microwakeword checkout -q --detach FETCH_HEAD \
    && git -C /opt/trainer-microwakeword apply /opt/amd-trainer/microwakeword-validation.patch

# Extend the pinned companion launchers for ROCm. Their separate venvs
# inherit the image's PyTorch and keep ONNX feature extraction on the CPU.
COPY install-companion-trainers.sh companion-rocm-env.sh companion-runtime.py /opt/amd-trainer/
COPY patches/openwakeword-rocm.patch patches/nanowakeword-rocm.patch /opt/amd-trainer/
RUN bash /opt/amd-trainer/install-companion-trainers.sh

COPY trainer.py /opt/amd-trainer/trainer.py
COPY LICENSE /opt/amd-trainer/LICENSE
ENV PYTHONUNBUFFERED=1 DATA_DIR=/data REC_VENV_DIR=/opt/trainer-qa
ENV PYTHONPATH=/opt/trainer-microwakeword
WORKDIR /data
EXPOSE 8789
ENTRYPOINT ["/opt/trainer-qa/bin/python", "/opt/amd-trainer/trainer.py"]
CMD ["serve"]
