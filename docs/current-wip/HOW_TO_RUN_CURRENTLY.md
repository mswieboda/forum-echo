# How to run forum-echo (current state)

> **Living doc.** It describes what works **right now**, and is updated at the end of every build step (see
> `AGENTS.md`, *Run docs as we go*). Every command here has been run against the current code. Its git history is the
> step-by-step record of the build. The README gets a short quickstart distilled from this file in E10.

## Status

| Build step | Epics | State |
|---|---|---|
| 1 | E0 Foundation & walking skeleton, E1 Embedder | ✅ Done |
| 2 | E4 Data model, E2 Ingestion | ✅ Done |
| 3 | E3 Chunking, embedding & projection | ✅ Done |
| 4 | E5 Retrieval, E6 Generation | Next |
| 5–8 | E7, E10, then E8, E9 | Not started |

**What you can do today:** start the four services, embed text through the embedder, check the backend's health
endpoint (directly and through the frontend), run the walking-skeleton check `forum:smoke`
(Rails → embedder → pgvector → PCA), and **ingest the last 7 days of the Crystal forum** with `forum:ingest`. The
ingest stores topics and posts, packs the posts into **chunks**, embeds them (384-d vectors in pgvector) and gives each
in-window chunk **2-D map coordinates** (PCA). You can run a nearest-neighbour search over the real chunks from the
Rails runner. There is **no** retrieval for the LLM, report generation or real UI yet, and `reports` and
`retrieval_events` stay empty. New to chunks and embeddings? Read
[`E3_CHUNKS_EMBEDDINGS_MAP_EXPLAINED.md`](E3_CHUNKS_EMBEDDINGS_MAP_EXPLAINED.md) first.

## 1. Prerequisites

- Docker Desktop (Compose v2). Nothing else: Ruby, Python and Node all run inside containers.
- Free ports: `3000` (backend), `5173` (frontend), `8000` (embedder). Postgres is not published to the host.

## 2. Configure

```sh
cp .env.example .env
```

`GROQ_API_KEY` can stay empty: the app then reports `llm_provider: "mock"`. Groq isn't called by anything yet either
way. See the README for getting a free key.

## 3. Start

```sh
docker compose up -d --wait     # first run builds the images (a few minutes: gems, npm, embedding model)
docker compose ps
```

Expected: all four services `(healthy)`.

```
SERVICE    STATUS
backend    Up (healthy)    0.0.0.0:3000->3000/tcp
db         Up (healthy)    5432/tcp
embedder   Up (healthy)    0.0.0.0:8000->8000/tcp
frontend   Up (healthy)    0.0.0.0:5173->5173/tcp
```

On every start the backend runs `db:prepare` for the development **and** test databases (`forum_echo_development`,
`forum_echo_test`), then starts Puma with Solid Queue inside it.

## 4. Check it works

### Embedder (E1)

```sh
curl -s localhost:8000/health
# {"status":"ok","model":"BAAI/bge-small-en-v1.5","dim":384}

curl -s -XPOST localhost:8000/embed -H 'Content-Type: application/json' \
  -d '{"texts":["Crystal 1.15 is out","How do I write a shard?"],"kind":"passage"}' \
  | python3 -c 'import json,sys; b=json.load(sys.stdin); print(b["dim"], [len(v) for v in b["vectors"]])'
# 384 [384, 384]
```

That output reads: `dim` is 384, and you got back **one vector per text** (2 texts → 2 vectors), each 384 numbers
long. The Python one-liner prints only the sizes, because the raw response is ~768 floats. To see the numbers
themselves, drop the pipe and add `| head -c 300`.

- `"kind":"query"` prepends BGE's search instruction, so the same text gives a different vector.
- More than 64 texts in one request → HTTP `422`.

### Backend health (E0)

```sh
curl -s localhost:3000/api/health
# {"db":true,"embedder":true,"llm_provider":"groq"}     ("mock" when GROQ_API_KEY is empty)
```

`db` / `embedder` turn `false` if that service is down (try `docker compose stop embedder`, then `start` it again).

### Walking skeleton: `forum:smoke` (E0)

```sh
docker compose exec backend bin/rails forum:smoke
```

It embeds 3 sentences, stores them in a temporary pgvector table, finds the nearest one to a query by cosine distance,
and projects them to 2-D with PCA. The 3 sentences are a **fixed sample written into the task, not forum data**:
nothing fetches from the forum until E2. The check passes when the release sentence is nearest to the query.
Expected (numbers may differ slightly):

