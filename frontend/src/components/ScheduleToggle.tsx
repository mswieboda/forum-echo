import type { IngestSchedule } from '../api/client'

interface Props {
  schedule: IngestSchedule
  onToggle: (enabled: boolean) => void
}

export function ScheduleToggle({ schedule, onToggle }: Props) {
  const { enabled } = schedule

  return (
    <div className="mb-6">
      <button
        type="button"
        role="switch"
        aria-checked={enabled}
        onClick={() => onToggle(!enabled)}
        className={`rounded-md px-3 py-1.5 text-sm font-medium border cursor-pointer ${
          enabled
            ? 'border-purple-300 bg-purple-900 text-white hover:bg-purple-700'
            : 'border-neutral-600 text-neutral-400 hover:border-purple-600 hover:bg-purple-950'
        }`}
      >
        Daily ingest: {enabled ? 'On' : 'Off'}
      </button>
      <p className="mt-1.5 text-xs text-neutral-500">{describe(schedule)}</p>
    </div>
  )
}

function describe({ enabled, schedule, next_run_at }: IngestSchedule) {
  const when = `${schedule}, while the app is running`
  if (!enabled || !next_run_at) return `Off. When on, it ingests the last 7 days of the forum ${when}.`

  const next = new Date(next_run_at).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' })
  return `On: it ingests the last 7 days of the forum ${when}. Next run: ${next}.`
}
