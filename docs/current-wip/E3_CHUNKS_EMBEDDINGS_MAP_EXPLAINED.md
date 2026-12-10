# E3 explained: chunks, embeddings and the 2-D map

> A plain-language guide to build step 3 (epic **E3**: *Chunking, Embedding & Projection*). It assumes no
> background in RAG or machine learning. The exact rules live in [`docs/PLAN_EPICS.md`](../PLAN_EPICS.md) (E3); how to
> run and check it lives in [`HOW_TO_RUN_CURRENTLY.md`](HOW_TO_RUN_CURRENTLY.md).

## 1. Why this step exists: RAG in two minutes

An LLM (Large Language Model) like the one we'll call through Groq has read a lot of the internet, but **it hasn't
read this week's Crystal forum**. Ask it "what did the community talk about this week?" and it can only guess.

**RAG** (*Retrieval-Augmented Generation*) fixes that with an "open-book exam" approach: before asking the LLM to
write, we **look up the forum passages most relevant to the question** and paste them into the prompt. The LLM then
writes from real evidence instead of memory.

To look things up **by meaning**, not by exact words, we need three things:

| We need… | Because… | Built in |
|---|---|---|
| **Passages of a sensible size** ("chunks") | A whole thread is too big and too mixed to look up; a lone "+1" is too small to mean anything | **E3** (this step) |
| **A way to compare meanings** ("embeddings") | "new compiler release" and "Crystal 1.15 is out" share no words but mean similar things | **E3** (this step), using the E1 embedder |
| **A store that finds the closest meanings fast** | Comparing against every passage by hand doesn't scale | E4 (`chunks` table + pgvector), **filled by E3** |
| The lookup itself, and the LLM call | | E5 (retrieval), E6 (generation) |

E3 also computes a **2-D map** of all the chunks, so a person can *see* what the forum talked about (drawn in E9).

```mermaid
flowchart LR
    F[(Crystal forum)] -->|E2: fetch| P[topics + posts]
    subgraph E3 [E3: this step]
        direction LR
        C[Step 1: Chunker<br/>pack posts into<br/>~400-token chunks] --> E[Step 2: Embedder<br/>text → 384 numbers]
        E --> S[(Step 3: chunks table<br/>text + vector)]
        S --> M[Step 4: PCA<br/>384 numbers → x, y]
        M --> S
    end
    P --> C
    S -.->|E5: find closest<br/>chunks to a question| R[Retriever]
    R -.->|E6: paste into prompt| L[LLM writes<br/>Variant B]
    S -.->|E9: draw x, y| V[Map in the UI]
```

