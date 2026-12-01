'use strict'

/**
 * lib/sheetzoom.js — an enlarged copy of the top of the auction sheet, sent to Claude beside the whole sheet. The first
 * registration month, the car name and the grade are printed small there; enlarged, they are read more surely.
 * A SMALL sheet picture (under 700 pixels wide, about 1 in 100) is instead sent enlarged as a whole: everything on it is hard to read.
 * It costs a few hundred input tokens (about 1,600 for a small sheet). If anything goes wrong the car is simply read without it.
 */

// the part of the sheet that holds the header, as a share of its width and height
const REGIONS = {
  uss: { left: 0.13, top: 0.06, width: 0.72, height: 0.16 },        // USS sheets all have one layout: 型式, 初度登録年月, 車名, グレード
  asnet: { left: 0, top: 0, width: 0.65, height: 0.28 },            // many layouts, but the first registration box is always top left
}
const OUT_WIDTH = { uss: 1400, asnet: 1300 }
const SMALL = 700, WHOLE_WIDTH = 1100

/** @returns {Buffer} the header of a sheet picture, enlarged, as a JPEG */
async function cropHeader(buffer, source) {
  const sharp = require('sharp')
  const kind = source === 'asnet' ? 'asnet' : 'uss'
  const r = REGIONS[kind]
  const { width, height } = await sharp(buffer).metadata()
  const box = { left: Math.round(width * r.left), top: Math.round(height * r.top), width: Math.round(width * r.width), height: Math.round(height * r.height) }
  return sharp(buffer).extract(box).resize({ width: OUT_WIDTH[kind], kernel: 'lanczos3' }).sharpen().jpeg({ quality: 85 }).toBuffer()
}

/** @returns {{ jpg: Buffer, what: string }} the picture to send beside the sheet: the whole sheet when it is small, else its header */
async function enlarge(buffer, source) {
  const sharp = require('sharp')
  const { width } = await sharp(buffer).metadata()
  if (width < SMALL) return { jpg: await sharp(buffer).resize({ width: WHOLE_WIDTH, kernel: 'lanczos3' }).sharpen().jpeg({ quality: 88 }).toBuffer(), what: 'ENLARGED COPY of the whole sheet' }
  return { jpg: await cropHeader(buffer, source), what: 'ENLARGED HEADER of the same sheet' }
}

/** @returns {{ block: object, what: string }|null} an image content block for Claude and what it shows, or null (the sheet could not be fetched or cut) */
async function headerZoom(url, source) {
  try {
    const res = await fetch(url, { signal: AbortSignal.timeout(30000) })
    if (!res.ok) return null
    const { jpg, what } = await enlarge(Buffer.from(await res.arrayBuffer()), source)
    return { block: { type: 'image', source: { type: 'base64', media_type: 'image/jpeg', data: jpg.toString('base64') } }, what }
  } catch { return null }
}

module.exports = { headerZoom, cropHeader, enlarge }
