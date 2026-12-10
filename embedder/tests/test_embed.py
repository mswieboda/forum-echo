from fastapi.testclient import TestClient

from app.main import DIM, MAX_BATCH, app

client = TestClient(app)


def embed(texts, kind="passage"):
    return client.post("/embed", json={"texts": texts, "kind": kind})


def test_returns_one_384_dimension_vector_per_text():
    response = embed(["Crystal 1.15 is out", "How do I write a shard?"])

    assert response.status_code == 200
    body = response.json()
    assert body["dim"] == DIM == 384
    assert len(body["vectors"]) == 2
    assert all(len(vector) == DIM for vector in body["vectors"])


def test_query_kind_embeds_differently_from_passage_kind():
    text = "Crystal release notes"

    passage = embed([text], kind="passage").json()["vectors"][0]
    query = embed([text], kind="query").json()["vectors"][0]

    assert passage != query


def test_rejects_a_batch_above_the_limit_with_422():
    response = embed(["text"] * (MAX_BATCH + 1))

    assert response.status_code == 422
