FROM ghcr.io/astral-sh/uv:python3.12-bookworm-slim

WORKDIR /app
# Keep the virtualenv outside /app so the dev bind mount of ./embedder doesn't hide it.
ENV UV_PROJECT_ENVIRONMENT=/opt/venv \
    UV_LINK_MODE=copy \
    FASTEMBED_CACHE_PATH=/models

COPY pyproject.toml uv.lock ./
RUN uv sync --frozen

# Download the model at build time, so the first request isn't slow and runtime needs no network.
RUN uv run python -c "from fastembed import TextEmbedding; TextEmbedding('BAAI/bge-small-en-v1.5')"
ENV HF_HUB_OFFLINE=1

COPY . .

EXPOSE 8000
CMD ["uv", "run", "--frozen", "uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
