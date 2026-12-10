# How to run forum-echo (current state)

> **Living doc.** It describes what works **right now**, and is updated at the end of every build step (see
> `AGENTS.md`, *Run docs as we go*). Every command here has been run against the current code. Its git history is the
> step-by-step record of the build. The [README](../../README.md) has the short quickstart, distilled from this file.

## Status

| Build step | Epics | State |
|---|---|---|
| 1 | E0 Foundation & walking skeleton, E1 Embedder | ✅ Done |
| 2 | E4 Data model, E2 Ingestion | ✅ Done |
| 3 | E3 Chunking, embedding & projection | ✅ Done |
| 4 | E5 Retrieval, E6 Generation | ✅ Done |
| 5 | E7 API & frontend | ✅ Done |
| 6 | E10 Quality & docs: README, final real run | ✅ Done |
| 6b | E2 daily ingest (D14): on/off switch on the page | ✅ Done |
| 7 | E8 Retrieval stats leaderboard | ✅ Done |
| 8 | E9 Embedding map | Not built (the `x, y` coordinates are stored) |

**What you can do today:** open **the web page** at http://localhost:5173 and drive the whole demo from it: ingest the
forum, generate a report, and read **A (LLM only) and B (LLM + RAG) side by side**, with live status while the jobs run
(see *The web page* below). A switch turns on a **daily ingest** at 12am CT (1am ET), off by default (see *Daily
ingest*). Under the panes, a foldable **Most-retrieved chunks** list shows which forum chunks Variant B has used most,
marking the ones the current report used (see *Most-retrieved chunks*). Everything the page does also works from the
command line and over a small JSON API. Beyond that: start the four services, embed text through the embedder, check the
backend's health endpoint (directly and through the frontend), run the walking-skeleton check `forum:smoke` (Rails →
embedder → pgvector → PCA), and **ingest the last 7 days of the Crystal forum** with `forum:ingest`. The ingest stores
topics and posts, packs the posts into **chunks**, embeds them (384-d vectors in pgvector) and gives each in-window
chunk **2-D map coordinates** (PCA). You can run a nearest-neighbour search over the real chunks from the Rails runner.
And you can **generate a Community Voices report** with `forum:generate`: Variant A (LLM only) and Variant B (LLM + up
to 2,500 tokens of retrieved forum posts), on Groq or on the built-in mock, with every chunk B used recorded in
`retrieval_events`. New to chunks and embeddings? Read
[`E3_CHUNKS_EMBEDDINGS_MAP_EXPLAINED.md`](E3_CHUNKS_EMBEDDINGS_MAP_EXPLAINED.md) first.

## 1. Prerequisites

- Docker Desktop (Compose v2). Nothing else: Ruby, Python and Node all run inside containers.
- Free ports: `3000` (backend), `5173` (frontend), `8000` (embedder). Postgres is not published to the host.

## 2. Configure

```sh
cp .env.example .env
```

`GROQ_API_KEY` can stay empty: the app then uses a **mock LLM** that answers in the report's layout, labeled MOCK, so
everything runs without a key. With a key (free at https://console.groq.com/keys), `forum:generate` calls Groq's
`openai/gpt-oss-120b`. `.env` is gitignored: the key never goes in the repo.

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
  first post is split in three). They are stored, but the map and retrieval only use in-window chunks.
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

`ingest_runs.chunks_embedded` records how many chunks each run newly embedded.

### Generate a report: `forum:generate` (E5, E6)

Needs an ingest first (it fails fast with *"No chunks in the window: run forum:ingest first"* otherwise). It creates a
`Report` for the window and runs `GenerateReportJob` in the foreground:

1. **A (LLM only):** the prompt has the date range, a one-paragraph description of the forum and the output template,
   and says *"use your general knowledge"*.
