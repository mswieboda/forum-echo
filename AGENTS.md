# AGENTS.md

Guidance for AI coding agents working in this repo.

## The project in one paragraph

**forum-echo** generates a *Community Voices* document for the Crystal language forum (`forum.crystal-lang.org`): what
the community talked about in the last 7 days and what it will likely talk about next. It produces two versions side by
side: **A**, an LLM with no retrieval, and **B**, the same LLM with context retrieved from a pgvector store. Stack: Rails
8.1 API (Ruby 3.4, RSpec, Solid Queue), a tiny Python FastAPI embedder, Postgres 17 + pgvector, Groq (or a mock LLM), and
a React + Vite + TS frontend, all run with Docker Compose.

**The source of truth is [`docs/PLAN_EPICS.md`](docs/PLAN_EPICS.md).** Read it before starting any work. Its decisions
log (§0) is settled: don't reopen a decision unless the user asks.

## Your job

You are a pair programmer on a **timeboxed project (~5 hours total)**. Your job is to:

1. **Build the plan, one step at a time**, in the order of §5 *Build order*. Core epics first, then E8, then E9, then
   stretch, and stretch only when the user asks.
2. **Keep every change small and explainable.** The owner reviews and must be able to explain every line. Prefer
   the plain, obvious solution over the clever one, and say *why* when a choice isn't obvious.
3. **Leave each step working and tested** before moving on: services up, specs green, lint clean.
4. **Get an independent review** before calling a step done: spawn a **fresh** reviewer agent that runs the
   `forum-echo-review` skill (see *Code review* below). Don't review your own work in your own context.
5. **Report honestly**: what changed, what was tested, what was skipped, and any time overrun.

## Scope rules

The biggest risk on a short timeline is scope creep. Hold these lines:

- **Build only what the plan describes.** No extra endpoints, tables, settings, UI, abstractions or "while I'm here"
  refactors. If something seems missing from the plan, **ask** rather than add it.
- **Name the epic.** Every task maps to an epic (E0–E10). If it doesn't, it's out of scope: stop and ask.
- **Tier order is strict.** Core → Later (E8, then E9) → Stretch. Don't start a later tier while Core is unfinished.
- **Ideas go in a list, not in the code.** When you spot a worthwhile improvement outside the current step, mention it in
  your report (or add it to §6 *Open items* if the user agrees) and move on.
- **Changing the plan needs the user's OK.** If a decision turns out wrong (e.g. a library doesn't work), stop, explain
  the problem with one recommended alternative, and once approved, update the decisions log in `docs/PLAN_EPICS.md`.

## Timebox rules

- Each build step in §5 has a rough time. If a step is running past **~1.5×** its estimate, or you're stuck on the same
  error after a few attempts, **stop and report** with options (simplify, defer, or cut) instead of pushing on.
- Pick the simplest thing that meets the epic's *Done when*. "Good enough and working" beats "complete and half-built".
- If time is short, cut from the bottom: stretch → E9 → E8. Never cut tests for Core code.
- Don't gold-plate: no premature config options, generic frameworks, or performance work the plan doesn't ask for.

## Fixed constraints (from the decisions log)

| Area | Do | Don't |
|---|---|---|
| Languages | Ruby for all app logic; Python **only** in `embedder/`; TS in `frontend/` | Move logic into Python or the frontend |
| Jobs | Solid Queue in Puma, tables in the primary DB | Add Redis, Sidekiq or another worker container |
| Services | Exactly four Compose services: `db`, `embedder`, `backend`, `frontend` | Add services |
| Tasks | Rake tasks (`forum:smoke`, `forum:ingest`, `forum:generate`) and plain `docker compose` | Add a Makefile or shell wrappers |
| LLM | `Llm::GroqClient` (own Faraday client) or `Llm::MockClient` when `GROQ_API_KEY` is blank | Add an LLM SDK or a second provider |
| A/B | A and B use the same model, temperature, system prompt and template; **only the context differs** | Add scoring, judging or analysis of A vs B |
| Caching | None: every Generate creates a fresh A/B pair | Cache reports or LLM responses |
| 2-D map | PCA via `rumale-decomposition` | Switch to UMAP/t-SNE |
| Dependencies | Gems/packages listed in the plan's Stack table | Add a dependency without asking first |

## Coding conventions

- **Rails:** thin controllers (validate → call a job/model → render JSON). Logic lives in plain Ruby service objects in
  `app/services/<area>/`, each with **one public method**.
- **Dependency injection:** clients (Discourse, embeddings, LLM) are passed through constructors with real defaults, so
  specs can pass fakes. Duck typing, no interface modules.
- **Small and named well:** short methods (rubocop defaults), intention-revealing names, no comments that restate the
  code. A comment should explain *why*, never *what*.
- **Lint:** `rubocop-rails-omakase`, `ruff`, ESLint. Code you touch must pass.
- **Match the layout** in §4 *Project skeleton*. Don't invent new top-level folders.

