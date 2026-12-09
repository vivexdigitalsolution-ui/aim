/** How many requests (and page changes) are in flight right now. The BusyIndicator reads it; the database plugin and the router feed it. */
export const useBusy = () => useState<number>('busy-count', () => 0)
