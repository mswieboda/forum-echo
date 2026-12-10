import { useEffect } from 'react'
import { isActive, type Status } from './client'

const POLL_INTERVAL_MS = 2000

// While the record is queued or running, fetch it again every 2 s. Each fetch hands back a new object, which re-runs
// this effect, so polling stops by itself once the status is final (or a fetch fails).
export function usePolling<T extends { id: number; status: Status }>(
  record: T | null,
  fetchById: (id: number) => Promise<T>,
  onUpdate: (record: T) => void,
  onError: (message: string) => void,
) {
  useEffect(() => {
    if (!record || !isActive(record.status)) return

    const timer = setTimeout(() => {
      fetchById(record.id)
        .then(onUpdate)
        .catch((error: Error) => onError(error.message))
    }, POLL_INTERVAL_MS)
    return () => clearTimeout(timer)
  }, [record, fetchById, onUpdate, onError])
}
