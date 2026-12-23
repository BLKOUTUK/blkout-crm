import { NextResponse, type NextRequest } from 'next/server'
import { createAdminClient } from '@/lib/supabase'

// Server-side figures for the Evidence page, via the service-role key.
// contacts has no anon read policy (closed 3 Sep 2026, migration 010), organizations
// is readable only by authenticated/service role (001), and anon sees only its own
// event_rsvps. The browser client therefore counted zero rows with no error. Each
// figure here is null when its query fails, so the page can say "Unavailable".
export const dynamic = 'force-dynamic'

const ENGAGEMENT_LEVELS = ['champion', 'high', 'medium', 'low', 'new', 'dormant'] // engagement_level_enum (001)

export async function GET(request: NextRequest) {
  const sb = createAdminClient()
  const { searchParams } = new URL(request.url)
  const start = searchParams.get('start')
  const end = searchParams.get('end')

  const count = async (q: PromiseLike<{ count: number | null; error: unknown }>) => {
    const { count, error } = await q
    if (error) {
      console.error('Evidence count failed:', error)
      return null
    }
    return count ?? 0
  }
  const rows = async <T,>(q: PromiseLike<{ data: T[] | null; error: unknown }>) => {
    const { data, error } = await q
    if (error) {
      console.error('Evidence query failed:', error)
      return null
    }
    return data ?? []
  }
  const contacts = () => sb.from('contacts').select('id', { count: 'exact', head: true })

  const [totalContacts, newContactsThisQuarter, cbsMembers, unknownLevel, ...levels] = await Promise.all([
    count(contacts()),
    start && end ? count(contacts().gte('created_at', start).lte('created_at', end)) : Promise.resolve(null),
    // contact_type is a TEXT[] array, so this needs contains, not eq.
    count(contacts().contains('contact_type', ['cbs_member'])),
    count(contacts().is('engagement_level', null)),
    ...ENGAGEMENT_LEVELS.map((level) => count(contacts().eq('engagement_level', level))),
  ])

  const engagement: Record<string, number | null> = { unknown: unknownLevel }
  ENGAGEMENT_LEVELS.forEach((level, i) => {
    engagement[level] = levels[i]
  })

  // Partners by relationship_type, funders by the is_funder flag (as
  // hooks/use-organizations.ts filters them). org_type has no partner value.
  const orgs = () => sb.from('organizations').select('id', { count: 'exact', head: true })
  const [totalOrganizations, partnerOrganizations, funderOrganizations] = await Promise.all([
    count(orgs()),
    count(orgs().in('relationship_type', ['coalition_member', 'strategic_partner'])),
    count(orgs().eq('is_funder', true)),
  ])

  let events: { id: string; title: string }[] | null = null
  let rsvps: { event_id: string; status: string; checked_in: boolean | null }[] | null = null
  if (start && end) {
    events = await rows(sb.from('events').select('id, title').gte('date', start).lte('date', end))
    rsvps = events && events.length
      ? await rows(sb.from('event_rsvps').select('event_id, status, checked_in').in('event_id', events.map((e) => e.id)))
      : events && []
  }

  return NextResponse.json({
    totalContacts,
    newContactsThisQuarter,
    cbsMembers,
    engagement,
    totalOrganizations,
    partnerOrganizations,
    funderOrganizations,
    events,
    rsvps,
  })
}
