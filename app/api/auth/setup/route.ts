import { NextResponse } from 'next/server'
import { z } from 'zod'
import { emailField, nameField, passwordField } from '@/lib/auth-schemas'
import { isCountryCode } from '@/lib/countries'
import { isStandalone } from '@/lib/edition'
import { createPlatformAdmin, isSetUp, setUpStandaloneShop } from '@/lib/local-auth'
import { blockCrossOrigin, clientInfo, errorResponse, isSelfHosted, jsonResponse, parseBody, setSessionCookie } from '@/lib/local-session'

export const runtime = 'nodejs'
export const dynamic = 'force-dynamic'

const account = z.object({ email: emailField, full_name: nameField, password: passwordField })
const standaloneShop = account.extend({
  shop_name: z.string().trim().min(1, 'Enter your shop name.').max(120),
  country: z.string().trim().toUpperCase().refine(isCountryCode, 'Choose your country.').optional(),
})

// First run only, closed for good after that. A ShopOS service creates its platform admin; a standalone
// install (lib/edition.ts) creates the shop and its owner and signs them in.
export async function GET() {
  if (!isSelfHosted()) return jsonResponse(null, 'Not found.', 404)
  try {
    return jsonResponse({ needs_setup: !(await isSetUp()) })
  } catch (error) {
    return errorResponse(error, 'Unable to check setup status.')
  }
}

export async function POST(request: Request) {
  if (!isSelfHosted()) return jsonResponse(null, 'Not found.', 404)
  const blocked = await blockCrossOrigin(request)
  if (blocked) return blocked
  try {
    if (isStandalone()) {
      const body = await parseBody(request, standaloneShop)
      if (body instanceof NextResponse) return body
      const { user, token } = await setUpStandaloneShop(body.data, await clientInfo())
      return setSessionCookie(jsonResponse({ email: user.email }, null, 201), token)
    }
    const body = await parseBody(request, account)
    if (body instanceof NextResponse) return body
    const user = await createPlatformAdmin(body.data)
    return jsonResponse({ email: user.email }, null, 201)
  } catch (error) {
    return errorResponse(error, 'Unable to create the account.')
  }
}
