# forum-echo — Plan by Epics

> A **Community Voices** generator for the Crystal language forum (`forum.crystal-lang.org`). It writes what the
> community talked about in the last 7 days and predicts what it will talk about in the next 7. It produces two versions
> side by side: one from an LLM **without** retrieval (A) and one **with** retrieval from our pgvector store (B).

Status: **DRAFT v3**. Decisions settled. Ready to scaffold.

---

## 0. Decisions log

| # | Topic | Decision | Why |
|---|---|---|---|
| D0 | Community | Crystal forum, a Discourse site. Its public JSON API needs no auth | Structured, active, no scraping friction. LinkedIn, X and Discord were ruled out (auth walls, rate limits) |
| D1 | Backend | **Rails 8.1 API-only**, Ruby 3.4.x, **RSpec** | The language I know best, so every line is explainable |
| D1a | Embeddings | Small **Python FastAPI + fastembed** service, `BAAI/bge-small-en-v1.5` (384-d) | fastembed is the well-trodden option. The ML stays isolated behind one HTTP endpoint and Rails owns everything else |
| D1b | Jobs | **Solid Queue**, built into Rails 8. Runs inside Puma, stores its tables in the primary DB | No Redis, no extra container |
| D2 | LLM | **Groq** (OpenAI-compatible API), default model `openai/gpt-oss-120b` (Production; free tier 8K TPM / 200K TPD), plus a **mock** when no key is set | Free tier, fast. `llama-3.3-70b-versatile` reportedly left the free tier in Aug 2026. The mock lets the app run end to end without a key |
| D3 | 2-D map | **PCA** via `rumale-decomposition`, in Ruby | Deterministic and fast; explainable in one sentence. UMAP was rejected as slower, random and harder to explain |
| D4 | Fixtures | Commit only a **small, trimmed set of recorded Discourse responses**, used by tests (WebMock) | Tests need them anyway, and we don't republish a full week of other people's posts. Anonymize later if needed |
| D5 | A/B | **Display only**: A and B side by side, **no scoring or analysis** | The requirement is an in-app comparison; side by side meets it at the lowest cost |
| D6 | Frontend | Simple **React + Vite + TS** app: Ingest button, Generate button, two Markdown panes. Raw Markdown in `<pre>` first, rendered Markdown next | Smallest UI that shows the whole pipeline |
| D7 | Caching | **None.** Every Generate creates a new A/B pair from the live DB | Simpler; new replies land on old threads all the time anyway |
| D8 | Run model | **Docker Compose**: `db`, `embedder`, `backend`, `frontend` | Anyone can clone the repo and run one command; no need to install Ruby, Python and Node locally |
| D9 | Task runner | **No Makefile.** README uses plain `docker compose …`. App actions are **rake tasks** (`forum:ingest`, `forum:generate`) | Rake tasks are Ruby, testable, and call the same services as the UI |
| D10 | Time budget | **About 5 hours** total, timeboxed. Core first, then the later epics | Keeps scope from growing, while leaving time to learn, review and explain every part |
| D11 | Run docs | **`docs/current-wip/HOW_TO_RUN_CURRENTLY.md`** is updated at the end of every build step and is the source of truth for running and checking the current state. The README stays short and gets its quickstart in E10, distilled from it | The owner can follow along and test each step. The doc's history records how the project was built, without cluttering the README |
| D12 | Coverage guard | **Promoted from stretch to Core (E5).** The 3 most active topics in the window always get at least one chunk in Variant B's context, **inside** `RAG_TOKEN_BUDGET` | A *Community Voices* doc should reflect the busiest threads, not only those that match the 4 seed queries. Staying inside the budget keeps A + B under Groq's 8K TPM |
| D13 | Frontend styling & tests | **Tailwind CSS v4** via `tailwindcss` + `@tailwindcss/vite` (no PostCSS, no config file; `@import "tailwindcss"` in `src/index.css`), and `@tailwindcss/typography` for the rendered Markdown. Always dark, built-in Tailwind colors only, class strings inline in each component. Tests: **Vitest** with `@testing-library/react`, `@testing-library/dom` and `jsdom`, run by `npm test`. No component, icon, clsx or state libraries | Styling is not the point: plain utilities and move on. The test packages are the minimum to render a component and query it |
| D14 | Daily scheduled ingest | **Promoted from stretch to Core (E2)**, done after E10. A Solid Queue **dynamic recurring task** (`daily_ingest`, `IngestJob` every day at 12am CT / 1am ET, cron `0 0 * * * America/Chicago`), switched on and off from the page and **off by default**. On = its row exists in `solid_queue_recurring_tasks`; no table of our own. `GET`/`PUT /api/ingest_schedule`. `config/queue.yml` enables dynamic tasks. No CI | R4 asks to ingest the community's weekly data *automatically*; the buttons alone need a person. Daily, not weekly, because the window is a rolling 7 days. Off by default so a fresh clone doesn't call the forum unasked |

