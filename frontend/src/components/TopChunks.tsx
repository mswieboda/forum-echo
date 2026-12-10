import type { TopChunk } from '../api/client'

// A <details>, open at first, so the leaderboard can be folded away.
export function TopChunks({ chunks, reportId }: { chunks: TopChunk[]; reportId: number | undefined }) {
  return (
    <details open className="mt-6 rounded-md bg-mauve-900 p-4">
      <summary className="cursor-pointer text-xs font-semibold uppercase tracking-wide text-neutral-400">
        Most-retrieved chunks ({chunks.length})
      </summary>
      {chunks.length === 0 ? (
        <p className="mt-3 text-sm text-neutral-400">No chunk has been retrieved yet. Click Generate.</p>
      ) : (
        <LeaderboardTable chunks={chunks} reportId={reportId} />
      )}
    </details>
  )
}

function LeaderboardTable({ chunks, reportId }: { chunks: TopChunk[]; reportId: number | undefined }) {
  return (
    <table className="mt-3 w-full text-left text-sm">
      <thead className="text-xs uppercase text-neutral-500">
        <tr>
          <th className="py-1 pr-3">#</th>
          <th className="py-1 pr-3">Retrievals</th>
          <th className="py-1 pr-3">Topic</th>
          <th className="py-1">Snippet</th>
        </tr>
      </thead>
      <tbody>
        {chunks.map((chunk, index) => (
          <tr key={chunk.id} className={`border-t border-neutral-800 ${chunk.used_by_report ? 'bg-purple-950/30' : ''}`}>
            <td className="pl-3 py-1.5 pr-3 align-top text-neutral-500">{index + 1}</td>
            <td className="py-1.5 pr-3 align-top">{chunk.retrieval_count}</td>
            <td className="py-1.5 pr-3 align-top">
              <a href={chunk.topic_url} target="_blank" rel="noreferrer" className="text-purple-300 hover:underline">
                {chunk.topic_title}
              </a>
              {chunk.used_by_report && (
                <span className="ml-2 rounded-full bg-purple-900/60 px-2 py-0.5 text-xs text-purple-200">
                  used by #{reportId}
                </span>
              )}
            </td>
            <td className="pr-3 py-1.5 align-top text-neutral-400">{chunk.snippet}</td>
          </tr>
        ))}
      </tbody>
    </table>
  )
}
