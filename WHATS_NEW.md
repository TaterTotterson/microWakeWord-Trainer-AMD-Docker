First public AMD Docker Trainer release. Run the web UI or train from the command line on a Linux host with a supported AMD GPU.

- ROCm accelerates Qwen speech generation and openWakeWord and NanoWakeWord model training.
- Train MicroWakeWord, openWakeWord, and NanoWakeWord CNN and GRU, with wake boundary and verifier assets when available.
- Community publishing generates the ESPHome JSON and validates the models before adding them to the catalog. It can reuse a complete training run if publishing needs a retry.
- Initial hardware testing used a Ryzen AI Max+ 395 with Radeon 8060S graphics (Strix Halo). Use `doctor` to check other AMD GPUs.
