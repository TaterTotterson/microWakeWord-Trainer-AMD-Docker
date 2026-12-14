<div align="center">
  <a href="https://taterassistant.com">
    <img src="images/tater-repo-logo.png" alt="Tater Wake Word Trainer" width="460"/>
  </a>
</div>
<p align="center">
  <a href="https://github.com/TaterTotterson/microWakeWord-Trainer-AppleSilicon">Apple Silicon</a> · <a href="https://github.com/TaterTotterson/microWakeWord-Trainer-Nvidia-Docker">NVIDIA Docker</a> · <strong>AMD Docker</strong>
</p>

# Wake Word Trainer for AMD

Train custom **MicroWakeWord**, **openWakeWord**, and **NanoWakeWord CNN/GRU**
models on a Linux host with an AMD GPU. Use the web UI to train a phrase,
compare versions, and copy the wake bundle for your satellites.

## Wake boundary and on-device verification

A full **MicroWakeWord (MWW)** training run also trains the **wake boundary**
model. For English phrases, it also fits an **on-device wake verifier**.
The Tater wake bundle includes these models when available.

- **Wake boundary** finds the end of the wake phrase. In “Hey Tater, turn on
  the lights,” it helps preserve “turn on the lights” for speech recognition.
- **On-device wake verifier** checks a detected wake before a compatible
  satellite opens a voice session. It helps reject sound-alikes and background
  audio that trigger the wake detector.

**False-wake recordings can improve both MWW and its verifier.** Mark a
confirmed false wake as negative and train a new version. The Trainer uses
those clips to help both models reject similar sounds. You can also train
a new phrase entirely from generated speech. Personal recordings are optional.

## Get started

