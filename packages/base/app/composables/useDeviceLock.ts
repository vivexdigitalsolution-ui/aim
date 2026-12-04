// One dealer account, one device at a time (database update 72). The database is the real lock: this only registers the
// device and shows the right page. Staff and walk-in customers are always 'ok'.
export type DeviceState = 'ok' | 'verify' | 'suspended' | 'held'      // held: a trial or period just ended and the account is suspended

const KEY = 'aim-device-id'
let memoryId = ''      // a browser that blocks storage: a new device on every visit

function deviceId(): string {
  try {
    const saved = localStorage.getItem(KEY)
    if (saved) return saved
    const id = crypto.randomUUID()
    localStorage.setItem(KEY, id)
    return id
  } catch { return (memoryId ||= crypto.randomUUID()) }
}

/** "Chrome on Windows · pawj.example": enough for staff to tell a dealer's devices apart. */
function deviceLabel(): string {
  const ua = navigator.userAgent
  const browser = /Edg\//.test(ua) ? 'Edge' : /OPR\//.test(ua) ? 'Opera' : /SamsungBrowser/.test(ua) ? 'Samsung Internet' : /Firefox|FxiOS/.test(ua) ? 'Firefox' : /Chrome|CriOS/.test(ua) ? 'Chrome' : /Safari/.test(ua) ? 'Safari' : 'Browser'
  const os = /iPhone/.test(ua) ? 'iPhone' : /iPad/.test(ua) ? 'iPad' : /Android/.test(ua) ? 'Android' : /Windows/.test(ua) ? 'Windows' : /Mac OS X/.test(ua) ? 'Mac' : /Linux/.test(ua) ? 'Linux' : 'unknown system'
  return `${browser} on ${os} · ${location.hostname}`
}

export function useDeviceLock() {
  const db = useDb()
  const state = useState<DeviceState>('device-state', () => 'ok')
  const info = useState<{ max: number; support: string | null }>('device-info', () => ({ max: 5, support: null }))
  const checkedAt = useState('device-checked', () => 0)

  /** Registers this device as the working one, or says why it cannot be. A network error leaves the state as it was. */
  async function check(): Promise<DeviceState> {
    const { data, error } = await db.rpc('claim_device', { p_device_id: deviceId(), p_label: deviceLabel() })
    if (error) {
      // before database update 72 the function is not there: nothing to enforce
      if (error.code === 'PGRST202' || /claim_device.*(find|exist)/i.test(error.message)) state.value = 'ok'
      return state.value
    }
    checkedAt.value = Date.now()
    state.value = ((data as any)?.state as DeviceState) || 'ok'
    info.value = { max: (data as any)?.max ?? info.value.max, support: (data as any)?.support ?? info.value.support }
    return state.value
  }

  function reset() { state.value = 'ok'; checkedAt.value = 0 }

  return { state, info, checkedAt, check, reset }
}
