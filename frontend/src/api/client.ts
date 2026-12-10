// Field names match the Rails JSON, which matches the database columns.
export type Status = 'queued' | 'running' | 'succeeded' | 'rate_limited' | 'failed'

export interface Health {
  db: boolean
  embedder: boolean
  llm_provider: 'groq' | 'mock'
}

export interface IngestRun {
  id: number
  status: Status
  started_at: string | null
  finished_at: string | null
  topics_seen: number
  posts_upserted: number
  chunks_embedded: number
  error_message: string | null
}

export interface Report {
  id: number
  status: Status
  window_from: string
  window_to: string
  llm_provider: string | null
  model: string | null
  no_rag_markdown: string | null
  rag_markdown: string | null
  error_message: string | null
  retry_after_seconds: number | null
}

export interface IngestSchedule {
  enabled: boolean
  schedule: string
  next_run_at: string | null
}

export interface TopChunk {
  id: number
  retrieval_count: number
  topic_title: string
  topic_url: string
  snippet: string
  used_by_report: boolean
}

async function request<T>(method: 'GET' | 'POST' | 'PUT', path: string, body?: object): Promise<T> {
  const response = await fetch(`/api/${path}`, {
    method,
    headers: body ? { 'Content-Type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
  })
  if (!response.ok) throw new Error(`${method} /api/${path} → HTTP ${response.status}`)
  return response.json()
}

// The latest* calls resolve to null when there is nothing yet.
export const api = {
  health: () => request<Health>('GET', 'health'),
  latestIngestRun: () => request<IngestRun | null>('GET', 'ingest_runs/latest'),
  ingestRun: (id: number) => request<IngestRun>('GET', `ingest_runs/${id}`),
  startIngest: () => request<IngestRun>('POST', 'ingest_runs'),
  ingestSchedule: () => request<IngestSchedule>('GET', 'ingest_schedule'),
  setIngestSchedule: (enabled: boolean) => request<IngestSchedule>('PUT', 'ingest_schedule', { enabled }),
  latestReport: () => request<Report | null>('GET', 'reports/latest'),
  report: (id: number) => request<Report>('GET', `reports/${id}`),
  startReport: () => request<Report>('POST', 'reports'),
  topChunks: (reportId?: number) =>
    request<TopChunk[]>('GET', reportId ? `chunks/top?report_id=${reportId}` : 'chunks/top'),
}

export function isActive(status: Status | undefined) {
  return status === 'queued' || status === 'running'
}
