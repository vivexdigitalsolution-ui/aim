<template>
  <div class="auth" :class="'k-' + kind">
    <!-- the AIM sign-in pages: the brand panel beside the form; on a phone it becomes a header above it.
         Keep this note INSIDE the box: a note above it makes a second top part in the local server, and the page change then stays blank. -->
    <section class="brandside">
      <div v-if="isPartner" class="who"><img src="/paw-j-partner.png" alt="PAW-J Partner" class="plogo" width="560" height="188" /></div>
      <div v-else class="who"><span class="mark">AIM</span><span><b>Auction Import Margin</b><small>For AP holders and car dealers</small></span></div>

      <div v-if="isPartner" class="pitch">
        <h2>Japan auction cars, <br class="wide" /><span>priced in RM.</span></h2>
        <p class="lead">See the import price, a suggested bid and the closing time of every car. Place your bid order in a minute.</p>
        <p><NuxtLink to="/about" class="alink">About PAW-J ›</NuxtLink></p>
      </div>
      <div v-else class="pitch">
        <template v-if="kind === 'signin'">
          <h2>See the real cost <br class="wide" /><span>before you bid.</span></h2>
          <p class="lead">Japan auction cars, with the import cost worked out in ringgit.</p>
        </template>
        <template v-else-if="kind === 'register'">
          <h2>Join as a dealer. <br class="wide" /><span>Start on the Free plan.</span></h2>
          <p class="short">1 Create account → 2 We check your business → 3 Start on Free</p>
          <ol class="steps">
            <li><i class="on">1</i><span><b>Create your account</b><small>Your company and contact details.</small></span></li>
            <li><i>2</i><span><b>We check your business</b><small>Our team approves every new account.</small></span></li>
            <li><i>3</i><span><b>Sign in and start</b><small>Upgrade later if you need more.</small></span></li>
          </ol>
          <div class="freebox"><b>Free includes</b>Car listings with photos and basic filters<br />Recommended price<br />3 import calculations a month<br />2 car sourcing requests</div>
        </template>
        <h2 v-else-if="kind === 'device'" class="devh">Your account, <br class="wide" /><span>one device at a time.</span></h2>
        <h2 v-else class="devh">See the real cost <br class="wide" /><span>before you bid.</span></h2>
      </div>

      <div v-if="kind === 'signin' && !isPartner" class="extra">
        <div class="cards">
          <article>
            <header><i><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M18 9a6 6 0 10-12 0c0 6-2 7-2 7h16s-2-1-2-7M10 20a2 2 0 004 0" /></svg></i><span><b>New car alerts</b><small>When a car fits your buy list</small></span></header>
            <div class="demo"><div class="newcar"><b>Sample car A</b><em>● NEW</em></div><div class="newcar dim">Sample car B</div></div>
            <small class="note">Business plan</small>
          </article>
          <article>
            <header><i><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M6 3h12v18l-3-2-3 2-3-2-3 2V3zM9 8h6M9 12h6" /></svg></i><span><b>Costing</b><small>Estimated import cost in ringgit</small></span></header>
            <div class="demo">
              <div class="line"><span>Car price</span><span>120,000</span></div>
              <div class="line"><span>Shipping and fees</span><span>15,000</span></div>
              <div class="line"><span>Duty and tax</span><span>65,000</span></div>
              <div class="bar" aria-hidden="true"><span style="width: 60%" /><span style="width: 7.5%" /><span style="width: 32.5%" /></div>
              <div class="total"><b>Total cost</b><strong>RM 200,000</strong></div>
            </div>
          </article>
          <article>
            <header><i><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M5 17h14v-5l-2-5H7l-2 5v5zM5 12h14M7 17v2M17 17v2" /></svg></i><span><b>Car marketplace</b><small>Auction and one-price cars from Japan</small></span></header>
            <div class="demo brands"><span>Toyota</span><span>Lexus</span><span>Mercedes-Benz</span><span>BMW</span><span>and more</span></div>
            <small class="note">Feature search from auction sheets with Pro and above</small>
          </article>
          <article>
            <header><i><svg aria-hidden="true" viewBox="0 0 24 24"><path d="M4 8h15l-4-4M20 16H5l4 4" /></svg></i><span><b>Exchange rate</b><small>Japanese yen to ringgit</small></span></header>
            <template v-if="rate">
              <div class="demo">
                <div class="fx"><b>¥ 100</b><strong>RM {{ rate.hundred }}</strong></div>
                <div class="fx"><b>¥ 1,000,000</b><strong>RM {{ rate.million }}</strong></div>
              </div>
              <small class="note">CIMB selling rate, {{ rate.date }}</small>
            </template>
            <small v-else class="note">Today's rate is shown on every car after you sign in.</small>
          </article>
        </div>
        <p class="examples">Car names and costing figures in these cards are examples. Some features depend on your plan.</p>
      </div>
      <div class="spacer" />
    </section>

    <main class="formside">
      <div class="formbox">
        <slot />
        <footer class="legal">
          <span v-if="!isPartner">{{ APP_ABOUT }}</span>
          <span v-if="kind === 'register'">See our <NuxtLink to="/terms">Terms and Conditions</NuxtLink> and <NuxtLink to="/privacy">Privacy Policy</NuxtLink>.</span>
          <span v-else>By signing in, you agree to our <NuxtLink to="/terms">Terms and Conditions</NuxtLink> and confirm you have read our <NuxtLink to="/privacy">Privacy Policy</NuxtLink>.</span>
          <span>© {{ year }} {{ isPartner ? 'PAW-J Partner' : 'AIM · Auction Import Margin' }}. All rights reserved.</span>
        </footer>
      </div>
    </main>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{ kind: 'signin' | 'register' | 'sent' | 'device' }>()
