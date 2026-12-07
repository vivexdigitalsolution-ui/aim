/** A phone photo made small enough to keep and to open on a phone: at most 1600 px on the long side, saved as JPEG. */
export async function shrinkPhoto(file: File, max = 1600): Promise<Blob> {
  let img: ImageBitmap
  try { img = await createImageBitmap(file, { imageOrientation: 'from-image' }) }
  catch { throw new Error(`${file.name}: this picture cannot be read. Use JPG, PNG or WEBP`) }
  const k = Math.min(1, max / Math.max(img.width, img.height))
  const canvas = document.createElement('canvas')
  canvas.width = Math.round(img.width * k); canvas.height = Math.round(img.height * k)
  canvas.getContext('2d')!.drawImage(img, 0, 0, canvas.width, canvas.height)
  img.close()
  const out = await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', 0.8))
  if (!out) throw new Error(`${file.name}: this picture cannot be made smaller`)
  return out
}
