// The AIM screens an admin can switch off and on per role (hub > Access control > AIM, database update 157).
// The same list of screens and roles is in the database file: keep them together.
export type AimRole = 'marketing' | 'distributor' | 'ap_holder' | 'customer'
export interface AimScreen { key: string; label: string; note?: string; group: string; roles: AimRole[]; paths: string[] }

export const AIM_ROLES: { key: AimRole; label: string; note: string }[] = [
  { key: 'marketing', label: 'Marketing', note: 'Shows customers around; has invite links and earnings.' },
  { key: 'distributor', label: 'Distributor', note: 'Marketing screens, plus their network and team.' },
  { key: 'ap_holder', label: 'Dealer', note: 'AP holders buying cars, AIM and Partner.' },
  { key: 'customer', label: 'Walk-in', note: 'A shop visitor with viewing time.' },
]

const MD: AimRole[] = ['marketing', 'distributor'], MDA: AimRole[] = [...MD, 'ap_holder']
const s = (group: string, key: string, label: string, roles: AimRole[], paths: string[], note?: string): AimScreen => ({ group, key, label, roles, paths, note })

export const AIM_SCREENS: AimScreen[] = [
  s('General', 'alerts', 'Alerts', MDA, ['/alerts']),
  s('Cars', 'cars', 'Cars', MDA, ['/cars', '/car', '/one-price', '/search'], 'list and car page'),
  s('Cars', 'for_you', 'Cars for you', ['customer'], ['/for-you']),
  s('Cars', 'ready_stock', 'Ready stock', MDA, ['/ready-stock']),
  s('Cars', 'watchlist', 'Watchlist', MDA, ['/watchlist']),
  s('Market tools', 'today', 'Today for you', MDA, ['/today']),
  s('Market tools', 'margin', 'Margin analysis', MDA, ['/margin']),
  s('Market tools', 'explorer', 'Market explorer', MDA, ['/explorer']),
  s('Market tools', 'history', 'History price', MDA, ['/history']),
  s('Market tools', 'calculator', 'Import calculator', MDA, ['/calculator']),
  s('Market tools', 'buylist', 'My buy list', MDA, ['/buylist']),
  s('Market tools', 'preferences', 'My preferences', MDA, ['/preferences']),
  s('Market tools', 'requests', 'Find me a car', MDA, ['/requests']),
  s('Orders and money', 'orders', 'My bid orders', MDA, ['/orders'], 'off also stops bidding and buying'),
  s('Orders and money', 'payments', 'My payments', ['ap_holder'], ['/payments'], 'payments and invoices'),
  s('Orders and money', 'plans', 'Plans', ['ap_holder'], ['/upgrade', '/checkout'], 'buy or renew'),
  s('Orders and money', 'membership', 'My membership', ['ap_holder'], ['/my-plan']),
  s('Orders and money', 'referrals', 'My referrals', ['ap_holder', 'customer'], ['/referrals']),
  s('Their own (under "My")', 'invite', 'Invite links', MD, ['/my']),
  s('Their own (under "My")', 'earnings', 'Earnings', MD, ['/earnings']),
  s('Their own (under "My")', 'network', 'My network', ['distributor'], ['/network']),
  s('Their own (under "My")', 'team', 'My team', ['distributor'], ['/team']),
]
