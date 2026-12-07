/** Open one private car document or photo in a new tab, with a link that lasts two minutes. */
export async function openCarFile(db: any, path: string) {
  const w = window.open('', '_blank')
  const { data, error } = await db.storage.from('car-files').createSignedUrl(path, 120)
  if (error || !data?.signedUrl) { w?.close(); throw error || new Error('The file cannot be opened') }
  if (w) w.location.href = data.signedUrl
  else window.location.href = data.signedUrl
}
