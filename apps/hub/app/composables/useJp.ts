// The Japan screens are in English and Japanese. The choice is kept on this device.
import { ORDER_STAGE_LABELS, isStockFree, type OrderStage, type PipelineStep } from '@aim/core'

export function useJp() {
  const lang = useState<'en' | 'ja'>('jp-lang', () => (import.meta.client && localStorage.getItem('jp-lang') === 'ja' ? 'ja' : 'en'))
  const setLang = (v: 'en' | 'ja') => { lang.value = v; try { localStorage.setItem('jp-lang', v) } catch { /* private window */ } }
  const t = (en: string, ja: string) => (lang.value === 'ja' ? ja : en)

  const PIPE: Record<PipelineStep, [string, string]> = {
    order: ['Order', '受注'], bidding: ['Bidding / buying', '入札・購入'], won: ['Won', '落札'], sold: ['Sold to buyer', '販売済み'], invoice: ['Invoice', '請求書'], deposit: ['Deposit', '手付金'],
    port: ['At port', '港搬入'], shipped: ['Shipped', '出港'], bl: ['Bill of lading', 'B/L'], soft: ['Soft copy sent', 'コピー送付'], balance: ['Balance', '残金'],
    originals: ['Originals sent', '原本発送'], arrived: ['Arrived', '到着'], closed: ['Closed', '完了'],
  }
  const STAGE_JA: Record<OrderStage, string> = {
    deposit_paid: '手付金入金', payment_due: '支払期日', paid: '残金入金', deregistered: '抹消登録完了', at_port: '日本の港に搬入',
    shipped: '船積み完了', bl_received: 'B/L受領', soft_sent: '書類コピー送付済み', documents_sent: '書類送付済み', arrived: 'マレーシア到着', cleared: '通関完了', delivered: '納車完了',
  }
  const SOURCE: Record<string, [string, string]> = { system: ['Our system', '自社システム'], whatsapp: ['WhatsApp', 'WhatsApp'], phone: ['Phone call', '電話'], stock: ['PAW-J stock', 'PAW-J在庫'] }
  const ITEM_JA: Record<string, string> = {
    auction_fee: 'オークション手数料', land_transport: '陸送費', port_charges: '港湾費用', export_handling: '輸出手続手数料', deregistration: '抹消登録費用', customs_inspection: '通関検査料',
    inspection_attendance: '検査立会料', insurance: '保険料', handling: '取扱手数料', vessel_loading: '船積料', radiation: '放射線検査', accessories_transfer: '付属品移送費', ocean_freight: '海上運賃',
    plate_postage: '打刻確認・プレート郵送', bank_my: '銀行手数料(マレーシア)', bank_jp: '銀行手数料(日本)', document: '書類費用', relisting: '再出品料',
    sst: '消費税(還付)', recycling: 'リサイクル預託金(還付)', auto_tax: '自動車税(還付)',
  }
  /** A cost line's name: Japanese for the standard ones, otherwise as it was typed. */
  const item = (key: string | null | undefined, label: string) => (lang.value === 'ja' && key && ITEM_JA[key] ? ITEM_JA[key]! : label)
  const pick = (m: Record<string, [string, string]>, k: string) => (m[k] ? t(m[k]![0], m[k]![1]) : k)
  /** What still stops a car's sales commission from being worked out. */
  const WHY: Record<string, [string, string]> = {
    no_salesperson: ['no salesperson on the car', '営業担当が未設定'], no_rates: ['no commission rates for this salesperson', 'この営業担当のコミッション率が未設定'],
    no_cif: ['CIF charge not set', 'CIF請求額が未設定'], no_freight_cost: ['ocean freight cost not entered', '海上運賃の費用が未入力'], no_inland_cost: ['inland transport cost not entered', '陸送費の費用が未入力'],
  }

  /** One short line for where a car file stands. */
  function standing(f: { result: string; closed_at?: string | null; source?: string | null; offer_jpy?: number | string | null }, now: PipelineStep | null) {
    if (f.closed_at) return { label: t('Closed', '完了'), cls: '' }
    if (f.result === 'lost') return { label: t('Not won', '落札できず'), cls: '' }
    if (f.result === 'cancelled') return { label: t('Cancelled', 'キャンセル'), cls: 'bad' }
    if (f.result === 'won' && isStockFree(f)) return { label: t('In stock, no buyer yet', '在庫・買い手未定'), cls: 'ac' }
    const waiting: Partial<Record<PipelineStep, [string, string]>> = {
      bidding: ['Bidding', '入札中'], won: ['Won, to prepare', '落札・手配中'], sold: ['Waiting for a buyer', '買い手待ち'], invoice: ['To invoice', '請求書待ち'], deposit: ['Waiting for deposit', '手付金待ち'],
      port: ['To take to port', '港搬入待ち'], shipped: ['Waiting to ship', '船積み待ち'], bl: ['Waiting for the B/L', 'B/L待ち'], soft: ['Send the soft copy', 'コピー送付待ち'],
      balance: ['Waiting for balance', '残金待ち'], originals: ['Send the originals', '原本発送待ち'], arrived: ['On the way', '輸送中'], closed: ['Ready to close', '完了処理待ち'],
    }
    const w = now ? waiting[now] : null
    return { label: w ? t(w[0], w[1]) : '', cls: now === 'deposit' || now === 'balance' ? 'warn' : 'ac' }
  }

  // our own stock has no buyer yet: the file says "PAW-J" or "PAW-J stock" as its party; show the company's proper name instead (read once from the company profile)
  const db = useDb()
  const co = useState<{ name: string; name_ja: string | null } | null>('jp-company', () => null)
  async function loadCompany() {
    if (co.value) return
    try { const r = await db.rpc('company_public'); if (!r.error && r.data) co.value = { name: (r.data as any).name, name_ja: (r.data as any).name_ja || null } } catch { /* the plain label stays */ }
  }
  const partyOf = (f: any): string => {
    const n = String(f?.party_name || '').trim()
    // "PAW-J", "PAW-J stock" or nothing (a car of ours with no buyer): the company's own name
    if (!/^paw-?j( stock)?$/i.test(n) && !(f?.source === 'stock' && !n)) return n
    return (lang.value === 'ja' && co.value?.name_ja) || co.value?.name || 'PAW-J stock'
  }
  return {
    partyOf, loadCompany,
    lang, setLang, t, standing, item, why: (k: string) => pick(WHY, k),
    rm: (v: number) => (v < 0 ? '-' : '') + 'RM ' + Math.abs(Math.round(v)).toLocaleString('en-US'),
    yen: (v: unknown) => (v == null || v === '' ? '—' : (Number(v) < 0 ? '-¥' : '¥') + Math.abs(Math.round(Number(v))).toLocaleString('en-US')),
    today: () => new Date(Date.now() - new Date().getTimezoneOffset() * 60_000).toISOString().slice(0, 10),
    pipe: (k: string) => pick(PIPE, k), stage: (k: string) => t(ORDER_STAGE_LABELS[k as OrderStage] || k, STAGE_JA[k as OrderStage] || k), source: (k: string) => pick(SOURCE, k),
  }
}
