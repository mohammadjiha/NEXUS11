# NEXUS's fine-tuned model behind llama.cpp's OpenAI-compatible server.
# Put the exported GGUF next to this file as nexus.gguf, then deploy (README).
FROM ghcr.io/ggml-org/llama.cpp:server
COPY nexus.gguf /models/nexus.gguf
# Cloud Run sends traffic to 8080. -c 4096: the longest prompt + plan fits.
# --jinja: use the model's own chat template (Qwen) for system/user turns.
CMD ["-m", "/models/nexus.gguf", "--host", "0.0.0.0", "--port", "8080", \
     "-c", "4096", "--jinja", "--parallel", "2"]