```
Embedded 3 sentences and 1 query (384 dimensions)

Cosine distance to "new version announcement":
  0.375  Crystal 1.15 has been released with faster compile times
  0.545  My shard fails to compile with a segmentation fault
  0.556  I baked sourdough bread this weekend

PCA to 2-D:
  (-0.308, -0.432)  Crystal 1.15 has been released with faster compile times
  (-0.287,  0.451)  My shard fails to compile with a segmentation fault
  ( 0.595, -0.019)  I baked sourdough bread this weekend

forum:smoke passed: Rails -> embedder -> pgvector -> Rumale all work together
```

It exits non-zero with `forum:smoke FAILED: …` if any part is wrong.

### Ingest the forum: `forum:ingest` (E2, E4, E3)

```sh
docker compose exec backend bin/rails forum:ingest
```

It reads the forum's public JSON API (no key needed), politely: about 1 request per second, a generic User-Agent, and
retries with backoff on HTTP 429/5xx. It pages through the latest topics until one was last bumped before the window
(`INGEST_WINDOW_DAYS=7`), stores each topic's posts from inside the window, then chunks, embeds and maps them (see
*Chunks, embeddings and the 2-D map* below). Expected shape (the counts depend on the forum's week; step 2 measured
10 topics and 43 posts in about 12 s; a real 5-topic example follows below):

```
Ingesting the last 7 days from https://forum.crystal-lang.org (up to 100 topics, about 1 request/s)...
IngestRun #<id> succeeded in <s>s: <t> topics seen, <p> posts inserted or updated, <c> chunks embedded
Database now holds <t> topics and <p> posts (<n> of them first posts kept as context)
Chunks: <c> stored, <w> in the window, <w> placed on the 2-D map
```

What it keeps, per topic:

- Replies **created** inside the window, minus automated posts (system users, "closed this topic" notices) and very
  short ones under 20 characters ("+1", "thanks!").
- The topic's **first post, always**. If it is older than the window it is stored with `context_only = true`, so a
  new reply on an old thread still has its question.
- At most `MAX_POSTS_PER_TOPIC` (50) posts: the first post, the most recent half and the most-liked rest.
- At most `MAX_TOPICS_PER_RUN` (100) topics.
- Post text is plain text from Discourse's HTML: quoted replies and images are dropped, code blocks are fenced with
  triple backticks.

**Fewer requests while trying things out:** cap the topics for one run with `-e`.

```sh
docker compose exec -e MAX_TOPICS_PER_RUN=5 backend bin/rails forum:ingest
# IngestRun #6 succeeded in 7s: 5 topics seen, 0 posts inserted or updated, 23 chunks embedded
# Database now holds 10 topics and 43 posts (5 of them first posts kept as context)
# Chunks: 23 stored, 19 in the window, 19 placed on the 2-D map
```

(Here the posts were already stored by an earlier run, so only the chunks were new. On an empty database the first
run also reports its posts as inserted.)

**Re-running is idempotent.** Topics and posts are upserted by their Discourse ids, and a post is only written when
its `content_hash` (a SHA-256 of its text), like count or context flag changed. Chunks work the same way: a chunk is
only embedded when its own `content_hash` is new. Run the same command twice: the second run reports `0 posts
inserted or updated` and `0 chunks embedded` (or a few, if someone replied or liked in between), and the totals don't
grow.

```
IngestRun #7 succeeded in 7s: 5 topics seen, 0 posts inserted or updated, 0 chunks embedded
Database now holds 10 topics and 43 posts (5 of them first posts kept as context)
Chunks: 23 stored, 19 in the window, 19 placed on the 2-D map
```

If the forum can't be reached, the command prints `forum:ingest FAILED: <error>`, exits non-zero, and the
`IngestRun` row is left `failed` with that error.

**Look at what was stored:**

```sh
docker compose exec db psql -U postgres -d forum_echo_development \
  -c "select id, status, topics_seen, posts_upserted, chunks_embedded, finished_at - started_at as took from ingest_runs order by id desc limit 4"
#  id |  status   | topics_seen | posts_upserted | chunks_embedded |      took
# ----+-----------+-------------+----------------+-----------------+-----------------
#   9 | succeeded |           5 |              0 |               1 | 00:00:07.219436
#   8 | failed    |           0 |              0 |               0 | 00:00:04.167728
#   7 | succeeded |           5 |              0 |               0 | 00:00:07.303191
#   6 | succeeded |           5 |              0 |              23 | 00:00:07.484293

docker compose exec db psql -U postgres -d forum_echo_development -c "select t.id, left(t.title, 45) as title,
  t.category, count(p.id) as posts, count(p.id) filter (where p.context_only) as context from topics t
  join posts p on p.topic_id = t.id group by t.id order by t.bumped_at desc limit 5"
#   id  |                     title                     |      category       | posts | context
# ------+-----------------------------------------------+---------------------+-------+---------
#  9601 | I'm archiving the GTK bindings                | Community           |    15 |       0
#  9536 | Crystal compiler memory experiments (- 13-18% | Crystal Contrib     |     8 |       1
#  9605 | Creating a UInt8 or other kind-specific int v | Help & Support      |     6 |       0
#  5168 | ISM - Ingenius System Manager (Linux)         | Community           |     2 |       1
#  9132 | Announcing the Fedora Crystal SIG & Matrix Ro | Package Maintainers |     2 |       1
```

