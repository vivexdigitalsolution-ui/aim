// Files of the Payables pages (invoices from suppliers, transfer slips): kept in R2 under payables/<uuid>/<file> behind the file worker.
const filesBase = () => ((useRuntimeConfig().public as any).filesUrl as string) || 'https://files.paw-j.com'
const tokenOf = async (db: any) => (await db.auth.getSession()).data.session?.access_token as string | undefined
const uuid = () => (crypto as any).randomUUID() as string
/** Put a file; returns the path to write down. */
export async function payFilePut(db: any, body: Blob, fileName: string): Promise<string> {
  if (body.size > 25 * 1024 * 1024) throw new Error('The file is larger than 25 MB')
  const safe = fileName.replace(/[^A-Za-z0-9._-]+/g, '_').slice(-70) || 'file'
  const path = `payables/${uuid()}/${safe}`
  const res = await fetch(`${filesBase()}/f/${path}`, { method: 'PUT', headers: { authorization: `Bearer ${await tokenOf(db)}`, 'content-type': body.type || 'application/octet-stream' }, body })
  if (!res.ok) throw new Error(res.status === 403 ? 'Not allowed' : res.status === 413 ? 'The file is larger than 25 MB' : res.status === 415 ? 'Only a PDF or a picture' : (await res.text()) || 'Upload failed')
  return path
}
/** Open a file in a new tab. */
export async function payFileOpen(db: any, path: string) {
  const w = window.open('', '_blank')
  try {
    const res = await fetch(`${filesBase()}/f/${path}`, { headers: { authorization: `Bearer ${await tokenOf(db)}` } })
    if (!res.ok) throw new Error('The file cannot be opened')
    const url = URL.createObjectURL(await res.blob()); setTimeout(() => URL.revokeObjectURL(url), 120_000)
    if (w) w.location.href = url; else window.location.href = url
  } catch (e) { w?.close(); throw e }
}
