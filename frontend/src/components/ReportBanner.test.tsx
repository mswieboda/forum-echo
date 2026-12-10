import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import type { Report } from '../api/client'
import { ReportBanner } from './ReportBanner'

const report: Report = {
  id: 7,
  status: 'succeeded',
  window_from: '2026-12-02T22:00:00.000Z',
  window_to: '2026-12-09T22:00:00.000Z',
  llm_provider: 'groq',
  model: 'openai/gpt-oss-120b',
  no_rag_markdown: '# A',
  rag_markdown: '# B',
  error_message: null,
  retry_after_seconds: null,
}

afterEach(cleanup)

describe('ReportBanner', () => {
  it('tells the user when to retry after a Groq rate limit', () => {
    const rateLimited: Report = {
      ...report,
      status: 'rate_limited',
      rag_markdown: null,
      error_message: 'Groq free-tier limit hit, try again in 19 s',
      retry_after_seconds: 19,
    }

    render(<ReportBanner report={rateLimited} />)

    expect(screen.getByRole('alert').textContent).toBe('Groq free-tier limit hit, try again in 19 s')
  })

  it('shows nothing for a succeeded report', () => {
    render(<ReportBanner report={report} />)

    expect(screen.queryByRole('alert')).toBeNull()
  })
})