Run 6 is the first ingest with E3 (23 chunks embedded), run 7 a re-run (0), run 8 failed with the embedder stopped,
and run 9 embedded only the one chunk that run 8 missed (see *Troubleshooting*).

Topic 5168 is the first-post rule at work: a thread from 2022 with one new reply this week is stored as its first
post (`context_only`) plus that reply.

```sh
docker compose exec db psql -U postgres -d forum_echo_development \
  -c "select post_number, author, posted_at::date, context_only, left(body_text, 40) as body from posts where topic_id = 5168 order by post_number"
#  post_number |   author   | posted_at  | context_only |                   body
# -------------+------------+------------+--------------+------------------------------------------
#            1 | Fulgurance | 2022-12-10 | t            | Hello, I’m happy to introduce my project
#           51 | Fulgurance | 2026-12-08 | f            | Hi everyone! I hope you are okay !      +
#              |            |            |              | I did
```

### Chunks, embeddings and the 2-D map (E3)

Every ingest also turns each topic's selected posts into **chunks** (the plain-language walkthrough is in
[`E3_CHUNKS_EMBEDDINGS_MAP_EXPLAINED.md`](E3_CHUNKS_EMBEDDINGS_MAP_EXPLAINED.md)):

- Posts are packed **in post order** into chunks of up to ~400 tokens (`characters ÷ 4`). A post is split only when
  it's too big on its own. Each post in a chunk starts with `Post #n by author:`.
- Each chunk's text starts with a **header**: `[Topic: …] [Category: …] [Tags: …] [Posts #a–#b] [YYYY-MM-DD–YYYY-MM-DD]`.
- Chunks are matched by `content_hash` (SHA-256 of header + text): unchanged ones are kept, new ones are embedded
  through the embedder in batches of 32, and the topic's chunks whose hash disappeared are deleted.
- After all topics, **PCA** squashes the in-window chunks' 384-d vectors to `x, y` in [-1, 1]. Chunks outside the
  window have `x, y` cleared.

