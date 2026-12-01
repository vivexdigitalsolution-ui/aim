// Seat colour and One price features live in protected tables since database update 71 (lot_paid, one_price_paid): the
// scraper still WRITES the old columns (the database moves them at once) but must READ them from there.
const SIDE = {
  lots: { table: 'lot_paid', key: 'lot_id', cols: ['interior_color'] },
  one_price_lots: { table: 'one_price_paid', key: 'one_price_id', cols: ['features', 'interior_color'] },
}
const notThere = (e) => e && (e.code === '42P01' || e.code === 'PGRST205' || /could not find the table|does not exist/i.test(e.message || ''))

/** the same rows with the moved values filled back in. Before update 71 the rows already hold them. */
async function withPaid(supabase, table, rows) {
  const side = SIDE[table]
  const found = new Map()
  for (let i = 0; i < rows.length; i += 200) {
    const { data, error } = await supabase.from(side.table).select([side.key, ...side.cols].join(',')).in(side.key, rows.slice(i, i + 200).map((r) => r.id))
    if (notThere(error)) return rows
    if (error) throw new Error(`${side.table}: ${error.message}`)
    for (const p of data || []) found.set(p[side.key], p)
  }
  return rows.map((r) => {
    const p = found.get(r.id)
    return p ? { ...r, ...Object.fromEntries(side.cols.map((c) => [c, p[c] ?? r[c] ?? null])) } : r
  })
}

module.exports = { withPaid }