const year = new Date().getFullYear()
const { isPartner } = useLook()
const { info, load } = useSigninInfo()
const rate = computed(() => {
  const r = Number(info.value?.jpy_rate)
  if (!r || !info.value?.rate_date) return null
  return {
    hundred: (r * 100).toFixed(2),
    million: Math.round(r * 1_000_000).toLocaleString('en-US'),
    date: new Date(info.value.rate_date + 'T00:00:00').toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' }),
  }
})
onMounted(() => { if (props.kind === 'signin') load() })
</script>

<style scoped>
.auth { min-height: 100vh; min-height: 100dvh; display: grid; grid-template-columns: minmax(0, 1.55fr) minmax(400px, 1fr); }
.brandside { background: var(--s1); border-right: 1px solid var(--line); padding: 40px 56px; display: flex; flex-direction: column; gap: 24px; min-width: 0; }
.who { display: flex; gap: 12px; align-items: center; }
.who b { display: block; font-size: 16px; } .who small { display: block; color: var(--mu); font-size: 13px; }
.plogo { width: 210px; max-width: 100%; height: auto; display: block; }
.mark { width: 44px; height: 44px; border-radius: 12px; background: var(--ac); color: var(--onac, #1a0b05); display: grid; place-items: center; font-weight: 800; font-size: 15px; flex: none; }
.pitch { margin-top: auto; max-width: 620px; display: flex; flex-direction: column; gap: 16px; }
.pitch h2 { font-size: 40px; line-height: 1.14; letter-spacing: -1px; } .pitch h2 span { color: var(--ac2); }
.lead { color: #b9b9c4; font-size: 17px; }
.short { display: none; color: #b9b9c4; font-size: 13px; }
.steps { list-style: none; padding: 0; display: grid; gap: 16px; }
.steps li { display: flex; gap: 14px; }
.steps i { flex: none; width: 34px; height: 34px; border-radius: 50%; border: 2px solid var(--ac); color: var(--ac2); display: grid; place-items: center; font-style: normal; font-weight: 800; }
.steps i.on { background: var(--ac); color: var(--onac, #1a0b05); }
.steps b { display: block; font-size: 16px; } .steps small { display: block; color: var(--mu); font-size: 14px; }
.freebox { background: var(--bg); border: 1px solid var(--line); border-radius: 14px; padding: 16px 18px; line-height: 1.7; color: #d6d6de; }
.freebox b { display: block; color: var(--tx); }
.extra { max-width: 620px; display: grid; gap: 12px; }
.cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(240px, 1fr)); gap: 12px; }
.cards article { background: var(--bg); border: 1px solid var(--line); border-radius: 16px; padding: 16px; display: flex; flex-direction: column; gap: 10px; min-width: 0; }
.cards header { display: flex; gap: 10px; align-items: center; }
.cards header i { flex: none; width: 36px; height: 36px; border-radius: 10px; background: var(--ac); display: grid; place-items: center; }
.cards svg { width: 19px; height: 19px; fill: none; stroke: var(--onac, #1a0b05); stroke-width: 2.2; }
.cards header b { display: block; font-size: 14px; } .cards header small { display: block; color: var(--mu); font-size: 12px; }
.demo { display: grid; gap: 8px; }
.newcar { display: flex; justify-content: space-between; gap: 8px; background: var(--s2); border-radius: 10px; padding: 9px 11px; font-size: 13px; }
.newcar.dim { color: #b9b9c4; }
.newcar em { color: var(--ok); font-size: 11px; font-weight: 700; font-style: normal; }
.line { display: flex; justify-content: space-between; gap: 8px; font-size: 12px; color: #b9b9c4; }
.bar { display: flex; height: 5px; border-radius: 4px; overflow: hidden; }
.bar span:nth-child(1) { background: #d6d6de; } .bar span:nth-child(2) { background: var(--mu2); } .bar span:nth-child(3) { background: var(--ac); }
.total { display: flex; justify-content: space-between; align-items: baseline; gap: 8px; font-size: 12px; } .total strong { font-size: 17px; }
.brands { display: flex; flex-wrap: wrap; gap: 6px; font-size: 12px; } .brands span { background: var(--s2); border-radius: 20px; padding: 5px 11px; }
.fx { display: flex; justify-content: space-between; align-items: center; gap: 8px; font-size: 13px; }
.fx b { background: var(--s2); border-radius: 8px; padding: 5px 9px; } .fx strong { color: var(--ac2); }
.note { color: var(--mu); font-size: 11.5px; }
.examples { color: var(--mu); font-size: 12px; }
.spacer { margin-bottom: auto; }
.formside { display: flex; align-items: center; justify-content: center; padding: 36px 28px; min-width: 0; }
.formbox { width: 100%; max-width: 380px; display: flex; flex-direction: column; gap: 16px; }
.legal { margin-top: 14px; text-align: center; font-size: 12px; color: var(--mu); line-height: 1.6; display: flex; flex-direction: column; gap: 8px; }
.legal a { color: var(--ac2); }

/* phone and narrow screens: heading, form, then the four cards, then the footer */
@media (max-width: 900px) {
  .auth { display: flex; flex-direction: column; }
  .brandside { display: contents; }
  .who { order: 1; background: var(--s1); padding: 20px 20px 12px; padding-top: calc(20px + env(safe-area-inset-top)); }
  .who small { display: none; }
  .plogo { width: 150px; }
  .mark { width: 38px; height: 38px; border-radius: 10px; font-size: 13px; }
  .pitch { order: 2; background: var(--s1); border-bottom: 1px solid var(--line); margin: 0; max-width: none; padding: 0 20px 20px; gap: 10px; }
  .pitch h2 { font-size: 25px; line-height: 1.2; letter-spacing: -.5px; } .wide { display: none; }
  .lead { font-size: 14px; }
  .steps, .freebox, .devh { display: none; }
  .spacer { display: none; }
  .short { display: block; }
  .formside { order: 3; align-items: flex-start; padding: 20px 20px 0; }
  .formbox { max-width: 440px; }
  .extra { order: 4; width: 100%; max-width: 480px; margin: 0 auto; padding: 18px 20px 0; }
  .cards { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
  .cards article { background: var(--s1); border-radius: 14px; padding: 12px; gap: 6px; }
  .cards header i, .demo { display: none; }
  .legal { margin: 0; }          /* it stays under the form: the agreement is read next to the button, the cards follow */
  .extra:last-of-type { padding-bottom: 28px; }
  .formside:last-child { padding-bottom: 28px; }
  .k-sent .pitch, .k-device .pitch { padding: 0; height: 0; }
  .k-sent .who, .k-device .who { border-bottom: 1px solid var(--line); padding-bottom: 20px; }
}
</style>
