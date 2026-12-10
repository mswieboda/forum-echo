import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import type { Report } from '../api/client'
import { ReportPanes } from './ReportPanes'

const runningReport: Report = {
  id: 6,
  status: 'running',
  window_from: '2026-12-02T22:00:00.000Z',
  window_to: '2026-12-09T22:00:00.000Z',
  llm_provider: 'groq',
  model: 'openai/gpt-oss-120b',
  no_rag_markdown: '# Crystal Community Voices\n\nA [thread](https://forum.crystal-lang.org/t/1).',
  rag_markdown: null,
  error_message: null,
  retry_after_seconds: null,
}

afterEach(cleanup)

describe('ReportPanes', () => {
  it("renders A's Markdown while B is still being generated", () => {
    render(<ReportPanes report={runningReport} />)

    expect(screen.getByRole('heading', { name: 'A — LLM only' })).toBeTruthy()
    expect(screen.getByRole('heading', { name: 'Crystal Community Voices' })).toBeTruthy()
    expect(screen.getByRole('link', { name: 'thread' }).getAttribute('target')).toBe('_blank')
    expect(screen.getByRole('heading', { name: 'B — LLM + RAG' })).toBeTruthy()
    expect(screen.getByText('Generating…')).toBeTruthy()
  })

  it('invites a first Generate when there is no report yet', () => {
    render(<ReportPanes report={null} />)

    expect(screen.getAllByText('No report yet. Click Generate.')).toHaveLength(2)
  })
})
