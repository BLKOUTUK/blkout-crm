import { NextResponse, type NextRequest } from 'next/server'

// Single-user deployment: HTTP Basic auth gate via env vars.
// Set BASIC_AUTH_USER + BASIC_AUTH_PASS in Coolify. With either unset, production
// fails closed (503): the /api/crm/* routes run on the service-role key, so an open
// gate would hand the whole CRM to anyone. Local dev (NODE_ENV !== 'production')
// still lets everything through.

export function middleware(request: NextRequest) {
  const user = process.env.BASIC_AUTH_USER
  const pass = process.env.BASIC_AUTH_PASS
  if (!user || !pass) {
    if (process.env.NODE_ENV !== 'production') return NextResponse.next()
    return new Response('Service unavailable: auth not configured', {
      status: 503,
      headers: { 'X-Robots-Tag': 'noindex, nofollow, noarchive' },
    })
  }

  const expected = `Basic ${Buffer.from(`${user}:${pass}`).toString('base64')}`
  const provided = request.headers.get('authorization')
  if (provided === expected) return NextResponse.next()

  return new Response('Authentication required', {
    status: 401,
    headers: {
      'WWW-Authenticate': 'Basic realm="BLKOUT CRM"',
      'X-Robots-Tag': 'noindex, nofollow, noarchive',
    },
  })
}

export const config = {
  matcher: [
    // Skip Next.js internals + static assets, and the public endpoints called
    // cross-origin from the blkoutuk.com sites (community/join, the legacy
    // subscribe alias, and health). A browser never sends Authorization on a
    // CORS preflight, so gating these here 401'd every public newsletter
    // signup from 29 Apr to 3 Sep 2026.
    // community/data-rights and community/share are NOT public (23 Dec 2026):
    // they returned or deleted a member's record for any email, with no check
    // of who was asking, and no site calls them. They now need the CRM login.
    '/((?!_next/static|_next/image|favicon.ico|api/community/join|api/newsletter|api/health|.*\\.(?:svg|png|jpg|jpeg|gif|webp)$).*)',
  ],
}
