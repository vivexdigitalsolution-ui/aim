// USS writes grade names on its one-price (Japanese) pages in half-width katakana, often cut short.
// translateGrade() turns one into English with the word list below. It never guesses: a name with any Japanese
// left over gives null, and staff (or a later step) name it.

const WORDS: Record<string, string> = {
  // the parts that appear most
  'ハイブリッド': 'HYBRID', 'ハイブリ': 'HYBRID', 'プラグインハイブリッド': 'PLUG-IN HYBRID', 'プラグインハイブリ': 'PLUG-IN HYBRID', 'プラグイン': 'PLUG-IN',
  'プレミアム': 'PREMIUM', 'プレミアムス': 'PREMIUM S', 'プレミア': 'PREMIER', 'プレミ': 'PREMIUM', 'プレミリミテッド': 'PREMIUM LIMITED',
  'パッケージ': 'PACKAGE', 'パッケ': 'PACKAGE', 'パック': 'PACK', 'レザー': 'LEATHER', 'レザ': 'LEATHER',
  'スポーツ': 'SPORT', 'スポ': 'SPORT', 'スポーツス': 'SPORTS', 'ターボ': 'TURBO', 'タボ': 'TURBO',
  'エグゼクティブ': 'EXECUTIVE', 'エグゼクティ': 'EXECUTIVE', 'エグゼ': 'EXECUTIVE', 'ラウンジ': 'LOUNGE', 'ラウン': 'LOUNGE',
  'ベースグレード': 'BASE GRADE', 'ベーシック': 'BASIC', 'ベース': 'BASE', 'ハイウェイスター': 'HIGHWAY STAR', 'ハイスタ': 'HIGHWAY STAR', 'ハイウェイS': 'HIGHWAY STAR ',
  'タイプ': 'TYPE', 'ゴールド': 'GOLD', 'ゴルド': 'GOLD', 'ブラック': 'BLACK', 'エディション': 'EDITION', 'エディショ': 'EDITION', 'エデ': 'EDITION', 'エディ': 'EDITION',
  'リミテッド': 'LIMITED', 'リミテ': 'LIMITED', 'リミテド': 'LIMITED', 'セレクション': 'SELECTION', 'セレク': 'SELECTION', 'セレ': 'SELECTION',
  'アドベンチャー': 'ADVENTURE', 'アドベンチャ': 'ADVENTURE', 'アドベン': 'ADVEN', 'オフロード': 'OFF-ROAD',
  'バージョン': 'VERSION ', 'バージョ': 'VERSION ', 'アドバンス': 'ADVANCE', 'アドバンスド': 'ADVANCED', 'アドバン': 'ADVANCE',
  'レーシング': 'RACING', 'パフォーマンス': 'PERFORMANCE', 'パフォ': 'PERFORMANCE', 'モリゾウ': 'MORIZO', 'サハラ': 'SAHARA', 'ルビコン': 'RUBICON',
  'リラックス': 'RELAX', 'クール': 'COOL', 'タフ': 'TOUGH ', 'ワイルド': 'WILD', 'ファンクロス': 'FUNCROSS', 'クロスター': 'CROSSTAR', 'クロス': 'CROSS',
  'スパーダ': 'SPADA', 'エレガンス': 'ELEGANCE', 'エレガント': 'ELEGANT', 'グランド': 'GRAND', 'キャビン': 'CABIN', 'エステート': 'ESTATE',
  'センシング': 'SENSING', 'ホンダ': 'HONDA', 'ホンタ': 'HONDA', 'カスタム': 'CUSTOM', 'カス': 'CUSTOM', 'スタイル': 'STYLE', 'スタイ': 'STYLE', 
  'ストライプス': 'STRIPES', 'セオリー': 'THEORY', 'ラフィネ': 'RAFFINE', 'シャモニー': 'CHAMONIX', 'ジャスパー': 'JASPER',
  'ファースト': 'FIRST', 'ファイナル': 'FINAL', 'ファインテック': 'FINE TECH', 'ツアラー': 'TOURER', 'ツアー': 'TOUR', 'ツーリング': 'TOURING', 'ツリング': 'TOURING',
  'プロアクティブ': 'PROACTIVE', 'プロアク': 'PROACTIVE', 'アクティブ': 'ACTIVE', 'アクティ': 'ACTIVE', 'アクテ': 'ACTIVE',
  'ライン': 'LINE', 'ラグジュアリー': 'LUXURY', 'ラグ': 'LUXURY', 'ロング': 'LONG', 'ロンク': 'LONG', 'ショート': 'SHORT',
  'トーンインテリア': 'TONE INTERIOR', 'ツートーン': 'TWO-TONE', 'トーン': 'TONE', 'モノトーン': 'MONOTONE', 'インテリア': 'INTERIOR', 'インテ': 'INTERIOR', 'トップ': 'TOP',
  'クワトロ': 'QUATTRO', 'クワ': 'QUATTRO', 'クワト': 'QUATTRO', 'マチック': 'MATIC', 'マチ': 'MATIC', 'クーペ': 'COUPE', 'クペ': 'COUPE', 'セダン': 'SEDAN', 'ステーション': 'STATION',
  'カブリオレ': 'CABRIOLET', 'コンバーチブル': 'CONVERTIBLE', 'クロスオーバー': 'CROSSOVER', 'オーバー': 'OVER', 'オーテック': 'AUTECH', 'ニスモ': 'NISMO', 'モデューロ': 'MODULO',
  'チューンド': 'TUNED', 'パワー': 'POWER', 'ルキシオン': 'LUXION', 'プロパイロット': 'PROPILOT', 'プロパイ': 'PROPILOT', 'プロパ': 'PROPILOT',
  'スペシャル': 'SPECIAL', 'スペ': 'SPECIAL', 'セーフティ': 'SAFETY', 'セフティ': 'SAFETY', 'セフ': 'SAFETY', 'プラス': 'PLUS', 'プラチナ': 'PLATINUM', 'プラチナム': 'PLATINUM',
  'ナイトシェード': 'NIGHTSHADE', 'ナイト': 'NIGHT', 'シェード': 'SHADE', 'クロム': 'CHROME', 'ベンチャー': 'VENTURE', 'ダーク': 'DARK',
  'レトロ': 'RETRO', 'ネロ': 'NERO', 'モード': 'MODE', 'モダ': 'MODA', 'モダン': 'MODERN', 'モデナ': 'MODENA', 'プロ': 'PRO',
  'ウルトラ': 'ULTRA ', 'ウルト': 'ULTRA ', 'インスクリプション': 'INSCRIPTION', 'インスクリプ': 'INSCRIPTION', 'モーメンタム': 'MOMENTUM', 'プラグ': 'PLUG',
  'インテンス': 'INTENS', 'トロフェオ': 'TROFEO', 'ドルチェ': 'DOLCE', 'カルト': 'CULT', 'シャイン': 'SHINE', 'ルノー': 'RENAULT', 'ダイナミック': 'DYNAMIC', 'ダイナミク': 'DYNAMIC',
  'ラゲージ': 'LUGGAGE', 'リザーブ': 'RESERVE', 'サミット': 'SUMMIT', 'アバンセレクション': 'AVANT SELECTION', 'アーバン': 'URBAN', 'アバン': 'AVANT', 'アーバンス': 'URBAN S',
  'ホーム': 'HOME', 'エア': 'AIR', 'ファン': 'FUN', 'ベー': 'BASE', 'メイクアップ': 'MAKE-UP', 'ホワイト': 'WHITE', 'アクセント': 'ACCENT',
  'コーデ': 'COORDINATE', 'コーディネート': 'COORDINATE', 'クリーム': 'CREAM', 'ネイビー': 'NAVY', 'イエロー': 'YELLOW', 'テラコッタ': 'TERRACOTTA', 'ブラウン': 'BROWN',
  'フィールドジャーニー': 'FIELD JOURNEY', 'フィールドジャーニ': 'FIELD JOURNEY', 'フィールドジャニ': 'FIELD JOURNEY', 'エクスクルシブ': 'EXCLUSIVE', 'エクスクルーシブ': 'EXCLUSIVE', 'エクスクル': 'EXCLUSIVE', 'エクセレンス': 'EXCELLENCE', 'エクセ': 'EXCELLENCE',
  'アピアランス': 'APPEARANCE', 'アピアラ': 'APPEARANCE', 'コンフォート': 'COMFORT', 'コンフォ': 'COMFORT', 'ハイライン': 'HIGHLINE', 'テクノロジー': 'TECHNOLOGY', 'テクノロ': 'TECHNOLOGY', 'デザイン': 'DESIGN', 'デザ': 'DESIGN',
  'コンプリート': 'COMPLETE', 'コンペティツィオーネ': 'COMPETIZIONE', 'トレイル': 'TRAIL', 'オーバーランド': 'OVERLAND', 'ロンチ': 'LAUNCH', 'マグノ': 'MAGNO', 'マヌファクトゥア': 'MANUFAKTUR', 'マヌファク': 'MANUFAKTUR', 'マヌファ': 'MANUFAKTUR',
  'アニバーサリー': 'ANNIVERSARY', 'アニバサリ': 'ANNIVERSARY', 'アニバ': 'ANNIVERSARY', 'キネン': 'ANNIVERSARY', 'フリーダム': 'FREEDOM', 'ファッション': 'FASHION',
  'カンタンリミ': 'KANTAN LIMITED', 'ハイパ': 'HIGH PERFORMANCE', 'ハイP': 'HIGH PERFORMANCE ', 'エアロ': 'AERO', 'ホワイトアク': 'WHITE ACCENT',
  'サイド': 'SIDE', 'リフトアップ': 'LIFT-UP', 'チルト': 'TILT', 'シート': 'SEAT', 'スロープ': 'SLOPE', 'スロー': 'SLOPE ', 
  'ウェルキャブ': 'WELCAB', 'ターンアウト': 'TURN-OUT', 'ドライブ': 'DRIVE', 'カンタム': 'QUANTUM', 'ピュア': 'PURE', 'シグネチャー': 'SIGNATURE', 'シグネ': 'SIGNATURE',
  'ジュノ': 'JUNO', 'アリュール': 'ALLURE', 'アルファ': 'ALPHA', 'インフィニート': 'INFINITO', 'ボレロ': 'BOLERO', 'マックス': 'MAX', 'カレラ': 'CARRERA', 'タルガ': 'TARGA', 'ケイマン': 'CAYMAN', 'マカン': 'MACAN',
  'カントリーマン': 'COUNTRYMAN', 'プレイ': 'PLAY', 'コア': 'CORE', 'シャドー': 'SHADOW', 'シャド': 'SHADOW', 'グレースフル': 'GRACEFUL', 'グレスフル': 'GRACEFUL', 'イヤーズ': 'YEARS', 'アイサイト': 'EYESIGHT', 'アイサイ': 'EYESIGHT',
  'アンド': 'AND', 'ディスプレイ': 'DISPLAY', 'サンライダー': 'SUNRIDER', 'フリップ': 'FLIP', 'クラフト': 'CRAFT', 'クラフ': 'CRAFT', 'ブリックレーン': 'BRICK LANE', 'オール': 'ALL', 'アンテ': 'ANTE',
  'スーパーレッジェーラ': 'SUPERLEGGERA', 'ゴールデンアイズ': 'GOLDEN EYES', 'スペーシャス': 'SPACIOUS', 'スペーシャス ': 'SPACIOUS', 'スペーシャ': 'SPACIOUS', 'ビュー': 'VIEW', 'パノラマ': 'PANORAMA',
  // cut short by USS
  'Fスパフォ': 'F SPORT PERFORMANCE', 'レーシン': 'RACING', 'ブラク': 'BLACK', 'ハイウェイスタ': 'HIGHWAY STAR ', 'ハイパフォーマンス': 'HIGH PERFORMANCE', 'ツーリン': 'TOURING', 'ツーリ': 'TOURING',
  'デリマル': 'DELI MARU', 'バジョン': 'VERSION ', 'アドバンスト': 'ADVANCED', 'アドバ': 'ADVANCE', 'アド': 'ADVANCE', 'スポツ': 'SPORTS', 'マットブラ': 'MATTE BLACK ', 'ミリ': 'MILLION ',
  'アブソルート': 'ABSOLUTE', 'セーフ': 'SAFETY', 'セフテイ': 'SAFETY', 'サーキット': 'CIRCUIT', 'サキット': 'CIRCUIT', 'モド': 'MODE', 'モノトン': 'MONOTONE', 'クエロ': 'CUERO', 'エモー': 'EMOTION',
  'クロスオーバ': 'CROSSOVER', 'クロスタ': 'CROSSTAR', 'オバトレイル': 'OVERTRAIL', 'マスターピース': 'MASTERPIECE', 'ゴルト': 'GOLD', 'スパイダ': 'SPYDER', 'チューン': 'TUNE', 'パワ': 'POWER',
  'ベンチャ': 'VENTURE', 'ブリックレン': 'BRICK LANE', 'スマート': 'SMART', 'スマト': 'SMART', 'フレンチ': 'FRENCH', 'タッチ': 'TOUCH', 'アウト': 'OUT', 'カブリ': 'CABRIO', 'トレイルホーク': 'TRAILHAWK',
  'フクシ': 'WELFARE', 'シリーズ': 'SERIES', 'レカロ': 'RECARO', 'ラウ': 'LOUNGE', 'エグセ': 'EXECUTIVE', 'エグゼグ': 'EXECUTIVE', 'エクゼクティ': 'EXECUTIVE', 'エクゼ': 'EXECUTIVE',
  'ゼンカメラ': 'ALL-ROUND CAMERA', 'ゼンカメ': 'ALL-ROUND CAMERA', 'カメラ': 'CAMERA', 'ナビ': 'NAVI', 'アップグレ': 'UPGRADE', 'カイテキ': 'COMFORT', 'リベン': 'CONVENIENCE',
}
const KEYS = Object.keys(WORDS).sort((a, b) => b.length - a.length)
const JAPANESE = /[ぁ-ヿ㐀-鿿ｦ-ﾟ]/

