<template>
  <div>
    <div v-if="err" class="err" role="alert" style="margin-bottom: 12px">{{ err }}</div>
    <div v-if="ok" class="okmsg" role="status" style="margin-bottom: 12px">{{ ok }}</div>
    <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>

    <template v-else>
      <div v-if="missing" class="card warn" role="alert">The AIM access list is not in the database yet. Run database file 157 first.</div>
      <template v-else>
        <div class="card aa-card" aria-label="AIM roles">
          <div class="aa-roles">
            <div v-for="r in AIM_ROLES" :key="r.key" class="aa-role">
              <b>{{ r.label }}</b><span class="small muted">{{ r.note }}</span>
              <button type="button" class="btn ghost sm" :disabled="busy" @click="allOn(r.key, r.label)">Turn all on</button>
            </div>
          </div>
        </div>

        <div class="card aa-card" aria-label="AIM screens">
          <table class="aa-table">
            <thead><tr><th>Screen</th><th v-for="r in AIM_ROLES" :key="r.key">{{ r.label }}</th></tr></thead>
            <tbody>
              <template v-for="g in groups" :key="g.name">
                <tr class="aa-group"><td :colspan="AIM_ROLES.length + 1">{{ g.name }}</td></tr>
                <tr v-for="s in g.items" :key="s.key">
                  <td>{{ s.label }}<small v-if="s.note">{{ s.note }}</small></td>
                  <td v-for="r in AIM_ROLES" :key="r.key">
                    <span v-if="s.always" class="aa-always">always</span>
                    <span v-else-if="!s.roles.includes(r.key)" class="aa-none">–</span>
                    <label v-else class="aa-sw" :class="{ ch: changed(r.key, s.key) }"><input type="checkbox" :checked="on(r.key, s.key)" :aria-label="s.label + ' for ' + r.label" @change="flip(r.key, s.key, ($event.target as HTMLInputElement).checked)" /><i /></label>
                  </td>
                </tr>
              </template>
            </tbody>
          </table>
          <div class="row wrap" style="gap: 10px; justify-content: flex-start; margin-top: 12px">
            <button type="button" class="btn pri" :disabled="busy || !diffs.length" @click="save">Save changes{{ diffs.length ? ' (' + diffs.length + ')' : '' }}</button>
            <button v-if="diffs.length" type="button" class="btn ghost" :disabled="busy" @click="draft = {}">Undo changes</button>
            <span class="small muted">Takes effect the next time the person opens a screen.</span>
          </div>
        </div>

        <div class="card aa-card" aria-label="AIM history">
          <h2>History</h2>
          <div v-if="!log.length" class="muted small">No changes yet.</div>
          <div v-for="x in log" :key="x.id" class="small aa-hist"><span class="muted">{{ new Date(x.at).toLocaleString('en-GB', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' }) }}</span> · {{ x.by_name || 'someone' }} · <template v-if="x.screen">{{ labelOf(x.screen) }} for {{ roleLabel(x.role) }}: <b :class="x.allowed ? 'aa-ok' : 'aa-bad'">{{ x.allowed ? 'on' : 'off' }}</b></template><template v-else>{{ roleLabel(x.role) }}: {{ x.note }}</template></div>
        </div>

        <div class="card aa-card">
          <h2>How it works</h2>
          <ul class="aa-how muted small">
            <li>A dash means that role does not have the screen. This page only switches screens off and on.</li>
            <li>Dealer: a screen must be on here and allowed by their plan and version. Off here wins over both.</li>
            <li>Dashboard and Account are always on, so nobody is locked out.</li>
            <li>A suspended Partner dealer keeps My payments, so they can still pay.</li>
            <li>Dealer covers AIM and Partner dealers (aim.paw-j.com and partner.paw-j.com).</li>
          </ul>
        </div>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const loading = ref(true), busy = ref(false), err = ref(''), ok = ref(''), missing = ref(false)
const rows = ref<{ role: string; screen: string; allowed: boolean }[]>([]), log = ref<any[]>([])
const draft = ref<Record<string, boolean>>({})
const k = (r: string, s: string) => r + '|' + s
const saved = computed(() => Object.fromEntries(rows.value.map((x) => [k(x.role, x.screen), x.allowed])))
const on = (r: string, s: string) => (k(r, s) in draft.value ? draft.value[k(r, s)]! : saved.value[k(r, s)] !== false)
const changed = (r: string, s: string) => k(r, s) in draft.value
function flip(r: string, s: string, v: boolean) { if (v === (saved.value[k(r, s)] !== false)) { const d = { ...draft.value }; delete d[k(r, s)]; draft.value = d } else draft.value = { ...draft.value, [k(r, s)]: v } }
const diffs = computed(() => Object.entries(draft.value).map(([key, v]) => ({ role: key.split('|')[0]!, screen: key.split('|')[1]!, allowed: v })))

// Dashboard and Account are shown so it is clear they cannot be switched off
type Row = { key: string; label: string; note?: string; group: string; roles: string[]; always?: boolean }
const EVERY = AIM_ROLES.map((r) => r.key)
const list: Row[] = [{ key: 'home', label: 'Dashboard', group: 'General', roles: EVERY, always: true }, { key: 'account', label: 'Account', group: 'General', roles: EVERY, always: true }, ...AIM_SCREENS]
const groups = computed(() => { const m = new Map<string, Row[]>(); for (const s of list) m.set(s.group, [...(m.get(s.group) || []), s]); return [...m].map(([name, items]) => ({ name, items })) })
const labelOf = (key: string) => list.find((s) => s.key === key)?.label || key
const roleLabel = (r: string) => AIM_ROLES.find((x) => x.key === r)?.label || r

async function load() {
  loading.value = true
  const [a, l] = await Promise.all([db.from('aim_access').select('role, screen, allowed'), db.from('aim_access_log').select('*').order('at', { ascending: false }).limit(40)])
  if (a.error) { missing.value = true; rows.value = []; loading.value = false; return }
  rows.value = a.data || []; log.value = l.data || []; draft.value = {}; loading.value = false
}
async function save() {
  const n = diffs.value.length
  const off = diffs.value.filter((d) => !d.allowed).map((d) => `${labelOf(d.screen)} off for ${roleLabel(d.role)}`)
  if (!await askYes(`Save ${n} change${n === 1 ? '' : 's'}?${off.length ? ' ' + off.join(', ') + '.' : ''}`, { title: 'Save AIM access', ok: 'Save', cancel: 'Not yet' })) return
  busy.value = true; err.value = ''; ok.value = ''
  for (const d of diffs.value) {
    const r = await db.rpc('aim_access_save', { p_role: d.role, p_screen: d.screen, p_allowed: d.allowed })
    if (r.error) { err.value = r.error.message; busy.value = false; await load(); return }
  }
  busy.value = false; ok.value = `${n} change${n === 1 ? '' : 's'} saved.`; await load()
}
async function allOn(role: string, label: string) {
  if (!await askYes(`Turn every screen on for ${label}?`, { title: 'Turn all on', ok: 'Turn on', cancel: 'Keep as it is' })) return
  busy.value = true; err.value = ''; ok.value = ''
  const r = await db.rpc('aim_access_reset', { p_role: role })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  ok.value = `Every screen is on for ${label}.`; await load()
}
onMounted(load)
</script>

<style scoped>
.aa-card { margin-bottom: 14px; }
.aa-roles { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; }
.aa-role { display: flex; flex-direction: column; gap: 6px; background: var(--s2); border: 1px solid var(--line); border-radius: 12px; padding: 12px; }
.aa-role span { flex: 1; }
.aa-table { width: 100%; border-collapse: collapse; table-layout: fixed; }
.aa-table th { color: var(--mu); font-weight: 500; font-size: 12px; text-align: center; padding: 8px 2px; border-bottom: 1px solid var(--line); position: sticky; top: 0; background: var(--s1); z-index: 1; overflow-wrap: anywhere; }
.aa-table th:first-child { text-align: left; width: 40%; }
.aa-table td { padding: 7px 2px; border-bottom: 1px solid var(--line); text-align: center; vertical-align: middle; }
.aa-table td:first-child { text-align: left; padding-left: 6px; }
.aa-table td small { display: block; color: var(--mu); font-size: 11.5px; }
.aa-group td { background: var(--s2); color: var(--ac); font-size: 11.5px; letter-spacing: .08em; text-transform: uppercase; }
.aa-none { color: var(--mu2); } .aa-always { color: var(--mu); font-size: 11px; }
.aa-sw { position: relative; display: inline-block; width: 38px; height: 22px; cursor: pointer; margin: 0; }
.aa-sw input { opacity: 0; position: absolute; inset: 0; margin: 0; cursor: pointer; }
.aa-sw i { position: absolute; inset: 0; background: var(--s3); border-radius: 22px; transition: .2s; pointer-events: none; }
.aa-sw i::before { content: ""; position: absolute; left: 3px; top: 3px; width: 16px; height: 16px; border-radius: 50%; background: #aaa; transition: .2s; }
.aa-sw input:checked + i { background: var(--ac); } .aa-sw input:checked + i::before { left: 19px; background: #fff; }
.aa-sw input:focus-visible + i { outline: 2px solid var(--ac2); outline-offset: 2px; }
.aa-sw.ch i { box-shadow: 0 0 0 2px var(--warn); }
.aa-hist { padding: 3px 0; } .aa-ok { color: var(--ok); } .aa-bad { color: var(--bad); }
.aa-how { margin: 6px 0 0; padding-left: 18px; } .aa-how li { margin-bottom: 5px; }
@media (max-width: 700px) { .aa-roles { grid-template-columns: repeat(2, minmax(0, 1fr)); } .aa-table th { font-size: 10px; } .aa-table th:first-child { width: 34%; } }
</style>