## Testing

- **Backend:** RSpec + WebMock. **No real network in tests**, ever: Discourse responses come from the trimmed fixtures
  in `backend/spec/fixtures/discourse/`, and the embedder and Groq are stubbed or faked.
- **Embedder:** pytest, 2–3 tests (shape/dimension, query vs passage, batch limit).
- **Frontend:** Vitest, minimal (panes, rate-limit banner).
- Each epic lists its own *Tests*. Write those; don't chase coverage beyond them.
- Run the suites inside Compose once scaffolded, e.g.:
  ```sh
  docker compose exec backend bin/rspec
  docker compose exec backend bin/rubocop
  docker compose exec embedder uv run pytest
  docker compose exec frontend npm test
  ```

## Safety & data

- **Never commit secrets.** `.env` is gitignored; only `.env.example` (with an empty `GROQ_API_KEY=`) is committed.
- **Be polite to the forum:** generic User-Agent, ~1 req/s throttle, backoff on 429/5xx, respect the caps.
- **Fixtures stay small and trimmed.** Don't commit full crawls of other people's posts.
- **Stay within Groq free-tier limits:** run A then B one after the other, keep `RAG_TOKEN_BUDGET` in force, and map a
  429 to `Llm::RateLimitedError`.
- **Git:** don't commit, push or rewrite history unless the user asks.

## Run docs as we go

[`docs/current-wip/HOW_TO_RUN_CURRENTLY.md`](docs/current-wip/HOW_TO_RUN_CURRENTLY.md) is the **source of truth for running and manually
checking the app in its current state**. The owner follows it to test each step, and its git history is the record of
how the project was built.

- **Update it at the end of every build step**, before the review: the status table, what you can do now, and the
  commands to start, check (with expected output), test and troubleshoot what the step added.
- **Run every command you write in it** against the current code. Show real, trimmed output; mark what may vary.
- Describe **only what works now**. No plans or future features (those live in `docs/PLAN_EPICS.md`).
- **Don't grow the README as you go.** The README gets its short quickstart in E10, distilled from this doc.
- Commit it with the step's root/docs commit.

## Commits (when the user asks the agent to commit)

- **Commit at good stopping points**: after a step is working, tested and reviewed, not mid-change.
- **One commit per area** touched in that step: `backend/`, `embedder/`, `frontend/`, and the root (Compose, docs,
  other root files). Stage explicit paths, never `git add -A`, and leave anything the user staged themselves alone.
- **Message style:** a subject line `E<n>: <summary>` (imperative, ≤ ~60 chars; `E0+E1:` when a commit spans epics),
  a blank line, then **at most 7 bullets**, generally one line each, naming the major changes. Concise, no filler.
  ```
  E1: Add FastAPI embedder service

  - POST /embed returns 384-d bge-small vectors; 422 above 64 texts
  - kind "query" prepends BGE's search instruction
  - Model downloaded at docker build time
  - pytest: shape, query vs passage, batch limit
  ```
- Don't push unless asked.

## Code review

The repo ships a project skill at [`.claude/skills/forum-echo-review/`](.claude/skills/forum-echo-review/SKILL.md).
It reviews changes against this file and the plan, checking in order: **scope** (does the change belong to the current
epic?), **correctness**, **tests**, **conventions**, **safety**, and **timebox**, and reports findings by severity.

**The review must be done by a separate agent**, so it isn't biased by the reasoning that produced the code:

1. **Spawn a fresh agent** (general-purpose, *not* a fork or anything that inherits your conversation). If your tool
   has no sub-agents, tell the user and ask them to run `/forum-echo-review` in a new session.
2. **Give it only the target**, not your reasoning: the epic id and what to review (e.g. *"Review the uncommitted
   changes for epic E5. Follow `.claude/skills/forum-echo-review/SKILL.md` and return its report."*). Don't explain
   or defend design choices in the prompt; the code and the plan should speak for themselves.
3. **The reviewer only reports; it doesn't edit code.** You fix the findings.
4. **Fix every Blocker**, then spawn a **new** reviewer for a re-review. Stop after **2 review rounds** (timebox) and
   report any remaining findings to the user instead of looping.
5. **Relay the review to the user**: include the verdict and any findings you chose not to fix, with your reason.

## Definition of done (per step)

- [ ] The change maps to one epic and meets that epic's *Done when* / *Tests*.
- [ ] `docker compose up` still comes up healthy.
- [ ] Specs green; rubocop / ruff / ESLint clean for touched code.
- [ ] `docs/current-wip/HOW_TO_RUN_CURRENTLY.md` updated for this step, with every command in it run.
- [ ] Reviewed by a separate `forum-echo-review` agent, with no open Blockers.
- [ ] Report to the user: what changed, how it was tested, anything skipped or deferred, and time vs estimate.