2. **Retrieval for B (E5):** 4 seed queries ("bugs, errors and help requests", …) are embedded, and each finds its 8
   nearest in-window chunks. The **3 most active topics** (most posts in the window) each put one chunk in first
   (their best hit, or their latest chunk if no query found them: `coverage`). The rest of `RAG_TOKEN_BUDGET` (2,500)
   is filled by distance. Every chosen chunk gets a `retrieval_events` row, and its `retrieval_count` goes up by 1.
3. **B (LLM + RAG):** the same system prompt and template, but the context block is the chosen chunks, each under a
   `Source: [title](url)` line, with the instruction to cite them.

A and B use the same client, model, temperature (0.3) and output cap. Only the context differs. They run one after the
other, and each Markdown is saved as soon as it arrives.

**Without Groq (mock):** override the key for one run with `-e GROQ_API_KEY=`.

```sh
docker compose exec -e GROQ_API_KEY= backend bin/rails forum:generate
```

Real output (trimmed; the window dates are in UTC). A's mock finds no forum context in its prompt, while B's lists the
topics it was sent:

```
Generating Report #5 for 2026-12-03–2026-12-10...
LLM: mock (mock)

===== A: LLM only =====

# Crystal Community Voices (MOCK)
…
### Topics in the prompt
- none: this prompt had no forum context
…
===== B: LLM + RAG =====

# Crystal Community Voices (MOCK)
…
### Topics in the prompt
- I'm archiving the GTK bindings
- Crystal compiler memory experiments (- 13-18% total, - 30-40% heap) for fun…
- Creating a UInt8 or other kind-specific int via macro
- Announcing the Fedora Crystal SIG & Matrix Room (Fedora 46+ Readiness)
…
===== B's context: 7 chunks, 2421 tokens =====
   1  0.310   413 tok  bugs, errors and help requests            I'm archiving the GTK bindings
   2  0.307   330 tok  bugs, errors and help requests            Crystal compiler memory experiments (- 13-18% t...
   3    -     389 tok  coverage                                  Creating a UInt8 or other kind-specific int via...
   4  0.301   254 tok  shards, libraries and tooling             Announcing the Fedora Crystal SIG & Matrix Room...
   5  0.312   429 tok  shards, libraries and tooling             Announcing the Fedora Crystal SIG & Matrix Room...
   6  0.317   402 tok  bugs, errors and help requests            I'm archiving the GTK bindings
   7  0.332   204 tok  bugs, errors and help requests            I'm archiving the GTK bindings

Report #5 succeeded
```

The context list reads: rank, cosine distance (`-` for a coverage pick), the chunk's estimated tokens, the query that
found it and the topic. Ranks 1–3 are the guard's picks for the three busiest topics. That's why they come before
rank 4, even though rank 4 is closer. Here 7 of the window's 19 chunks fit the budget, covering 4 of its 5 topics.

**With Groq:** set `GROQ_API_KEY` in `.env`, then:

```sh
docker compose exec backend bin/rails forum:generate
```

Real output (trimmed). A invents plausible-sounding news, while B reports what was actually posted and cites it:

```
…
LLM: groq (openai/gpt-oss-120b)

===== A: LLM only =====
…
## The week in one line
The community rallied around the upcoming 1.13 release, a new async I/O proposal, and several shard updates.
…
===== B: LLM + RAG =====
…
## The week in one line
AI‑driven development sparked debates on GUI bindings, memory tweaks, and Fedora's push to ship Crystal‑based packages.

## What the community talked about (last 7 days)
### The future of GUI bindings in an AI era
The maintainer of the GTK bindings announced the project's archival, … [I'm archiving the GTK bindings](https://forum.crystal-lang.org/t/im-archiving-the-gtk-bindings/9601).
…
Report #2 succeeded
```

