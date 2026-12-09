/** How many requests (and page changes) are in flight right now. The BusyIndicator reads it; the database plugin and the router feed it. */
export const useBusy = () => useState<number>('busy-count', () => 0)

/** The requests still waiting right now (address and start time), so a slow one can be named on screen. Plain list, not reactive. */
const pendingList: { u: string, t0: number }[] = []
export const busyPending = () => pendingList

/** Background work (the counts that refresh every minute, the device check, the menu badges): it must not flash the loading bar or box. Requests started while this runs are not counted. */
let quietN = 0
export const isQuiet = () => quietN > 0
export async function quietly<T>(fn: () => Promise<T>): Promise<T> { quietN++; try { return await fn() } finally { quietN-- } }
