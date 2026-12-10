#!/usr/bin/env python3
"""Command-line and web entry points for the AMD Docker Trainer."""

import argparse
import json
import os
from pathlib import Path
import shlex
import signal
import subprocess
import sys
import tempfile

SOURCE = Path("/opt/trainer")
COMPANIONS = Path("/opt/trainer-companions")
ROCM_PYTHON_PATH = Path(__file__).with_name("rocm-python")
MODELS = ("mww", "oww", "nww-cnn", "nww-gru")


def rocm_python():
    return ROCM_PYTHON_PATH.read_text(encoding="utf-8").strip()


def configure_companion_training(data):
    policy = os.environ.get("AMD_WAKE_TRAIN_DEVICE", "auto")
    if policy not in ("auto", "cpu"):
        raise RuntimeError("AMD_WAKE_TRAIN_DEVICE must be auto or cpu.")
    if policy == "auto":
        probe = subprocess.run([
            rocm_python(), "-c",
            "import torch; raise SystemExit(0 if torch.version.hip and torch.cuda.is_available() else 1)",
        ], capture_output=True)
        if probe.returncode == 0:
            os.environ.update({
                "TATER_COMPANION_ROCM_PYTHON": rocm_python(),
                "TATER_OWW_TRAINER_DIR": str(COMPANIONS / "openwakeword"),
                "TATER_NWW_TRAINER_DIR": str(COMPANIONS / "nanowakeword"),
                "OWW_VENV_DIR": str(data / "openwakeword" / ".venv-rocm"),
                "NWW_VENV_DIR": str(data / "nanowakeword" / ".venv-rocm"),
                "OWW_FORCE_CPU": "",
                "NWW_FORCE_CPU": "",
                "OWW_TORCH_CUDA": "",
                "NWW_TORCH_CUDA": "",
                "NWW_TORCH_DEVICE": "cuda",
                "OWW_FEATURE_DEVICE": "cpu",
                "NWW_FEATURE_DEVICE": "cpu",
                "OWW_PIPER_DEVICE": "cpu",
            })
            print("openWakeWord and NanoWakeWord model training: ROCm GPU", flush=True)
            return
    os.environ.pop("TATER_COMPANION_ROCM_PYTHON", None)
    os.environ.update({"OWW_FORCE_CPU": "1", "NWW_FORCE_CPU": "1", "NWW_TORCH_DEVICE": "cpu"})
    print("openWakeWord and NanoWakeWord model training: CPU", flush=True)


def check_gpu():
    """Exercise the same PyTorch build used by the Qwen worker."""
    probe = """
import torch

if not torch.version.hip or not torch.cuda.is_available():
    raise SystemExit("ROCm GPU unavailable. Check the host kernel, GPU support and Docker device mappings.")
device = torch.cuda.get_device_properties(0)
matrix = torch.ones((32, 32), device="cuda", dtype=torch.float16)
result = (matrix @ matrix)[0, 0].item()
if result != 32:
    raise SystemExit("ROCm FP16 self-test failed")
print(f"ROCm {torch.version.hip} · {device.name} · {device.gcnArchName} · FP16 self-test passed")
"""
    subprocess.run([rocm_python(), "-c", probe], check=True)


def positive_int(value):
    number = int(value)
    if number < 1:
        raise argparse.ArgumentTypeError("must be a positive integer")
    return number


def port_number(value):
    port = positive_int(value)
    if port > 65535:
        raise argparse.ArgumentTypeError("must be a port from 1 to 65535")
    return port


def parser_for_cli():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    default_data = Path(os.environ.get("DATA_DIR", "/data"))
    web = commands.add_parser("serve", help="Start the Trainer web UI")
    web.add_argument("--host", default=os.environ.get("REC_HOST", "0.0.0.0"))
    web.add_argument("--port", type=port_number, default=os.environ.get("REC_PORT", "8789"))
    web.add_argument("--data-dir", type=Path, default=default_data)
    commands.add_parser("doctor", help="Verify ROCm access and FP16 compute")
    smoke = commands.add_parser("tts-smoke", help="Generate a small Qwen voice-design sample on ROCm")
    smoke.add_argument("phrase")
    smoke.add_argument("--clips", type=positive_int, default=2)
    smoke.add_argument("--output", type=Path)
    smoke.add_argument("--data-dir", type=Path, default=default_data)
    train = commands.add_parser("train", help="Train and export a wake bundle")
    train.add_argument("phrase")
    train.add_argument("--data-dir", type=Path, default=default_data)
    train.add_argument("--language", default="en")
    train.add_argument("--samples", type=positive_int, default=50000)
    train.add_argument("--training-steps", type=positive_int, default=80000)
    train.add_argument("--batch-size", type=positive_int, default=4)
    train.add_argument("--tts", choices=("hybrid", "piper_pocket", "piper"), default="hybrid")
    train.add_argument("--child-voice-mix", choices=("balanced", "off"), default="balanced")
    train.add_argument("--accent", default="mixed")
    train.add_argument("--reject", action="append", default=[], metavar="PHRASE")
    train.add_argument("--models", nargs="+", choices=MODELS, default=list(MODELS))
    return parser


