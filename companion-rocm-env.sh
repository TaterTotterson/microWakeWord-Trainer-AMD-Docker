# Sourced by the AMD companion launchers. The venv and its dependency marker
# live in the data directory while the ROCm wheels come from the image.

rocm_companion_key() {
    "$TATER_COMPANION_ROCM_PYTHON" -c '
import sys
from importlib.metadata import version

print("rocm:{}:{}:{}".format(sys.version.split()[0], version("torch"), version("torchaudio")))
'
}

install_rocm_companion_requirements() {
    local python="$1" venv="$2" requirements="$3"
    local constraints="$venv/requirements-train.rocm-constraints.txt"
    local filtered="$venv/requirements-train.no-torch.txt"

    "$TATER_COMPANION_ROCM_PYTHON" - "$requirements" "$filtered" "$constraints" <<'PY'
from importlib.metadata import version
from pathlib import Path
import re
import sys

requirements, filtered, constraints = map(Path, sys.argv[1:])
packages = {"torch", "torchaudio"}
lines = []
for line in requirements.read_text(encoding="utf-8").splitlines():
    name = re.match(r"[A-Za-z0-9_.-]+", line.lstrip())
    if not name or name.group().lower() not in packages:
        lines.append(re.sub(r"(?i)^nanowakeword\[train\]", "nanowakeword", line))
filtered.write_text("\n".join(lines) + "\n", encoding="utf-8")
constraints.write_text("".join(f"{name}=={version(name)}\n" for name in sorted(packages)), encoding="utf-8")
PY
    "$python" -m pip install -c "$constraints" -r "$filtered"
    if grep -qi '^nanowakeword==' "$filtered"; then
        # NanoWakeWord's training extra pins a different Torch series. Use the
        # image Torch ABI and install the rest of that extra from wheel metadata.
        local extras="$venv/requirements-train.nano-extra.txt"
        "$python" - "$extras" <<'PY'
from importlib.metadata import requires
from pathlib import Path
import sys

from packaging.requirements import Requirement

lines = []
for item in requires("nanowakeword") or ():
    requirement = Requirement(item)
    if requirement.name.lower() in {"torch", "torchaudio"} or requirement.marker is None:
        continue
    if requirement.marker.evaluate({"extra": "train"}) and not requirement.marker.evaluate({"extra": ""}):
        requirement.marker = None
        lines.append(str(requirement))
Path(sys.argv[1]).write_text("\n".join(lines) + "\n", encoding="utf-8")
PY
        "$python" -m pip install -c "$constraints" -r "$extras"
    fi
    # The ROCm image's TorchAudio uses TorchCodec for WAV I/O. Decode and
    # encode audio with its CPU wheel, using the same FFmpeg libraries as the image.
    "$python" -m pip install --no-deps --index-url https://download.pytorch.org/whl/cpu 'torchcodec==0.17.0+cpu'
    "$python" -c 'import torch, torchaudio; assert torch.version.hip and torch.cuda.is_available(), "ROCm companion training requires a visible AMD GPU"'
}
