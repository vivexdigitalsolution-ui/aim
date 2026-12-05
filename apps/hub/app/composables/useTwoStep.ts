// The second step of the staff sign-in: a 6-digit code from an authenticator app (Supabase's own two-step).
// This decides which page to show. The database is the real lock once an admin has switched the rule on (database update 90).
export type Step = 'ok' | 'code' | 'enrol'

export function useTwoStep() {
  const db = useDb()
  const kept = useState<{ at: number; user: string; step: Step } | null>('two-step', () => null)

  /** What this sign-in still has to do: type a code, set up a phone first, or nothing. */
  async function check(userId: string): Promise<Step> {
    // a sign-in that cannot be read must not leave a blank error page: the database question below still applies
    const aal = (await db.auth.mfa.getAuthenticatorAssuranceLevel().catch(() => null))?.data
    if (aal?.currentLevel === 'aal2') return 'ok'
    if (aal?.nextLevel === 'aal2') return 'code'
    if (kept.value && kept.value.user === userId && kept.value.step === 'ok' && Date.now() - kept.value.at < 60_000) return 'ok'
    // before database update 90 this is not there: then only a person who set up a phone is asked
    const { data } = await db.rpc('two_step_state')
    const d = data as { required?: boolean; enrolled?: boolean } | null
    const step: Step = d?.enrolled ? 'code' : d?.required ? 'enrol' : 'ok'
    kept.value = { at: Date.now(), user: userId, step }
    return step
  }
  const forget = () => { kept.value = null }
  return { check, forget }
}