**Look at the chunks** (sizes and positions vary with the forum's week):

```sh
docker compose exec db psql -U postgres -d forum_echo_development -c "select topic_id, post_numbers,
  token_estimate as tokens, round(x::numeric, 2) as x, round(y::numeric, 2) as y, left(header, 90) as header
  from chunks order by topic_id, id limit 8"
#  topic_id | post_numbers | tokens |   x   |   y   |                                          header
# ----------+--------------+--------+-------+-------+-------------------------------------------------------------------------------------------
#      5168 | {1,51}       |    384 | -0.10 | -0.34 | [Topic: ISM - Ingenius System Manager (Linux)] [Category: Community] [Tags: none] [Posts #
#      9132 | {1}          |    408 |       |       | [Topic: Announcing the Fedora Crystal SIG & Matrix Room (Fedora 46+ Readiness)] [Category:
#      9132 | {4}          |    429 |  0.32 | -1.00 | [Topic: Announcing the Fedora Crystal SIG & Matrix Room (Fedora 46+ Readiness)] [Category:
#      9132 | {4}          |    254 |  0.07 | -0.89 | [Topic: Announcing the Fedora Crystal SIG & Matrix Room (Fedora 46+ Readiness)] [Category:
#      9536 | {1}          |    398 |       |       | [Topic: Crystal compiler memory experiments (- 13-18% total, - 30-40% heap) for fun…] [Cat
#      9536 | {1}          |    411 |       |       | [Topic: Crystal compiler memory experiments (- 13-18% total, - 30-40% heap) for fun…] [Cat
#      9536 | {1}          |    412 |       |       | [Topic: Crystal compiler memory experiments (- 13-18% total, - 30-40% heap) for fun…] [Cat
#      9536 | {10,11}      |    330 |  0.20 |  0.07 | [Topic: Crystal compiler memory experiments (- 13-18% total, - 30-40% heap) for fun…] [Cat
```

How to read it:

- Topic **5168**: the old first post (2022) is packed with this week's reply into one chunk, `{1,51}`.
- Topic **9132**: post #4 was too long for one chunk, so it was split in two (`{4}` twice).
- Rows with **no x/y** are chunks outside the window: a long old first post that filled a chunk on its own (topic 9536's
  first post is split in three). They are stored, but the map and (later) retrieval only use in-window chunks.
- `tokens` is the estimate for header + text, so it can go a little over 400.

**Check every in-window chunk has a vector and map coordinates in [-1, 1]:**

```sh
docker compose exec db psql -U postgres -d forum_echo_development -c "select count(*) as in_window,
  count(*) filter (where vector_dims(embedding) = 384 and x between -1 and 1 and y between -1 and 1) as mapped
  from chunks where last_posted_at >= now() - interval '7 days'"
#  in_window | mapped
# -----------+--------
#         19 |     19
```

**Nearest-neighbour check over the real chunks.** Embed a question as a `query` and ask pgvector for the closest
in-window chunks by cosine distance (0 = same meaning). Pick words that are *not* in the topic titles, to see that it
matches by meaning:

```sh
docker compose exec backend bin/rails runner '
query = ARGV.first
vector = Embeddings::Client.new.embed([ query ], kind: "query").first
puts "Nearest chunks to \"#{query}\":"
Chunk.in_window.nearest_neighbors(:embedding, vector, distance: "cosine").includes(:topic).first(3).each do |chunk|
  puts format("  %.3f  %-45.45s  posts %s", chunk.neighbor_distance, chunk.topic.title, chunk.post_numbers.join(","))
end' "packaging Crystal for a Linux distribution"
```

Expected (distances and topics vary with the forum's week):

```
Nearest chunks to "packaging Crystal for a Linux distribution":
  0.238  Announcing the Fedora Crystal SIG & Matrix Ro  posts 4
  0.268  Announcing the Fedora Crystal SIG & Matrix Ro  posts 4
  0.279  ISM - Ingenius System Manager (Linux)          posts 1,51
```

Other queries tried on the same data: *"reducing how much RAM the compiler uses"* → the compiler memory experiments
topic (0.269); *"GUI toolkit library no longer maintained"* → *I'm archiving the GTK bindings* (0.328).

`ingest_runs.chunks_embedded` records how many chunks each run newly embedded. The `reports` and `retrieval_events`
tables exist but stay empty until E5/E6.

### Frontend (E0)

Open **http://localhost:5173**. The page shows **Backend health** with the same JSON as above. The browser calls
`/api/health` on the Vite server, which proxies it to `backend:3000` (so no CORS setup is needed).

## 5. Tests and lint

```sh
docker compose exec backend bin/rspec          # 78 examples, 0 failures (runs against forum_echo_test)
docker compose exec backend bin/rubocop        # no offenses
docker compose exec embedder uv run pytest     # 3 passed
docker compose exec embedder uv run ruff check .
docker compose exec frontend npm run lint      # ESLint; prints nothing when clean
```

No real network in specs: WebMock blocks it. The ingestion specs replay a few trimmed, recorded forum responses from
`backend/spec/fixtures/discourse/` (two topics, two listing pages, the category list). The embedder is replaced by a
fake (`spec/support/fake_embeddings.rb`) or by WebMock in the client's own spec, and PCA is tested on a tiny
hand-made matrix. The frontend has no tests yet
(Vitest arrives in E7).

## 6. Day to day

| I want to… | Run |
|---|---|
| Follow logs | `docker compose logs -f backend` (or `embedder`, `frontend`, `db`) |
| Pick up a Ruby/Python/TS code change | Nothing: bind mounts + reloaders pick it up |
| Pick up a change in `backend/config/` | `docker compose restart backend` |
| Pick up a new gem / npm package / Python dep | `docker compose up -d --build --wait` |
| Open a Rails console | `docker compose exec backend bin/rails console` |
| Look at the database | `docker compose exec db psql -U postgres -d forum_echo_development` |
| Stop everything | `docker compose down` |
| Stop and **wipe the database** | `docker compose down -v` |

## 7. Troubleshooting

- **A service isn't healthy:** `docker compose logs <service>`. The backend waits for `db` and `embedder` to be healthy
  first, and the frontend waits for the backend.
- **"Blocked hosts: backend:3000" from the frontend:** `config.hosts << "backend"` in
  `backend/config/environments/development.rb` allows the proxy's Host header; restart the backend after editing config.
- **`forum:ingest FAILED: Faraday::TooManyRequestsError` (or `ServerError`):** the forum kept answering 429/5xx after
  3 retries (it waits 2, 4 and 8 s, or the forum's `Retry-After`). Wait a minute and run it again; nothing is
  duplicated. `Faraday::ConnectionFailed` means the backend container has no internet access.
- **`forum:ingest FAILED: Faraday::ConnectionFailed: … embedder:8000`:** the embedder is down. Topics and posts
  already fetched are kept, but chunks are only added for topics before the failure. Start it again
  (`docker compose up -d --wait`) and re-run the ingest: it embeds the missing chunks and nothing else (tried: the
  re-run reported `1 chunks embedded`).
- **Specs say `database "forum_echo_test" does not exist`:** restart the backend (`docker compose restart backend`); its
  start command prepares the test database.