---

## 1. Requirements → Epic traceability

| # | Requirement | Covered by |
|---|---|---|
| R1 | Pick an active online community | D0 |
| R2 | Generate a **Community Voices Document** (past week + next-week prediction) | E6 Generation, E7 Frontend |
| R3 | Use **RAG** | E1 Embedder, E3 Chunk+Embed, E4 Data model, E5 Retrieval |
| R3a | Vector DB / vectorized Postgres table | E4 (`pgvector` + `neighbor` gem) |
| R3b | Flattened embedding visualization | E3 (PCA x/y stored), **E9** map UI *(later)* |
| R3c | Stats on most-retrieved embeddings | E5 (events + counter), **E8** leaderboard UI *(later)* |
| R4 | Automated ingestion | E2 (rake task, UI button, daily Solid Queue recurring task switched on from the page, D14) |
| R4b | Handle overly large data | E2 caps and filters, E3 hash dedupe, E5 token budget |
| R5 | A/B: no-RAG vs RAG, comparison in the app | E6 (two variants, same prompt), E7 (side-by-side panes) |
| — | `git clone` → README → local demo | E0 Foundation |
| — | Self-documenting code, unit tests, compact functions, Clean Code | E10 (applies to every epic) |
| — | Notes on the AI-assisted workflow | E10 (`docs/PROMPT_SAMPLES.md`) |
| — | Run and check each step as it lands | Every step (`docs/current-wip/HOW_TO_RUN_CURRENTLY.md`, D11) |

---

## 2. Architecture

```
 ┌──────────── frontend (React/Vite :5173) ── proxies /api → backend ────────────┐
 │  [Ingest] [Generate]      Pane A (no RAG)  |  Pane B (RAG)                    │
 └───────────────────────────────┬───────────────────────────────────────────────┘
                                 │ JSON
 ┌──────────── backend (Rails 8.1 API :3000, Solid Queue in Puma) ────────────────┐
 │                                                                               │
 │  IngestJob:  Discourse::Client ─► normalize ─► upsert topics/posts            │
 │              ─► Chunker ─► Embeddings::Client ──HTTP──► embedder (:8000)       │
 │              ─► save chunks (vector 384) ─► PcaProjector (x,y)                │
 │                                                                               │
 │  GenerateReportJob:                                                           │
 │     Variant A: PromptBuilder(no context) ─► LLM client ─► markdown A          │
 │     Variant B: Retriever (seed queries ─► embedder ─► pgvector top-k,         │
 │                log retrieval_events) ─► PromptBuilder(context) ─► LLM ─► B    │
 │                                       LLM client = Groq │ Mock                │
 └───────────────────────────────┬───────────────────────────────────────────────┘
                                 │ ActiveRecord + neighbor
                      ┌──────────▼──────────┐        ┌───────────────────────────┐
                      │ db: Postgres 17 +   │        │ embedder: FastAPI +       │
                      │ pgvector (:5432)    │        │ fastembed bge-small (:8000)│
                      └─────────────────────┘        └───────────────────────────┘
```

