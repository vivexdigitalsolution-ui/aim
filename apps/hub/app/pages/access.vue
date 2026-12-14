<template>
  <div style="max-width: 1000px">
    <h1>Access control</h1>
    <p class="sub">Choose which screens each role can open. A screen that is off is hidden from the menu, blocked if someone types its address, and closed in the database too. Admin always has everything.</p>

    <div v-if="!isAdmin" class="card" role="alert">Only an admin can change access.</div>
    <template v-else>
      <div class="actabs" role="tablist" aria-label="Which app">
        <button type="button" role="tab" :aria-selected="tab === 'hub'" :class="{ on: tab === 'hub' }" @click="tab = 'hub'">Hub staff</button>
        <button type="button" role="tab" :aria-selected="tab === 'aim'" :class="{ on: tab === 'aim' }" @click="tab = 'aim'">AIM</button>
      </div>
      <AimAccess v-if="tab === 'aim'" />
      <template v-else>
      <div v-if="err" class="err" role="alert" style="margin-bottom: 12px">{{ err }}</div>
      <div v-if="ok" class="okmsg" role="status" style="margin-bottom: 12px">{{ ok }}</div>
      <div v-if="loading" class="muted"><span class="spin" aria-hidden="true"></span>Loading ...</div>

      <template v-else>
        <div v-if="missing" class="card warn" role="alert">The access list is not in the database yet. Run database file 102 first.</div>
        <div class="card" aria-label="Roles">
          <div class="roles">
            <div v-for="r in ACCESS_ROLES" :key="r.key" class="role">
              <b>{{ r.label }}</b><span class="small muted">{{ r.note }}</span>
              <button type="button" class="btn ghost sm" :disabled="busy" @click="resetRole(r.key, r.label)">Reset to the suggested set</button>
            </div>
          </div>
        </div>

        <div class="card" aria-label="Screens">
          <div class="tw"><table class="t">
            <thead><tr><th>Screen</th><th v-for="r in ACCESS_ROLES" :key="r.key" class="c">{{ r.label }}</th><th class="c">Admin</th></tr></thead>
            <tbody>
              <template v-for="g in groups" :key="g.name">
                <tr class="grp"><td :colspan="ACCESS_ROLES.length + 2">{{ g.name }}</td></tr>
                <tr v-for="s in g.items" :key="s.key">
                  <td>{{ s.label }} <span class="small muted">{{ s.to }}</span></td>
                  <template v-if="s.adminOnly"><td class="c muted small" :colspan="ACCESS_ROLES.length">Admin only</td></template>
                  <td v-for="r in ACCESS_ROLES" v-else :key="r.key" class="c">
                    <label class="sw" :class="{ ch: changed(r.key, s.key) }"><input type="checkbox" :checked="on(r.key, s.key)" :aria-label="s.label + ' for ' + r.label" @change="flip(r.key, s.key, ($event.target as HTMLInputElement).checked)" /><i /></label>
                  </td>
                  <td class="c adm">✓</td>
                </tr>
              </template>
            </tbody>
          </table></div>
          <div class="row wrap" style="gap: 10px; justify-content: flex-start; margin-top: 12px">
            <button type="button" class="btn pri" :disabled="busy || !diffs.length" @click="save">Save changes{{ diffs.length ? ' (' + diffs.length + ')' : '' }}</button>
            <button v-if="diffs.length" type="button" class="btn ghost" :disabled="busy" @click="draft = {}">Undo changes</button>
            <span class="small muted">Takes effect the next time the person opens a screen. Every save is written to the history below.</span>
          </div>
        </div>

        <div class="card" aria-label="History">
          <h2>History</h2>
          <div v-if="!log.length" class="muted small">No changes yet.</div>
          <div v-for="x in log" :key="x.id" class="small hi"><span class="muted">{{ new Date(x.at).toLocaleString('en-GB', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' }) }}</span> · {{ x.by_name || 'someone' }} · <template v-if="x.screen">{{ labelOf(x.screen) }} for {{ roleLabel(x.role) }}: <b :class="x.allowed ? 'okc' : 'bad'">{{ x.allowed ? 'on' : 'off' }}</b></template><template v-else>{{ roleLabel(x.role) }}: {{ x.note }}</template></div>
        </div>
      </template>
      </template>
    </template>
  </div>
</template>

<script setup lang="ts">
const db = useDb()
const { isAdmin } = useAuth()
const { load: reloadMine } = useAccess()
const route = useRoute()
const tab = ref<'hub' | 'aim'>(route.query.tab === 'aim' ? 'aim' : 'hub')
const loading = ref(true), busy = ref(false), err = ref(''), ok = ref(''), missing = ref(false)
const rows = ref<{ role: string; screen: string; allowed: boolean }[]>([]), log = ref<any[]>([])
const draft = ref<Record<string, boolean>>({})
const k = (r: string, s: string) => r + '|' + s
const saved = computed(() => Object.fromEntries(rows.value.map((x) => [k(x.role, x.screen), x.allowed])))
const on = (r: string, s: string) => (k(r, s) in draft.value ? draft.value[k(r, s)]! : !!saved.value[k(r, s)])
const changed = (r: string, s: string) => k(r, s) in draft.value && draft.value[k(r, s)] !== !!saved.value[k(r, s)]
function flip(r: string, s: string, v: boolean) { if (v === !!saved.value[k(r, s)]) { const d = { ...draft.value }; delete d[k(r, s)]; draft.value = d } else draft.value = { ...draft.value, [k(r, s)]: v } }
const diffs = computed(() => Object.entries(draft.value).filter(([key, v]) => v !== !!saved.value[key]).map(([key, v]) => ({ role: key.split('|')[0]!, screen: key.split('|')[1]!, allowed: v })))
const groups = computed(() => { const m = new Map<string, Screen[]>(); for (const s of SCREENS) m.set(s.group, [...(m.get(s.group) || []), s]); return [...m].map(([name, items]) => ({ name, items })) })
const labelOf = (key: string) => SCREENS.find((s) => s.key === key)?.label || key
const roleLabel = (r: string) => ACCESS_ROLES.find((x) => x.key === r)?.label || r

async function load() {
  loading.value = true
  const [a, l] = await Promise.all([db.from('role_access').select('role, screen, allowed'), db.from('role_access_log').select('*').order('at', { ascending: false }).limit(40)])
  if (a.error) { missing.value = true; rows.value = []; loading.value = false; return }
  rows.value = a.data || []; log.value = l.data || []; draft.value = {}; loading.value = false
}
async function save() {
  const n = diffs.value.length
  if (!await askYes(`Save ${n} change${n === 1 ? '' : 's'} to who can open what?`, { title: 'Save access', ok: 'Save', cancel: 'Not yet' })) return
  busy.value = true; err.value = ''; ok.value = ''
  for (const d of diffs.value) {
    const r = await db.rpc('access_save', { p_role: d.role, p_screen: d.screen, p_allowed: d.allowed })
    if (r.error) { err.value = r.error.message; busy.value = false; await load(); return }
  }
  busy.value = false; ok.value = `${n} change${n === 1 ? '' : 's'} saved.`; await load(); await reloadMine(true)
}
async function resetRole(role: string, label: string) {
  if (!await askYes(`Put ${label} back to the suggested set? Your own choices for this role are replaced.`, { title: 'Reset ' + label, ok: 'Reset', cancel: 'Keep mine', danger: true })) return
  busy.value = true; err.value = ''; ok.value = ''
  const r = await db.rpc('access_reset', { p_role: role })
  busy.value = false
  if (r.error) { err.value = r.error.message; return }
  ok.value = `${label} is back to the suggested set.`; await load()
}
onMounted(() => { if (isAdmin.value) load() })
watch(isAdmin, (a) => { if (a) load() })
</script>

<style scoped>
.card { margin-bottom: 14px; }
.actabs { display: flex; gap: 6px; margin-bottom: 14px; }
.actabs button { border: 1px solid var(--line); background: var(--s1); color: var(--mu); border-radius: 20px; padding: 8px 18px; cursor: pointer; font: inherit; }
.actabs button.on { background: var(--ac); border-color: var(--ac); color: #1a0b05; font-weight: 600; }
.roles { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 12px; }
.role { display: grid; gap: 6px; align-content: start; background: var(--s2); border: 1px solid var(--line); border-radius: 12px; padding: 12px; }
.tw { overflow-x: auto; }
.t { width: 100%; border-collapse: collapse; min-width: 640px; }
.t th { text-align: left; color: var(--mu); font-weight: 500; font-size: 12px; padding: 8px 6px; border-bottom: 1px solid var(--line); position: sticky; top: 0; background: var(--s1); }
.t td { padding: 7px 6px; border-bottom: 1px solid var(--line); }
.c { text-align: center; width: 110px; } .adm { color: var(--ok); }
.grp td { background: var(--s2); color: var(--ac); font-size: 12px; letter-spacing: .08em; text-transform: uppercase; padding: 6px; }
.sw { position: relative; display: inline-block; width: 38px; height: 22px; cursor: pointer; }
.sw input { opacity: 0; position: absolute; inset: 0; margin: 0; cursor: pointer; }
.sw i { position: absolute; inset: 0; background: var(--s3); border-radius: 22px; transition: .2s; pointer-events: none; }
.sw i::before { content: ""; position: absolute; left: 3px; top: 3px; width: 16px; height: 16px; border-radius: 50%; background: #aaa; transition: .2s; }
.sw input:checked + i { background: var(--ac); } .sw input:checked + i::before { left: 19px; background: #fff; }
.sw input:focus-visible + i { outline: 2px solid var(--ac2); outline-offset: 2px; }
.sw.ch i { box-shadow: 0 0 0 2px var(--warn); }
.hi { padding: 3px 0; } .okc { color: var(--ok); } .bad { color: var(--bad); }
@media (max-width: 900px) { .roles { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
@media (max-width: 520px) { .roles { grid-template-columns: 1fr; } }
</style>