It takes about 5 s. **Token use per Generate**: Groq returns it with every answer, and the backend logs one line per
variant. Right after a successful Generate, the last two lines are its A and B (these are from Report #2):

```sh
docker compose exec backend grep "Groq usage" log/development.log | tail -2
# … Groq usage: {"prompt_tokens" => 351, "completion_tokens" => 594, "total_tokens" => 945}      ← A
# … Groq usage: {"prompt_tokens" => 3180, "completion_tokens" => 747, "total_tokens" => 3927}    ← B
```

So one Generate uses about 4,900 tokens, under the free tier's 8,000 tokens per minute. A second Generate within the
same minute goes over it. Groq answers 429, and the run stops with the report `rate_limited` (A's Markdown kept, B not
generated). It happened here when two Generates ran less than a minute apart:

```
forum:generate RATE LIMITED: Groq free-tier limit hit, try again in 19 s
```

**Check the reports and what B retrieved:**

```sh
docker compose exec db psql -U postgres -d forum_echo_development -c "select id, status, llm_provider,
  retry_after_seconds, length(no_rag_markdown) as a_chars, length(rag_markdown) as b_chars from reports order by id"
#  id |    status    | llm_provider | retry_after_seconds | a_chars | b_chars
# ----+--------------+--------------+---------------------+---------+---------
#   1 | succeeded    | mock         |                     |     336 |     536
#   2 | succeeded    | groq         |                     |    2290 |    3039
#   3 | succeeded    | groq         |                     |    2580 |    3050
#   4 | rate_limited | groq         |                  19 |    2639 |
#   5 | succeeded    | mock         |                     |     336 |     536

docker compose exec db psql -U postgres -d forum_echo_development -c "select rank, query,
  round(distance::numeric, 3) as distance, chunk_id from retrieval_events
  where report_id = (select max(report_id) from retrieval_events) order by rank"
#  rank |             query              | distance | chunk_id
# ------+--------------------------------+----------+----------
#     1 | bugs, errors and help requests |    0.310 |        1
#     2 | bugs, errors and help requests |    0.307 |       12
#     3 | coverage                       |          |       24
#     4 | shards, libraries and tooling  |    0.301 |       23
#   …
```

A rate-limited report still has its retrieval events: they record what retrieval chose, whatever the LLM did next.
`chunks.retrieval_count` adds them up per chunk. After the 5 reports above,
each of the 7 chosen chunks has `retrieval_count = 5`.

### The web page (E7)

Open **http://localhost:5173**. The browser calls `/api/…` on the Vite server, which proxies it to `backend:3000`
(so no CORS setup is needed). One dark page:

- **Header:** the title, a **Groq** or **Mock** badge (`llm_provider` from `/api/health`), the **Ingest** button and
  the last ingest run, e.g. `Last ingest Dec 9, 2026, 10:16 PM · 10 topics · 2 posts new or changed · 9 chunks
  embedded` (that run's counts, as `forum:ingest` prints them; the time is in your browser's locale).
- The **Generate** button and the report's status, e.g. `Report #8 succeeded · groq (openai/gpt-oss-120b)`.
- **Two panes:** *A — LLM only* and *B — LLM + RAG*, each report's Markdown rendered (headings, lists, links). B's
  citations open the forum thread in a new tab, so the comparison stays on screen.
- A red **banner** when the report was rate limited or failed.
- **Most-retrieved chunks**, open under the panes (click its title to fold it) (see *Most-retrieved chunks (E8)* below).

On load it shows the **latest succeeded report** and the **latest ingest run** (whatever its status).

**Ingest** creates an `IngestRun` and runs `IngestJob` in the background (Solid Queue inside Puma). The header shows
`Ingest #N running…` with a spinner, and the page asks for the run again every 2 s until it is `succeeded` (the
counts appear) or `failed` (the error appears in red). It takes about 12 s for this week's 10 topics. The button is
disabled while it runs, and reloading the page picks the polling back up.

**Generate** creates a `Report` for the last 7 days and runs `GenerateReportJob` the same way. Both panes say
*Generating…* and fill in as each variant is saved: A first, then B (about 5 s in all with Groq, a moment with the
mock). The button is disabled until the report is finished.

**Rate limit:** two Generates within a minute on Groq. The second report ends `rate_limited`: the banner says
*Groq free-tier limit hit, try again in N s*, pane A keeps the Markdown that was generated, and pane B says
*Not generated.* That happened here to Report #9 (A kept, B none, retry in 2 s). A reload shows the last succeeded
report (#8) again, without the banner.

**Empty and error states** (from the code and its specs; this database has data, so the first three weren't
reproduced here):

| Situation | The page shows |
|---|---|
| No ingest yet | `No ingest yet.` next to the Ingest button |
| No succeeded report yet | `No report yet. Click Generate.` in both panes |
| Generate before any ingest | the banner `Generate failed: RuntimeError: No chunks in the window: run forum:ingest first` |
| Backend down | the banner `Backend request failed: GET /api/… → HTTP 502`, and no badge (tried: Vite answers 502 with the backend stopped) |

**Mock or Groq:** the badge follows `GROQ_API_KEY` in `.env`. After changing it, recreate the backend and reload
the page:

```sh
docker compose up -d --wait backend
curl -s localhost:3000/api/health
# {"db":true,"embedder":true,"llm_provider":"mock"}      (after emptying the key; "groq" with it)
```

### The JSON API (E7)

The page uses these endpoints. Each record is a flat object whose fields are its table's columns (no timestamps).
An unknown id gives `404`.

| Request | Returns |
|---|---|
| `POST /api/ingest_runs` | `201` and the new run (`queued`), and enqueues `IngestJob` |
| `GET /api/ingest_runs/:id` | the run: `id status started_at finished_at topics_seen posts_upserted chunks_embedded error_message` |
| `GET /api/ingest_runs/latest` | the newest run in **any** status, or `null` before the first one |
| `POST /api/reports` | `201` and the new report (`queued`, window = the last 7 days), and enqueues `GenerateReportJob` |
| `GET /api/reports/:id` | the report: `id status window_from window_to llm_provider model no_rag_markdown rag_markdown error_message retry_after_seconds` |
| `GET /api/reports/latest` | the newest **`succeeded`** report, or `null` before the first one |
| `GET /api/chunks/top?limit=20&report_id=N` | the most-retrieved chunks (E8, below) |

**Ingest over the API** (a real ingest: about 12 s, about 1 request/s to the forum):

```sh
curl -s -XPOST localhost:3000/api/ingest_runs
# {"id":10,"status":"queued","started_at":null,"finished_at":null,"topics_seen":0,"posts_upserted":0,"chunks_embedded":0,"error_message":null}

curl -s localhost:3000/api/ingest_runs/10       # repeat until "succeeded" or "failed"
# {"id":10,"status":"succeeded","started_at":"2026-12-10T04:16:45.106Z","finished_at":"2026-12-10T04:16:57.573Z","topics_seen":10,"posts_upserted":2,"chunks_embedded":9,"error_message":null}
```

**Generate over the API** (this one ran on the mock; with Groq each POST spends about 4,900 tokens):

```sh
curl -s -XPOST localhost:3000/api/reports
# {"id":7,"status":"queued","window_from":"2026-12-03T04:15:14.743Z","window_to":"2026-12-10T04:15:14.744Z","llm_provider":null,"model":null,"no_rag_markdown":null,"rag_markdown":null,"error_message":null,"retry_after_seconds":null}
```

A report's Markdown is long, so this prints each field cut to 50 characters:

```sh
curl -s localhost:3000/api/reports/9 | python3 -c 'import json,sys; [print(k.ljust(20), v[:50] + "…" if isinstance(v, str) and len(v) > 50 else v) for k, v in json.load(sys.stdin).items()]'
# id                   9
# status               rate_limited
# window_from          2026-12-03T04:17:35.209Z
# window_to            2026-12-10T04:17:35.210Z
# llm_provider         groq
# model                openai/gpt-oss-120b
# no_rag_markdown      # Crystal Community Voices: 2026-12-03 – 2026-12-1…
# rag_markdown         None
# error_message        Groq free-tier limit hit, try again in 2 s
# retry_after_seconds  2
```

Swap `9` for `latest` to get the newest succeeded report (here #8, with both Markdowns). An unknown id:

```sh
curl -s -o /dev/null -w '%{http_code}\n' localhost:3000/api/reports/999999
# 404
```

**Why `latest` isn't read as an id:** a `resources` block draws its own routes before the `:id` ones.

```sh
docker compose exec backend bin/rails routes -g api
#                 Prefix Verb  URI Pattern                       Controller#Action
#             api_health GET   /api/health(.:format)             api/health#show
# latest_api_ingest_runs GET   /api/ingest_runs/latest(.:format) api/ingest_runs#latest
#        api_ingest_runs POST  /api/ingest_runs(.:format)        api/ingest_runs#create
#         api_ingest_run GET   /api/ingest_runs/:id(.:format)    api/ingest_runs#show
#     latest_api_reports GET   /api/reports/latest(.:format)     api/reports#latest
#            api_reports POST  /api/reports(.:format)            api/reports#create
#             api_report GET   /api/reports/:id(.:format)        api/reports#show
#    api_ingest_schedule GET   /api/ingest_schedule(.:format)    api/ingest_schedules#show
#                        PATCH /api/ingest_schedule(.:format)    api/ingest_schedules#update
#                        PUT   /api/ingest_schedule(.:format)    api/ingest_schedules#update
#         top_api_chunks GET   /api/chunks/top(.:format)         api/chunks#top
```

### Most-retrieved chunks (E8)

Every Generate logs the chunks Variant B used in `retrieval_events` and adds 1 to each one's `retrieval_count`. Under
the two panes, **Most-retrieved chunks (N)** shows a table of the top 20 (open at first; click the title to fold it):
rank, retrievals, the topic (links to the forum thread in a new tab) and the first 160 characters of the chunk. The rows
the report on screen used are highlighted, with a `used by #N` badge. The list loads with the page and refreshes when a
Generate finishes. Before any Generate it says `No chunk has been retrieved yet. Click Generate.`

**Over the API:** chunks with `retrieval_count > 0`, most retrieved first (ties by id). `limit` defaults to 20 and is
kept within 1–100. With `report_id`, `used_by_report` is `true` for the chunks that report used. Without it, all are
`false`.

```sh
curl -s 'localhost:3000/api/chunks/top?limit=1&report_id=3'
# [{"id":1,"retrieval_count":2,"topic_title":"I'm archiving the GTK bindings","topic_url":"https://forum.crystal-lang.org/t/im-archiving-the-gtk-bindings/9601","snippet":"Post #1 by hugopl: I started the GTK bindings because I wanted to write GUI applications in Crystal for my personal use since I’m a Linux/Gnome user. Crystal...","used_by_report":true}]

curl -s 'localhost:3000/api/chunks/top?report_id=3' | python3 -c 'import json,sys; [print(r["retrieval_count"], r["used_by_report"], r["topic_title"][:45]) for r in json.load(sys.stdin)]'
# 2 True I'm archiving the GTK bindings
# 2 True I'm archiving the GTK bindings
# 2 True I'm archiving the GTK bindings
# 2 True Crystal compiler memory experiments (- 13-18%
# 2 True Creating a UInt8 or other kind-specific int v
# 2 True Announcing the Fedora Crystal SIG & Matrix Ro
# 2 True Announcing the Fedora Crystal SIG & Matrix Ro
# 2 True Archive Installer – my next GTK4 app written
```

Your ids, counts and topics will differ. Here, two Generates (reports #2 and #3) on the same corpus picked the same 8
chunks, so each has 2 retrievals. Counts are lost when a topic is re-chunked (the old chunks are deleted with their
events).

### Daily ingest (D14)

Under the page header there's a **Daily ingest: Off** switch, with a line below it saying when it runs. It's **off by
default**. Click it to switch it on and the line changes to the next run, in your browser's time:

| Switch | The line under it says |
|---|---|
| Off | `Off. When on, it ingests the last 7 days of the forum every day at 12am CT (1am ET), while the app is running.` |
| On | `On: it ingests the last 7 days of the forum every day at 12am CT (1am ET), while the app is running. Next run: Dec 10, 2026, 1:00 AM.` |

How it works: switching on creates a Solid Queue **dynamic recurring task** (a row in `solid_queue_recurring_tasks`)
that runs `IngestJob` on the cron schedule `0 0 * * * America/Chicago`. Switching off deletes the row. Solid Queue's
scheduler runs inside Puma and checks for added or removed tasks every 5 s (`dynamic_tasks_enabled` in
`backend/config/queue.yml`), so no restart is needed, and the choice survives restarts. `IngestJob` creates its own
`IngestRun`, so a scheduled run shows in the header like a button run (reload the page to see it).

**Over the API:**

```sh
curl -s localhost:3000/api/ingest_schedule
# {"enabled":false,"schedule":"every day at 12am CT (1am ET)","next_run_at":null}

curl -s -XPUT localhost:3000/api/ingest_schedule -H 'Content-Type: application/json' -d '{"enabled":true}'
# {"enabled":true,"schedule":"every day at 12am CT (1am ET)","next_run_at":"2026-12-10T06:00:00.000Z"}

docker compose exec db psql -U postgres -d forum_echo_development \
  -c "select key, schedule, class_name, static from solid_queue_recurring_tasks"
#      key      |         schedule          | class_name | static
# --------------+---------------------------+------------+--------
#  daily_ingest | 0 0 * * * America/Chicago | IngestJob  | f

curl -s -XPUT localhost:3000/api/ingest_schedule -H 'Content-Type: application/json' -d '{"enabled":false}'
# {"enabled":false,"schedule":"every day at 12am CT (1am ET)","next_run_at":null}
```

`next_run_at` is in UTC: midnight in Chicago is 06:00 UTC in winter (05:00 in summer). A `PUT` without `enabled`
gives `400`.

**See the scheduler really fire, without waiting for midnight.** Add a temporary task that runs every minute, wait
for the next full minute plus the ~12 s ingest, look at the newest run, then remove the task (otherwise it keeps
ingesting every minute):

```sh
docker compose exec backend bin/rails runner 'SolidQueue.schedule_recurring_task("fire_test", class: "IngestJob", schedule: "every minute")'

docker compose exec db psql -U postgres -d forum_echo_development \
  -c "select id, status, topics_seen, started_at from ingest_runs order by id desc limit 1" \
  -c "select task_key, run_at from solid_queue_recurring_executions order by id desc limit 1"
#  id |  status   | topics_seen |         started_at
# ----+-----------+-------------+----------------------------
#   2 | succeeded |          10 | 2026-12-10 04:46:00.578222
#
#  task_key  |       run_at
# -----------+---------------------
#  fire_test | 2026-12-10 04:46:00

docker compose exec backend bin/rails runner 'SolidQueue.unschedule_recurring_task("fire_test")'
```

The run started on the minute, enqueued by the scheduler with no `IngestRun` given.

## 5. Tests and lint

```sh
docker compose exec backend bin/rspec          # 127 examples, 0 failures (runs against forum_echo_test)
docker compose exec backend bin/rubocop        # no offenses
docker compose exec embedder uv run pytest     # 3 passed
docker compose exec embedder uv run ruff check .
docker compose exec frontend npm test          # Vitest: Test Files 4 passed (4), Tests 8 passed (8)
docker compose exec frontend npm run lint      # ESLint; prints nothing when clean
docker compose exec frontend npx tsc -b        # type check; prints nothing when clean
```

No real network in specs: WebMock blocks it. The ingestion specs replay a few trimmed, recorded forum responses from
`backend/spec/fixtures/discourse/` (two topics, two listing pages, the category list). The embedder is replaced by a
fake (`spec/support/fake_embeddings.rb`) or by WebMock in the client's own spec, and PCA is tested on a tiny
hand-made matrix. Groq is never called: its client is tested against WebMock (request shape, 429 mapping), and the
generator and job specs use a fake LLM. The retrieval specs build chunks with hand-made vectors, so the distances are
known. The API's request specs check each endpoint's status code, fields and enqueued job (the `:test` queue
adapter: jobs are recorded, not run). The frontend tests (Vitest and Testing Library, in a simulated browser DOM,
`jsdom`) render the panes and the banner from hand-made reports: A's Markdown shows while B is still generating, and
a rate-limited report shows Groq's retry time. They also render the daily-ingest switch off and on,
and the most-retrieved list (open at first, with the current report's chunks marked, or its empty message). No
backend is involved. The schedule's specs create and delete the Solid Queue task row in the test database.

## 6. Day to day

| I want to… | Run |
|---|---|
| Follow logs | `docker compose logs -f backend` (or `embedder`, `frontend`, `db`) |
| Pick up a Ruby/Python/TS code change | Nothing: bind mounts + reloaders pick it up |
| Pick up a change in `backend/config/` | `docker compose restart backend` |
| Pick up a new gem / Python dep | `docker compose up -d --build --wait` |
| Pick up a new npm package | `docker compose up -d --build --wait -V` (see *Troubleshooting*) |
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
- **`forum:generate RATE LIMITED: Groq free-tier limit hit, try again in N s`:** Groq's free tier allows 8,000 tokens a
  minute (and 200,000 a day), and a Generate uses about 4,900. Wait N seconds and run it again. A's Markdown from the
  limited run is kept on its report.
- **`forum:generate FAILED: RuntimeError: No chunks in the window: run forum:ingest first`:** nothing in the database
  is from the last 7 days. Run `forum:ingest`.
- **`forum:generate FAILED: Faraday::UnauthorizedError …`:** Groq rejected `GROQ_API_KEY`. Check the key in `.env`,
  then `docker compose up -d --wait` (the backend reads `.env` when its container is created), or leave the key empty
  to use the mock.
- **`forum:generate FAILED: RuntimeError: Groq returned no answer (finish_reason: length)`:** the model spent its whole
  `GROQ_MAX_COMPLETION_TOKENS` (1,500) reasoning. Run it again. If it keeps happening, raise the cap a little (it
  counts toward the per-minute limit).
- **The daily ingest didn't run:** it only fires while the stack is up, and a missed midnight isn't caught up later.
  Check the switch is on (`curl -s localhost:3000/api/ingest_schedule`) and that the scheduler process exists:
  `docker compose exec db psql -U postgres -d forum_echo_development -c "select kind from solid_queue_processes"`
  should list `Scheduler`. If it doesn't, `docker compose restart backend` (it reads `config/queue.yml` at start).
- **Specs say `database "forum_echo_test" does not exist`:** restart the backend (`docker compose restart backend`); its
  start command prepares the test database.
- **The page shows `Backend request failed: GET /api/… → HTTP 502`:** the Vite server can't reach the backend.
  `docker compose ps`, then `docker compose up -d --wait`, and reload the page. (Tried: `docker compose stop backend`
  gives exactly this 502, and `docker compose start backend` fixes it.)
- **The frontend doesn't see a new npm package** (e.g. after a pull that changed `frontend/package.json`):
  `docker compose exec frontend npm ls tailwindcss` prints `(empty)` even after `docker compose up -d --build --wait`.
  The container keeps `node_modules` in an anonymous volume (so the bind mount doesn't hide the image's Linux
  packages), and a plain `up` reuses the old volume. `-V` (`--renew-anon-volumes`) starts it fresh from the new image:
  `docker compose up -d --build --wait -V`. (Tried: before `-V`, `(empty)`; after, `tailwindcss@4.3.5`.) It recreates
  all four containers, but the database lives in a named volume and keeps its data.
