# NEXUS's fine-tuned model behind llama.cpp's OpenAI-compatible server.
# Put the exported GGUF next to this file as nexus.gguf, then deploy (README).
FROM ghcr.io/ggml-org/llama.cpp:server
COPY nexus.gguf /models/nexus.gguf
# Cloud Run sends traffic to 8080. -c 4096: the longest prompt + plan fits.
# --parallel 1 -t 8: one request at a time on all 8 vCPUs (README); a plan
# took 32-44 s on 6, ~2x slower when two share an instance.
# --jinja: use the model's own chat template (Qwen) for system/user turns.
# --reasoning-budget 0: Qwen thinks before answering by default, and the
# fine-tune never learned to; left on it spends max_tokens musing in English.
# --no-mmap: read the whole model into memory before /health answers. Mapped,
# Cloud Run pages it in from the lazily streamed image during the first
# requests: 40-45 s each instead of 22-26 s.
CMD ["-m", "/models/nexus.gguf", "--host", "0.0.0.0", "--port", "8080", \
     "-c", "4096", "--jinja", "--parallel", "1", "-t", "8", "--reasoning-budget", "0", "--no-mmap"]
