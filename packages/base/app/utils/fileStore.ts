// Every uploaded file and picture is kept in Cloudflare R2 behind the file worker. Never use Supabase Storage for a new upload.
const filesBase = () => ((useRuntimeConfig().public as any).filesUrl as string) || 'https://files.paw-j.com'
const tokenOf = async (db: any) => (await db.auth.getSession()).data.session?.access_token as string | undefined
/** Put a file at this path (folder/.../name). */
export async function filePut(db: any, path: string, body: Blob) {
  const res = await fetch(`${filesBase()}/f/${path}`, { method: 'PUT', headers: { authorization: `Bearer ${await tokenOf(db)}`, 'content-type': body.type || 'application/octet-stream' }, body })
  if (!res.ok) throw new Error(res.status === 403 ? 'Not allowed' : res.status === 413 ? 'The file is too large' : res.status === 415 ? 'Only a PDF or a picture' : (await res.text()) || 'Upload failed')
}
/** A private file, read with the person's own sign-in. null: there is no such file. */
export async function fileBlob(db: any, path: string): Promise<Blob | null> {
  const res = await fetch(`${filesBase()}/f/${path}`, { headers: { authorization: `Bearer ${await tokenOf(db)}` } })
  if (res.status === 404) return null
  if (!res.ok) throw new Error('The file cannot be opened')
  return await res.blob()
}
/** Take a file away. A stray file is harmless, so a failure here is not an error. */
export async function fileDrop(db: any, path: string) {
  try { await fetch(`${filesBase()}/f/${path}`, { method: 'DELETE', headers: { authorization: `Bearer ${await tokenOf(db)}` } }) } catch { /* the record is gone */ }
}
/** The address of a public picture (ready stock only). */
export const publicFileUrl = (path: string) => `${filesBase()}/f/${path}`