### Stack

| Layer | Choice |
|---|---|
| Backend | Rails 8.1 `--api`, Ruby 3.4.x, PostgreSQL adapter |
| Vector search | `pgvector/pgvector:pg17` image + `neighbor` gem (`has_neighbors :embedding`, `nearest_neighbors(..., distance: "cosine")`) |
| Jobs | Solid Queue (`SOLID_QUEUE_IN_PUMA=true`, tables in the primary DB). Tests use the `:test` adapter |
| HTTP clients | Faraday (Discourse, embedder, Groq) |
| HTML → text | Nokogiri |
| PCA | `rumale-decomposition` (uses `numo-narray`) |
| Embedder | Python 3.12, FastAPI, fastembed, `uv`; model baked into the image at build time |
| LLM | Groq `POST https://api.groq.com/openai/v1/chat/completions` via our own ~30-line Faraday client; `MockLlmClient` fallback |
| Frontend | React + Vite + TypeScript; `react-markdown`; Tailwind CSS v4 (`tailwindcss`, `@tailwindcss/vite`, `@tailwindcss/typography`) (D13) |
| Tests | RSpec + WebMock (backend), pytest (embedder, 2–3 tests), Vitest + `@testing-library/react` + `@testing-library/dom` + `jsdom` (frontend, minimal) |
| Lint | `rubocop-rails-omakase` (Rails 8 default), `ruff`, ESLint |

---

## 3. Epics

Tiers: **Core** = the end-to-end demo. **Later** = after core works (leaderboard first, then map). **Stretch** = only with time to spare.

### E0 — Foundation & Walking Skeleton · **Core**

**Goal:** `git clone` → `cp .env.example .env` → `docker compose up` gives four healthy services and a page in the browser.

- Repo layout per §4. Root `docker-compose.yml` with `db`, `embedder`, `backend`, `frontend`. Dev Dockerfiles with bind
  mounts so code edits reload. Healthchecks; `backend` waits for `db` and `embedder`.
- `rails new backend --api -d postgresql -T`, then add RSpec, WebMock, `neighbor`, `faraday`, `rumale-decomposition`.
- `enable_extension "vector"` migration. Solid Queue tables installed into the primary DB.
- `.env.example`: `GROQ_API_KEY=` (empty → mock), `GROQ_MODEL=openai/gpt-oss-120b`, `EMBEDDER_URL`,
  `INGEST_WINDOW_DAYS=7`, caps, `RAG_TOKEN_BUDGET`. `.env` is gitignored.
- `GET /api/health` reports DB, embedder reachability and `llm_provider: groq|mock`.
- Vite app with an `/api` proxy to `backend:3000`, so no CORS setup is needed.
- **Walking-skeleton check** (replaces the earlier 15-min spike): a rake task `forum:smoke` embeds 3 sentences through the
  embedder, saves them as vectors, runs a cosine nearest-neighbor query and a PCA, and prints the results. This proves
  Rails ↔ embedder ↔ pgvector ↔ Rumale all work together.

**Done when:** `docker compose up` is green, `forum:smoke` passes, and the frontend shows the health JSON.

---

### E1 — Embedder Service (Python) · **Core**

**Goal:** the only Python in the repo. Tiny, stateless, does one thing.

- `POST /embed` takes `{ "texts": [...], "kind": "passage" | "query" }` and returns `{ "model", "dim", "vectors": [[...]] }`.
  - For `kind: "query"` the service prepends BGE's query instruction
    (`"Represent this sentence for searching relevant passages: "`). This is explicit, so it's easy to explain.
  - Reject batches above a max size (e.g. 64) with a 422.
- `GET /health` returns the model name and dimension.
- The model downloads during `docker build`, so the first request isn't slow.
- pytest: vector shape and dimension, query vs passage path, batch limit.

