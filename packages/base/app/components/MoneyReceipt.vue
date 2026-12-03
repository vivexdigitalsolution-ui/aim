<template>
  <Teleport to="body">
    <div class="omover" role="dialog" aria-label="Receipt" @click.self="$emit('close')">
      <div class="omdialog">
        <h2 style="margin: 0">{{ pay.kind === 'refund' ? 'Refund record' : 'Official receipt' }} {{ pay.receipt_no }}</h2>
        <div>Order {{ order.no }} · {{ order.car }}</div>
        <div v-if="order.party_name">{{ pay.kind === 'refund' ? 'Paid back to' : 'Received from' }} {{ order.party_name }}</div>
        <div class="omkv total"><span>{{ omWhat[pay.kind] }}</span><b>{{ omFmt(order.currency, pay.amount) }}</b></div>
        <div>Money {{ pay.kind === 'refund' ? 'sent' : 'received' }} on {{ omDay(pay.paid_on) }}<template v-if="pay.bank_ref"> · bank reference {{ pay.bank_ref }}</template></div>
        <div v-if="outstanding != null">Still outstanding on this order: {{ omFmt(order.currency, outstanding) }}</div>
        <div v-if="account" style="white-space: pre-line; font-size: 13px">{{ account }}</div>
        <div class="omrow noprint" style="margin-top: 8px">
          <button type="button" class="btn omb" @click="print">Print or save as PDF</button>
          <a v-if="wa" :href="wa" target="_blank" rel="noopener" class="btn ghost omb">Send on WhatsApp</a>
          <button type="button" class="btn ghost omb" @click="$emit('close')">Close</button>
        </div>
      </div>
    </div>
  </Teleport>
</template>

<script setup lang="ts">
const props = defineProps<{ order: any; pay: any; outstanding?: number | null; account?: string | null; phone?: string | null }>()
defineEmits<{ close: [] }>()
const print = () => window.print()
const wa = computed(() => {
  const num = String(props.phone || '').replace(/\D/g, '').replace(/^0/, '60')
  if (num.length < 9) return ''
  const p = props.pay, o = props.order
  return `https://wa.me/${num}?text=` + encodeURIComponent(`${p.kind === 'refund' ? 'Refund' : 'Receipt'} ${p.receipt_no}: ${omWhat[p.kind]} ${omFmt(o.currency, p.amount)} on ${omDay(p.paid_on)} for order ${o.no} (${o.car}).${props.outstanding != null ? ' Outstanding: ' + omFmt(o.currency, props.outstanding) + '.' : ''}`)
})
</script>
