import { isActive, type IngestRun } from '../api/client'
import { StatusLine } from './StatusLine'

interface Props {
  run: IngestRun | null
  onIngest: () => void
}

export function IngestControls({ run, onIngest }: Props) {
  const active = isActive(run?.status)

  return (
    <div className="flex items-center gap-4">
      <button
        type="button"
        onClick={onIngest}
        disabled={active}
        className="rounded-md px-3 py-1.5 text-sm font-medium text-purple-300 border border-purple-300 hover:border-purple-600 hover:bg-purple-950 cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed"
      >
        Ingest
      </button>
      {run?.status === 'failed' ? (
        <p className="text-sm text-red-300">
          Ingest #{run.id} failed: {run.error_message}
        </p>
      ) : (
        <StatusLine active={active}>{describe(run)}</StatusLine>
      )}
    </div>
  )
}

function describe(run: IngestRun | null) {
  if (!run) return 'No ingest yet.'
  if (isActive(run.status)) return `Ingest #${run.id} ${run.status}…`

  // Only a succeeded run gets here, and IngestJob always sets its finished_at.
  const finished = new Date(run.finished_at!).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' })
  return `Last ingest ${finished} · ${run.topics_seen} topics · ${run.posts_upserted} posts new or changed · ${run.chunks_embedded} chunks embedded`
}
