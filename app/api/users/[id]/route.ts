import { NextResponse } from 'next/server'
import { z } from 'zod'
import { passwordField, staffRole } from '@/lib/auth-schemas'
import { updateStaff } from '@/lib/local-auth'
import { authorize, errorResponse, isSelfHosted, jsonResponse, parseBody } from '@/lib/local-session'

export const runtime = 'nodejs'

// Change a staff member's role or enable/disable their account. Owner only.
export async function PATCH(request: Request, { params }: { params: Promise<{ id: string }> }) {
  if (!isSelfHosted()) return jsonResponse(null, 'Not found.', 404)
  try {
    const auth = await authorize(request, 'users')
    if (auth instanceof NextResponse) return auth
    // password: standalone installs only (lib/local-auth.ts refuses it elsewhere).
    const body = await parseBody(request, z.object({ role: staffRole.optional(), is_active: z.boolean().optional(), password: passwordField.optional() }).refine((value) => value.role !== undefined || value.is_active !== undefined || value.password !== undefined, 'Nothing to change.'))
    if (body instanceof NextResponse) return body
    const { id } = await params
    return jsonResponse(await updateStaff(auth.user, id, body.data))
  } catch (error) {
    return errorResponse(error, 'Unable to update the account.')
  }
}
