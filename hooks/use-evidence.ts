'use client'

import { useQuery } from '@tanstack/react-query'

// --- Types ---

// A figure is a number only when its query succeeded. A failed query is
// UNAVAILABLE and a figure this CRM doesn't hold is NOT_TRACKED, never a false 0.
export const UNAVAILABLE = 'Unavailable'
export const NOT_TRACKED = 'Not tracked'
export type Metric = number | typeof UNAVAILABLE | typeof NOT_TRACKED

export interface HealthMetrics {
  totalContacts: Metric
  activeContacts: Metric
  dormantContacts: Metric
  newContactsThisQuarter: Metric
  cbsMembers: Metric
  engagementBreakdown: { level: string; count: number }[]
}

export interface WealthMetrics {
  totalIncome: Metric
  totalExpenses: Metric
  netBalance: Metric
  grantIncome: Metric
  membershipIncome: Metric
  donationIncome: Metric
  incomeByCategory: { category: string; amount: number }[]
  expenseByCategory: { category: string; amount: number }[]
}

export interface HappinessMetrics {
  totalEvents: Metric
  totalRsvps: Metric
  checkedInCount: Metric
  checkInRate: Metric
  avgRsvpsPerEvent: Metric
  topEvents: { title: string; rsvp_count: number; checked_in: number }[]
}

export interface MethodMetrics {
  automationsRunning: number
  crmPagesActive: number
  newsletterSubscribers: number | null
  contentItemsPublished: number
  platformUptime: string
}

export interface GovernanceMetrics {
  boardMembers: Metric
  totalOrganizations: Metric
  partnerOrganizations: Metric
  funderOrganizations: Metric
  grantsInPipeline: Metric
  grantsApproved: Metric
  totalGrantValue: Metric
}

export interface QuarterRange {
  label: string
  start: string
  end: string
}

// --- Helpers ---

// Contacts, organizations and RSVPs come from the server route: none of them is
// readable by the anon browser client, which counted zero rows with no error.
interface EvidenceCounts {
  totalContacts: number | null
  newContactsThisQuarter: number | null
  cbsMembers: number | null
  engagement: Record<string, number | null>
  totalOrganizations: number | null
  partnerOrganizations: number | null
  funderOrganizations: number | null
  events: { id: string; title: string }[] | null
  rsvps: { event_id: string; status: string; checked_in: boolean | null }[] | null
}

async function fetchEvidenceCounts(quarter?: QuarterRange): Promise<EvidenceCounts | null> {
  const qs = quarter ? `?start=${quarter.start}&end=${quarter.end}` : ''
  const res = await fetch(`/api/crm/evidence${qs}`)
  if (!res.ok) return null
  return res.json()
}

function metric(value: number | null | undefined): Metric {
  return typeof value === 'number' ? value : UNAVAILABLE
}

function getQuarterRange(quarterOffset = 0): QuarterRange {
  const now = new Date()
  const currentQuarter = Math.floor(now.getMonth() / 3)
  const targetQuarter = currentQuarter + quarterOffset
  const year = now.getFullYear() + Math.floor(targetQuarter / 4)
  const q = ((targetQuarter % 4) + 4) % 4

  const startMonth = q * 3
  const start = new Date(year, startMonth, 1)
  const end = new Date(year, startMonth + 3, 0, 23, 59, 59)

  const qLabel = `Q${q + 1} ${year}`
  return {
    label: qLabel,
    start: start.toISOString().split('T')[0],
    end: end.toISOString().split('T')[0],
  }
}

// --- Hooks ---

export function useQuarterRange(quarterOffset = 0) {
  return getQuarterRange(quarterOffset)
}

export function useHealthMetrics(quarter: QuarterRange) {
  return useQuery({
    queryKey: ['evidence', 'health', quarter.label],
    queryFn: async () => {
      const counts = await fetchEvidenceCounts(quarter)
      const levels = counts?.engagement ?? {}
      const sum = (names: string[]): Metric =>
        names.every((n) => typeof levels[n] === 'number')
          ? names.reduce((t, n) => t + (levels[n] as number), 0)
          : UNAVAILABLE

      const engagementBreakdown = Object.entries(levels)
        .filter((e): e is [string, number] => typeof e[1] === 'number' && e[1] > 0)
        .map(([level, count]) => ({ level, count }))
        .sort((a, b) => b.count - a.count)

      return {
        totalContacts: metric(counts?.totalContacts),
        activeContacts: sum(['champion', 'high', 'medium']),
        dormantContacts: sum(['dormant']),
        newContactsThisQuarter: metric(counts?.newContactsThisQuarter),
        cbsMembers: metric(counts?.cbsMembers),
        engagementBreakdown,
      } as HealthMetrics
    },
  })
}

export function useWealthMetrics(quarter: QuarterRange) {
  return useQuery({
    queryKey: ['evidence', 'wealth', quarter.label],
    queryFn: async () => {
      // The CRM holds no finance figures: financial_transactions exists but has never
      // held a row, and the society's books are published at comms /admin/finance
      // (see next.config.js). Say so rather than report £0.
      return {
        totalIncome: NOT_TRACKED,
        totalExpenses: NOT_TRACKED,
        netBalance: NOT_TRACKED,
        grantIncome: NOT_TRACKED,
        membershipIncome: NOT_TRACKED,
        donationIncome: NOT_TRACKED,
        incomeByCategory: [],
        expenseByCategory: [],
      } as WealthMetrics
    },
  })
}

