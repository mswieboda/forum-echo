# forum-echo

A **Community Voices** generator for the [Crystal language forum](https://forum.crystal-lang.org). It summarizes what the
community talked about in the last 7 days and predicts what it will talk about next. It shows two versions side by side:
an LLM on its own (A) and the same LLM using retrieved forum posts (B, RAG).

> Quickstart, architecture and usage: coming soon. Until then, [docs/current-wip/HOW_TO_RUN_CURRENTLY.md](docs/current-wip/HOW_TO_RUN_CURRENTLY.md)
> shows how to run what's built so far, and [docs/PLAN_EPICS.md](docs/PLAN_EPICS.md) has the plan.

## Getting a free Groq API key

The app uses [Groq](https://groq.com) to run the LLM. Groq's free tier is enough for this app, and no credit card is needed.

1. Sign up at **https://console.groq.com**.
2. Open **API Keys** (https://console.groq.com/keys) and click **Create API Key**. Copy it; it's only shown once.
3. In the project root, copy the example env file and paste your key:
   ```sh
   cp .env.example .env
   ```
   ```sh
   GROQ_API_KEY=gsk_your_key_here
   ```

**No key?** Leave `GROQ_API_KEY` empty. The app still runs end to end using a built-in **mock** LLM that returns
placeholder text. The UI shows a `MOCK` badge so it's obvious.

**"Free-tier limit hit"?** Groq's free tier limits how many tokens you can use per minute and per day. If you see this
message, wait the number of seconds shown and click **Generate** again.
