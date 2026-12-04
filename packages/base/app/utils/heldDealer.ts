/** A suspended Partner dealer: only their payments and invoices, and WhatsApp (database update 88). Not a suspension for too many devices. */
export const heldDealer = (p: { role?: string; status?: string; app_version?: string; suspended_reason?: string | null } | null | undefined) =>
  !!p && p.role === 'ap_holder' && p.status === 'suspended' && p.app_version === 'partner' && !/^Too many devices/.test(p.suspended_reason || '')
