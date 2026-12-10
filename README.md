# forum-echo

A **Community Voices** generator for the [Crystal language forum](https://forum.crystal-lang.org). It summarizes what the
community talked about in the last 7 days and predicts what it will talk about next. It shows two versions side by side:
an LLM on its own (A) and the same LLM using retrieved forum posts (B, RAG).

A and B use the same model, temperature, system prompt and output template. **Only the context differs**, so the page
shows what retrieval adds: A writes plausible-sounding but invented news, while B reports the week's real threads and
links to them.

## Quickstart

You need Docker Desktop (Compose v2) and free ports `3000`, `5173` and `8000`. Ruby, Python and Node all run in
containers.

```sh
git clone <this repo> forum-echo && cd forum-echo
cp .env.example .env              # required; a free Groq key in GROQ_API_KEY is optional (see below)
docker compose up -d --wait       # the first run builds the images: a few minutes (gems, npm, embedding model)
```

Then open **http://localhost:5173**:

1. Click **Ingest**. It reads the last 7 days of the forum (about 12 s, about 1 request per second to the forum).
2. Click **Generate**. **A — LLM only** and **B — LLM + RAG** fill in side by side (about 5 s on Groq).
3. *Optional:* switch **Daily ingest** on. The app then ingests by itself every day at 12am CT (1am ET). It's off by default.

`docker compose ps` should show all four services `(healthy)`. To stop, run `docker compose down`. Add `-v` to also wipe
the database.

The full run-and-check guide is [`docs/current-wip/HOW_TO_RUN_CURRENTLY.md`](docs/current-wip/HOW_TO_RUN_CURRENTLY.md).
It covers every command with its expected output, the JSON API, the database queries and troubleshooting.

## Getting a free Groq API key

The app uses [Groq](https://groq.com) to run the LLM (`openai/gpt-oss-120b`). Groq's free tier is enough for this app,
and no credit card is needed.

1. Sign up at **https://console.groq.com**.
2. Open **API Keys** (https://console.groq.com/keys) and click **Create API Key**. Copy it; it's only shown once.
3. Paste it into `.env` (created by `cp .env.example .env`), then restart the backend:
   ```sh
   GROQ_API_KEY=gsk_your_key_here
   ```
   ```sh
   docker compose up -d --wait backend
   ```

`.env` is gitignored, so the key never goes in the repo.

**No key?** Leave `GROQ_API_KEY` empty. The app still runs end to end using a built-in **mock** LLM that returns
placeholder text in the report's layout. The page shows a **Mock** badge so it's obvious. B's mock lists the topics it was
sent, so you can still see retrieval working.

**"Free-tier limit hit"?** Groq's free tier allows 8,000 tokens per minute, and one Generate uses about 5,000. A second
Generate within the same minute is refused. The page shows the wait in seconds and keeps A's text. Wait, then click
**Generate** again.

## Demo
screenshot:

<img width="631" height="624" alt="forum-echo-preview" src="https://github.com/user-attachments/assets/bd70562f-d996-4826-9b49-c0846a4647b7" />

screenshare:


https://github.com/user-attachments/assets/99411ee8-5c89-4ab2-824b-eacac94dd029



## How it works

```
 ┌──────────── frontend: React + Vite :5173, proxies /api to the backend ───────────────┐
 │  [Ingest] [Generate]           Pane A (LLM only)  |  Pane B (LLM + RAG)              │
 └──────────────────────────────────────────┬───────────────────────────────────────────┘
                                            │ JSON, polled every 2 s
 ┌──────────── backend: Rails 8.1 API :3000, Solid Queue jobs inside Puma ──────────────┐
 │                                                                                      │
 │  IngestJob:  Discourse::Client ─► normalize ─► upsert topics and posts               │
 │              ─► Chunker ─► Embeddings::Client ──HTTP──► embedder                     │
 │              ─► save chunks (vector 384) ─► PcaProjector (x, y)                      │
 │                                                                                      │
 │  GenerateReportJob:                                                                  │
 │    A: PromptBuilder (no context) ─► LLM ─► Markdown A                                │
 │    B: Retriever (4 seed queries ─► embedder ─► pgvector top-k, logs retrieval_events)│
 │       ─► PromptBuilder (with context) ─► LLM ─► Markdown B                           │
 │                                        LLM = Llm::GroqClient or Llm::MockClient      │
 └──────────────────────────────────────────┬───────────────────────────────────────────┘
                                            │ ActiveRecord + neighbor
                ┌───────────────────────────▼──┐           ┌──────────────────────────────────┐
                │ db: Postgres 17 + pgvector   │           │ embedder: FastAPI + fastembed    │
                │ (not published to the host)  │           │ bge-small-en-v1.5, 384-d (:8000) │
                └──────────────────────────────┘           └──────────────────────────────────┘
```

**Ingest** pages through the forum's public JSON API (no key) until topics were last active before the window. It
keeps each topic's replies from the last 7 days plus its first post as context, and skips bot and "+1"-sized posts. It
packs the posts into ~400-token chunks, each with a `[Topic] [Category] [Tags] [Posts] [Dates]` header, and embeds
only the chunks whose content hash is new. Last, it projects the window's chunk vectors to 2-D with PCA. It runs from
the **Ingest** button, from `forum:ingest`, or by itself every day once **Daily ingest** is on. That switch adds or
removes a Solid Queue recurring task, which the scheduler inside Puma picks up without a restart.

**Generate** writes A first, from a prompt with no forum context. Then it retrieves B's context: 4 seed queries ("new
releases…", "bugs, errors and help requests", "shards, libraries and tooling", "language design proposals…") each
find their 8 nearest chunks by cosine distance. The 3 busiest topics are always included. The rest of a
2,500-token budget is filled by distance. B gets the same prompt plus those chunks, each under a `Source: [title](url)`
line, and is told to cite them. Every chunk B used is logged in `retrieval_events`, and its `retrieval_count` goes up.
The page lists the most-retrieved chunks under the panes (click its title to fold it), marking the ones the current
report used.

More detail: [the data model](docs/current-wip/BACKEND_DATA_MODEL.md) and
[chunks, embeddings and the 2-D map, in plain language](docs/current-wip/E3_CHUNKS_EMBEDDINGS_MAP_EXPLAINED.md).

## Rake tasks

Everything the page does also works from the command line:

| Command | What it does |
|---|---|
| `docker compose exec backend bin/rails forum:smoke` | Walking-skeleton check: embeds 3 fixed sentences, stores them in pgvector, finds the nearest to a query, runs a PCA |
| `docker compose exec backend bin/rails forum:ingest` | Ingests the last 7 days of the forum and prints the run's counts. Safe to re-run: nothing is duplicated or re-embedded |
| `docker compose exec backend bin/rails forum:generate` | Creates a report and prints A, B and the list of chunks B was given |

Add `-e GROQ_API_KEY=` after `exec` to run one Generate on the mock, or `-e MAX_TOPICS_PER_RUN=5` to ingest fewer
topics.

## Tests and lint

```sh
docker compose exec backend bin/rspec          # RSpec; WebMock blocks all real network
docker compose exec backend bin/rubocop
docker compose exec embedder uv run pytest
docker compose exec embedder uv run ruff check .
docker compose exec frontend npm test          # Vitest
docker compose exec frontend npm run lint      # ESLint
```

The specs never call the forum, the embedder or Groq. Forum responses come from small, trimmed recorded fixtures in
`backend/spec/fixtures/discourse/`. The embedder and the LLM are replaced by fakes or by WebMock stubs.

## Key decisions

The full log, with the reasoning for each decision, is §0 of [`docs/PLAN_EPICS.md`](docs/PLAN_EPICS.md).

| # | Decision | Why |
|---|---|---|
| D0 | The Crystal forum, a Discourse site | Its public JSON API needs no auth, and it's active and structured |
| D1 | Rails 8.1 API-only, Ruby 3.4, RSpec | The language the owner knows best, so every line is explainable |
| D1a | A small Python FastAPI + fastembed service for embeddings (`BAAI/bge-small-en-v1.5`, 384-d) | The well-trodden option; the ML stays behind one HTTP endpoint and Rails owns everything else |
| D1b | Solid Queue, running inside Puma, tables in the main database | Built into Rails 8: no Redis, no extra container |
| D2 | Groq (`openai/gpt-oss-120b`), with a mock when no key is set | Free tier and fast; the mock lets anyone run the app without a key |
| D3 | PCA (`rumale-decomposition`) for the 2-D map | Deterministic, fast, explainable in one sentence |
| D4 | Commit only small, trimmed forum fixtures, for tests | Tests need them, and the repo shouldn't republish a week of other people's posts |
| D5 | A/B is display only: side by side, no scoring | The requirement is an in-app comparison, and this is the cheapest way to meet it |
| D6, D13 | One React + Vite + TS page, Tailwind CSS, rendered Markdown | The smallest UI that shows the whole pipeline |
| D7 | No caching: every Generate makes a fresh A/B pair | Simpler, and new replies land on old threads all the time |
| D8, D9 | Docker Compose with four services; rake tasks, no Makefile | `git clone` + one command, and the tasks call the same Ruby services as the page |
| D12 | The 3 busiest topics always get a chunk in B, inside the token budget | A *Community Voices* report should cover the busiest threads, not only those matching the seed queries |
| D14 | A daily ingest, switched on from the page and off by default (a Solid Queue dynamic recurring task) | Ingests the forum automatically without a person clicking, and a fresh clone doesn't call the forum unasked |

## Known limitations

- **Small context for B.** B gets at most `RAG_TOKEN_BUDGET` (2,500) tokens of forum posts so that A + B fit Groq's
  free tier of 8,000 tokens per minute. In a typical week that's about 7 of ~19 recent chunks, so smaller threads can be
  left out. It also allows about one Generate per minute and about 28 per day (200K tokens per day).
- **The daily ingest needs the app running.** It's a local setup, so the 12am CT (1am ET) run is skipped when the stack is down
  (it is not caught up later). The page also doesn't refresh by itself: reload it to see a scheduled run's result.
- **Map coordinates are stored but not shown.** Each chunk's 2-D `x, y` is in the database, but the page doesn't plot
  it yet.
- **Long old first posts can drop out of retrieval.** An old first post that fills a chunk on its own is dated by that
  post, so it falls outside the 7-day window. The thread's recent replies are still found, and the first post rides
  along whenever it shares a chunk with them.
- **Retrieval stats are lost on re-chunk.** When a topic's chunks change, the chunks that no longer exist are deleted
  along with their retrieval events.
- **Approximate token counts.** Tokens are estimated as characters ÷ 4, so the budget is approximate. Headroom is left
  for the error.
- **Filtering after the vector index (at scale).** The 7-day filter is applied after the HNSW index scan, so on a much
  larger table a query could return fewer than 8 chunks. At this size Postgres scans the whole table, so it doesn't
  happen here.
- **Development setup only.** Rails runs in development mode and the frontend is Vite's dev server. There are no users,
  no auth and no production build.

## Docs

- [`docs/current-wip/HOW_TO_RUN_CURRENTLY.md`](docs/current-wip/HOW_TO_RUN_CURRENTLY.md): how to run and check
  everything, with real output.
- [`docs/PLAN_EPICS.md`](docs/PLAN_EPICS.md): the plan, decisions log and build order.
- [`docs/PROMPT_SAMPLES.md`](docs/PROMPT_SAMPLES.md): sample prompts showing how AI agents were used to plan and
  build the project.
- [`frontend/public/claude-insights-report.html`](frontend/public/claude-insights-report.html): my Claude Code
  `/insights` usage report (see below).

## Claude Code insights report

[`frontend/public/claude-insights-report.html`](frontend/public/claude-insights-report.html) is the report Claude
Code's `/insights` command generated from my sessions between 2026-11-11 and 2026-12-09.

The web app serves it as a static file. With the app running, open **http://localhost:5173/claude-insights-report.html**
or click **Claude Code insights report** at the bottom of the page (it opens in a new tab). Without the app running,
download the file and open it in a browser. GitHub only shows its source.

Some context for reading it: I installed Claude Code in early November. I had worked extensively with Claude at work
before that, but for hobby work over the past few years I used the Gemini Antigravity CLI instead. I haven't moved my
skills, commands and other setup over from it yet, apart from a few shell status-line enhancements from my dotfiles
repo. So most of the data in this report comes from recent interview practice (including this project) and smaller
projects, not from the several large hobby repos I've built with Gemini assistance and workflows.
