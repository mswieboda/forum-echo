# Data model (backend, as of build step 3: E4 + E2 + E3)

Rails models only: the embedder and frontend aren't covered here.

## 1. Database tables (ActiveRecord models)

```
                    ┌──────────────┐
                    │    topics    │   id = Discourse topic id
                    └──────┬───────┘
              1 ┌──────────┴──────────┐ 1
                │                     │
              * ▼                     ▼ *
        ┌──────────────┐      ┌──────────────┐
        │    posts     │      │    chunks    │   embedding vector(384), HNSW cosine index
        └──────────────┘      └──────┬───────┘
     id = Discourse post id         1 │
                                      │  (FK on delete cascade)
                                    * ▼
        ┌──────────────┐ 1  * ┌──────────────────┐
        │   reports    ├─────►│ retrieval_events │
        └──────────────┘      └──────────────────┘

        ┌──────────────┐
        │ ingest_runs  │   standalone: one row per ingest, no foreign keys
        └──────────────┘
```

| Model | Associations |
|---|---|
| `Topic` | `has_many :posts`, `has_many :chunks` |
| `Post` | `belongs_to :topic` |
| `Chunk` | `belongs_to :topic`, `has_many :retrieval_events`, `has_neighbors :embedding`, scope `in_window`, `#text` (header + newline + body, the embedded and hashed text) |
| `Report` | `has_many :retrieval_events` |
| `RetrievalEvent` | `belongs_to :chunk`, `belongs_to :report` |
| `IngestRun` | none |

Filled so far: `topics`, `posts`, `chunks` and `ingest_runs` (all by `forum:ingest`). `reports` and
`retrieval_events` arrive in E5/E6.

### Attributes

**topics**

| Column | Type | Notes |
|---|---|---|
| `id` | bigint PK | Discourse topic id |
| `title`, `slug` | string | required |
| `category` | string | category name |
| `tags` | string[] | default `[]` |
| `bumped_at` | datetime | |
| `posts_count` | integer | Discourse's total, default 0 |
| `url` | string | required |
| `created_at` | datetime | Discourse creation time |
| `updated_at` | datetime | |

**posts**

| Column | Type | Notes |
|---|---|---|
| `id` | bigint PK | Discourse post id |
| `topic_id` | bigint FK | → topics |
| `post_number` | integer | unique per topic |
| `reply_to_post_number` | integer | nullable |
| `author` | string | |
| `posted_at` | datetime | Discourse `created_at` |
| `body_text` | text | plain text from cooked HTML |
| `like_count` | integer | default 0 |
| `context_only` | boolean | first post older than the window |
| `content_hash` | string | SHA-256 of `body_text` |
| `created_at`, `updated_at` | datetime | |

**chunks**

| Column | Type | Notes |
|---|---|---|
| `id` | bigint PK | |
| `topic_id` | bigint FK | → topics |
| `post_numbers` | integer[] | posts packed into the chunk; a split post appears in several chunks |
| `header`, `body_text` | text | `[Topic: …] [Category: …] [Tags: …] [Posts #a–#b] [dates]`; posts as `Post #n by author:` + text |
| `token_estimate` | integer | header + body, `characters ÷ 4` |
| `content_hash` | string | unique; SHA-256 of `header + "\n" + body_text`. Matching hash = no re-embedding |
| `embedding` | vector(384) | HNSW `vector_cosine_ops` index; bge-small `passage` vector |
| `x`, `y` | float | PCA coordinates in [-1, 1]; nil outside the window |
| `first_posted_at`, `last_posted_at` | datetime | `in_window` uses `last_posted_at` |
| `retrieval_count` | integer | default 0, denormalized counter |
| `created_at`, `updated_at` | datetime | |

**reports**

