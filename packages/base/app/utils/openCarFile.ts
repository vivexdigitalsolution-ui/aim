// A car's private files. Older ones are in Supabase Storage (path = <file id>/...); new ones are in Cloudflare R2 behind the file worker
// (path = cars/<JP-0001>/<folder>/<file>). The functions here hide the difference.
const isR2 = (path: string) => path.startsWith('cars/')
const filesBase = () => ((useRuntimeConfig().public as any).filesUrl as string) || 'https://files.paw-j.com'
const tokenOf = async (db: any) => (await db.auth.getSession()).data.session?.access_token as string | undefined
/** The folder a kind of file is kept in, inside the car's own folder. */
export const CAR_FOLDER: Record<string, string> = {
  photo: 'port-photos', engine_photo: 'engine', export_cert_en: 'documents', export_cert_ja: 'documents', reg_record_en: 'documents', reg_record_ja: 'documents', vvr: 'documents',
  export_cert: 'documents', bl: 'documents', inspection: 'documents', auction_sheet: 'documents', other: 'documents', receipt: 'receipts',
}

/** Read a file of the car as a blob (R2 through the worker, with the user's own sign-in). */
async function r2Blob(db: any, path: string): Promise<Blob> {
  const res = await fetch(`${filesBase()}/f/${path}`, { headers: { authorization: `Bearer ${await tokenOf(db)}` } })
  if (!res.ok) throw new Error('The file cannot be opened')
  return await res.blob()
}

/** Open one private car document or photo in a new tab. */
export async function openCarFile(db: any, path: string) {
  const w = window.open('', '_blank')
  try {
    let url: string
    if (isR2(path)) { url = URL.createObjectURL(await r2Blob(db, path)); setTimeout(() => URL.revokeObjectURL(url), 120_000) }
    else {
      const { data, error } = await db.storage.from('car-files').createSignedUrl(path, 120)
      if (error || !data?.signedUrl) throw error || new Error('The file cannot be opened')
      url = data.signedUrl
    }
    if (w) w.location.href = url
    else window.location.href = url
  } catch (e) { w?.close(); throw e }
}

/** Addresses to show pictures with: a link for old files, a local copy for R2 files. Keyed by path. */
export async function carPicUrls(db: any, paths: string[]): Promise<Record<string, string>> {
  const out: Record<string, string> = {}
  const old = paths.filter((p) => !isR2(p)), fresh = paths.filter(isR2)
  if (old.length) for (const x of (await db.storage.from('car-files').createSignedUrls(old, 3600)).data || []) if (x.signedUrl && x.path) out[x.path] = x.signedUrl
  await Promise.all(fresh.map(async (p) => { try { out[p] = URL.createObjectURL(await r2Blob(db, p)) } catch { /* the picture stays empty */ } }))
  return out
}

/** Put a file in the car's R2 folder; returns the path to write down. */
export async function carFilePut(db: any, carNo: string, kind: string, body: Blob, fileName: string): Promise<string> {
  if (body.size > 25 * 1024 * 1024) throw new Error('The file is larger than 25 MB')
  const safe = fileName.replace(/[^A-Za-z0-9._-]+/g, '_').slice(-70) || 'file'
  const path = `cars/${carNo}/${CAR_FOLDER[kind] || 'documents'}/${Date.now()}-${Math.random().toString(36).slice(2, 6)}-${safe}`
  const res = await fetch(`${filesBase()}/f/${path}`, { method: 'PUT', headers: { authorization: `Bearer ${await tokenOf(db)}`, 'content-type': body.type || 'application/octet-stream' }, body })
  if (!res.ok) throw new Error(res.status === 403 ? 'Not allowed' : res.status === 413 ? 'The file is larger than 25 MB' : res.status === 415 ? 'Only a PDF or a picture' : (await res.text()) || 'Upload failed')
  return path
}

/** Take a file away from wherever it is kept. A stray file is harmless, so a failure here is not an error. */
export async function carFileDrop(db: any, path: string) {
  try {
    if (isR2(path)) await fetch(`${filesBase()}/f/${path}`, { method: 'DELETE', headers: { authorization: `Bearer ${await tokenOf(db)}` } })
    else await db.storage.from('car-files').remove([path])
  } catch { /* the record is gone */ }
}
