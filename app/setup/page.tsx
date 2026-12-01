import { Suspense } from 'react'
import { headers } from 'next/headers'
import { LocalSetupPage, StandaloneSetupPage } from '@/components/auth/local-auth-pages'
import { visitorCountry } from '@/lib/countries'
import { isStandalone } from '@/lib/edition'

export default async function Setup() {
  const page = isStandalone() ? <StandaloneSetupPage suggestedCountry={visitorCountry(await headers())} /> : <LocalSetupPage />
  return <Suspense fallback={null}>{page}</Suspense>
}

export const dynamic = 'force-dynamic'
