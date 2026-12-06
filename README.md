# Tater Wake Word Trainer for AMD GPUs

A Docker build of the Tater Wake Word Trainer for Linux with the existing web UI and command-line training. It reuses the upstream training pipeline, assets, and wake bundle format at a pinned revision of the NVIDIA Docker Trainer. Its commands are `serve`, `doctor`, `tts-smoke`, and `train`.

## GPU support

The image uses AMD's ROCm 7.2.4 PyTorch image. It selects the GPU exposed by Docker and uses FP16 for Qwen TTS. The host needs a Linux kernel and an AMD GPU supported by that ROCm build. Strix Halo (`gfx1151`) is the initial hardware target. Use `doctor` to check other AMD GPUs before starting a training run. See [AMD's ROCm compatibility guidance](https://rocm.docs.amd.com/en/latest/compatibility/compatibility-matrix.html) and [AMD's Ryzen kernel requirements](https://rocm.docs.amd.com/en/latest/reference/system-optimization/rdna3-5.html#required-linux-kernel-version).

| Stage | Backend |
| --- | --- |
| Qwen TTS in hybrid mode | ROCm PyTorch |
| Pocket/Piper TTS and speech quality checks | CPU |
| microWakeWord, wake boundary, and verifier | CPU TensorFlow / LiteRT |
| openWakeWord and NanoWakeWord CNN/GRU | CPU in this initial port |

## Build and test

```sh
docker build -t tater-wakeword-trainer-amd:dev .
docker run --rm --device=/dev/kfd --device=/dev/dri \
  tater-wakeword-trainer-amd:dev doctor
```

## Run the web UI

`serve` is the default command. Use a persistent data directory for recordings, model caches, and bundles.

```sh
mkdir -p ./data
docker run -d --name tater-amd-trainer --init --stop-timeout=30 \
  --device=/dev/kfd --device=/dev/dri --shm-size=2g -p 8789:8789 \
  --mount "type=bind,src=$(pwd)/data,dst=/data" \
  tater-wakeword-trainer-amd:dev
```

Open [localhost:8789](http://localhost:8789) on the Docker host, or use the host's IP address from another device on the LAN. Use `serve --help` for the bind address and port options. Pocket setup and community worker controls are available in **More**.

Standalone `train` and `serve` each reserve their data directory. Stop the server before running a standalone CLI training job with the same directory, or give the CLI a separate data mount.

## Generate a short GPU test

For a short Qwen test, mount a dedicated data directory. The first run downloads the public Qwen voice-design model and writes sample WAVs into `tts-smoke/`.

```sh
mkdir -p ./data
docker run --rm --device=/dev/kfd --device=/dev/dri --shm-size=2g \
  --mount "type=bind,src=$(pwd)/data,dst=/data" \
  tater-wakeword-trainer-amd:dev tts-smoke "Hey Tater" --clips 2
```

The examples use Docker's container root. To write files as your host user, add `--user "$(id -u):$(id -g)"`, `--group-add "$(stat -c %g /dev/kfd)"`, and `-e HOME=/data`. Add the render device's group as well if its group differs.

## Train a wake bundle

Hybrid mode uses Qwen, Pocket, and Piper. For Pocket cloning, accept the [Pocket model terms](https://huggingface.co/kyutai/pocket-tts) and set `HF_TOKEN` in your shell before passing it to Docker. Sample recordings are optional. The Trainer reads `/data/personal_samples` and `/data/negative_samples` when those folders contain recordings.

```sh
docker run --rm --init --device=/dev/kfd --device=/dev/dri --shm-size=2g \
  --mount "type=bind,src=$(pwd)/data,dst=/data" -e HF_TOKEN \
  tater-wakeword-trainer-amd:dev train "Hey Tater"
```

This runs all four detector stages. Use `--models mww` for the MicroWakeWord bundle with boundary and verifier training. The verifier is exported when training produces a usable profile for the phrase. Use `--tts piper` for a CPU-only run. Other options include `--samples`, `--training-steps`, `--language`, and repeatable `--reject` phrases. See `train --help`.

Bundles are written beneath `/data/trained_wake_words`. The first training run downloads training datasets and models into the mounted directory. Subsequent runs reuse them. Use separate runtime directories for this image and the CUDA Trainer so their Python environments stay separate.

## Verified on Strix Halo

On a Ryzen AI Max+ 395 with Radeon 8060S graphics, the built image passed the ROCm FP16 check and generated two 24 kHz Qwen WAVs. The upstream microWakeWord environment passed its dependency check, and CPU TensorFlow ran an optimizer step and the verifier's acoustic model. A full model-training run and testing on other AMD GPUs are pending.

## Source and license

The Dockerfile checks out a fixed [Tater NVIDIA Docker Trainer](https://github.com/TaterTotterson/microWakeWord-Trainer-Nvidia-Docker/tree/cae1e8f96756953374c9b71a16988160d6e5c9d7) commit and applies the ROCm and web UI patches. The upstream project provides model credits and asset notices. This repository is licensed under the GNU AGPL v3. See [LICENSE](LICENSE).
