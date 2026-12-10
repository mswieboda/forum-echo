import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import type { IngestSchedule } from '../api/client'
import { ScheduleToggle } from './ScheduleToggle'

const off: IngestSchedule = { enabled: false, schedule: 'every day at 12am CT (1am ET)', next_run_at: null }

afterEach(cleanup)

describe('ScheduleToggle', () => {
  it('is off by default and says when it would run', () => {
    render(<ScheduleToggle schedule={off} onToggle={() => {}} />)

    expect(screen.getByRole('switch').getAttribute('aria-checked')).toBe('false')
    expect(screen.getByText(/^Off\. When on, it ingests the last 7 days of the forum every day at 12am CT \(1am ET\)/)).toBeTruthy()
  })

  it('asks to switch on when clicked, and shows the next run once on', () => {
    const onToggle = vi.fn()
    const { rerender } = render(<ScheduleToggle schedule={off} onToggle={onToggle} />)

    fireEvent.click(screen.getByRole('switch'))
    expect(onToggle).toHaveBeenCalledWith(true)

    rerender(<ScheduleToggle schedule={{ ...off, enabled: true, next_run_at: '2026-12-10T06:00:00Z' }} onToggle={onToggle} />)
    expect(screen.getByRole('switch').textContent).toBe('Daily ingest: On')
    expect(screen.getByText(/Next run:/)).toBeTruthy()
  })
})
