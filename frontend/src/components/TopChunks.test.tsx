import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import type { TopChunk } from '../api/client'
import { TopChunks } from './TopChunks'

const chunks: TopChunk[] = [
  {
    id: 4,
    retrieval_count: 5,
    topic_title: 'Crystal 1.15 released',
    topic_url: 'https://forum.crystal-lang.org/t/1',
    snippet: 'Post #1 by ann: Crystal 1.15 is out',
    used_by_report: true,
  },
  {
    id: 9,
    retrieval_count: 2,
    topic_title: 'Shard for HTTP/2',
    topic_url: 'https://forum.crystal-lang.org/t/2',
    snippet: 'Post #3 by bob: any shard for HTTP/2?',
    used_by_report: false,
  },
]

afterEach(cleanup)

describe('TopChunks', () => {
  it('starts expanded and lists chunks, marking the ones the current report used', () => {
    const { container } = render(<TopChunks chunks={chunks} reportId={7} />)

    expect(container.querySelector('details')?.open).toBe(true)
    expect(screen.getByText('Most-retrieved chunks (2)')).toBeTruthy()
    expect(screen.getByRole('link', { name: 'Crystal 1.15 released' }).getAttribute('target')).toBe('_blank')
    expect(screen.getByText('Post #3 by bob: any shard for HTTP/2?')).toBeTruthy()
    expect(screen.getAllByText('used by #7')).toHaveLength(1)
  })

  it('says so when nothing has been retrieved yet', () => {
    render(<TopChunks chunks={[]} reportId={undefined} />)

    expect(screen.getByText('No chunk has been retrieved yet. Click Generate.')).toBeTruthy()
  })
})
