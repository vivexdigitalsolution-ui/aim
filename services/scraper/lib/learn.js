'use strict'

/** lib/learn.js — saves the new words a sheet reading found for the feature dictionary (table feature_dictionary, migrations 69 and 70). */

/**
 * @param {object} supabase
 * @param {{ dictionary: object[]|null }} ref   the words go into ref.dictionary at once, so the next car of the same run finds them too
 * @param {{ word, key, label, grp }[]} words   core learnWords()
 * @returns {Promise<number>} how many were new
 */
async function saveWords(supabase, ref, words, log = console.log) {
  if (!ref.dictionary || !words?.length) return 0
  const known = new Set(ref.dictionary.map((d) => d.word))
  const fresh = words.filter((w) => !known.has(w.word))
  if (!fresh.length) return 0
  fresh.forEach((w) => ref.dictionary.push({ ...w, active: true }))
  // a word already saved is left as it is (it may have been switched off or renamed by staff). confirmed = it counts at once
  const rows = fresh.map((w) => ({ word: w.word, key: w.key, label: w.label, grp: w.grp || 'Other', confirmed: true }))
  const { error } = await supabase.from('feature_dictionary').upsert(rows, { onConflict: 'word', ignoreDuplicates: true })
  if (error) { log('   new feature words not saved: ' + error.message); return 0 }
  fresh.forEach((w) => log(`   new feature word: ${w.word} = ${w.label}`))
  return fresh.length
}

module.exports = { saveWords }
