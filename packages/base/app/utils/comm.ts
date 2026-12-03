// Commission (phase 5): shared words. Every figure and state is worked out by the database (migrations 83 and 84).
export const commState: Record<string, { label: string; cls: string }> = {
  waiting: { label: 'Not earned yet', cls: '' }, earned: { label: 'To approve', cls: 'warn' }, 'no person': { label: 'Earned: choose who gets it', cls: 'bad' },
  approved: { label: 'Approved, to pay', cls: 'ac' }, paid: { label: 'Paid', cls: 'ok' }, cancelled: { label: 'Cancelled, nothing', cls: '' },
  'to take back': { label: 'Cancelled: to take off the next payment', cls: 'bad' }, 'taken back': { label: 'Taken off a later payment', cls: '' }, none: { label: 'Nobody', cls: '' },
}
export const commPoints: [string, string][] = [['port', 'Car reaches the port in Malaysia'], ['yard', 'Car reaches the yard or Japan office'], ['delivered', 'Delivered and paid in full']]
export const commRM = (n: unknown) => 'RM' + Number(n || 0).toLocaleString('en-US', { maximumFractionDigits: 2 })
export const commMissing = (e: any) => /comm_|intro_|referral|stock|schema cache|does not exist|Could not find/i.test(String(e?.message || e))
