"""Embedding service: the only Python in forum-echo. Stateless; turns texts into vectors."""

from typing import Literal

from fastapi import FastAPI
from fastembed import TextEmbedding
from pydantic import BaseModel, Field

MODEL_NAME = "BAAI/bge-small-en-v1.5"
DIM = 384
MAX_BATCH = 64
# BGE models expect this instruction in front of search queries, but not in front of passages.
QUERY_INSTRUCTION = "Represent this sentence for searching relevant passages: "

# Loaded once at startup from the cache baked into the image (see Dockerfile).
model = TextEmbedding(MODEL_NAME)
app = FastAPI(title="forum-echo embedder")


class EmbedRequest(BaseModel):
    # Pydantic answers 422 when the batch is larger than MAX_BATCH.
    texts: list[str] = Field(max_length=MAX_BATCH)
    kind: Literal["passage", "query"] = "passage"


@app.get("/health")
def health() -> dict:
    return {"status": "ok", "model": MODEL_NAME, "dim": DIM}


@app.post("/embed")
def embed(request: EmbedRequest) -> dict:
    texts = request.texts
    if request.kind == "query":
        texts = [QUERY_INSTRUCTION + text for text in texts]
    vectors = [vector.tolist() for vector in model.embed(texts)]
    return {"model": MODEL_NAME, "dim": DIM, "vectors": vectors}