export const hasJapanese = (s: unknown): boolean => JAPANESE.test(String(s ?? ''))

/** The same spelling whatever the source wrote: "GOLDⅢ", "Gold 3" and "GOLD III" are one name. */
export function gradeNorm(s: unknown): string {
  return String(s ?? '').normalize('NFKC').toUpperCase().replace(/\bIII\b|III$/g, '3').replace(/\bII\b|II$/g, '2').replace(/[^A-Z0-9.+]+/g, '')
}

/**
 * English for one Japanese grade name, or null when part of it is not in the word list.
 * `known` = the English grade names USS itself uses for this model: when one is the same name, its spelling is used.
 */
export function translateGrade(ja: unknown, known: string[] = []): string | null {
  if (!hasJapanese(ja)) return null
  // NFKC joins half-width katakana with its voicing marks; USS types the long vowel as a hyphen.
  // Two short forms only mean something next to a letter or number: "Hスタ" (Highway Star) and "4マ" (4MATIC).
  const s = String(ja).normalize('NFKC').replace(/([ァ-ヺー])-/g, '$1ー').replace(/・/g, ' ')
    .replace(/Hスタ(?!イ)/g, 'HIGHWAY STAR ').replace(/(\d)マ(?![ァ-ヺー])/g, '$1MATIC ')
    .replace(/AMGライ?(?![ァ-ヺー])/g, 'AMG LINE ').replace(/Rラ(イ(?!ン)|(?=プ))/g, 'R LINE ')
  const out: string[] = []
  let plain = ''
  const flush = () => { if (plain.trim()) out.push(plain.trim()); plain = '' }
  for (let i = 0; i < s.length;) {
    const key = KEYS.find((k) => s.startsWith(k, i))
    if (key) { flush(); out.push(WORDS[key]!.trim()); i += key.length; continue }
    if (JAPANESE.test(s[i]!)) return null
    plain += s[i]; i++
  }
  flush()
  const en = out.join(' ').replace(/\s+/g, ' ').replace(/\( /g, '(').replace(/ \)/g, ')').replace(/ ([+])/g, '$1').trim().toUpperCase()
  const want = gradeNorm(en)
  return known.find((k) => !hasJapanese(k) && gradeNorm(k) === want) || en
}