**Done when:** `curl -XPOST :8000/embed` returns 384-d vectors, and the service is under ~60 lines.

---

### E2 — Ingestion: Discourse Crawler · **Core** (R4)

**Goal:** pull the last 7 days of forum activity into `topics` and `posts`, automatically and politely.

- `Discourse::Client` (Faraday): base URL from config, generic User-Agent, ~1 req/s throttle, retry with backoff on 429/5xx.
- **Topic discovery:** page through `/latest.json?page=N`, which is sorted by bump time. Stop once `bumped_at` is older
  than the window.
- **Topic detail:** `/t/{id}.json`. Its `post_stream.posts` holds only the first ~20 posts; fetch the rest via
  `/t/{id}/posts.json?post_ids[]=…`, batching IDs from `post_stream.stream`.
- `Discourse::PostNormalizer` (Nokogiri): `cooked` HTML → plain text. Drop quoted replies and images, mark code blocks.
  Keep author, `created_at`, `post_number`, `reply_to_post_number`, `like_count`, category and tags.
- **Window rule:** keep posts with `created_at ≥ now − 7d`. Always keep the topic's **first post as context**, even if
  older (`context_only: true`), because new replies on old threads are common.
- Upsert by Discourse IDs. Skip posts whose `content_hash` hasn't changed.
- `IngestRun` record: status (`queued/running/succeeded/failed`), counts, error, timestamps. The UI polls it.
- **Entry points:** `IngestJob` (Solid Queue), `POST /api/ingest_runs`, and `bin/rails forum:ingest`.
- **Daily schedule (D14):** `IngestSchedule` switches a Solid Queue dynamic recurring task (`IngestJob` every day at 12am
  CT, 1am ET) on and off. Off by default. `GET /api/ingest_schedule` and `PUT /api/ingest_schedule {enabled}`; a toggle under
  the page header says when it runs and when it runs next. `IngestJob` without a run creates its own.

**Large-data strategy (R4b)**
- Caps: `MAX_TOPICS_PER_RUN`, `MAX_POSTS_PER_TOPIC` (keep the first post, the most recent N and the most-liked N).
- Skip system/bot posts and very short posts ("+1", "thanks!") under a minimum length.
- Hash dedupe makes re-runs cheap. Retrieval (E5) caps LLM input by a token budget regardless of corpus size.

**Tests (WebMock + trimmed recorded fixtures in `spec/fixtures/discourse/`):** pagination stop condition, extra-posts
batching, window filter, first-post-as-context rule, normalizer, caps. No network in tests.

---

### E3 — Chunking, Embedding & Projection · **Core** (R3, R3b)

**Goal:** turn posts into retrieval-sized chunks with vectors and 2-D coordinates.

- `Chunker` (plain Ruby): **post-aware**. Packs consecutive posts of one topic in order up to ~400 tokens, and splits a
  single post only if it alone exceeds the limit. Because packing follows post order, new replies usually change only the
  topic's last chunk.
- Each chunk's embedded text starts with a **metadata header**:
  `[Topic: …] [Category: …] [Tags: …] [Posts #a–#b] [YYYY-MM-DD–YYYY-MM-DD]`. It helps retrieval and lets the LLM cite.
- Token count is a simple `chars / 4` estimate behind one method (`TokenEstimate.for(text)`).
- `content_hash = SHA256(header + text)`. Unchanged chunks are not re-embedded. A topic's chunks whose hash disappeared
  are deleted (accepted trade-off: their retrieval stats go with them).
- `Embeddings::Client` (Faraday → embedder) sends batches of 32.
- `PcaProjector`: after each ingest, fit PCA (2 components) on all chunk vectors in the window. Scale to [-1, 1] and
  save `x, y`. The map UI is E9; computing the coordinates now is cheap.

