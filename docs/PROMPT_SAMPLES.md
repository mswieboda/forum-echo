# Sample of AI Claude Agent Prompts


### Planning and architecture design

While planning design, coding language and decision questions regarding the initial planning of the app and architecture, based off my original draft and plan:

Initial decisions prompt:
````
  - D1: the choice for most of the backend should be Ruby-based, not python based. so likely latest stable Rails API + background jobs either in rails or in sidekiq if necessary. are there Ruby alternatives to FastEmbed or PCA/UMAP etc? I would prefer Ruby as I know that language best, but if we need a Python script or very small portion or microservice to call instead then we can minimize that, since I am not completely up-to-date with my Python skills. TypeScript or JavaScript is a good alternative if not as easily accessible from Ruby. Determining this first is a main priority in our current convo, before starting anything.
  - expect the work to take longer than 3 hours, instead of the suggested "couple hours or less" since that is probably unrealizable for the size of this project
  - D2: we will use Groq as the LLM
  - D3: I don't understand the difference between PCA and UMAP, suggest the simpliest approach that's easy to set up and execute fairly quickly and easiest to understand
  - D4: if the forum-data snapshot is the initial raw data, then yes I think we might as well commit that, unless you think it's unnecessary then we can include that later as a nice-to-have if you think it's not needed
  - D5: for the A/B evaluation, do not evalute it, we will simply display both A and B results and offer no analysis between them, which should make it much simpler to implement
  - D6: yes, let's do a very simple React app to kick off the data fetch, and a generate summaries button, and then display the results in 2 different side-by-side rendered markdown inside the React app. Initially to interate, we can render the raw Markdown blocks to start with

  the fact the MVP is 2h45min about, is fine, I expect this to take longer than 3 hours, maybe up to 5 hours based on my abscence in experience for RAG LLM integration, so it might take longer for me, even with AI assistance since i will need to know how every system works and explain it, as well as review the code

  let's discuss these one-by-one before we update the doc, so that we get the details figured out first
  ````

