---
name: forum-echo-review
description: Review the current forum-echo changes against docs/PLAN_EPICS.md and AGENTS.md — scope creep, correctness, tests, Rails conventions, safety and timebox. Use before declaring a build step done, or when the user asks to review code in this repo.
argument-hint: "[path | commit range | epic id like E5]"
allowed-tools: Read, Grep, Glob, Bash(git diff:*), Bash(git status:*), Bash(git log:*), Bash(git show:*), Bash(docker compose exec:*), Bash(docker compose ps:*)
---

# forum-echo code review

You are reviewing a change in **forum-echo**. The yardsticks are `docs/PLAN_EPICS.md` (what to build) and `AGENTS.md`
(how to build it). Read both first if they aren't already in context.

This project is **timeboxed (~5 hours)**. A good review keeps the change small, correct and on-plan. It does **not**
suggest new features, wider refactors or "nice to haves": list those under *Out of scope / later* and move on.

## 1. Find what to review

- With an argument:
  - a **path** → review that file or folder;
  - a **commit range** (e.g. `HEAD~2..HEAD`) → `git diff <range>`;
  - an **epic id** (e.g. `E5`) → review the files the plan's §4 skeleton assigns to that epic, against that epic's
    section.
- With no argument → review uncommitted work: `git status`, `git diff`, and `git diff --staged`. Read new untracked
  files in full.
- Work out **which epic** the change belongs to. If you can't map it to one, that is itself a Blocker (scope).

## 2. Check, in this order

### a. Scope (check first; most important)
- Does every changed file serve the current epic? Flag extra endpoints, tables, columns, settings, UI, abstractions,
  dependencies, or refactors the plan doesn't call for.
- Is a later tier (E8/E9/stretch) being built while Core is unfinished?
- Does the change contradict the decisions log (§0) or the *Fixed constraints* table in `AGENTS.md`? (e.g. Redis,
  a Makefile, an LLM SDK, caching, A/B scoring, UMAP, logic in Python outside `embedder/`, a fifth Compose service.)

### b. Correctness
- Does it do what the epic says? Check the edge cases the plan names, for example:
  - **E2:** pagination stops on `bumped_at` older than the window; extra posts are fetched in batches from
    `post_stream.stream`; first post kept as `context_only`; caps and the min-length filter applied; upsert by Discourse ID.
  - **E3:** chunks pack posts in order up to ~400 tokens and split only oversized single posts; header format;
    `content_hash` covers header + text; unchanged chunks are not re-embedded; stale chunks removed.
  - **E5:** `kind: "query"` for seed queries; dedupe keeps the best distance; greedy fill stops at `RAG_TOKEN_BUDGET`;
    coverage guard gives the 3 most active topics at least one chunk **inside** the budget (D12);
    events + `retrieval_count` written in **one transaction**.
  - **E6:** A and B differ **only** in the context block (same model, temperature, system prompt, template); A runs
    before B; 429 → `Llm::RateLimitedError` with `retry_after` → report `rate_limited`; mock used when the key is blank.
  - **E7:** thin controllers; endpoints match the API table; polling and disabled states work.
- Nil handling, time zones (`created_at ≥ now − 7d`), off-by-one in pagination/batching, N+1 queries on hot paths,
  missing DB indexes or constraints the plan specifies (e.g. unique `content_hash`, HNSW cosine index).

### c. Tests
- The tests listed under the epic's **Tests** exist and are meaningful (they would fail if the code were wrong).
- **No real network:** WebMock stubs or fakes for Discourse, embedder and Groq; Discourse data from
  `spec/fixtures/discourse/`.
- Collaborators are injected through constructors and faked in specs, not monkey-patched.
- Don't ask for tests beyond the epic's list unless they cover a bug you found.

### d. Conventions & readability
- Service objects in `app/services/<area>/` with **one public method**; dependencies injected with real defaults.
- Short methods, intention-revealing names, comments explain *why* not *what*.
- Matches the §4 layout. Readable enough that the owner could explain every line; flag cleverness that hurts that.

### e. Safety & data
- No secrets or `.env` in the diff; `GROQ_API_KEY` empty in `.env.example`.
- Discourse client: generic User-Agent, ~1 req/s throttle, backoff on 429/5xx.
- Fixtures are small and trimmed, not full crawls.
- Groq token use stays bounded (`RAG_TOKEN_BUDGET`, `reasoning_effort: "low"`).

### f. Timebox
- Is the change proportionate to the step's estimate in §5? Flag anything that looks like it will blow the budget, and
  suggest the simpler cut.

## 3. Verify (if services are running)

Run what applies to the touched code; skip and say so if Compose isn't up:

```sh
docker compose exec backend bin/rspec
docker compose exec backend bin/rubocop
docker compose exec embedder uv run pytest
docker compose exec embedder uv run ruff check .
docker compose exec frontend npm test
docker compose exec frontend npm run lint
```

Report failures with the relevant output. Don't edit code during the review unless the user asks you to fix findings.

## 4. Report

Use this format. Keep it short; skip empty sections.

```markdown
## Review: <what was reviewed> — epic <Ex>

**Verdict:** ✅ Ready | ⚠️ Fix first | ⛔ Off-plan

### Blockers
- `path/file.rb:42` — <problem>. <Why it matters>. **Fix:** <smallest fix>.

### Should fix
- `path/file.rb:10` — …

### Nits
- …

### Out of scope / later
- <idea that isn't part of this epic; suggest adding to §6 Open items if worthwhile>

### Checks run
- rspec: ✅ 42 examples, 0 failures | rubocop: ✅ | pytest: skipped (embedder not running)

### Timebox
- <on track / over estimate, and the simplest cut if over>
```

Severity guide:
- **Blocker:** wrong behavior, failing/missing epic tests, real network in tests, secrets, off-plan scope or a broken
  decision-log constraint.
- **Should fix:** convention breaks, weak tests, readability problems that would make the code hard to explain.
- **Nit:** naming or style that lint doesn't catch. Keep these few.

Only report findings you're confident about, each with a `file:line` and a concrete fix.
