/** The address to put in a link meant for a dealer, a buyer or an introducer. In the staff hub that is the outsider site, never the hub; elsewhere it is this site.
 *  A Partner dealer's link from the hub goes to the Partner address: the same app, opened on the Partner sign-in. */
export function outsiderUrl(version?: string): string {
  const cfg = useRuntimeConfig().public
  return (version === 'partner' && (cfg.partnerUrl as string)) || (cfg.outsiderUrl as string) || location.origin
}