[visual online flowchart rendering](https://mermaid.live/edit#pako:eNpVkN2O2jAQhV9l5KtdbZLmH7CqlVqUSpVAQqDuRRMuTDKQiMRObWeBAr3sA_QR-yRVHLalc2WP53zneM4kFwUSSra1OOQlkxpmy4wDAHxKH6bypDSrYStk1zyuwbafL4lPYYs6Ly-wSLVoq1zBE7RCabUehKrb7CRrS0gCSJOAgi4rBUpjexvoq6gk5roS_K9fX9PUc2BadnyP8v1GvntuWb4f4FBxLUzvR-i6thZ75JD3o8oEgyT1HUiaDRbFTazxqOH3z18QjEPgXbNBqe4iJEa2Sh8C5wYCzTY1_tM-wSvmWsjHO9XKqOZp6MBi-sHM3uGN3dGC051iPvgMDeTFcFiY7nS4rMB2-t1GFLYVLyCvhUKlDf0tmgAG3zpU_dIusEyXqGWFryhvVssbI6bQMqXRLAxaKZpWX2CWzmZzOMhKozLYFyYrxjV8XP8fYUKhkOxgPnGBl3TOWqg46BLhy-c1schOVgWhWnZokQZlw_orOfeUjOgSG8wIhYxILLqjXTC5t3NRC5mRjF-JRVrGvwrRvCGk6HYloVtWKzSPhJ7JkdDId0ZREHnjUeSN_HHoWeREqB9MnND1J2M_jr3JJIjjq0W-G5znuLHneq4fu-4oDKI4uP4Bbtze-w)

Solid arrows are what this step builds; dotted arrows come later.

## 2. Words you'll meet

| Word | Plain meaning | In this project |
|---|---|---|
| **Token** | A word-piece; LLMs and embedders count text in tokens. About 4 characters of English | Estimated as `characters ÷ 4` (`Chunking::TokenEstimate`) |
| **Chunk** | A passage: a few consecutive posts of one topic, with a label on top | A row in `chunks` |
| **Header** | The chunk's label: topic, category, tags, post numbers, dates | `chunks.header` |
| **Embedding** (or **vector**) | A list of numbers that captures what a text *means*. Similar meanings give similar lists | 384 numbers from `BAAI/bge-small-en-v1.5` (E1), in `chunks.embedding` |
| **Cosine distance** | How far apart two embeddings point. 0 = same meaning, bigger = less related | pgvector computes it; the `neighbor` gem asks for it |
| **Nearest neighbours** | The chunks whose embeddings are closest to a given one | `Chunk.nearest_neighbors(:embedding, …)` |
| **Content hash** | A fingerprint of a text. Same text → same fingerprint; change one letter → a completely different one | SHA-256 of header + text, in `chunks.content_hash` |
| **PCA** | A classic math technique that squashes many numbers per item down to a few, keeping as much of the differences between items as it can | 384 → 2 numbers (`x`, `y`) per chunk, via Rumale |
| **Window** | The time range we care about: the last 7 days | A chunk is in the window if its newest post is (`Chunk.in_window`) |

## 3. Step 1: Chunking (cutting threads into passages)

### Why not just use whole topics, or single posts?

| Unit | Problem |
|---|---|
| Whole topic | Can be 50 posts on several sub-subjects. One embedding would blur them all together, and one topic could eat the whole LLM token budget in E5 |
| Single post | "Thanks, that fixed it!" means nothing without the question above it, and we'd get many tiny, weak matches |
| **A few consecutive posts, up to ~400 tokens** ✅ | Big enough to carry a question *and* its answers, small enough to be about one thing |

### The packing rule

Take a topic's posts **in order** (by post number) and put them in the current chunk until the next one won't fit
under ~400 tokens; then start a new chunk. Only a post that is too big **on its own** gets split (by paragraph, then
by length if a paragraph is huge). Example topic, where post #1 is the old first post kept as context:

```
 Post          tokens   Chunk it lands in
 ───────────── ──────   ─────────────────────────────────────────────────────────────
 #1  (2022)       150   ┐ chunk 1  [Posts #1–#51]    270 tokens
 #51              120   ┘          (adding #52 would make 470 > 400, so start a new chunk)
 #52              200   ─ chunk 2  [Posts #52–#52]   200 tokens   (#53 can't fit next to it)
 #53              900   ┬ chunk 3  [Posts #53–#53]   ~400 tokens  ┐
   (too big alone:      ├ chunk 4  [Posts #53–#53]   ~400 tokens  ├ #53 is split in 3 pieces
    split)              ┴ chunk 5  [Posts #53–#54]   ~100 + 80    ┘ last piece packs with #54
 #54               80
```

Each post inside a chunk starts with `Post #52 by alice:`, so the LLM knows who said what.

**Why "in order" matters:** when someone replies tomorrow, the new post lands at the end. Only the topic's **last**
chunk changes; every earlier chunk stays byte-for-byte the same and doesn't need re-embedding (see §5).

### The header: a label on every chunk

Every chunk's text starts with one line of metadata, for example:

```
[Topic: ISM - Ingenius System Manager (Linux)] [Category: Community] [Tags: none] [Posts #1–#51] [2022-12-10–2026-12-08]
Post #1 by Fulgurance:
Hello, I’m happy to introduce my project …

Post #51 by Fulgurance:
Hi everyone! I hope you are okay ! …
```

(A real chunk: a 2022 thread whose first post is packed with this week's reply.)

| Part | Why it's there |
|---|---|
| `Topic`, `Category`, `Tags` | Helps retrieval: a chunk of replies saying "yes, that works" is still findable by its topic's subject |
| `Posts #a–#b` | Lets the LLM cite exactly which posts it used |
| `YYYY-MM-DD–YYYY-MM-DD` | Lets the LLM say *when* things happened, and tell this week's posts from old context |

A missing category or no tags shows as `none`, so the header always has the same shape.

### The old first post (decided for this step)

When an old thread gets a new reply, E2 keeps the thread's first post as **context** (`context_only = true`). In E3
it is **packed with the replies like any other post**, so the question and its new answers share a chunk. That
chunk's newest post is recent, so it counts as in the window and retrieval can find it. Only a very long first post
(over ~400 tokens alone) ends up in chunks of its own, which then fall outside the window.

## 4. Step 2: Embedding (turning text into numbers)

The embedder (E1, a small Python service) reads a chunk's text and returns **384 numbers**. Think of them as GPS
coordinates for meaning, with 384 directions instead of 2. Texts about the same thing land close together, even
with no words in common. The walking-skeleton check from step 1 shows it with real numbers:

| Sentence | Cosine distance to the query *"new version announcement"* |
|---|---|
| Crystal 1.15 has been released with faster compile times | **0.375** (closest) |
| My shard fails to compile with a segmentation fault | 0.545 |
| I baked sourdough bread this weekend | 0.556 (furthest) |

- **Passage vs query.** Chunks are embedded as `passage`. In E5, questions are embedded as `query`, and the
  embedder adds the model's recommended search instruction first. That's how this model was trained to match
  questions to passages.
- **Batches of 32.** The Rails client sends at most 32 texts per request (the embedder refuses more than 64), so each
  request stays small and quick. 70 new chunks means 3 requests: 32 + 32 + 6.

```mermaid
flowchart LR
    T[70 new chunk texts] --> B1[batch 1: 32] & B2[batch 2: 32] & B3[batch 3: 6]
    B1 & B2 & B3 -->|POST /embed| EM[embedder :8000]
    EM --> V[70 vectors, same order] --> DB[(chunks.embedding)]
```

## 5. Step 3: Storing, and re-runs that don't redo work

Embedding is the slowest part of an ingest, so we never embed the same text twice. Each chunk gets a **fingerprint**:
`content_hash = SHA-256(header + text)`. On every ingest, for each topic, the chunker rebuilds the topic's chunks
from its posts and compares fingerprints with what's already stored:

| Situation | What happens | Calls to the embedder |
|---|---|---|
| Fingerprint already stored | **Keep** the stored chunk as it is | none |
| New fingerprint | **Embed** it and insert it | one per 32 new chunks |
| Stored fingerprint no longer produced | **Delete** that chunk (and, by design, its retrieval stats) | none |

A new reply on a topic, in pictures:

```
 Before (stored)                         After the next ingest
 ──────────────────────────────          ────────────────────────────────────────────
 chunk A  [Posts #1–#3]   hash 9f2…  ──► chunk A  [Posts #1–#3]   hash 9f2…  kept
 chunk B  [Posts #4–#5]   hash c71…  ──► chunk B' [Posts #4–#6]   hash 0ad…  embedded + inserted
                                         chunk B  (hash c71… gone)            deleted
```

So the **second ingest in a row embeds 0 chunks** (unless someone posted in between), and `ingest_runs.chunks_embedded`
records the number for each run.

Only the posts **selected in this run** are chunked (this week's replies plus the first post). Posts stored by
earlier runs are never swept back in.

## 6. Step 4: The 2-D map (PCA)

384 numbers per chunk can't be drawn on a screen. **PCA** (*Principal Component Analysis*) finds the two directions in
which the chunks differ the most and measures each chunk along them. Think of the **shadow** a 3-D object casts on a
wall, with the light placed so the shadow shows as much of the shape as possible. Here the "object" has 384
dimensions and the shadow has 2.

```
  y  1 ┤                 ·  ·            ·  each dot = one chunk
       │     ·  ·  ·        ·               dots close together = similar subjects
       │   ·  ·  ·                ·  ·      (e.g. a cluster of "help: compile errors",
     0 ┤                        ·  ·  ·      another of "release announcements")
       │        ·                 ·
       │   ·         ·  ·
    -1 ┤
       └───┬──────────────┬──────────────┬─ x
          -1              0              1
```

| Rule | Why |
|---|---|
| Fit on the chunks **in the window** only | The map shows this week, not all history |
| Scale both axes by the same factor so everything fits in **[-1, 1]** | Easy to draw, and the map keeps its proportions |
| **Fixed random seed**, tight tolerance | Rumale's PCA starts from random numbers unless you give it a seed: same chunks in → same map out. It also refines its answer step by step and stops at a tolerance; the default (1e-4) left visible error on small inputs, so we use 1e-10 (still ~0.05 s for 300 chunks) |
| **Refit after every ingest**, even when nothing new was embedded (decided for this step) | The window slides with time, so the set of chunks changes. A refit takes well under a second |
| Chunks outside the window get `x`, `y` cleared | Coordinates from an older fit don't line up with the new one |
| 0 chunks → nothing to do; 1 chunk → placed at (0, 0) (decided for this step) | PCA needs at least 2 points (with 1 it returns "not a number"). With exactly 2 chunks only the x axis means anything |

The map is **for people**. Search (E5) always uses the full 384 numbers, which are far more precise than the shadow.

## 7. How it plugs into `forum:ingest`

```mermaid
sequenceDiagram
    autonumber
    participant Rake as forum:ingest
    participant Job as IngestJob
    participant IW as Ingestion::IngestWindow
    participant RC as Chunking::TopicRechunker
    participant EC as Embeddings::Client
    participant PCA as Projection::PcaProjector
    participant DB as Postgres + pgvector

    Rake->>Job: perform_now(ingest_run)
    Job->>IW: call
    loop each recent topic (E2, unchanged)
        IW->>DB: upsert topic + selected posts
        IW->>RC: call(topic, selected posts)
        RC->>RC: Chunker packs posts → chunks + hashes
        RC->>DB: which hashes are already stored?
        RC->>EC: embed only the new chunks (batches of 32)
        RC->>DB: insert new chunks, delete vanished ones
        RC-->>IW: number newly embedded
    end
    IW->>PCA: call
    PCA->>DB: vectors of in-window chunks → save x, y
    IW-->>Job: topics_seen, posts_upserted, chunks_embedded
    Job->>DB: IngestRun succeeded + counts
```

## 8. Code map

| Class | File (`backend/app/…`) | Its one job |
|---|---|---|
| `Chunking::TokenEstimate` | `services/chunking/token_estimate.rb` | `for(text)` → characters ÷ 4, rounded up |
| `Chunking::Chunker` | `services/chunking/chunker.rb` | A topic + its posts → unsaved chunks with header, text, hash and dates. No database, no network |
| `Chunking::TopicRechunker` | `services/chunking/topic_rechunker.rb` | Keep / embed + insert / delete a topic's chunks by hash; returns how many were embedded |
| `Embeddings::Client` | `services/embeddings/client.rb` | HTTP to the embedder, now in batches of 32 |
| `Projection::PcaProjector` | `services/projection/pca_projector.rb` | Fit PCA on in-window vectors, save `x`, `y` in [-1, 1] |
| `Ingestion::IngestWindow` | `services/ingestion/ingest_window.rb` | E2's ingest, now also calling the two above and returning `chunks_embedded` |
| `Chunk#text` | `models/chunk.rb` | The text that gets embedded (and later shown to the LLM): header, newline, posts |

## 9. Decisions made for this step

| Question | Decision |
|---|---|
| Old first post: own chunk, or packed with replies? | **Packed with replies**, in post order (§3) |
| Refit PCA when a re-run embedded nothing? | **Yes, always** (§6) |
| PCA with fewer than 2 in-window chunks? | **0 → nothing, 1 → (0, 0)** (§6) |
| What does the ~400-token limit count? | The posts' text with their `Post #n by author:` labels. The header (~30–50 tokens) comes on top, and `token_estimate` covers header + text, because E5 sends both to the LLM |
| How is a too-big post split? | By paragraph first, then by length for a giant paragraph. Every piece keeps its `Post #n by author:` label |
| How is the map scaled into [-1, 1]? | One factor for both axes (the largest absolute value), so proportions are kept |

## 10. What a real run produced

The first E3 ingest over 5 real topics (`MAX_TOPICS_PER_RUN=5`, December 2026):

| Measure | Value |
|---|---|
| Chunks embedded on the first run | **23** (in about 7 s, including fetching from the forum) |
| Chunks embedded on an immediate re-run | **0** |
| Chunks in the window, all with a vector and `x, y` in [-1, 1] | 19 |
| Chunks outside the window (no `x, y`) | 4: long old first posts that filled chunks of their own |
| Smallest / largest chunk | ~190 / ~430 tokens (header included) |

Nearest neighbours for questions worded **differently** from the topic titles:

| Question (embedded as a query) | Closest chunk's topic | Cosine distance |
|---|---|---|
| "reducing how much RAM the compiler uses" | Crystal compiler memory experiments (- 13-18% total, - 30-40% heap) | 0.269 |
| "packaging Crystal for a Linux distribution" | Announcing the Fedora Crystal SIG & Matrix Room | 0.238 |
| "GUI toolkit library no longer maintained" | I'm archiving the GTK bindings | 0.328 |

The commands to reproduce these are in [`HOW_TO_RUN_CURRENTLY.md`](HOW_TO_RUN_CURRENTLY.md).

## 11. Limits worth knowing

- **`characters ÷ 4` is an estimate.** Code and non-English text use more tokens per character. The embedder reads
  at most 512 real tokens, so a code-heavy chunk can be cut short when embedded. That's acceptable for a 7-day digest.
- **A long old first post sits outside the window.** If the context first post fills a chunk by itself, that chunk's
  newest post is old, so retrieval and the map skip it (2 of the 5 topics in §10). Its replies are still found.
- **Deleted chunks lose their retrieval stats** (E5's `retrieval_events` go with them). The plan accepts this.
- **A topic dropped by a later run keeps its old chunks**; they leave the window (and the map) as they age.
- **This step doesn't search or generate anything.** Nearest-neighbour lookups here are only a manual check; real
  retrieval is E5, and the map UI is E9.
