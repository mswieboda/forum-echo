import { useCallback, useEffect, useState } from 'react'
import { api, isActive, type Health, type IngestRun, type IngestSchedule, type Report, type TopChunk } from './api/client'
import { usePolling } from './api/usePolling'
import { IngestControls } from './components/IngestControls'
import { ReportBanner } from './components/ReportBanner'
import { ReportPanes } from './components/ReportPanes'
import { ScheduleToggle } from './components/ScheduleToggle'
import { StatusLine } from './components/StatusLine'
import { TopChunks } from './components/TopChunks'

function App() {
  const [health, setHealth] = useState<Health | null>(null)
  const [ingestRun, setIngestRun] = useState<IngestRun | null>(null)
  const [schedule, setSchedule] = useState<IngestSchedule | null>(null)
  const [report, setReport] = useState<Report | null>(null)
  // The list keeps the report id it was loaded for, so a new report's number never labels the old report's chunks.
  const [leaderboard, setLeaderboard] = useState<{ chunks: TopChunk[]; reportId?: number }>({ chunks: [] })
  const [error, setError] = useState<string | null>(null)

  const showError = useCallback((message: string) => setError(`Backend request failed: ${message}`), [])

  useEffect(() => {
    api.health().then(setHealth).catch((e: Error) => showError(e.message))
    api.latestIngestRun().then(setIngestRun).catch((e: Error) => showError(e.message))
    api.ingestSchedule().then(setSchedule).catch((e: Error) => showError(e.message))
    api.latestReport().then(setReport).catch((e: Error) => showError(e.message))
  }, [showError])

  // Retrieval counts only change while a report runs, so refresh the leaderboard once it has finished.
  const reportId = report?.id
  const reportFinished = !isActive(report?.status)
  useEffect(() => {
    if (!reportFinished) return
    // On load this runs before and after the latest report arrives; drop the older answer if it comes back last.
    let stale = false
    api
      .topChunks(reportId)
      .then((chunks) => stale || setLeaderboard({ chunks, reportId }))
      .catch((e: Error) => showError(e.message))
    return () => {
      stale = true
    }
  }, [reportId, reportFinished, showError])

  usePolling(ingestRun, api.ingestRun, setIngestRun, showError)
  usePolling(report, api.report, setReport, showError)

  function startIngest() {
    api
      .startIngest()
      .then((run) => {
        setError(null)
        setIngestRun(run)
      })
      .catch((e: Error) => showError(e.message))
  }

  function toggleSchedule(enabled: boolean) {
    api
      .setIngestSchedule(enabled)
      .then(setSchedule)
      .catch((e: Error) => showError(e.message))
  }

  function startGenerate() {
    api
      .startReport()
      .then((newReport) => {
        setError(null)
        setReport(newReport)
      })
      .catch((e: Error) => showError(e.message))
  }

  return (
    <div className="min-h-screen bg-neutral-950 text-neutral-300 px-6 py-10">
      <div className="mx-auto max-w-6xl">
        <header className="flex flex-wrap items-center gap-4 mb-6">
          <h1 className="text-xl font-bold text-purple-300">forum-echo: Crystal Community Voices</h1>
          {health && (
            <span className="rounded-full bg-purple-900/60 px-2.5 py-0.5 text-xs font-medium text-purple-200">
              {health.llm_provider === 'groq' ? 'Groq' : 'Mock'}
            </span>
          )}
          <IngestControls run={ingestRun} onIngest={startIngest} />
        </header>

        {schedule && <ScheduleToggle schedule={schedule} onToggle={toggleSchedule} />}

        {error && (
          <div role="alert" className="mb-4 rounded-md border border-red-800 bg-red-950/60 px-4 py-3 text-sm text-red-300">
            {error}
          </div>
        )}

        <div className="flex items-center gap-4 mb-4">
          <button
            type="button"
            onClick={startGenerate}
            disabled={isActive(report?.status)}
            className="rounded-md px-3 py-1.5 text-sm font-medium bg-purple-900 text-white hover:bg-purple-700 cursor-pointer focus-visible:outline-3 focus-visible:outline-offset-3 focus-visible:outline-purple-500 disabled:opacity-50 disabled:cursor-not-allowed"
          >
            Generate
          </button>
          {report && <StatusLine active={isActive(report.status)}>{describe(report)}</StatusLine>}
        </div>

        <ReportBanner report={report} />
        <ReportPanes report={report} />
        <TopChunks chunks={leaderboard.chunks} reportId={leaderboard.reportId} />

        <footer className="mt-10 text-xs text-neutral-500">
          <a
            href="/claude-insights-report.html"
            target="_blank"
            rel="noreferrer"
            className="underline hover:text-purple-300 focus-visible:outline-2 focus-visible:outline-purple-500"
          >
            Claude Code insights report
          </a>{' '}
          : the owner's Claude Code usage, including this project
        </footer>
      </div>
    </div>
  )
}

function describe(report: Report) {
  const llm = report.llm_provider ? ` · ${report.llm_provider} (${report.model})` : ''
  return `Report #${report.id} ${report.status.replace('_', ' ')}${llm}`
}

export default App
