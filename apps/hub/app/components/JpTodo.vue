<template>
  <div class="card" :aria-label="t('To do on this car', 'この車両のやること')">
    <h2>{{ t('To do on this car', 'この車両のやること') }}</h2>
    <div class="bar" role="progressbar" :aria-valuenow="pct" aria-valuemin="0" aria-valuemax="100"><i :style="{ width: pct + '%' }" /></div>
    <div class="small muted" style="margin-bottom: 6px">{{ t(`${doneCount} of ${total} done`, `${total}件中${doneCount}件完了`) }}</div>
    <div class="todo">
      <template v-for="g in groups" :key="g.step">
        <div class="grp">{{ g.n }}. {{ pipe(g.step) }} · {{ g.state }}</div>
        <label v-for="x in g.tasks" :key="x.key" :class="{ d: x.on }">
          <input type="checkbox" :checked="x.on" :disabled="busy || ended || g.done" @change="emit('tick', g.step + '.' + x.key, ($event.target as HTMLInputElement).checked)" />
          <span>{{ t(x.en, x.ja) }}</span>
        </label>
      </template>
    </div>
  </div>
</template>

<script setup lang="ts">
import { pipelineOf, STEP_TASKS } from '@aim/core'

const props = defineProps<{ file: any; stages: any[]; inside: any[]; ticks: Set<string>; busy?: boolean }>()
const emit = defineEmits<{ tick: [task: string, on: boolean] }>()
const { t, pipe } = useJp()
const line = computed(() => pipelineOf(props.file, props.stages.map((s) => s.stage), props.inside.map((p) => p.step)))
const ended = computed(() => !!props.file.closed_at || props.file.result === 'lost' || props.file.result === 'cancelled')
// the steps done, the current one and the one after it
const groups = computed(() => {
  const steps = line.value.steps, nowI = line.value.now ? steps.indexOf(line.value.now) : steps.length
  return steps.map((k, i) => ({ step: k, n: i + 1, done: !!line.value.done[k], i })).filter((g) => g.i <= nowI + 1).map((g) => ({
    ...g, state: g.done ? t('done', '完了') : g.i === nowI ? t('now', '現在') : t('next', '次'),
    tasks: STEP_TASKS[g.step].map((x) => ({ ...x, on: g.done || props.ticks.has(g.step + '.' + x.key) })),
  }))
})
const total = computed(() => groups.value.reduce((s, g) => s + g.tasks.length, 0))
const doneCount = computed(() => groups.value.reduce((s, g) => s + g.tasks.filter((x) => x.on).length, 0))
const pct = computed(() => (total.value ? Math.round((doneCount.value / total.value) * 100) : 0))
</script>

<style scoped>
.bar { height: 6px; background: var(--s2); border-radius: 9px; overflow: hidden; margin: 8px 0 6px; } .bar i { display: block; height: 100%; background: var(--ok); transition: width .4s; }
.todo { display: grid; gap: 6px; }
.grp { color: var(--mu); font-size: 11.5px; letter-spacing: .06em; text-transform: uppercase; margin-top: 8px; }
label { display: flex; gap: 8px; align-items: flex-start; padding: 6px 10px; border-radius: 9px; background: var(--s2); border: 1px solid var(--line); cursor: pointer; transition: border-color .2s; }
label:hover { border-color: var(--ac); } label input { accent-color: var(--ac); margin-top: 3px; width: auto; height: auto; } label.d span { text-decoration: line-through; color: var(--mu); }
</style>
