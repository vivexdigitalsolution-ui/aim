/** The address to put in a link meant for a dealer, a buyer or an introducer. In the staff hub that is the outsider site, never the hub; elsewhere it is this site. */
export function outsiderUrl(): string {
  return (useRuntimeConfig().public.outsiderUrl as string) || location.origin
}
