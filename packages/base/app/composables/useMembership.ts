import type { Plan, Feature } from './useAuth'

export interface MyPayment { plan: string; amount: number; received_on: string; method: string; period_from: string; period_to: string }

/** The dealer's own membership: how the plan started (trial or paid), their payments, and the WhatsApp number staff set for upgrades. */
export function useMembership() {
  const db = useDb()
  const { profile, user, planNow, planLabel, planOf, plans } = useAuth()
  const source = useState<string | null>('mship-source', () => null)
  const payments = useState<MyPayment[]>('mship-payments', () => [])
  const whatsapp = useState<string | null>('mship-wa', () => null)
  const loaded = useState('mship-loaded', () => false)

  /** Before updates 75 and 76 are run the calls fail: the screens then still work, without trial details and the button. */
  async function load(force = false) {
    if (loaded.value && !force) return
    const [m, w] = await Promise.all([db.rpc('my_membership'), db.rpc('plan_contact')])
    if (!m.error && m.data) { source.value = (m.data as any).source ?? null; payments.value = (m.data as any).payments || [] }
    if (!w.error) whatsapp.value = (w.data as string | null) || null
    loaded.value = true
  }

  const endsAt = computed(() => (planNow.value !== 'free' && profile.value?.expires_at ? new Date(profile.value.expires_at) : null))
  const onTrial = computed(() => source.value === 'trial' && !!endsAt.value && endsAt.value.getTime() > Date.now())
  const daysLeft = computed(() => (endsAt.value ? Math.max(0, Math.ceil((endsAt.value.getTime() - Date.now()) / 86400000)) : 0))
  const day = (d: string | Date | null | undefined) => (d ? new Date(d).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' }) : '')
  const money = (n: number | string) => Number(n).toLocaleString('en-US', { maximumFractionDigits: 2 })

  /** The lowest plan that has the feature, to say which plan opens it. */
  const planWith = (f: Feature): Plan | undefined => [...plans.value].sort((a, b) => a.sort - b.sort).find((p) => p.id !== 'free' && p.features.includes(f))

  /** The WhatsApp link with the message already written. Null when staff have not set a number. */
  function whatsappLink(plan: Plan, keep = false) {
    if (!whatsapp.value) return null
    const price = plan.price_month > 0 ? ` (RM${money(plan.price_month)} a month)` : ''
    const lines = [`Hi, I would like to ${keep ? 'keep' : 'upgrade to'} ${plan.name}${price}.`, profile.value?.company_name ? `Company: ${profile.value.company_name}.` : '', user.value?.email ? `Email: ${user.value.email}` : '']
    return `https://wa.me/${whatsapp.value}?text=${encodeURIComponent(lines.filter(Boolean).join(' '))}`
  }

  return { source, payments, whatsapp, loaded, load, endsAt, onTrial, daysLeft, day, money, planWith, whatsappLink, planNow, planLabel, planOf, plans, profile }
}
