// The Terms and Privacy pages. DRAFT: summaries only, waiting for a lawyer's check; words in [brackets] are still to be filled in.
// Change LEGAL_VERSION whenever the wording changes: it is saved with each new dealer's acceptance (database update 73).
export const LEGAL_VERSION = 'draft-2026-12-01'
export const APP_ABOUT = 'AIM (Auction Import Margin) helps AP holders and car dealers check the estimated import cost of cars from Japan before they bid.'

export type LegalSection = { title: string; text: string }

export const TERMS: LegalSection[] = [
  { title: 'Who can join', text: 'Accounts are for car dealer businesses. Your details must be true. We approve every new account, including Free ones, and may refuse one. Keep your login private.' },
  { title: 'Plans', text: "Each plan has its own features, limits and price. A new price applies to later purchases and renewals. Time you have paid for keeps its price." },
  { title: 'Trial and offers', text: 'A trial needs no card and is once per business. When it ends, you move to Free. An offer applies only on the conditions shown with it.' },
  { title: 'Payment, renewal and refunds', text: 'You pay before a paid period starts. There is no automatic charge: your plan ends on its end date unless you renew. A paid plan is not refundable once its paid period has started. We refund in full a payment taken twice or by mistake, or a paid plan we could not provide. Within 7 days of your first purchase you may ask for a refund if you have not used the paid features; we keep the payment gateway fee. We approve every refund and pay it by bank transfer within 14 working days of approving it. A free trial has nothing to refund. [Lawyer to check these refund rules, and the tax wording once the company charges tax.] Your legal rights stay.' },
  { title: 'One account, one device', text: 'One account works on one device at a time. Moving to another needs a code sent to your email. We save a device ID for each browser used. An account used on more than the allowed number of devices is suspended until our team checks it.' },
  { title: 'Fair use', text: 'Do not copy data or photos in bulk, resell or republish our data, share your account, get around a plan limit or access control, disrupt AIM, or use it to mislead or break the law.' },
  { title: 'Car details and estimates', text: 'Car details come from suppliers and automated reading of auction sheets, including translation. They can be wrong. Check the original sheet and auction record before you bid. Prices, costs, exchange rates and margins are estimates, with no promise of a winning price or profit.' },
  { title: 'Bid orders and deposits', text: 'A bid order lets us bid up to your limit. If we win, you must buy the car. We do not promise to win. Pay only into our company account. [Deposit amount, refund and cancellation rules, balance due date, shipping, ownership and complaints.]' },
  { title: 'Suspension and ending', text: 'We may suspend or end an account for non-payment, false details, a serious or repeated breach, or where the law requires. Where we reasonably can, we explain why and let you respond.' },
  { title: 'Liability, changes and law', text: 'AIM may sometimes be unavailable. [Liability limit.] We give notice before changing these terms. Malaysian law applies. [Dispute process.]' },
]

export const PRIVACY: LegalSection[] = [
  { title: 'What we collect', text: 'Company and contact names, phone, WhatsApp, email, address, login, plan, limits, alert choices and staff notes. If you order or ask for a car: bids, orders, requests, budget, notes, payment proof and shipping documents. [Online payment records, once used.]' },
  { title: 'Devices and sign-ins', text: 'Sign-in records and technical data such as IP address. For dealer accounts we save a device ID, the browser and system name, the site used, when it was first and last used, and device changes. We use this to stop account sharing and misuse.' },
  { title: 'Why we use it', text: 'To open and approve accounts, provide AIM, handle orders and payments, send alerts you asked for, prevent misuse and fraud, keep records the law requires, and answer questions.' },
  { title: 'What you must give', text: 'Required fields are needed to open an account or handle an order or payment. Without them we may be unable to do so.' },
  { title: 'Who receives it', text: 'Staff who need it, and our service providers: Supabase (database and sign-in), Cloudflare (hosting and photos), [email, messaging and payment providers]. Order partners such as auction, shipping, customs, registration and banking parties. Advisers and authorities where the law allows or requires. [Confirm: we do not sell personal data.]' },
  { title: 'Outside Malaysia', text: 'Our main database is in Singapore. Some providers and order partners may handle data in Japan or other countries. [Legal basis and consent wording.]' },
  { title: 'Safety and how long we keep it', text: 'We limit access by role and use measures meant to protect your data. No system is risk-free. [How long account, order, payment and device records are kept.]' },
  { title: 'Your choices and rights', text: 'You may ask to see or correct your data, withdraw consent, limit its use or object to direct marketing. Some requests may be limited by law or stop us providing a service. You may complain to the Personal Data Protection Commissioner.' },
  { title: 'Changes and contact', text: 'We show the date of each version and tell you about important changes. Privacy questions: [name or role, email, phone].' },
]
