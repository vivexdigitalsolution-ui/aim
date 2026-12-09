/** How many requests (and page changes) are in flight right now. The BusyIndicator reads it; the database plugin and the router feed it. */
export const useBusy = () => useState<number>('busy-count', () => 0)

/** The requests still waiting right now (address and start time), so a slow one can be named on screen. Plain list, not reactive. */
const pendingList: { u: string, t0: number }[] = []
export const busyPending = () => pendingList
