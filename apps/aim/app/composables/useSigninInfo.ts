// What the sign-in pages may show a visitor (database update 73): the bank's published yen rate with its date, and the
// support contact. Before the update both are empty.
export function useSigninInfo() {
  const db = useDb()
  const info = useState<{ jpy_rate: number | null; rate_date: string | null; support: string | null } | null>('signin-info', () => null)
  async function load() {
    if (info.value) return
    const { data, error } = await db.rpc('public_signin_info')
    if (!error && data) info.value = data as any
  }
  return { info, load }
}