| Column | Type | Notes |
|---|---|---|
| `id` | bigint PK | |
| `status` | string | `queued/running/succeeded/rate_limited/failed` |
| `window_from`, `window_to` | datetime | required |
| `llm_provider`, `model` | string | |
| `no_rag_markdown`, `rag_markdown` | text | variant A and B |
| `error_message` | text | |
| `retry_after_seconds` | integer | |
| `created_at`, `updated_at` | datetime | |

**retrieval_events**

| Column | Type | Notes |
|---|---|---|
| `id` | bigint PK | |
| `chunk_id` | bigint FK | → chunks, on delete cascade |
| `report_id` | bigint FK | → reports |
| `query` | string | seed query, or `"coverage"` |
| `rank` | integer | |
| `distance` | float | null for coverage-guard picks |
| `created_at` | datetime | |

**ingest_runs**

| Column | Type | Notes |
|---|---|---|
| `id` | bigint PK | |
| `status` | string | `queued/running/succeeded/failed` |
| `started_at`, `finished_at` | datetime | |
| `topics_seen`, `posts_upserted`, `chunks_embedded` | integer | default 0; `chunks_embedded` = newly embedded this run |
| `error_message` | text | |
| `created_at`, `updated_at` | datetime | |

## 2. Objects not saved to the database

Plain Ruby service objects and the job. Arrows show who calls whom during `forum:ingest`.

```
 forum:ingest (rake)
   │ IngestRun.create!
   ▼
 IngestJob#perform(ingest_run) ──── updates ────► IngestRun (status, counts)
   │
   ▼
 Ingestion::IngestWindow#call ─── writes ───► Topic, Post
   │   uses Ingestion.window_start (INGEST_WINDOW_DAYS)
   ├──► Discourse::RecentTopics#call ──┐
   ├──► Discourse::TopicFetcher#call ──┤
   ├──► Discourse::PostNormalizer#call │  (pure: raw post hash → attributes hash)
   ├──► Ingestion::PostSelector#call   │  (pure: window, first post, skips, caps)
   ├──► Discourse::Client ◄────────────┘  HTTP to forum.crystal-lang.org
   │
   │   per topic, with the posts selected this run:
   ├──► Chunking::TopicRechunker#call(topic, posts) ─── writes / deletes ───► Chunk
   │      ├──► Chunking::Chunker#call      (pure: posts → unsaved Chunks with header, hash, dates)
   │      │      └──► Chunking::TokenEstimate.for
   │      └──► Embeddings::Client#embed   HTTP to the embedder, batches of 32
   │
   │   once, after all topics:
   └──► Projection::PcaProjector#call ─── writes ───► Chunk x, y

 Also present (from E0): Llm.provider
```

| Object | Kind | Public method | Returns |
|---|---|---|---|
| `IngestJob` | ActiveJob | `perform(ingest_run)` | updates the run |
| `Ingestion::IngestWindow` | service | `call` | `{ topics_seen:, posts_upserted:, chunks_embedded: }` |
| `Ingestion::PostSelector` | service | `call(posts)` | kept post hashes with `context_only` |
| `Ingestion.window_start` | module method | | `INGEST_WINDOW_DAYS.days.ago` |
| `Discourse::RecentTopics` | service | `call` | listing topic hashes in the window |
| `Discourse::TopicFetcher` | service | `call(topic_id)` | raw post hashes |
| `Discourse::PostNormalizer` | service | `call(raw_post)` | post attributes hash |
| `Discourse::Client` | HTTP client | `latest_topics`, `topic`, `posts`, `category_names` | parsed JSON |
| `Chunking::TopicRechunker` | service | `call(topic, posts)` | number of chunks newly embedded |
| `Chunking::Chunker` | service | `call(topic, posts)` | unsaved `Chunk`s (no embedding) |
| `Chunking::TokenEstimate` | module method | `for(text)` | `characters ÷ 4`, rounded up |
| `Projection::PcaProjector` | service | `call` | number of chunks placed on the map |
| `Embeddings::Client` | HTTP client | `embed` (batches of 32), `healthy?` | vectors |