Use an x86-64 Linux host with Docker, a ROCm-compatible AMD GPU, and its host
GPU driver. The image includes the training software. It has been tested on
**Ryzen AI Max+ 395 with Radeon 8060S graphics (Strix Halo)**. For other GPUs,
check [AMD's ROCm compatibility matrix](https://rocm.docs.amd.com/en/latest/compatibility/compatibility-matrix.html)
and run the [GPU check](#check-your-gpu).

```bash
mkdir -p trainer-data
docker run -d --name tater-amd-trainer --init --stop-timeout=30 \
  --device=/dev/kfd --device=/dev/dri --shm-size=2g \
  -p 8789:8789 \
  --mount "type=bind,src=$(pwd)/trainer-data,dst=/data" \
  ghcr.io/tatertotterson/microwakeword-amd:latest
```

Open [localhost:8789](http://localhost:8789) on the Docker host, or use its LAN
address and port `8789` from another device.

The first training run downloads models and datasets into `trainer-data`.
Use a drive with space for those files and your saved versions. Update by
pulling the image and recreating the container with the same data mount.
For a fixed version, choose a tag from
[Releases](https://github.com/TaterTotterson/microWakeWord-Trainer-AMD-Docker/releases).

Use `docker logs -f tater-amd-trainer` to see the server log. To stop and
reopen the Trainer, use `docker stop tater-amd-trainer` and
`docker start tater-amd-trainer`.

## Train your first word

1. Choose **Create a wake word**, then enter the phrase and language.
2. Select the detectors you want and add any optional recordings or
   **Phrases to reject**. Follow **More → Pocket setup** if you want Pocket
   voice cloning.
3. Start training and follow its progress in the web UI.
4. Open **Results & JSON** to review the quality report and copy your links.

Use **Train a new version** to refine a saved word. Version-specific links
stay tied to their training run. The live links follow whichever saved
version you make live. If you only need to update the boundary model and
have the saved training data, choose **Retrain boundary only**.

## Use your models with Tater or Home Assistant

Manage your satellites and their wake words in
[Tater](https://github.com/TaterTotterson/Tater). The
[Home Assistant Satellites bridge](https://github.com/TaterTotterson/Tater-Home-Assistant-Satellites)
connects compatible satellites to Home Assistant Assist and lets you manage
their wake words there.

| Satellite firmware | Hardware | Wake detectors |
| --- | --- | --- |
| [Tater Native Firmware](https://github.com/TaterTotterson/Tater-Native-Firmware) | Voice PE, Satellite1, ReSpeaker XVF3800, S3-BOX-3, and original M5Stack Atom Echo (experimental) | MicroWakeWord |
| [Tater Echo Firmware](https://github.com/TaterTotterson/Tater-Echo-Firmware) | Supported Echo, Dot, Show, and Spot devices | MicroWakeWord, openWakeWord, NanoWakeWord, and dual modes |
| [Tater Linux Satellite](https://github.com/TaterTotterson/Tater-Linux-Satellite) | Linux hosts | MicroWakeWord, openWakeWord, NanoWakeWord, and dual modes |
| [Tater SAT1 RPi](https://github.com/TaterTotterson/Tater-SAT1-RPi) | Satellite1 HAT with Raspberry Pi | MicroWakeWord, openWakeWord, NanoWakeWord, and dual modes |
| [Tater ThirdReality Voice Firmware](https://github.com/TaterTotterson/Tater-ThirdReality-Voice-Firmware) | ThirdReality Voice & Music Assistant (S420) | MicroWakeWord, openWakeWord, NanoWakeWord, and dual modes |

Check your firmware's hardware list for boundary and verifier support. For
dual mode, train MWW and either openWakeWord (OWW) or NanoWakeWord (NWW).
NanoWakeWord offers CNN and GRU models. Both selected detectors must agree
before the satellite wakes.

### Which JSON link to use

| Link | Where it goes |
| --- | --- |
| **Tater bundle JSON** (`.wake-bundle.json`) | Tater or the Home Assistant bridge. It contains the available detectors, boundary, and verifier for the word. |
| **ESPHome JSON** (`.esphome.json`) | ESPHome's `micro_wake_word` configuration. Train MWW to export this link. |

Set **Trainer public URL** to an address your satellites can reach, such as
`http://192.168.1.50:8789`. Keep the Trainer reachable while using its links,
or host the JSON and its referenced model files at reachable URLs.
See the [bridge's wake-word setup guide](https://github.com/TaterTotterson/Tater-Home-Assistant-Satellites/blob/main/docs/user-guide.md#configure-wake-words).

If your satellite reports an active on-device verifier and it's working well,
you can turn off the offloaded speech-to-text (STT) wake check in Tater or
the bridge to avoid running two checks.

## Improve a word with recordings

Enable wake and close-miss capture in Tater or the bridge and set **Trainer
App URL** to the Trainer's LAN address. In **Captures**, play the clips and
check which word they belong to.

- **Add positive** keeps a genuine recording of the wake phrase.
- **Mark negative** keeps a false wake caused by a different phrase or sound.
- **Discard** removes a clip from the capture list.

Use **Samples** to import or trim recordings. Uploading clips works without
pairing. Pair the optional **Auto-training link** if you want new models
published back to Tater or the bridge automatically.
[Trainer-link guide](https://github.com/TaterTotterson/Tater-Home-Assistant-Satellites/blob/main/docs/user-guide.md#link-the-wake-word-trainer)

## Data and advanced setup

The host folder mounted at `/data` holds recordings, settings, cached
datasets, model files, and saved versions. Back up that folder to keep
your work. Use **Data & storage** to see disk use and clear rebuildable caches.

### Advanced command line

The Docker image also supports training without the web UI. Use a separate data
folder for CLI jobs, or stop the web server before a CLI job uses the same folder.

#### Check your GPU

```bash
docker run --rm --device=/dev/kfd --device=/dev/dri \
  ghcr.io/tatertotterson/microwakeword-amd:latest doctor
```

A successful check prints the GPU name and **FP16 self-test passed**. If it
fails, check the host driver and device mappings. Strix Halo users can check
[AMD's Ryzen kernel guidance](https://rocm.docs.amd.com/en/latest/reference/system-optimization/rdna3-5.html#required-linux-kernel-version).
See [AMD's Docker GPU setup](https://rocm.docs.amd.com/en/latest/install/docker-containers.html)
for device access and permissions.

To test Qwen speech generation, run the following. The first test downloads
the Qwen voice-design model and saves two WAVs in `trainer-cli-data/tts-smoke`.

```bash
mkdir -p trainer-cli-data
docker run --rm --device=/dev/kfd --device=/dev/dri --shm-size=2g \
  --mount "type=bind,src=$(pwd)/trainer-cli-data,dst=/data" \
  ghcr.io/tatertotterson/microwakeword-amd:latest tts-smoke "Hey Tater" --clips 2
```

#### Train without the web UI

For Pocket cloning, accept the [Pocket model agreement](https://huggingface.co/kyutai/pocket-tts)
and export `HF_TOKEN` in your shell. The example passes the variable through
to Docker.

```bash
mkdir -p trainer-cli-data
docker run --rm --init --device=/dev/kfd --device=/dev/dri --shm-size=2g \
  --mount "type=bind,src=$(pwd)/trainer-cli-data,dst=/data" -e HF_TOKEN \
  ghcr.io/tatertotterson/microwakeword-amd:latest train "Hey Tater"
```

The default trains all four detectors and writes bundles to
`trainer-cli-data/trained_wake_words`. Optional recordings go in
`trainer-cli-data/personal_samples` and `trainer-cli-data/negative_samples`.

| Option | What it does |
| --- | --- |
| `--models mww` | Train MWW and its boundary and verifier stages. Use `--models mww oww` to include openWakeWord. |
| `--language en` | Set the language for the wake phrase. |
| `--reject "Hey Tailor"` | Supply a similar phrase to reject. Repeat for multiple phrases. |
| `--tts piper` | Use CPU speech generation. Also pass `-e AMD_WAKE_TRAIN_DEVICE=cpu` before the image name to run detector training on the CPU. |
| `--samples`, `--training-steps` | Override the generated sample count or training steps. |

Run `docker run --rm ghcr.io/tatertotterson/microwakeword-amd:latest train --help`
to list every training option. Use `serve --help` for web server options.

#### GPU and storage details

- **ROCm GPU** runs Qwen TTS and model training for openWakeWord and NanoWakeWord
  CNN/GRU when the GPU is available. The companion detectors fall back to CPU
  training when ROCm is unavailable.
- **CPU** runs MicroWakeWord, wake-boundary and verifier training, speech
  quality checks, Pocket and Piper TTS, and ONNX feature extraction. MicroWakeWord
  validates in batches to limit peak RAM use.
- Keep separate data directories for the AMD and NVIDIA images. Each image
  installs its own training environments and can reuse its cached data.

The commands use the container's default user. To run as your Linux user, add
`--user "$(id -u):$(id -g)"`, `--group-add "$(stat -c %g /dev/kfd)"`, and
`-e HOME=/data` before the image name. Add the render device's group too if it
differs.

## Community training

Browse the [Tater Wake Words catalog](https://taterwakewords.com/) or request
a phrase in [Tater Wake Words on GitHub](https://github.com/TaterTotterson/Tater-Wake-Words).
To contribute training time, [request collaborator access](https://github.com/TaterTotterson/Tater-Wake-Words/issues/new),
then connect GitHub in **More → Community training**.
[Community training guide](https://github.com/TaterTotterson/microWakeWord-Trainer-Nvidia-Docker/blob/main/docs/community-training.md)

After verifying publication and closing the GitHub request, the worker
removes the job’s generated audio, features, checkpoints, and local results.
Shared inputs, saved personal words, and contribution history are preserved.
Jobs awaiting publication or issue closeout keep their workspaces for recovery.
For older published job folders, pause the worker and use **Clean up job data**.

## License and credits

The Dockerfile builds on ROCm 10.2 and a pinned revision of the
[NVIDIA Docker Trainer](https://github.com/TaterTotterson/microWakeWord-Trainer-Nvidia-Docker/tree/fd30edacd94c021538397974e8bfed5df1750555),
with AMD GPU, web UI, and training progress patches. Build from this checkout
with `docker build -t tater-wakeword-trainer-amd:dev .`.

- [What's New](WHATS_NEW.md)
- [Upstream credits and model notices](https://github.com/TaterTotterson/microWakeWord-Trainer-Nvidia-Docker/blob/main/docs/advanced.md#credits)
- [GNU Affero General Public License v3.0](LICENSE)
