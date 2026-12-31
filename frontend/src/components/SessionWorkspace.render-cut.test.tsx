import { describe, it, expect, vi, beforeEach } from 'vitest'
import { render, screen, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import { SessionWorkspace } from './SessionWorkspace'
import type { CoroutineState, SessionSnapshot, VizEvent } from '@/types/api'

/**
 * What one live event re-renders (#124 / #137, VZ-02). A live page gets an event about every second, and each one
 * re-rendered the whole workspace: the main view, the round picker, the session summary and the hidden dock panels
 * drew again although nothing they show had changed. An event re-renders only what shows it; what it changes still
 * reaches the page.
 */

const renders = vi.hoisted(() => ({ canvas: 0, summary: 0, evidence: 0, learn: 0 }))
vi.mock('./workspace/CoroutineCanvas', async importOriginal => {
  const actual = await importOriginal<typeof import('./workspace/CoroutineCanvas')>()
  return {
    ...actual,
    CoroutineCanvas: (props: Parameters<typeof actual.CoroutineCanvas>[0]) => {
      renders.canvas++
      return actual.CoroutineCanvas(props)
    },
  }
})
vi.mock('./workspace/SessionSummary', async importOriginal => {
  const actual = await importOriginal<typeof import('./workspace/SessionSummary')>()
  return {
    ...actual,
    SessionSummary: (props: Parameters<typeof actual.SessionSummary>[0]) => {
      renders.summary++
      return actual.SessionSummary(props)
    },
  }
})
vi.mock('./workspace/EvidencePanels', async importOriginal => {
  const actual = await importOriginal<typeof import('./workspace/EvidencePanels')>()
  return {
    ...actual,
    EvidencePanels: (props: Parameters<typeof actual.EvidencePanels>[0]) => {
      renders.evidence++
      return actual.EvidencePanels(props)
    },
  }
})
vi.mock('./workspace/LearnPanel', async importOriginal => {
  const actual = await importOriginal<typeof import('./workspace/LearnPanel')>()
  return {
    ...actual,
    LearnPanel: (props: Parameters<typeof actual.LearnPanel>[0]) => {
      renders.learn++
      return actual.LearnPanel(props)
    },
  }
})
vi.mock('@/hooks/use-sessions', () => ({
  useSession: vi.fn(),
  useSessionEvents: vi.fn(() => ({ data: [], isPending: false, isError: false })),
  useDeleteSession: vi.fn(() => ({ mutateAsync: vi.fn(), isPending: false })),
  useCreateSession: vi.fn(() => ({ mutateAsync: vi.fn(), isPending: false })),
}))
vi.mock('@/hooks/use-event-stream', () => ({ useEventStream: vi.fn() }))
vi.mock('@/hooks/use-scenarios', () => ({ useRunScenario: vi.fn(() => ({ mutateAsync: vi.fn(), isPending: false })) }))
vi.mock('@/lib/api-client', () => ({
  apiClient: {
    getThreadActivity: vi.fn(() => Promise.resolve({})),
    getCoroutineTimeline: vi.fn(() => new Promise(() => {})),
    getMetrics: vi.fn(() => new Promise(() => {})),
    getSessionEvents: vi.fn(() => Promise.resolve([])),
  },
}))
vi.mock('./DispatcherOverview', () => ({ DispatcherOverview: () => null }))
vi.mock('./SessionMetrics', () => ({ SessionMetrics: () => null }))
vi.mock('./export/ExportMenu', () => ({ ExportMenu: () => null }))
vi.mock('./replay/RecordConfirmModal', () => ({ RecordConfirmModal: () => null }))
vi.mock('@tanstack/react-router', () => ({ useNavigate: vi.fn(() => vi.fn()) }))
vi.mock('@/lib/animation-throttle', () => ({ useAnimationSlot: () => false }))
vi.mock('framer-motion', async () => {
  const actual = await vi.importActual<typeof import('framer-motion')>('framer-motion')
  const pass = ({ children, ...p }: Record<string, unknown>) => <div {...(p as object)}>{children as ReactNode}</div>
  return { ...actual, motion: { div: pass, span: pass, button: pass, circle: () => null }, AnimatePresence: ({ children }: { children: ReactNode }) => <>{children}</>, LayoutGroup: ({ children }: { children: ReactNode }) => <>{children}</> }
})

import { useSession } from '@/hooks/use-sessions'
import { useEventStream } from '@/hooks/use-event-stream'

const lock = { mutexId: 'm-1', mutexLabel: 'inventory-lock' }
let seq = 0
const ev = (kind: string, f: Record<string, unknown>) => ({ sessionId: 'session-1', seq: ++seq, tsNanos: seq * 1000, kind, ...f }) as unknown as VizEvent
const co = (kind: string, id: string, f: Record<string, unknown> = {}) =>
  ev(kind, { coroutineId: id, jobId: `j-${id}`, parentCoroutineId: null, scopeId: 's', label: id === 'c-1' ? 'order-1' : 'order-2', ...f })

const SNAPSHOT: SessionSnapshot = {
  sessionId: 'session-1', coroutineCount: 2, eventCount: 6,
  coroutines: [
    { id: 'c-1', jobId: 'j-c-1', parentId: null, scopeId: 's', label: 'order-1', state: 'ACTIVE' as CoroutineState },
    { id: 'c-2', jobId: 'j-c-2', parentId: null, scopeId: 's', label: 'order-2', state: 'ACTIVE' as CoroutineState },
  ],
}

function stream(events: VizEvent[]) {
  vi.mocked(useEventStream).mockReturnValue({
    events, isConnected: true, error: null, clearEvents: vi.fn(), droppedCount: 0, receivedCount: events.length, reconnect: vi.fn(),
  } as unknown as ReturnType<typeof useEventStream>)
}

function wrapper({ children }: { children: ReactNode }) {
  return <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>{children}</QueryClientProvider>
}

const card = (name: string) => screen.getByRole('button', { name: `Inspect ${name}` })

describe('SessionWorkspace — what one live event re-renders (VZ-02)', () => {
  beforeEach(() => {
    localStorage.clear()
    seq = 0
    vi.mocked(useSession).mockReturnValue({ data: SNAPSHOT, isLoading: false, refetch: vi.fn() } as unknown as ReturnType<typeof useSession>)
  })

  it('an event that changes nothing the main view or the session summary shows re-renders neither', async () => {
    const started = [co('coroutine.started', 'c-1'), co('coroutine.started', 'c-2')]
    stream(started)
    const { rerender } = render(<SessionWorkspace sessionId="session-1" startLive />, { wrapper })
    await userEvent.click(screen.getByRole('button', { name: 'List' }))
    const before = { ...renders }

    // Ten more events, each its own update of the live list, as the stream delivers them on a live page.
    let events = started
    for (let i = 0; i < 10; i++) {
      events = [...events, co('CoroutineSuspended', 'c-1')]
      stream(events)
      rerender(<SessionWorkspace sessionId="session-1" startLive />)
    }

    expect(renders.canvas - before.canvas).toBe(0)
    expect(renders.summary - before.summary).toBe(0)
  })

  it('an event that changes what a coroutine waits for still reaches the main view', async () => {
    const started = [ev('MutexCreated', { ...lock, ownerCoroutineId: null }), co('coroutine.started', 'c-1'), co('coroutine.started', 'c-2')]
    stream(started)
    const { rerender } = render(<SessionWorkspace sessionId="session-1" startLive />, { wrapper })
    await userEvent.click(screen.getByRole('button', { name: 'List' }))
    expect(within(card('order-2')).queryByTestId('activity-line')).toBeNull()

    stream([
      ...started,
      ev('MutexLockAcquired', { ...lock, acquirerId: 'c-1', acquirerLabel: 'order-1', waitDurationNanos: 0 }),
      ev('MutexQueueChanged', { ...lock, waitingCoroutineIds: ['c-2'], waitingLabels: ['order-2'] }),
      co('coroutine.suspended', 'c-2', { waitKind: 'MUTEX', resourceId: 'm-1', reason: 'mutex' }),
    ])
    rerender(<SessionWorkspace sessionId="session-1" startLive />)

    expect(within(card('order-1')).getByTestId('activity-line')).toHaveTextContent('holds inventory-lock')
    expect(within(card('order-2')).getByTestId('activity-line')).toHaveTextContent('waits for inventory-lock · 1st')
  })

  it('a new snapshot still reaches the main view and the session summary', async () => {
    stream([co('coroutine.started', 'c-1')])
    const { rerender } = render(<SessionWorkspace sessionId="session-1" startLive />, { wrapper })
    await userEvent.click(screen.getByRole('button', { name: 'List' }))
    const before = { ...renders }

    const third = { id: 'c-3', jobId: 'j-c-3', parentId: null, scopeId: 's', label: 'order-3', state: 'ACTIVE' as CoroutineState }
    vi.mocked(useSession).mockReturnValue({
      data: { ...SNAPSHOT, coroutineCount: 3, eventCount: 9, coroutines: [...SNAPSHOT.coroutines, third] },
      isLoading: false,
      refetch: vi.fn(),
    } as unknown as ReturnType<typeof useSession>)
    rerender(<SessionWorkspace sessionId="session-1" startLive />)

    expect(card('order-3')).toBeInTheDocument()
    expect(renders.canvas - before.canvas).toBeGreaterThan(0)
    expect(renders.summary - before.summary).toBeGreaterThan(0)
  })

  it('an event does not re-render a hidden dock panel; picking its tab shows the newest events', async () => {
    const started = [ev('MutexCreated', { ...lock, ownerCoroutineId: null }), co('coroutine.started', 'c-1'), co('coroutine.started', 'c-2')]
    stream(started)
    const { rerender } = render(<SessionWorkspace sessionId="session-1" startLive />, { wrapper })
    expect(screen.getByRole('tab', { name: /Evidence/ })).toHaveAttribute('aria-selected', 'false')
    const before = { ...renders }

    stream([...started, ev('MutexLockAcquired', { ...lock, acquirerId: 'c-1', acquirerLabel: 'order-1', waitDurationNanos: 0 })])
    rerender(<SessionWorkspace sessionId="session-1" startLive />)
    expect(renders.evidence - before.evidence).toBe(0)

    await userEvent.click(screen.getByRole('tab', { name: /Evidence/ }))
    await userEvent.click(screen.getByRole('button', { name: /Locks and permits/ }))
    expect(screen.getByTestId('mutex-state')).toHaveTextContent('order-1')
  })

  it('the hidden Learn panel still follows events: its story passes chapters as the run reaches them', async () => {
    // The cancellation demo's first chapter waits for fetch-activity-feed's first suspension.
    vi.mocked(useSession).mockReturnValue({ data: { ...SNAPSHOT, demoId: 'cancellation' }, isLoading: false, refetch: vi.fn() } as unknown as ReturnType<typeof useSession>)
    const feed = (kind: string) => ev(kind, { coroutineId: 'c-9', jobId: 'j-c-9', parentCoroutineId: null, scopeId: 's', label: 'fetch-activity-feed' })
    const started = [feed('coroutine.created'), feed('coroutine.started')]
    stream(started)
    const { rerender } = render(<SessionWorkspace sessionId="session-1" startLive />, { wrapper })
    await userEvent.click(screen.getByRole('tab', { name: 'Learn' }))
    await userEvent.click(screen.getByRole('switch', { name: 'Show chapters as the run reaches them' }))
    await userEvent.click(screen.getByRole('tab', { name: /Evidence/ }))
    expect(screen.getByRole('tab', { name: 'Learn' })).toHaveAttribute('aria-selected', 'false')

    // The chapter's moment arrives while Learn is hidden, then leaves the live list before Learn is opened again.
    stream([...started, feed('coroutine.suspended')])
    rerender(<SessionWorkspace sessionId="session-1" startLive />)
    stream(started)
    rerender(<SessionWorkspace sessionId="session-1" startLive />)

    await userEvent.click(screen.getByRole('tab', { name: 'Learn' }))
    expect(screen.getByTestId('story-recorded')).toHaveTextContent('fetch-activity-feed suspended')
    expect(screen.getByText('Chapter 2 of 5')).toBeInTheDocument()
  })
})