def tts_smoke(args):
    check_gpu()
    data = args.data_dir.resolve()
    output = (args.output or data / "tts-smoke").resolve()
    output.mkdir(parents=True, exist_ok=True)
    env = os.environ | {"HF_HOME": str(data / ".cache/huggingface")}
    # One sample per inference keeps the probe suitable for smaller GPUs.
    with tempfile.TemporaryDirectory(prefix="qwen-smoke-") as temp:
        inputs = Path(temp) / "inputs.jsonl"
        with inputs.open("w", encoding="utf-8") as stream:
            for index in range(args.clips):
                record = {
                    "id": f"sample-{index + 1:03}", "text": args.phrase,
                    "language_name": "English", "seed": 1200 + index,
                    "instruct": "A natural English-speaking adult voice saying a short wake phrase clearly.",
                }
                stream.write(json.dumps(record) + "\n")
        subprocess.run([
            rocm_python(), str(SOURCE / "cli/tts_qwen_worker.py"),
            "--mode", "direct", "--input-jsonl", str(inputs), "--output-dir", str(output),
            "--batch-size", "1",
        ], env=env, check=True)
    print(f"Qwen WAV files: {output}", flush=True)


def configure_trainer(data, training_options=()):
    for name in ("personal_samples", "negative_samples"):
        (data / name).mkdir(exist_ok=True)

    command = shlex.join([str(SOURCE / "train_wake_word"), f"--data-dir={data}", *training_options])
    os.environ.update({
        "DATA_DIR": str(data),
        "WAKEWORD_TRAINER_DATA_DIR": str(data),
        "TATER_WAKE_DATA_DIR": str(data),
        "TRAINED_WAKE_WORDS_DIR": str(data / "trained_wake_words"),
        "TRAIN_CMD": f"source {shlex.quote(str(data / '.venv/bin/activate'))} && {command}",
        "TATER_ROCM_PYTHON": rocm_python(),
        "PIP_EXTRA_INDEX_URL": "https://download.pytorch.org/whl/cpu",
    })
    configure_companion_training(data)


def reserve_data_directory(data):
    sys.path.insert(0, str(SOURCE))
    from community_api import acquire_file_slot

    slot = acquire_file_slot(data / "trainer-instance.lock")
    if slot is None:
        raise RuntimeError("This data directory is already in use by a Trainer. Choose a separate data directory or stop the other Trainer first.")
    return slot


def serve(args):
    data = args.data_dir.resolve()
    with reserve_data_directory(data) as slot:
        configure_trainer(data)
        os.set_inheritable(slot.fileno(), True)  # Keep the workspace reserved across exec.
        os.execv(sys.executable, [
            sys.executable, "-m", "uvicorn", "trainer_server:app", "--app-dir", str(SOURCE),
            "--host", args.host, "--port", str(args.port), "--timeout-graceful-shutdown", "20",
        ])


def train_bundle(args):
    if args.tts == "hybrid":
        check_gpu()
    data = args.data_dir.resolve()
    with reserve_data_directory(data):
        train_in_workspace(args, data)


def train_in_workspace(args, data):
    trained = data / "trained_wake_words"
    configure_trainer(data, (
        f"--samples={args.samples}", f"--training-steps={args.training_steps}", f"--batch-size={args.batch_size}",
    ))
    os.environ["MWW_CHILD_VOICE_MIX"] = args.child_voice_mix

    from community_api import acquire_file_slot, release_file_slot
    from room_verifier import suggest_reject_phrases
    import trainer_server as server
    from wake_bundle import load_bundle

    safe_word = server.safe_name(args.phrase)
    slot = acquire_file_slot(data / "training.lock")
    if slot is None:
        raise RuntimeError("This Trainer data directory already has an active training job")

    def stop(_signum, _frame):
        server.TRAINING_STOP_EVENT.set()
        if server.TRAINING_PROCESS is not None:
            server._terminate_training_process_tree(server.TRAINING_PROCESS)
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    append_log = server._append_train_log

    def log(line):
        print(str(line).rstrip(), flush=True)
        return append_log(line)

    server._append_train_log = log
    server.STATE["raw_phrase"] = args.phrase
    try:
        server._run_training_background(
            safe_word, args.language, allow_no_personal=True, tts_mode=args.tts,
            english_accent=args.accent,
            generated_negative_phrases=args.reject or suggest_reject_phrases(args.phrase, args.language),
            train_microwakeword="mww" in args.models, train_openwakeword="oww" in args.models,
            train_nanowakeword_cnn="nww-cnn" in args.models, train_nanowakeword_gru="nww-gru" in args.models,
        )
        if server.STATE["training"]["exit_code"] != 0:
            raise RuntimeError(f"Training failed. See {data / 'recorder_training.log'}")
        if not load_bundle(trained, safe_word):
            raise RuntimeError(f"The training run did not export a wake bundle for {safe_word}")
        print(f"Wake bundle: {trained / (safe_word + '.wake-bundle.json')}", flush=True)
    finally:
        release_file_slot(slot)


def main():
    parser = parser_for_cli()
    args = parser.parse_args()
    if getattr(args, "phrase", None) is not None:
        args.phrase = args.phrase.strip()
        if not args.phrase or len(args.phrase) > 160 or any(ord(c) < 32 for c in args.phrase):
            parser.error("wake phrase must contain 1–160 printable characters")
    try:
        commands = {"serve": serve, "doctor": lambda _: check_gpu(), "tts-smoke": tts_smoke, "train": train_bundle}
        commands[args.command](args)
        return 0
    except KeyboardInterrupt:
        return 130
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        print(f"AMD Trainer: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
