"""Support the pinned companion entry points on the image's ROCm stack."""

from functools import partial
from pathlib import Path
import runpy
import sys
from types import SimpleNamespace

import soundfile
import torch
import torchaudio


def audio_info(source, **_options):
    """Return the legacy TorchAudio metadata used by the WAV preparation code."""
    try:
        info = soundfile.info(source)
    except (OSError, RuntimeError) as error:
        raise RuntimeError(f"Could not read audio metadata for {source}") from error
    bits = {"PCM_S8": 8, "PCM_U8": 8, "PCM_16": 16, "PCM_24": 24, "PCM_32": 32,
            "FLOAT": 32, "DOUBLE": 64}.get(info.subtype, 0)
    return SimpleNamespace(sample_rate=info.samplerate, num_frames=info.frames,
                           num_channels=info.channels, bits_per_sample=bits, encoding=info.subtype)


if __name__ == "__main__":
    script = Path(sys.argv[1]).resolve()
    sys.argv = sys.argv[1:]
    sys.path[0] = str(script.parent)
    if not hasattr(torchaudio, "info"):
        torchaudio.info = audio_info
    if not hasattr(torchaudio, "list_audio_backends"):
        torchaudio.list_audio_backends = lambda: ["ffmpeg"]
    # PyTorch 2.9+ defaults to Dynamo. The pinned trainers were written for
    # the earlier exporter, which produces their single-file ONNX bundles.
    torch.onnx.export = partial(torch.onnx.export, dynamo=False)
    runpy.run_path(str(script), run_name="__main__")