**Tests:** chunk boundaries, header format, hash stability, re-chunk behavior. Embedder client tested with WebMock. PCA
tested on a tiny hand-made matrix (shape, determinism).

---

### E4 — Data Model · **Core** (R3a, R3c)

| Table | Key columns |
|---|---|
| `topics` | `id` (Discourse id), `title`, `slug`, `category`, `tags` (array), `created_at`, `bumped_at`, `posts_count`, `url` |
| `posts` | `id` (Discourse id), `topic_id` FK, `post_number`, `author`, `posted_at`, `body_text`, `like_count`, `context_only`, `content_hash` |
| `chunks` | `id`, `topic_id` FK, `post_numbers` (int array), `header`, `body_text`, `token_estimate`, `content_hash` (unique), `embedding vector(384)`, `x`, `y`, `first_posted_at`, `last_posted_at`, `retrieval_count` (default 0) |
| `retrieval_events` | `id`, `chunk_id` FK, `report_id` FK, `query`, `rank`, `distance` (null for coverage-guard picks), `created_at` |
| `reports` | `id`, `status` (`queued/running/succeeded/rate_limited/failed`), `window_from`, `window_to`, `llm_provider`, `model`, `no_rag_markdown`, `rag_markdown`, `error_message`, `retry_after_seconds`, timestamps |
| `ingest_runs` | `id`, `status`, `started_at`, `finished_at`, `topics_seen`, `posts_upserted`, `chunks_embedded`, `error_message` |

- `Chunk` gets `has_neighbors :embedding`. HNSW index with `vector_cosine_ops`.
- One `reports` row holds **both** variants, so the A/B pair is a single record and the UI reads one object.
- `retrieval_events` is the source of truth. `retrieval_count` is a denormalized counter for the leaderboard.

**Tests:** model validations and scopes (`Chunk.in_window`), and a nearest-neighbor query against the test DB.

---

### E5 — Retrieval · **Core** (R3, R3c)

**Goal:** choose the most relevant evidence for Variant B within a token budget, and record what was chosen.

- **Seed queries** (configurable list):
  1. "new releases, announcements and roadmap"
  2. "bugs, errors and help requests"
  3. "shards, libraries and tooling"
  4. "language design proposals and debates"
- Each query is embedded with `kind: "query"`, then `Chunk.in_window.nearest_neighbors(:embedding, vec, distance: "cosine").first(k)`, k ≈ 8.
- **Coverage guard (Core, D12):** the **3 most active topics** in the window (most posts) always get at least one chunk.
  Each one's **best-distance query hit** goes in first; for one with no chunk among the query results, its **most
  recent chunk** goes in instead, so the budget can never squeeze a busy topic out. Guard chunks count **toward**
  `RAG_TOKEN_BUDGET`, not on top of it: at most ~1,200 of the 2,500 tokens. Guard picks that no query found are
  logged as retrieval events with `query: "coverage"` and no distance.
- Merge and deduplicate across queries, keeping each chunk's best distance. Fill the rest of `RAG_TOKEN_BUDGET`
  greedily by distance.
- **Token budget (sized to Groq free tier for `openai/gpt-oss-120b`: 30 RPM, 1K RPD, 8K TPM, 200K TPD,
  confirmed in console):** A + B per Generate must fit under **TPM**:
  `2 × (prompt ≈ 800) + RAG_TOKEN_BUDGET + 2 × (output + reasoning ≤ 1,500) < 8,000`
  → **`RAG_TOKEN_BUDGET=2500`**, total ≈ 7,100 tokens, ~900 headroom for estimate error.
  Output is capped with `GROQ_MAX_COMPLETION_TOKENS=1500`, which includes reasoning tokens.
  Allows ≈ 1 Generate per minute and ≈ 28 per day (200K ÷ 7.1K); a second click within the minute hits the 429 UX.
- In one transaction: insert a `retrieval_event` per selected chunk and increment `retrieval_count`.
- Returns a `RetrievedContext` (plain Ruby object) with the chunks and their topic URLs, for citations.
- *Stretch:* MMR diversity re-rank.