export function useHappinessMetrics(quarter: QuarterRange) {
  return useQuery({
    queryKey: ['evidence', 'happiness', quarter.label],
    queryFn: async () => {
      const counts = await fetchEvidenceCounts(quarter)
      const events = counts?.events
      const rsvps = counts?.rsvps

      if (!events) {
        return {
          totalEvents: UNAVAILABLE,
          totalRsvps: UNAVAILABLE,
          checkedInCount: UNAVAILABLE,
          checkInRate: UNAVAILABLE,
          avgRsvpsPerEvent: UNAVAILABLE,
          topEvents: [],
        } as HappinessMetrics
      }

      const totalEvents = events.length

      // RSVPs for those events
      let totalRsvps = 0
      let checkedInCount = 0
      const topEvents: { title: string; rsvp_count: number; checked_in: number }[] = []

      if (events.length > 0) {
        if (!rsvps) {
          return {
            totalEvents,
            totalRsvps: UNAVAILABLE,
            checkedInCount: UNAVAILABLE,
            checkInRate: UNAVAILABLE,
            avgRsvpsPerEvent: UNAVAILABLE,
            topEvents: [],
          } as HappinessMetrics
        }

        if (rsvps) {
          const eventRsvpMap = new Map<string, { rsvps: number; checkins: number }>()
          for (const r of rsvps) {
            if (r.status === 'confirmed' || r.status === 'attended') {
              totalRsvps++
              const entry = eventRsvpMap.get(r.event_id) || { rsvps: 0, checkins: 0 }
              entry.rsvps++
              if (r.checked_in) {
                checkedInCount++
                entry.checkins++
              }
              eventRsvpMap.set(r.event_id, entry)
            }
          }

          for (const ev of events) {
            const stats = eventRsvpMap.get(ev.id)
            if (stats) {
              topEvents.push({
                title: ev.title,
                rsvp_count: stats.rsvps,
                checked_in: stats.checkins,
              })
            }
          }
          topEvents.sort((a, b) => b.rsvp_count - a.rsvp_count)
        }
      }

      return {
        totalEvents,
        totalRsvps,
        checkedInCount,
        checkInRate: totalRsvps > 0 ? Math.round((checkedInCount / totalRsvps) * 100) : 0,
        avgRsvpsPerEvent: totalEvents > 0 ? Math.round(totalRsvps / totalEvents) : 0,
        topEvents: topEvents.slice(0, 5),
      } as HappinessMetrics
    },
  })
}

export function useMethodMetrics() {
  return useQuery({
    queryKey: ['evidence', 'method'],
    queryFn: async () => {
      // Newsletter subscribers: newsletter_subscribers was dropped 10 Sep 2026. The list size
      // now lives in metrics.snapshots (newsletter.list, from SendFox), which the browser
      // client can't read, so show it as not collected rather than a false 0.
      const newsletterSubscribers = null

      // Platform stats (static for now, can be enhanced)
      return {
        automationsRunning: 4, // node-cron jobs in ivor-core
        crmPagesActive: 8, // dashboard, contacts, orgs, grants, policy, financial, events, evidence
        newsletterSubscribers,
        contentItemsPublished: 54, // from campaign calendar
        platformUptime: '99.5%', // estimated from Coolify
      } as MethodMetrics
    },
  })
}

export function useGovernanceMetrics() {
  return useQuery({
    queryKey: ['evidence', 'governance'],
    queryFn: async () => {
      const counts = await fetchEvidenceCounts()

      // Grants: the table is grant_pipeline (there is no grants table), read through
      // the server route because it has no anon read policy.
      let grantsInPipeline: Metric = UNAVAILABLE
      let grantsApproved: Metric = UNAVAILABLE
      let totalGrantValue: Metric = UNAVAILABLE

      const grantsRes = await fetch('/api/crm/grants?limit=1000')
      if (grantsRes.ok) {
        const grants: { stage: string; amount_awarded: number | null }[] = await grantsRes.json()
        // Same stages the funder summary view counts as funding received (001).
        const won = grants.filter((g) => ['approved', 'active', 'completed'].includes(g.stage))
        grantsInPipeline = grants.length
        grantsApproved = won.length
        totalGrantValue = won.reduce((t, g) => t + (Number(g.amount_awarded) || 0), 0)
      }

      return {
        // Nothing writes a 'board_member' contact_type (no migration or app does), so
        // the CRM doesn't hold this; the old query always returned 0.
        boardMembers: NOT_TRACKED,
        totalOrganizations: metric(counts?.totalOrganizations),
        partnerOrganizations: metric(counts?.partnerOrganizations),
        funderOrganizations: metric(counts?.funderOrganizations),
        grantsInPipeline,
        grantsApproved,
        totalGrantValue,
      } as GovernanceMetrics
    },
  })
}