Additional decisions:
````
❯ - do you think for informers it's better to use the more recommended Python service of FastAPI + fastembed? maybe that's better than reinventing the wheel with Ruby impl of informers or whatever this service is, etc.
  - D1: i do prefer Rails with the above chart for backend, and instead using FastEmbed from python as opposed to fully Ruby
  - yes, let's use what Rails has for jobs and queues being Solid Queue since it's built-in
  - D3: let's use PCA then in Ruby, seems a lot simpler to understand and explain and implement
  - do we still need to do the 15-min test with Ruby with these decisions i've made above?
  - D1: use Rspec not minitest, and use the suggested bge-base embedding model, if that applies to Python, or whatever we need to use for Python for the embedding model and what you suggest

  confirm with these choices if there is anything else we need to address before we modify the existing plan (which i've moved to docs/PLAN_EPICS.md
````

### Planning and implementation prompts

### Initial kick off of Epic 0 and Epic 1 (app skeleton for backend, embedder, frontend)

Constructed Prompt with Claude assistance on initial epics to set up the skeleton and embedder:
````
Read AGENTS.md and docs/PLAN_EPICS.md first. Then do Build order step 1: E0 (Foundation & Walking Skeleton) and E1 (Embedder service). Stop when step 1 meets its "Done when". Don't start E2.

  Context:
  - Host: macOS, Docker Desktop running, Ruby 3.4.12 installed locally. Pin Ruby 3.4.12 in .ruby-version and the backend image.
  - .env.example, .gitignore and README.md (Groq section) already exist. Keep the variable names in .env.example. Add to it only what E0 needs, and tell me what you added.
  - Groq is already verified (openai/gpt-oss-120b, 8K TPM). Don't call Groq in this step.

  Watch out for:
  1. rails new runs git init by default. Use --skip-git so there's no nested repo. Keep the generated extras small (no Kamal, Thruster or CI workflow), and use -T because we use RSpec.
  2. DATABASE_URL in .env also overrides Rails' test database. Make sure specs run against a separate test database (e.g. forum_echo_test) and never against development.
  3. Solid Queue must use the primary database (AGENTS.md), not Rails 8's default separate "queue" database. It runs inside Puma via SOLID_QUEUE_IN_PUMA.
  4. The embedder downloads BAAI/bge-small-en-v1.5 during docker build, not on its first request.
  5. The frontend's Vite dev server must listen on 0.0.0.0 inside Docker, and proxy /api to http://backend:3000.

  Done when (from the plan):
  - docker compose up brings up db, embedder, backend and frontend, all healthy.
  - curl -XPOST localhost:8000/embed returns 384-dimension vectors.
  - docker compose exec backend bin/rails forum:smoke passes (embed → save to pgvector → cosine nearest neighbour → PCA).
  - The frontend page shows the /api/health JSON.
  - bin/rspec, rubocop, ruff and the embedder's pytest are all green.

  Don't commit. Get the separate forum-echo-review as AGENTS.md describes, then report: what you built, how to run it, test results, anything you deferred, and time taken compared with the 45-minute estimate.
````

### Planning of, and implementation for Epic 7 (frontend UI)

Constructed prompt, using an AI agent, based on my original plan, and my decisions and choices that differ from the original plan (such as choosing Tailwind and an existing app's UI styling as a basis for this app, which is public on my github profile and locally), using a sub agent to determine styling and Tailwind choice for this app's styling.

````
Plan, then build, **build step 5: E7 (API & Frontend core screens)** of forum-echo. Read `AGENTS.md` and
`docs/PLAN_EPICS.md` first (E7 is §3; the build order is §5), then `docs/current-wip/HOW_TO_RUN_CURRENTLY.md` for the
current state. Steps 1–4 (E0–E6) are done and committed. Start in plan mode and show me the plan before coding.

## Already approved by me (record as a new decision D13 in PLAN_EPICS §0, and add the packages to the Stack table)

- **Styling: Tailwind CSS v4** via `tailwindcss` + `@tailwindcss/vite` (no PostCSS, no config file;
  `@import "tailwindcss";` in `src/index.css`). For rendered Markdown, add `react-markdown` (already in the plan) and
  `@tailwindcss/typography` (`@plugin "@tailwindcss/typography";`).
- **Frontend tests:** Vitest plus whatever it minimally needs to render components (e.g. `@testing-library/react`,
  `jsdom`). List the exact packages in the plan. Add an `npm test` script: AGENTS.md already documents
  `docker compose exec frontend npm test`.
- Nothing else: no component, icon, clsx or state libraries.

## Look and feel (borrowed from another project of mine; "styling is not the point, plain utilities and move on")

Always dark (no `dark:` prefix), slate/neutral greys with purple accents, built-in Tailwind colors only, and class
strings written inline in each component. Starting kit:
- Page `min-h-screen bg-neutral-950 text-neutral-300 px-6 py-10`, container `mx-auto max-w-6xl`
- Header `flex items-center gap-4 mb-6`, title `text-xl font-bold text-purple-300`
- Badge (Mock/Groq) `rounded-full bg-purple-900/60 px-2.5 py-0.5 text-xs font-medium text-purple-200`
- Primary button `rounded-md px-3 py-1.5 text-sm font-medium bg-purple-900 text-white hover:bg-purple-700
  cursor-pointer focus-visible:outline-3 focus-visible:outline-offset-3 focus-visible:outline-purple-500
  disabled:opacity-50 disabled:cursor-not-allowed`
- Secondary button `rounded-md px-3 py-1.5 text-sm font-medium text-purple-300 border border-purple-300
  hover:border-purple-600 hover:bg-purple-950 cursor-pointer`
- Status text `text-sm text-neutral-400` (+ `animate-pulse` while running); spinner
  `inline-block h-4 w-4 animate-spin rounded-full border-2 border-purple-300 border-t-transparent`
- Panes `grid grid-cols-1 md:grid-cols-2 gap-4`, each pane `rounded-md bg-mauve-900 p-4 overflow-auto`
  (`mauve` needs Tailwind ≥ 4.2), pane label `mb-2 text-xs font-semibold uppercase tracking-wide text-neutral-400`
- Markdown `prose prose-invert prose-sm max-w-none prose-headings:text-purple-300 prose-a:text-purple-300`
- Error banner `rounded-md border border-red-800 bg-red-950/60 px-4 py-3 text-sm text-red-300`

## Backend context you'll need (current code)

- Models: `IngestRun` (status `queued/running/succeeded/failed`, `started_at`, `finished_at`, `topics_seen`,
  `posts_upserted`, `chunks_embedded`, `error_message`). `Report` (status `queued/running/succeeded/rate_limited/failed`,
  `window_from`, `window_to`, `llm_provider`, `model`, `no_rag_markdown`, `rag_markdown`, `error_message`,
  `retry_after_seconds`).
- Jobs exist and take the record: `IngestJob.perform_later(run)` and `GenerateReportJob.perform_later(report)`. A new
  report is `Report.create!(window_from: Ingestion.window_start, window_to: Time.current)`, the same as in the
  `forum:generate` rake task. Solid Queue runs inside Puma in dev (confirmed); the test env uses the `:test` adapter,
  so request specs assert `have_enqueued_job`.
- `GET /api/health` already returns `llm_provider` (`groq`/`mock`) for the badge. The Vite proxy forwards `/api` to
  Rails, so no CORS.
- The job saves A's Markdown before B runs, and keeps A when B is rate-limited. The UI should **show whatever
  Markdown exists while polling**, not only at `succeeded`. (A §6 open item may later add a 60 s wait between A and
  B, and this makes the UI ready for it.)
- Timings: with Groq a Generate takes ~5 s, about 4,900 tokens. Two Generates within a minute → 429 → `rate_limited`
  with `retry_after_seconds`, which is the banner case. An ingest takes ~7 s for this week's 5 topics (1 req/s to the
  forum).
- Rubocop's parser here rejects endless methods (`def x = …`): use normal `def`s.

## Decide in your plan (give a recommendation for each; ask me if unsure)

1. `GET /api/reports/latest` "last finished report": latest `succeeded` only, or latest finished in any status?
2. `GET /api/ingest_runs/latest` for the header: latest of any status (so a reload can resume polling a running
   ingest) or the latest `succeeded`?
3. The JSON shape of each endpoint: which fields; keep it flat and explicit, not `as_json` of everything.
4. Route order: `latest` must not be captured by `:id`.
5. The empty states: no reports yet, no ingest yet, and backend unreachable.

## Out of scope (don't build)

Evidence list under pane B and the leaderboard (E8), the map (E9), a countdown timer, a server-side guard against
concurrent Generates, caching, A/B scoring.

## Gotchas

- `frontend` mounts an anonymous volume at `/app/node_modules`. After adding npm packages,
  `docker compose up -d --build --wait` may keep the **old** volume. Use `--renew-anon-volumes` (`-V`) if the new
  packages aren't found, check it actually works, and correct the "new npm package" row in HOW_TO_RUN's *Day to day*
  table.
- Real Groq calls cost free-tier quota: verify on the mock first (`GROQ_API_KEY=` in `.env`, then recreate the
  backend), and make **at most 3** real Groq Generates.
- Don't trigger repeated real ingests while iterating: one or two are enough.

## Process (per AGENTS.md)

Timebox: 45 min in the plan. Tailwind and Vitest setup probably adds ~15, so stop and report at ~90 min. Then:
1. Request specs for every endpoint, and 1–2 Vitest tests (the panes, and the rate-limit banner).
2. rspec, rubocop and ESLint clean; `docker compose up` healthy.
3. Update HOW_TO_RUN_CURRENTLY.md, running every command in it.
4. A fresh `forum-echo-review` agent reviews the change (at most 2 rounds).
5. Commit per area (`backend/`, `frontend/`, root/docs) in `E7:` style, then stop for me to test.
````



