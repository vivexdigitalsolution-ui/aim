// Every screen the access control page can switch on or off, and the address it belongs to. Made with the same list the database uses.
export interface Screen { key: string; label: string; group: string; to: string; adminOnly?: boolean; def: string }
export const SCREENS: Screen[] = [
  { key: "home", label: "Home", group: "General", to: "/", def: "MSA" },
  { key: "alerts", label: "Alerts", group: "General", to: "/alerts", def: "MSAJ" },
  { key: "bids", label: "Bid & Buy", group: "Orders", to: "/bid-buy", def: "MS" },
  { key: "reserve", label: "Reserve", group: "Orders", to: "/reserve", def: "MS" },
  { key: "japan_files", label: "Japan car files", group: "Orders", to: "/japan", def: "MSAJ" },
  { key: "orders_money", label: "Orders & money", group: "Orders", to: "/money", def: "MSA" },
  { key: "requests", label: "Sourcing requests", group: "Orders", to: "/requests", def: "MS" },
  { key: "dealers", label: "Dealers", group: "Dealers", to: "/aps", def: "MS" },
  { key: "membership", label: "Membership", group: "Dealers", to: "/membership", def: "M" },
  { key: "introducers", label: "Introducers", group: "Dealers", to: "/introducers", def: "M" },
  { key: "dealer_lists", label: "Dealer lists", group: "Dealers", to: "/lists", def: "MSJ" },
  { key: "cars", label: "Bid & One price", group: "Cars", to: "/bid-one-price", def: "MS" },
  { key: "ready_stock", label: "Ready stock", group: "Cars", to: "/ready-stock", def: "MS" },
  { key: "calculator", label: "Calculator", group: "Cars", to: "/calculator", def: "MS" },
  { key: "history", label: "History price", group: "Cars", to: "/history", def: "MS" },
  { key: "margin", label: "Margin analysis", group: "Cars", to: "/margin", def: "M" },
  { key: "explorer", label: "Market explorer", group: "Cars", to: "/explorer", def: "MS" },
  { key: "offer", label: "Recommend list", group: "Cars", to: "/offer", def: "MS" },
  { key: "autolist", label: "Daily list", group: "Cars", to: "/autolist", def: "MS" },
  { key: "walkin", label: "Walk-in customers", group: "Cars", to: "/customers", def: "MS" },
  { key: "cif", label: "CIF rates", group: "Cars", to: "/cif", def: "M" },
  { key: "docket", label: "Docket review", group: "Cars", to: "/review", def: "MS" },
  { key: "scrape", label: "Scrape targets", group: "Cars", to: "/targets", def: "M" },
  { key: "costing", label: "Order costing", group: "Money", to: "/costing", def: "MA" },
  { key: "commission", label: "Commission", group: "Money", to: "/commission", def: "MA" },
  { key: "my_commission", label: "My commission", group: "Money", to: "/my-commission", def: "MS" },
  { key: "my_referrals", label: "My referrals", group: "Money", to: "/referrals", def: "MS" },
  { key: "japan_company", label: "Company profile", group: "Office", to: "/company", def: "MA" },
  { key: "stock", label: "Stock", group: "Japan", to: "/stock", def: "M" },
  { key: "jp_cash", label: "Cash flow", group: "Japan", to: "/japan/cash", def: "MAJ" },
  { key: "jp_refunds", label: "Refunds", group: "Japan", to: "/japan/refunds", def: "MAJ" },
  { key: "jp_estimate", label: "Export estimate", group: "Japan", to: "/japan/estimate", def: "MSJ" },
  { key: "jp_lists", label: "Japan lists", group: "Japan", to: "/japan/lists", def: "MSJ" },
  { key: "jp_rates", label: "Export rates", group: "Japan", to: "/japan/rates", def: "MJ" },
  { key: "kpi", label: "KPIs", group: "Office", to: "/kpi", def: "M" },
  { key: "segments", label: "Segments", group: "Office", to: "/segments", def: "M" },
  { key: "market", label: "Market prices", group: "Office", to: "/market", def: "MS" },
  { key: "status", label: "System status", group: "Office", to: "/status", def: "M" },
  { key: "security", label: "Security", group: "Office", to: "/security", def: "MSAJ" },
  { key: "staff", label: "Staff accounts", group: "Office", to: "/staff", adminOnly: true, def: "" },
  { key: "access", label: "Access control", group: "Office", to: "/access", adminOnly: true, def: "" },
  { key: "partners", label: "Partners", group: "Office", to: "/partners", adminOnly: true, def: "" },
  { key: "jp_boss", label: "Boss view", group: "Japan", to: "/japan/boss", adminOnly: true, def: "" },
  { key: "jp_commission", label: "Commission setup", group: "Japan", to: "/japan/commission", adminOnly: true, def: "" },
]
export const ACCESS_ROLES = [
  { key: 'manager', label: 'Manager', letter: 'M', note: 'Runs the office: sees margins, commission, KPIs and the settings screens.' },
  { key: 'staff', label: 'Staff', letter: 'S', note: 'Day to day: dealers, bids, cars and orders.' },
  { key: 'accounts', label: 'Accounts', letter: 'A', note: 'Money and invoices only.' },
  { key: 'japan', label: 'Japan staff', letter: 'J', note: 'The Japan car files, shipping, refunds and cash flow.' },
] as const

/** The screen an address belongs to: the longest matching address wins (/money/company before /money, /japan/cash before /japan). */
export function screenOf(path: string): Screen | null {
  // the car pages (a bidding car, a One price car) belong to Bid & One price
  if (path === '/cars' || path.startsWith('/cars/') || path.startsWith('/one-price/')) path = '/bid-one-price'
  let best: Screen | null = null
  for (const s of SCREENS) {
    const hit = s.to === '/' ? path === '/' : path === s.to || path.startsWith(s.to + '/')
    if (hit && (!best || s.to.length > best.to.length)) best = s
  }
  return best
}
/** Addresses every signed-in staff person may open. */
export const ALWAYS = ['/account', '/two-step', '/reset', '/login', '/pending', '/no-access', '/money/company']      // the last is only a redirect to /company
