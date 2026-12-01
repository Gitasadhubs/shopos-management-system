import { NextResponse } from 'next/server'
import { z } from 'zod'
import { emailField, nameField, passwordField, staffRole } from '@/lib/auth-schemas'
import { isStandalone } from '@/lib/edition'
import { createStaff, inviteStaff, listStaff } from '@/lib/local-auth'
import { authorize, errorResponse, isSelfHosted, jsonResponse, parseBody } from '@/lib/local-session'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

// Staff accounts and pending invitations. Owner only.
// direct_accounts: a standalone install (no email) creates accounts with a password instead of inviting.
export async function GET(request: Request) {
  if (!isSelfHosted()) return jsonResponse(null, 'Not found.', 404)
  try {
    const auth = await authorize(request, 'users')
    if (auth instanceof NextResponse) return auth
    return jsonResponse({ ...(await listStaff(auth.user)), direct_accounts: isStandalone() })
  } catch (error) {
    return errorResponse(error, 'Unable to load staff.')
  }
}

export async function POST(request: Request) {
  if (!isSelfHosted()) return jsonResponse(null, 'Not found.', 404)
  try {
    const auth = await authorize(request, 'users')
    if (auth instanceof NextResponse) return auth
    if (isStandalone()) {
      const body = await parseBody(request, z.object({ email: emailField, role: staffRole, full_name: nameField, password: passwordField }))
      if (body instanceof NextResponse) return body
      await createStaff(auth.user, body.data)
    } else {
      const body = await parseBody(request, z.object({ email: emailField, role: staffRole, full_name: z.string().trim().max(120).optional() }))
      if (body instanceof NextResponse) return body
      await inviteStaff(auth.user, body.data)
    }
    return jsonResponse(true, null, 201)
  } catch (error) {
    return errorResponse(error, isStandalone() ? 'Unable to add the account.' : 'Unable to send the invitation.')
  }
}