**Tests:** dedupe, budget cut-off, coverage guard (an active topic missing from the query results still gets its
latest chunk; no duplicate when it's already there; guard chunks count toward the budget), events and counter
increments. Uses a fake embeddings client.

---

### E6 — Generation & A/B Variants · **Core** (R2, R5)

**Goal:** produce two Markdown Community Voices Documents that differ **only** in retrieved context.

- **LLM clients** with the same interface (`#complete(system:, user:) → text`), injected through the constructor:
  - `Llm::GroqClient`: Faraday POST to the OpenAI-compatible chat completions endpoint. `gpt-oss` models are
    reasoning models: send `reasoning_effort: "low"` (fewer tokens toward TPM) and use only the final message content.
  - `Llm::MockClient`: used when `GROQ_API_KEY` is blank. Returns canned Markdown labeled **MOCK**. Variant B's mock
    lists the titles of the retrieved topics so the pipeline is still visible.
- **Fairness:** same model, same temperature (e.g. 0.3), same system prompt and output template. Only the context block
  differs:
  - **A (no RAG):** community description, date range, "use your general knowledge."
  - **B (RAG):** the same, plus the `RetrievedContext` chunks, with instructions to cite as `[Topic title](url)`.
- **Output = Markdown, not JSON.** There's no scoring, so a fixed section template is enough:
  ```markdown
  # Crystal Community Voices: {from} – {to}
  ## The week in one line
  ## What the community talked about (last 7 days)
  ### {Theme}
  ## What we expect next week
  - **Prediction**: why (confidence: low/medium/high)
  ```
- `PromptBuilder` holds the template text (in `app/prompts/`, versioned by file name).
- `GenerateReportJob` runs A, then B, **one after the other** to stay under per-minute token limits. It saves each result
  as it finishes.
- **Rate limits:** a Groq 429 raises `Llm::RateLimitedError` with `retry_after`, taken from the `retry-after` header when
  present. The report gets `status: rate_limited`, and the UI shows *"Groq free-tier limit hit, try again in N s."*
- **Entry points:** `POST /api/reports`, and `bin/rails forum:generate` (prints both Markdowns).

**Tests:** prompt assembly for A and B (B contains the context, A doesn't), Groq client request shape and 429 mapping
(WebMock), mock selection when there's no key, job status transitions.

---

### E7 — API & Frontend (core screens) · **Core**

**API**

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/health` | DB, embedder, LLM provider |
| `POST` | `/api/ingest_runs` | Enqueue an ingest, returns the run |
| `GET` | `/api/ingest_runs/:id` | Status and counts (polled) |
| `GET` | `/api/ingest_runs/latest` | Corpus freshness for the header: the newest run in any status (so a reload resumes polling), or `null` |
| `POST` | `/api/reports` | Enqueue a Generate, returns the report |
| `GET` | `/api/reports/:id` | Status and both Markdowns (polled) |
| `GET` | `/api/reports/latest` | Last `succeeded` report, shown on page load, or `null` |
| `GET` | `/api/ingest_schedule` | Daily ingest (D14): on/off, when it runs, next run (`null` when off) |
| `PUT` | `/api/ingest_schedule` | `{enabled: true\|false}` switches it; `400` without `enabled` |

Thin controllers: they validate, call a job or model, and render JSON. No logic in controllers.

**Frontend (single page)**
1. **Header:** last ingest time and counts, a **Mock/Groq badge**, and the **Ingest** button with live status (polls every 2s).
2. **Generate** button with live status. It's disabled while a report runs.
3. **Two panes side by side:** "A — LLM only" | "B — LLM + RAG". Step 1 shows raw Markdown in `<pre>`. Step 2 renders it
   with `react-markdown`.
4. **Error banner** for `failed` and `rate_limited` reports.

**Tests:** request specs for every endpoint, plus 1–2 Vitest tests for the panes and the rate-limit banner.

---

### E8 — Retrieval Stats Leaderboard · **Later #1** (R3c)

- `GET /api/chunks/top?limit=20` returns chunks by `retrieval_count`, with topic title, URL and a snippet.
- Frontend: a simple table under the panes. Optionally highlight the chunks used by the current report (from `retrieval_events`).
- *Stretch:* an "evidence used" list under pane B, with links to the forum.

### E9 — Embedding Map · **Later #2** (R3b)

- `GET /api/chunks/map` returns `x, y`, topic title, category, `retrieval_count` and whether the current report used the chunk.
- Frontend: a scatter plot (Recharts) colored by category, with point size = retrieval count. Hover shows the title and
  snippet; click opens the thread.
- *Stretch:* project the seed-query vectors onto the same map (`pca.transform`) to show what each query "looked at".

### E10 — Quality & Docs · **Core** (cross-cutting)

- **Clean Code in Rails terms:**
  - Plain Ruby service objects in `app/services/` with one public method each.
  - Dependencies such as the embedder client, LLM client and Discourse client are **injected through constructors** and
    default to the real ones. Specs pass fakes; duck typing does the job of formal interfaces.
  - Methods kept short (rubocop defaults), intention-revealing names, no comments that restate the code.
- RSpec throughout, with WebMock blocking all real HTTP in tests.
- **README:**
  - Quickstart (3 commands), distilled from `docs/current-wip/HOW_TO_RUN_CURRENTLY.md`, and how to get a free Groq key. The key
    never goes in the repo.
  - Architecture diagram and the decisions log (§0).
  - The rake tasks.
  - Known limitations.
  - *(Optional, your call)* a few personal observations on A vs B.
- `docs/current-wip/HOW_TO_RUN_CURRENTLY.md`: kept current at every step (D11); in E10, make sure it matches the final app.
- `docs/PROMPT_SAMPLES.md`: sample prompts showing how AI agents were used to plan and build the project.
- *Stretch:* GitHub Actions running rubocop + RSpec. (The daily ingest moved to Core: D14.)

---

## 4. Project skeleton (target)

```
forum-echo/
├── docker-compose.yml
├── .env.example
├── README.md
├── docs/
│   ├── PLAN_EPICS.md
│   ├── current-wip/                   # docs describing the current state of the build
│   │   ├── HOW_TO_RUN_CURRENTLY.md    # living run/check guide, updated every step
│   │   ├── BACKEND_DATA_MODEL.md              # ERD of the Rails models
│   │   └── E3_CHUNKS_EMBEDDINGS_MAP_EXPLAINED.md  # plain-language guide to E3 (chunks, embeddings, PCA)
│   └── PROMPT_SAMPLES.md
├── embedder/                          # the only Python
│   ├── pyproject.toml
│   ├── Dockerfile
│   ├── app/main.py                    # FastAPI: /embed, /health
│   └── tests/test_embed.py
├── backend/                           # Rails 8.1 API
│   ├── Dockerfile.dev
│   ├── Gemfile
│   ├── app/
│   │   ├── controllers/api/           # health, ingest_runs, reports, ingest_schedules, chunks
│   │   ├── jobs/                      # ingest_job.rb, generate_report_job.rb
│   │   ├── models/                    # topic, post, chunk, ingest_run, report, retrieval_event, ingest_schedule
│   │   ├── prompts/                   # community_voices_v1.md.erb, community_voices_v1_system.md
│   │   └── services/
│   │       ├── discourse/             # client.rb, post_normalizer.rb, topic_fetcher.rb
│   │       ├── ingestion/             # ingest_window.rb (orchestrates E2+E3)
│   │       ├── chunking/              # chunker.rb, token_estimate.rb, topic_rechunker.rb
│   │       ├── embeddings/            # client.rb
│   │       ├── projection/            # pca_projector.rb
│   │       ├── retrieval/             # retriever.rb, retrieved_context.rb
│   │       ├── llm/                   # groq_client.rb, mock_client.rb, rate_limited_error.rb
│   │       └── generation/            # prompt_builder.rb, report_generator.rb
│   ├── lib/tasks/forum.rake           # forum:smoke, forum:ingest, forum:generate
│   └── spec/
│       ├── fixtures/discourse/        # trimmed recorded responses
│       ├── services/ models/ jobs/ requests/
│       └── support/
└── frontend/                          # React + Vite + TS
    ├── package.json
    ├── vite.config.ts                 # /api proxy → backend:3000
    └── src/{api,components}/
```

---

## 5. Build order (~5 h)

| Step | Scope | Rough time |
|---|---|---|
| 1 | **E0 + E1**: compose up, Rails/Vite/embedder skeletons, `forum:smoke` green | 45 min |
| 2 | **E4 + E2**: migrations and models, Discourse fetch and normalize, `forum:ingest` on real data, record trimmed fixtures | 60 min |
| 3 | **E3**: chunk, embed and PCA inside the ingest | 30 min |
| 4 | **E5 + E6**: retrieval, prompts, mock then Groq, `forum:generate`. Check Groq limits and tune the budget | 60 min |
| 5 | **E7**: API endpoints and the single-page UI (raw → rendered Markdown) | 45 min |
| 6 | **E10**: README (from `docs/current-wip/HOW_TO_RUN_CURRENTLY.md`), missing tests, rubocop clean, a final real run | 30 min |
| 6b | **E2 daily ingest (D14)**: scheduled ingest with an on/off toggle on the page | 15 min |
| — | **Core total** | **≈ 4 h 30** |
| 7 | **E8** leaderboard | 20 min |
| 8 | **E9** embedding map | 40 min |
| — | Stretch: CI, evidence list | as time allows |

If time runs short, ship E8 and skip E9: the coordinates already exist in the DB, so the map can be described in the README
as a next step.

---

## 6. Open items / TODOs

- [x] Groq sign-up instructions in the README.
- [x] Groq model `openai/gpt-oss-120b` confirmed as Production. Limits recorded (30 RPM, 1K RPD, 8K TPM, 200K TPD).
  `RAG_TOKEN_BUDGET=2500` and `GROQ_MAX_COMPLETION_TOKENS=1500` set (E5).
- [x] Review the trimmed fixtures for anything sensitive (E2). Reviewed 2026-12-09: only public usernames and links to
  the author's own public project; no emails, real names or secrets. No changes.
- [x] Repo name: keep `forum-echo`.
- [x] **Decide in E5:** a long old first post (`context_only`) that fills a chunk by itself gets an old
  `last_posted_at`, so `Chunk.in_window` drops it from retrieval and the map; its replies are still found. Seen on the
  first E3 run: 4 of 23 chunks, in 2 of 5 topics. **Decided 2026-12-09: accepted.** Retrieval and the coverage guard
  use `Chunk.in_window` unchanged.
- [ ] **Give Variant B its own minute:** wait ~60 s between A and B inside the job (wait time injected, 0 in specs), so
  B no longer shares Groq's 8K TPM with A. That would allow `RAG_TOKEN_BUDGET` ≈ 5,000 (B ≈ 800 + 5,000 + 1,500).
  On the 2026-12-09 corpus, B would get ~14 of 19 in-window chunks (all 5 topics) instead of 7 (4 topics). Cost: each
  Generate takes ~1 min longer, ~20 Generates/day instead of 28, and one Solid Queue thread is held during the wait.
  ~10–15 min. Revisit after E7/E10 once real Groq output has been seen.
- [ ] **Known limitation:** with the HNSW index, `in_window` filters *after* the index scan, so on a large table a query
  can return fewer than k chunks. At the current size Postgres scans the whole table and this doesn't happen.
  (pgvector's iterative index scans would fix it if needed.)
