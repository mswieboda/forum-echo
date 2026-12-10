import type { Report } from '../api/client'

export function ReportBanner({ report }: { report: Report | null }) {
  const message = bannerMessage(report)
  if (!message) return null

  return (
    <div role="alert" className="mb-4 rounded-md border border-red-800 bg-red-950/60 px-4 py-3 text-sm text-red-300">
      {message}
    </div>
  )
}

// The backend's message for a rate limit already reads "Groq free-tier limit hit, try again in N s".
function bannerMessage(report: Report | null) {
  if (report?.status === 'rate_limited') return report.error_message
  if (report?.status === 'failed') return `Generate failed: ${report.error_message}`
  return null
}
