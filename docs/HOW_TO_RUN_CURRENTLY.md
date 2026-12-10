# How to run forum-echo (current state)

> **Living doc.** It describes what works **right now**, and is updated at the end of every build step (see
> `AGENTS.md`, *Run docs as we go*). Every command here has been run against the current code. Its git history is the
> step-by-step record of the build. The README gets a short quickstart distilled from this file in E10.

## Status

| Build step | Epics | State |
|---|---|---|
| 1 | E0 Foundation & walking skeleton, E1 Embedder | ✅ Done |
| 2 | E4 Data model, E2 Ingestion | ✅ Done |
| 3 | E3 Chunking, embedding & projection | Next |
| 4–8 | E5, E6, E7, E10, then E8, E9 | Not started |

**What you can do today:** start the four services, embed text through the embedder, check the backend's health
endpoint (directly and through the frontend), run the walking-skeleton check `forum:smoke`
(Rails → embedder → pgvector → PCA), and **ingest the last 7 days of the Crystal forum** into the `topics` and `posts`
tables with `forum:ingest`. All six tables exist, but only `topics`, `posts` and `ingest_runs` are filled so far:
there is **no** chunking or embedding of forum posts, report generation or real UI yet.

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

### Ingest the forum: `forum:ingest` (E2, E4)

```sh
docker compose exec backend bin/rails forum:ingest
```

It reads the forum's public JSON API (no key needed), politely: about 1 request per second, a generic User-Agent, and
retries with backoff on HTTP 429/5xx. It pages through the latest topics until one was last bumped before the window
(`INGEST_WINDOW_DAYS=7`), then stores each topic's posts from inside the window. Expected (counts vary with the
forum's week; a full run takes about 10–30 s):

```
Ingesting the last 7 days from https://forum.crystal-lang.org (up to 100 topics, about 1 request/s)...
IngestRun #3 succeeded in 12s: 10 topics seen, 10 posts inserted or updated
Database now holds 10 topics and 43 posts (5 of them first posts kept as context)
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
# IngestRun #1 succeeded in 7s: 5 topics seen, 33 posts inserted or updated
# Database now holds 5 topics and 33 posts (3 of them first posts kept as context)
```

**Re-running is idempotent.** Topics and posts are upserted by their Discourse ids, and a post is only written when
its `content_hash` (a SHA-256 of its text), like count or context flag changed. Run the same command twice: the second
run reports `0 posts inserted or updated` (or a few, if someone replied or liked in between) and the totals don't grow.

```
IngestRun #2 succeeded in 7s: 5 topics seen, 0 posts inserted or updated
Database now holds 5 topics and 33 posts (3 of them first posts kept as context)
```

If the forum can't be reached, the command prints `forum:ingest FAILED: <error>`, exits non-zero, and the
`IngestRun` row is left `failed` with that error.

**Look at what was stored:**

```sh
docker compose exec db psql -U postgres -d forum_echo_development \
  -c "select id, status, topics_seen, posts_upserted, finished_at - started_at as took from ingest_runs order by id"
#  id |  status   | topics_seen | posts_upserted |      took
# ----+-----------+-------------+----------------+-----------------
#   1 | succeeded |           5 |             33 | 00:00:07.246443
#   2 | succeeded |           5 |              0 | 00:00:07.226196
#   3 | succeeded |          10 |             10 | 00:00:12.24113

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

The other E4 tables (`chunks` with its 384-d `embedding` and HNSW cosine index, `reports`, `retrieval_events`) exist
but stay empty until E3 and later steps fill them.

### Frontend (E0)

Open **http://localhost:5173**. The page shows **Backend health** with the same JSON as above. The browser calls
`/api/health` on the Vite server, which proxies it to `backend:3000` (so no CORS setup is needed).

## 5. Tests and lint

```sh
docker compose exec backend bin/rspec          # 53 examples, 0 failures (runs against forum_echo_test)
docker compose exec backend bin/rubocop        # no offenses
docker compose exec embedder uv run pytest     # 3 passed
docker compose exec embedder uv run ruff check .
docker compose exec frontend npm run lint      # ESLint; prints nothing when clean
```

No real network in specs: WebMock blocks it. The ingestion specs replay a few trimmed, recorded forum responses from
`backend/spec/fixtures/discourse/` (two topics, two listing pages, the category list). The frontend has no tests yet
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
- **Specs say `database "forum_echo_test" does not exist`:** restart the backend (`docker compose restart backend`); its
  start command prepares the test database.
