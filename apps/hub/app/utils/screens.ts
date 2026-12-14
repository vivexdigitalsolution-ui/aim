// Every screen the access control page can switch on or off, and the address it belongs to. Made with the same list the database uses.
export interface Screen { key: string; label: string; group: string; to: string; adminOnly?: boolean; def: string }
export const SCREENS: Screen[] = [
  { key: "home", label: "Home", group: "General", to: "/", def: "MSA" },
  { key: "alerts", label: "Alerts", group: "General", to: "/alerts", def: "MSAJ" },
  { key: "bids", label: "Bid & Buy", group: "Orders", to: "/bid-buy", def: "MS" },
  { key: "reserve", label: "Reserve", group: "Orders", to: "/reserve", def: "MS" },
  { key: "requests", label: "Sourcing requests", group: "Orders", to: "/requests", def: "MS" },
  { key: "orders_money", label: "Sales orders", group: "Orders", to: "/sales-orders", def: "MSA" },
  { key: "japan_files", label: "Car progress", group: "Japan", to: "/car-progress", def: "MSAJ" },
  { key: "dealers", label: "AP holders", group: "Dealers", to: "/aps", def: "MS" },
  { key: "membership", label: "Membership", group: "Dealers", to: "/membership", def: "M" },
  { key: "introducers", label: "Introducers", group: "Dealers", to: "/introducers", def: "M" },
  { key: "dealer_lists", label: "Buyer lists", group: "Marketing", to: "/buyer-lists", def: "MSJ" },
  { key: "cars", label: "Bid & One price", group: "Cars", to: "/bid-one-price", def: "MS" },
  { key: "ready_stock", label: "Ready stock", group: "Cars", to: "/ready-stock", def: "MS" },
  { key: "calculator", label: "Calculator", group: "Cars", to: "/calculator", def: "MS" },
  { key: "history", label: "History price", group: "Cars", to: "/history", def: "MS" },
  { key: "margin", label: "Margin analysis", group: "Cars", to: "/margin", def: "M" },
  { key: "explorer", label: "Market explorer", group: "Cars", to: "/explorer", def: "MS" },
  { key: "offer", label: "Recommend list", group: "Marketing", to: "/offer", def: "MS" },
  { key: "autolist", label: "Daily list", group: "Marketing", to: "/autolist", def: "MS" },
  { key: "walkin", label: "Walk-in customers", group: "Marketing", to: "/customers", def: "MS" },
  { key: "cif", label: "CIF rates", group: "Setup", to: "/cif", def: "M" },
  { key: "docket", label: "Docket review", group: "Setup", to: "/review", def: "MS" },
  { key: "scrape", label: "Scrape targets", group: "Setup", to: "/targets", def: "M" },
  { key: "finance", label: "Finance overview", group: "Finance", to: "/finance", def: "MA" },
  { key: "costing", label: "Order costing", group: "Finance", to: "/costing", def: "MA" },
  { key: "commission", label: "Commission payouts", group: "Finance", to: "/commission", def: "MA" },
  { key: "my_commission", label: "My commission", group: "My", to: "/my-commission", def: "MS" },
  { key: "my_referrals", label: "My referrals", group: "My", to: "/referrals", def: "MS" },
  { key: "japan_company", label: "Company profile", group: "Finance", to: "/company", def: "MA" },
  { key: "stock", label: "Stock", group: "Japan", to: "/stock", def: "M" },
  { key: "settlement", label: "Settlement", group: "Finance", to: "/settlement", def: "MSA" },
  { key: "payables", label: "Payables", group: "Finance", to: "/payables", def: "MA" },
  { key: "clearing", label: "Bank reconciliation", group: "Finance", to: "/reconciliation", def: "MA" },
  { key: "jp_cash", label: "Cash flow", group: "Finance", to: "/japan/cash", def: "MAJ" },
  { key: "jp_refunds", label: "Refunds", group: "Finance", to: "/japan/refunds", def: "MAJ" },
  { key: "jp_estimate", label: "Export estimate", group: "Japan", to: "/japan/estimate", def: "MSJ" },
  { key: "jp_lists", label: "Ports & shippers", group: "Japan", to: "/japan/ports", def: "MSJ" },
  { key: "jp_rates", label: "Export rates", group: "Japan", to: "/japan/rates", def: "MJ" },
  { key: "kpi", label: "KPIs", group: "Office", to: "/kpi", def: "M" },
  { key: "segments", label: "Segments", group: "Setup", to: "/segments", def: "M" },
  { key: "market", label: "Market prices", group: "Setup", to: "/market", def: "MS" },
  { key: "status", label: "System status", group: "Office", to: "/status", def: "M" },
  { key: "security", label: "Security", group: "Office", to: "/security", def: "MSAJ" },
  { key: "staff", label: "Staff accounts", group: "Office", to: "/staff", adminOnly: true, def: "" },
  { key: "access", label: "Access control", group: "Office", to: "/access", adminOnly: true, def: "" },
  { key: "partners", label: "Partners", group: "Dealers", to: "/partners", adminOnly: true, def: "" },
  { key: "jp_boss", label: "Boss view", group: "Finance", to: "/japan/boss", adminOnly: true, def: "" },
  { key: "jp_commission", label: "Commission setup", group: "Finance", to: "/japan/commission", adminOnly: true, def: "" },
]
export const ACCESS_ROLES = [
  { key: 'manager', label: 'Manager', letter: 'M', note: 'Runs the office: sees margins, commission, KPIs and the settings screens.' },
  { key: 'staff', label: 'Staff', letter: 'S', note: 'Day to day: dealers, bids, cars and orders.' },
  { key: 'accounts', label: 'Accounts', letter: 'A', note: 'Money and invoices only.' },
  { key: 'japan', label: 'Japan staff', letter: 'J', note: 'Car progress, shipping, refunds and cash flow.' },
] as const

const JP_SUB = ['cash', 'refunds', 'estimate', 'lists', 'ports', 'rates', 'boss', 'commission']
/** Pages that belong to a screen under another address: a car page lights up Bid & One price, an order or invoice Sales orders, a car file Car progress. */
export function screenAddress(path: string): string {
  if (path === '/cars' || path.startsWith('/cars/') || path.startsWith('/one-price/')) return '/bid-one-price'
  if (path === '/bidding-desk') return '/car-progress'
  if (path === '/payables/pay') return '/payables/payments'
  if (path.startsWith('/payables/payee/')) return '/payables/payees'
  if (path === '/money' || (path.startsWith('/money/') && path !== '/money/company')) return '/sales-orders'
  if (path === '/japan' || (path.startsWith('/japan/') && !JP_SUB.includes(path.split('/')[2] || ''))) return '/car-progress'
  return path
}
/** The screen an address belongs to: the longest matching address wins (/japan/cash before /car-progress). */
export function screenOf(path: string): Screen | null {
  path = screenAddress(path)
  let best: Screen | null = null
  for (const s of SCREENS) {
    const hit = s.to === '/' ? path === '/' : path === s.to || path.startsWith(s.to + '/')
    if (hit && (!best || s.to.length > best.to.length)) best = s
  }
  return best
}
/** Addresses every signed-in staff person may open. */
export const ALWAYS = ['/account', '/two-step', '/reset', '/login', '/pending', '/no-access', '/money/company', '/clearing']      // the last is only a redirect to /company
