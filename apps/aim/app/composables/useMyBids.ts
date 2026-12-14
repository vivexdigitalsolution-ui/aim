// A dealer's own bid orders. The database leaves out what this dealer may not see (the winning price, unless it is part of their agreement).
export function useMyBids() {
  const db = useDb()
  const { isOpen } = useAimAccess()
  async function myBids(): Promise<any[]> {
    if (!isOpen('orders')) return []
    const { data, error } = await db.rpc('my_bids')
    if (error) throw error
    return (data as any[]) || []
  }
  /** The order on this car that can still matter: waiting or placed. */
  const openOn = (rows: any[], lotId: string) => rows.find((b) => b.lot_id === lotId && (b.status === 'pending' || b.status === 'placed')) || null
  /** Does a new order of mine show me the winning price? */
  async function seesWonPrice(): Promise<boolean> {
    const { data } = await db.rpc('my_sees_won_price')
    return data === true
  }
  return { myBids, openOn, seesWonPrice }
}

/** What the amount typed in the bid box means. */
export const bidMeaning = (sees: boolean) => (sees
  ? 'It is the most we will bid. If we win, you pay the winning price, plus CIF and shipping.'
  : 'If we win, this amount is your price for the car. CIF and shipping are added on top.')
