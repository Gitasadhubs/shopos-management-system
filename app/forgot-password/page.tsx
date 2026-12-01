import { Suspense } from 'react'
import { LocalForgotPasswordPage, StandaloneForgotPasswordPage } from '@/components/auth/local-auth-pages'
import { isStandalone } from '@/lib/edition'

export default function ForgotPassword() {
  return <Suspense fallback={null}>{isStandalone() ? <StandaloneForgotPasswordPage /> : <LocalForgotPasswordPage />}</Suspense>
}

export const dynamic = 'force-dynamic'
