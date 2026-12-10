import type { ComponentProps } from 'react'
import Markdown from 'react-markdown'
import { isActive, type Report } from '../api/client'

// Each pane shows its Markdown as soon as it exists, so A is readable while B is still running (or rate-limited).
export function ReportPanes({ report }: { report: Report | null }) {
  const waiting = placeholderFor(report)

  return (
    <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
      <Pane label="A — LLM only" markdown={report?.no_rag_markdown} placeholder={waiting} />
      <Pane label="B — LLM + RAG" markdown={report?.rag_markdown} placeholder={waiting} />
    </div>
  )
}

interface PaneProps {
  label: string
  markdown: string | null | undefined
  placeholder: string
}

function Pane({ label, markdown, placeholder }: PaneProps) {
  return (
    <section className="rounded-md bg-mauve-900 p-4 overflow-auto">
      <h2 className="mb-2 text-xs font-semibold uppercase tracking-wide text-neutral-400">{label}</h2>
      {markdown ? (
        <div className="prose prose-invert prose-sm max-w-none prose-headings:text-purple-300 prose-a:text-purple-300">
          <Markdown components={{ a: NewTabLink }}>{markdown}</Markdown>
        </div>
      ) : (
        <p className="text-sm text-neutral-400">{placeholder}</p>
      )}
    </section>
  )
}

// Citations open in a new tab, so following one doesn't leave the comparison.
function NewTabLink({ href, children }: ComponentProps<'a'>) {
  return (
    <a href={href} target="_blank" rel="noreferrer">
      {children}
    </a>
  )
}

function placeholderFor(report: Report | null) {
  if (!report) return 'No report yet. Click Generate.'
  return isActive(report.status) ? 'Generating…' : 'Not generated.'
}
