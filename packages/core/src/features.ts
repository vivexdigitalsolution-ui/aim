// Car features: every feature of a car must be findable (JBL audio + GR body kit in a Vellfire, without opening sheets one by one).
// Two layers:
//   1. Claude reads the sheet and returns a list of features (FEATURE_SCHEMA), each with the printed words that show it. Whether a part is
//      original or not is NOT recorded: a sheet rarely says, and a wrong label is worse than none. Buyers only need to know the car has it.
//   2. normalizeFeatures() maps each one onto the catalog below so "JBL 14SP", "ＪＢＬ", "ジェービーエル" are all the key `jbl`.
//      textFeatures() is the free fallback: the same catalog matched on the sheet text with no AI.
// A feature the catalog does not know is kept as a free tag (key `x:<slug>`), so nothing Claude read is lost.

export type FeatureSource = 'factory' | 'dealer_option' | 'aftermarket' | 'unknown'
export interface Feature { key: string; label: string; group: string; source: FeatureSource; evidence?: string }
interface Def { key: string; label: string; group: string; re: RegExp; common?: boolean }

const D = (key: string, label: string, group: string, re: RegExp): Def => ({ key, label, group, re })
// common equipment a seller writes, often several in one phrase. `common`: a name alone never makes Claude's own tag be thrown away (see normalizeFeatures)
const C = (key: string, label: string, group: string, re: RegExp): Def => ({ key, label, group, re, common: true })
export const CATALOG: Def[] = [
  D('jbl', 'JBL audio', 'Audio', /\bJBL\b|ジェービーエル/i),
  D('mark_levinson', 'Mark Levinson', 'Audio', /MARK\s*LEVINSON|マークレビンソン/i),
  D('burmester', 'Burmester', 'Audio', /BURMESTER|ブルメスター/i),
  D('bose', 'Bose audio', 'Audio', /\bBOSE\b|ボーズ/i),
  D('bang_olufsen', 'Bang & Olufsen', 'Audio', /BANG\s*(&|AND)?\s*OLUFSEN|B\s*&\s*O\b/i),
  D('harman_kardon', 'Harman Kardon', 'Audio', /HARMAN\s*KARDON|ハーマンカードン/i),
  D('rear_entertainment', 'Rear entertainment', 'Audio', /REAR\s*(SEAT\s*)?(ENTERTAINMENT|MONITOR|DISPLAY)|フィ?リップ(ダウン|モニター)|後席(モニター|エンタ[ーテ])|リアモニター|(リア|リヤ)エンタ[ーテ]|R[\s-]?エンター|後席ディスプレイ/i),
  D('sunroof', 'Sunroof', 'Roof', /SUN\s*ROOF|MOON\s*ROOF|(?<![A-Z]\/)S\/R\b|サンルーフ|ムーンルーフ|(ガラス)?スライディングルーフ/i),
  D('panoramic_roof', 'Panoramic roof', 'Roof', /PANORAMIC\s*(SLIDING\s*)?(SUN\s*)?(ROOF|GLASS)|パノラ(マ|ミック)(ガラス)?(スライディング|サン)?ルーフ|GLASS\s*ROOF/i),
  D('gr_kit', 'GR body kit', 'Body kit', /\bGR\s*(AERO|KIT|BODY|PARTS|STYLE|BUMPER)|TRD\s*GR|GRパーツ|GRエアロ/i),
  D('gr_sport', 'GR Sport grade', 'Grade', /\bGR\s*SPORT\b|GRスポーツ/i),
  D('modellista', 'Modellista kit', 'Body kit', /MODELLISTA|モデリスタ/i),
  D('trd_kit', 'TRD kit', 'Body kit', /\bTRD\b(?!\s*GR)|ＴＲＤ/i),
  D('nismo_kit', 'NISMO parts', 'Body kit', /NISMO|ニスモ/i),
  D('mugen', 'Mugen parts', 'Body kit', /MUGEN|無限/i),
  D('amg_package', 'AMG package', 'Body kit', /AMG\s*(LINE|PACKAGE|SPORT)/i),
  D('m_sport', 'M Sport package', 'Body kit', /\bM[\s-]?SPORT\b|Mスポーツ/i),
  D('s_line', 'S line package', 'Body kit', /\bS[\s-]?LINE\b|Sライン/i),
  D('aero_kit', 'Aero kit (other)', 'Body kit', /AERO\s*(KIT|PARTS|BUMPER)|エアロ|(?<![A-Z.])F\.?S\.?R(?![A-Z])/i),
  D('leather', 'Leather seats', 'Interior', /LEATHER|本革|革シート|レザー(?!ライト)/i),
  D('alcantara', 'Alcantara', 'Interior', /ALCANTARA|アルカンターラ/i),
  D('heated_seats', 'Heated seats', 'Interior', /HEATED\s*SEAT|SEAT\s*HEATER|シート\s*[\/・&]?\s*ヒーター|シートH(?![A-Z])|(?<![A-Z])Sヒーター|(前席|運転席|助手席)ヒーター/i),
  D('ventilated_seats', 'Ventilated seats', 'Interior', /VENTILATED|COOLED\s*SEAT|ベンチレー(ション|ター|テッド)|シート(エアコン|クーラー)|ヒーター\s*[\/・&]\s*クーラー|エアー?シート/i),
  D('captain_seats', 'Captain seats', 'Interior', /CAPTAIN|キャプテンシート|エグゼクティブラウンジ/i),
  D('power_sliding_doors', 'Power sliding doors', 'Convenience', /POWER\s*SLID|ELECTRIC\s*SLID|(両側|左側|右側)?(電動|パワー|オート|自動|P)スライド|パワスラ|(?<![A-Z])PSD(?![A-Z])|(両側|左側|右側)PSD/i),
  D('power_tailgate', 'Power tailgate', 'Convenience', /POWER\s*(BACK|TAIL|LIFT)\s*(DOOR|GATE)|電動(バック|テール|リア|リヤ)(ゲート|ドア)|(パワー|オート)(バックドア|テールゲート|リフトゲート|リアゲート|リヤゲート|トランク)|(?<![A-Z])Pバックドア/i),
  D('surround_camera', '360° camera', 'Safety', /(360|SURROUND|AROUND\s*VIEW|PANORAMIC\s*VIEW)\s*(°|-?\s*DEGREES?)?\s*(CAMERA|MONITOR|VIEW)|360\s*(°|度)|360\s*(カメラ|ビュー|モニター)|サラウンド(ビュー|アイ)?(カメラ|モニター|ビュー)|全方位|全周囲(カメラ|モニター)|アラウンド(ビュー|モニター)|マルチアラウンド|マルチビュー(カメラ|モニター)|パノラ(ミック|マ)(ビュー|モニター)|(?<![A-Z])PVM(?![A-Z])/i),
  D('adaptive_cruise', 'Adaptive cruise control', 'Safety', /ADAPTIVE\s*CRUISE|ACC\b|(レーダー?|アクティブ|アダプティブ|インテリジェント)(クルーズ|クルコン)|追従(式|型)?(クルーズ|クルコン|機能)|車速追従|全車速/i),
  D('head_up_display', 'Head-up display', 'Safety', /HEAD[\s-]*UP|HUD(?![A-Z])|ヘッドアップ/i),
  D('safety_package', 'Safety package', 'Safety', /SAFETY\s*(SUPPORT|SENSE|SENCE|PACKAGE|PLUS|SYSTEM)|セーフティ|(?<![A-Z])TSS(?![A-Z])/i),
  D('4wd', '4WD / AWD', 'Drive', /\b4WD\b|\bAWD\b|四駆|4輪駆動|4MATIC|4マチック|QUATTRO|クワトロ|XDRIVE/i),
  D('air_suspension', 'Air suspension', 'Chassis', /AIR\s*SUS|AIR\s*SUSPENSION|エアサス/i),
  D('coilovers', 'Coilovers / lowered', 'Chassis', /COILOVER|COIL\s*OVER|LOWERED|車高調|ローダウン/i),
  D('aftermarket_wheels', 'Alloy wheels', 'Wheels', /AFTERMARKET\s*WHEEL|ALLOY\s*WHEELS?\s*\(?(NON|AFTER)|社外(アルミ|ホイール)|社外\s*\d+\s*(インチ|inch)/i),
  D('sport_exhaust', 'Sports exhaust', 'Exhaust', /AKRAPOVI[CČ]|アクラポ|FUJITSUBO|フジツボ|(SPORTS?|AFTERMARKET)\s*(EXHAUST|MUFFLER)|(社外|スポーツ)\s*(マフラー(?!カッター)|エキゾースト)|(HKS|BLITZ|TRD|MUGEN|無限|NISMO|ニスモ|SPOON|スプーン|MODELLISTA|モデリスタ)[^、,・\/\n]{0,15}(マフラー(?!カッター)|エキゾースト|EXHAUST|MUFFLER)/i),
  D('large_display', 'Large display / navi', 'Infotainment', /(?<![\d.])(9|1[0-4])(\.\d)?\s*(INCH|")\s*(DISPLAY|NAVI|MONITOR)|(?<![\d.])(9|1[0-4])(\.\d)?インチ(?!\s*(AW|アルミ|ホイール))/i),
  D('android_carplay', 'CarPlay / Android Auto', 'Infotainment', /CARPLAY|ANDROID\s*AUTO/i),
  C('display_audio', 'Display audio', 'Infotainment', /DISPLAY\s*AUDIO|ディスプレ[イー]オーディオ/i),
  C('digital_mirror', 'Digital rear-view mirror', 'Safety', /DIGITAL\s*(INNER|ROOM|REAR[\s-]*VIEW)?\s*MIRROR|CLEAR\s*SIGHT|(デジタル|スマート|インテリジェント)(インナー|ルーム)ミラー|デジタル(インナー|ミラー)|(?<![A-Z])Dインナー|クリアサイト/i),
  C('blind_spot', 'Blind spot monitor', 'Safety', /BLIND[\s-]*SPOT|(?<![A-Z])(BSM|BSW)(?![A-Z])|ブ(ライ|ラン)ンド?スポット|ブラインドスポット/i),
  C('back_camera', 'Back camera', 'Safety', /(BACK|REVERSE|REAR[\s-]*VIEW)[\s-]*(UP[\s-]*)?(CAMERA|MONITOR)|(バック|パック)(アイ|ガイド|ビュー)?(カメラ|モニター)|(リア|リヤ)(ビュー(カメラ|モニター)|カメラ)|(?<![A-Z])([BR]カメラ|Bモニター)/i),
  C('front_camera', 'Front camera', 'Safety', /FRONT\s*CAMERA|フロントカメラ/i),
  C('side_camera', 'Side camera', 'Safety', /SIDE\s*CAMERA|サイドカメラ/i),
  C('drive_recorder', 'Drive recorder', 'Safety', /DRIVE\s*RECORDER|DASH[\s-]*CAM|ドラレコ|ドライブレコーダー|(?<![A-Z])Dレコ(ーダー)?/i),
  C('pre_collision', 'Pre-collision braking', 'Safety', /PRE[\s-]*(COLLISION|CRASH)|衝突(被害)?(軽減|回避)|プリクラッシュ|(エマージェンシー|スマート|レーダー|シティ|自動|衝突)ブレーキ|ブレーキサポート|エマブレ|(?<![A-Z])(PCS|CMBS)(?![A-Z])/i),
  C('lane_assist', 'Lane keeping assist', 'Safety', /LANE\s*(KEEP|DEPARTURE|TRAC|ASSIST|CHANGE)|レーン(キープ|アシスト|トレーシング|ディパーチャー)|車線(逸脱|維持)|(?<![A-Z])(LKAS|LKA|LDA|LDW|LTA)(?![A-Z])/i),
  C('toyota_teammate', 'Toyota Teammate', 'Safety', /TEAM\s*MATE|チームメイト/i),
  C('advanced_park', 'Advanced Drive / Park', 'Safety', /ADVANCED\s*(DRIVE|PARK)|アドバンスト?ド?(ドライブ|パーク)/i),
  C('power_seats', 'Power seats', 'Interior', /POWER\s*SEATS?(?!\s*HEAT)|パワーシート|電動シート|(?<![A-Z])Pシート/i),
  C('ottoman', 'Ottoman seats', 'Interior', /OTTOMAN|オットマン/i),
  C('steering_heater', 'Heated steering wheel', 'Interior', /HEATED\s*STEERING|STEERING\s*(WHEEL\s*)?HEATER|(ステアリング|ステア|ハンドル)(ヒーター|H(?![A-Z]))/i),
  C('universal_step', 'Universal step', 'Convenience', /UNIVERSAL\s*(SIDE\s*)?STEP|ユニバーサル(サイド)?ステップ/i),
  C('smart_key', 'Smart key', 'Convenience', /SMART\s*(KEY|ENTRY)|スマートキー|スマートエントリー|インテリ(ジェント)?キー|コンフォートアクセス/i),
  C('wireless_charger', 'Wireless phone charger', 'Convenience', /WIRELESS\s*(PHONE\s*)?CHARG|(置く|おく)だけ充電|置型充電|ワイヤレス(充電|チャージ)/i),
  C('etc', 'ETC toll reader', 'Convenience', /(?<![A-Za-z])ETC(?![A-Za-z.])/),
  C('led_headlights', 'LED headlights', 'Exterior', /LED\s*HEAD\s*(LIGHT|LAMP)|LED\s*(オート)?\s*(H|ヘッド)\s*(ライト|ランプ)?(?!アップ)|LEDライト|3眼(式)?LED|(?<![A-Z])BI[\s-]?BEAM/i),
  C('honda_sensing', 'Honda Sensing', 'Safety', /HONDA\s*SENSING|ホンダ\s*センシング/i),
  C('propilot', 'ProPILOT', 'Safety', /PRO[\s-]?PILOT|プロパイロット/i),
  C('eyesight', 'EyeSight', 'Safety', /EYE\s*SIGHT|アイサイト/i),
  C('smart_assist', 'Smart Assist', 'Safety', /SMART\s*ASSIST|スマートアシスト|スマアシ/i),
  C('mi_pilot', 'MI-PILOT', 'Safety', /MI[\s-]?PILOT|マイパイロット/i),
  C('e_assist', 'e-Assist', 'Safety', /E[\s-]ASSIST|e-?アシスト/i),
  C('driving_assist', 'Driving assist package', 'Safety', /DRIVING\s*ASSIST|ドライビングアシスト/i),
  C('cruise_control', 'Cruise control', 'Safety', /CRUISE\s*CONTROL|(?<!レーダー|レーダ|アクティブ|アダプティブ|インテリジェント|追従)(クルーズコントロール|クルコン)|オートクルーズ/i),
  C('parking_sensors', 'Parking sensors', 'Safety', /PARKING\s*SENSOR|(パーキング|パーク|コーナー)(センサー|ソナー)|クリアランス(コーナー)?ソナー|(バック|リア|リヤ|前後)(ソナー|センサー)|(?<![A-Z])Pセンサー|パークディスタンス/i),
  C('parking_assist', 'Parking assist', 'Safety', /PARK(ING)?\s*ASSIST|(パーキング|パーク)アシスト/i),
  C('parking_brake_support', 'Parking support brake', 'Safety', /(?<![A-Z])PKSB(?![A-Z])|パーキングサポートブレーキ/i),
  C('rear_cross_traffic', 'Rear cross traffic alert', 'Safety', /(?<![A-Z])RCTA(?![A-Z])|CROSS\s*TRAFFIC|後方車両接近|クロストラフィック/i),
  C('auto_high_beam', 'Auto high beam', 'Safety', /AUTO(MATIC)?\s*HIGH\s*BEAM|オート(マチック|マティック)?ハイビーム|ハイビームアシスト|アダプティブ(ハイビーム|ドライビングビーム)|(?<![A-Z])(AHB|AHS)(?![A-Z])/i),
  C('auto_lights', 'Auto headlights', 'Convenience', /AUTO\s*(HEAD)?LIGHTS?|オート(H|ヘッド)?ライト/i),
  C('fog_lamps', 'Fog lamps', 'Exterior', /FOG\s*(LAMP|LIGHT)|フォー?グ/i),
  C('laser_lights', 'Laser headlights', 'Exterior', /LASER\s*(HEAD)?(LIGHT|LAMP)|レー?ザー(ヘッド)?ライト/i),
  C('sequential_turn', 'Sequential turn signals', 'Exterior', /SEQUENTIAL|シーケンシャル/i),
  C('multi_terrain_monitor', 'Multi-terrain monitor', 'Safety', /MULTI[\s-]*TERRAIN|マルチテレイン/i),
  C('push_start', 'Push start', 'Convenience', /PUSH[\s-]*(BUTTON\s*)?(ENGINE\s*)?START|(プッシュ|PUSH)(式)?(エンジン)?スタート|(?<![A-Z])Pスタート/i),
  C('engine_starter', 'Remote engine starter', 'Convenience', /ENGINE\s*STARTER|エンジンスターター|エンスタ(?!ート)/i),
  C('digital_key', 'Digital key', 'Convenience', /DIGITAL\s*KEY|デジタルキー/i),
  C('electric_parking_brake', 'Electric parking brake', 'Convenience', /ELECTRIC\s*PARKING|(電動|電子)(式)?(パーキング|サイドブレーキ)/i),
  C('brake_hold', 'Auto brake hold', 'Convenience', /BRAKE\s*HOLD|ブレーキホールド|オートホールド|(?<![A-Z])[AB]ホールド/i),
  C('idling_stop', 'Idling stop', 'Convenience', /IDL(E|ING)[\s-]*STOP|アイド(リング|ル)ストップ|(?<![A-Z])Aストップ/i),
  C('paddle_shift', 'Paddle shift', 'Convenience', /PADDLE\s*SHIFT|パドルシフト/i),
  C('aux_power', '100V power outlet', 'Convenience', /AC\s*100|(?<![\d])1500W|アクセサリーコンセント/i),
  C('cool_box', 'Cool box', 'Convenience', /COOL\s*BOX|クール(ボックス|BOX)/i),
  C('steering_switches', 'Steering wheel controls', 'Convenience', /STEERING\s*(SWITCH|REMOTE|CONTROLS?)|(ステアリング|ステア)(スイッチ|リモコン)|ステリモ|ステアリングS(?![A-Z])/i),
  C('heated_mirrors', 'Heated door mirrors', 'Convenience', /HEATED\s*(DOOR\s*)?MIRRORS?|ミラーヒーター/i),
  C('spare_tyre', 'Spare tyre', 'Exterior', /SPARE\s*TY?RE|REAR[\s-]*MOUNTED\s*TY?RE|(スペア|背面)タイヤ/i),
  C('road_sign_assist', 'Road sign assist', 'Safety', /ROAD\s*SIGN|ロードサインアシスト|(?<![A-Z])RSA(?![A-Z])/i),
  C('safe_exit', 'Safe exit assist', 'Safety', /SAFE\s*EXIT|安心降車/i),
  C('sos_call', 'SOS emergency call', 'Safety', /SOS(コール|\s*CALL)/i),
  C('digital_tv', 'Digital TV', 'Infotainment', /FULL[\s-]*SEG|フルセグ|地デジ/i),
  C('maker_navi', 'Maker navigation system', 'Infotainment', /(メーカー(オプション|OP)?)(DA)?(ナビ|ディスプレ)/i),
  C('alpine', 'Alpine navi / audio', 'Audio', /ALPINE(?!\s*(GR[AE]Y|WHITE))|アルパイン(?!グレー|ホワイト)|BIG[\s-]?X(?![A-Z])/i),
  C('kenwood', 'Kenwood navi / audio', 'Audio', /KENWOOD|ケンウッド/i),
  C('carrozzeria', 'Carrozzeria navi / audio', 'Audio', /CARROZZERIA|カロッツェリア/i),
  D('meridian', 'Meridian audio', 'Audio', /MERIDIAN|メリディアン/i),
  D('bowers_wilkins', 'Bowers & Wilkins', 'Audio', /BOWERS|(?<![A-Z])B\s*&\s*W(?![A-Z])|バウワース/i),
  D('dynaudio', 'Dynaudio', 'Audio', /DYNAUDIO|ディナウディオ/i),
  C('virtual_cockpit', 'Digital instrument cluster', 'Interior', /VIRTUAL\s*COCKPIT|バーチャルコックピット|デジタル(コックピット|メーター)/i),
  C('ambient_light', 'Ambient lighting', 'Interior', /AMBIENT|アンビエント/i),
  C('sport_seats', 'Sports seats', 'Interior', /SPORTS?\s*SEATS?|スポーツシート|RECARO|レカロ/i),
  C('seat_covers', 'Seat covers', 'Interior', /SEAT\s*COVER|シートカバー|CLAZZIO|クラッツィオ/i),
  C('wood_steering', 'Wood combination steering wheel', 'Interior', /WOOD[\s-]*(COMBI\w*\s*)?STEERING|ウッド(コンビ)?(ステアリング|ハンドル)/i),
  C('sunshade', 'Rear sunshades', 'Interior', /SUN\s*SHADE|サンシェード/i),
  C('floor_mats', 'Floor mats', 'Interior', /FLOOR\s*MAT|フロアマット|純正マット|ジュータン/i),
  C('door_visors', 'Door visors', 'Exterior', /(DOOR|SIDE)\s*VISORS?|(ドア|サイド)バイザー/i),
  C('privacy_glass', 'Privacy glass', 'Exterior', /PRIVACY\s*GLASS|プライバシーガラス/i),
  C('roof_rails', 'Roof rails / rack', 'Exterior', /ROOF\s*(RAIL|RACK|CARRIER)|ルーフ(レール|ラック|キャリア)/i),
  C('rear_spoiler', 'Rear spoiler', 'Body kit', /(REAR|TRUNK)\s*SPOILER|(リア|リヤ|トランク)(ウイング|スポ(?!ーツ))|(?<![A-Z])Rスポ(?!ーツ)/i),
  C('side_steps', 'Side steps', 'Exterior', /SIDE\s*STEPS?|(?<!ユニバーサル)(サイドステップ|オートステップ(?!レス))/i),
  C('over_fenders', 'Over fenders', 'Body kit', /OVER\s*FENDER|オーバーフェンダー/i),
  C('lift_kit', 'Lift-up suspension', 'Chassis', /LIFT[\s-]*(UP|KIT)|リフトアップ|サスキット/i),
  C('offroad_tyres', 'Off-road tyres', 'Wheels', /OPEN\s*COUNTRY|オープンカントリー|(MUD|ALL[\s-]*TERRAIN)\s*TY?RES?|マッドタイヤ|ホワイトレター/i),
  C('brake_calipers', 'Upgraded brake calipers', 'Chassis', /CALIPER|BREMBO|キャリパー|ブレンボ/i),
  C('diff_lock', 'Differential lock', 'Drive', /DIFF(ERENTIAL)?\s*LOCK|デフロック/i),
  C('hill_descent', 'Downhill assist', 'Drive', /(HILL\s*DESCENT|DOWNHILL\s*ASSIST)|ヒルディセント|ダウンヒルアシスト/i),
  C('cold_climate', 'Cold climate package', 'Convenience', /COLD[\s-]*(CLIMATE|REGION)|寒冷地|コールドクライメート|ワイパーデアイ[サザ]ー|ガラス熱線/i),
  C('connected', 'Connected services', 'Infotainment', /T[\s-]CONNECT|SUZUKI\s*CONNECT|スズキコネクト|ITS\s*(CONNECT|コネクト)/i),
  C('sport_chrono', 'Sport Chrono package', 'Chassis', /SPORT\s*CHRONO|スポーツクロノ/i),
  C('one_owner', 'One owner', 'History', /ONE[\s-]OWNER|(ワン|(?<!\d)1)オーナー/i),
  C('non_smoker', 'Non-smoker car', 'History', /NON[\s-]*SMOK|禁煙車/i),
  // wheel sizes: "純正18インチAW", "20インチアルミホイール", "19AW", and with the design named between: "21インチ5ツインスポークAW"
  ...[15, 16, 17, 18, 19, 20, 21, 22, 23].map((n) => C('wheels_' + n, n + '-inch alloy wheels', 'Wheels', new RegExp('(?<![\\d.])' + n + '(?:\\s*(インチ|型|-?\\s*INCH(ES)?)?\\s*(純正)?\\s*(AW(?![A-Z])|アルミ(?!ペダル)|ALLOY)|\\s*インチ(?:(?!ナビ|モニタ|ディスプレ|画面|タブレット)[^\\s・/、,&+☆★◎●■|()【】]){1,18}?(AW(?![A-Z])|アルミ(?!ペダル)))', 'i'))),
  // Mercedes special-order options, and the make of the leather
  D('manufaktur_paint', 'MANUFAKTUR special paint', 'Exterior', /MANUFAKTUR(?!.{0,6}(プログラム|PROGRAM|インテリア|INTERIOR)).{0,16}(マグノ|MAGNO|ペイント|PAINT|カラー|COLOU?R|ブルー|ブラック|ホワイト|グレー|レッド|グリーン|シルバー|ブラウン|イエロー|オレンジ)/i),
  D('manufaktur_program', 'MANUFAKTUR Programme Plus', 'Grade', /MANUFAKTUR.{0,6}(プログラム|PROGRAM)/i),
  D('manufaktur_interior', 'MANUFAKTUR Interior Plus', 'Interior', /MANUFAKTUR.{0,6}(インテリア|INTERIOR)/i),
  D('amg_carbon_exterior', 'AMG carbon exterior package', 'Body kit', /AMG\s*(カーボン\s*エクステリア|CARBON\s*EXTERIOR)/i),
  C('nappa_leather', 'Nappa leather', 'Interior', /NAPPA|ナッパ/i),
  C('diamond_stitch', 'Diamond-stitched seats', 'Interior', /DIAMOND[\s-]*STITCH|ダイヤモンドステッチ/i),
]

// INTERIOR COLOUR: never found in words (the pattern matches nothing). It comes from the USS cabin photo, or for ASNET from what the sheet writes.
export const SEAT_COLOURS = ['Black', 'Grey', 'White', 'Beige', 'Brown', 'Red', 'Blue', 'Orange', 'Yellow', 'Green'] as const
const NEVER = /(?!)/
CATALOG.push(D('int_two_tone', 'Two-tone interior', 'Interior colour', NEVER), ...SEAT_COLOURS.map((c) => D('int_' + c.toLowerCase(), c + ' interior', 'Interior colour', NEVER)))

/** One colour is recorded as one colour, two as two tone ("Black / Red"). Nothing, or more than two, cannot be told: null. */
export function interiorColour(colours: (string | null | undefined)[] | null | undefined): { value: string; feature: Feature } | null {
  const got = [...new Set((colours || []).map((c) => SEAT_COLOURS.find((k) => k.toLowerCase() === String(c || '').trim().toLowerCase())).filter(Boolean) as string[])]
  if (!got.length || got.length > 2) return null
  const value = got.join(' / ')
  const feature: Feature = got.length === 2
    ? { key: 'int_two_tone', label: 'Two-tone interior: ' + value, group: 'Interior colour', source: 'unknown', evidence: value }
    : { key: 'int_' + got[0]!.toLowerCase(), label: got[0] + ' interior', group: 'Interior colour', source: 'unknown', evidence: value }
  return { value, feature }
}

export const FEATURE_SCHEMA = {
  type: 'object', additionalProperties: false, required: ['features'],
  properties: {
    features: {
      type: 'array',
      description: 'Every notable feature, option, package, modification or equipment item shown on the sheet or in the text. One item per feature. Nothing that is not shown.',
      items: {
        type: 'object', additionalProperties: false, required: ['name', 'evidence'],
        properties: {
          name: { type: 'string', description: 'the feature in English, short, naming what the printed words show (e.g. "JBL 14 speaker audio", "GR aero kit", "sunroof"). Never the words aftermarket, genuine or original' },
          evidence: { type: 'string', description: 'the exact words from the sheet or text (Japanese or English) that show it, max 12 words' },
        },
      },
    },
  },
} as const

export const FEATURE_SYSTEM = `You list the features of ONE used Japanese car from its auction sheet and listing text, so a buyer can search for them (for example an audio brand, a body kit, a sunroof).
Rules:
- Only features that are shown on the sheet or in the text. If it is not printed there, the car does not have it: never add a feature because the model "usually has it", and never guess an audio or kit brand that is not printed. A feature without its printed words (evidence) is discarded.
- Do not say or judge whether a part is original, a maker option or aftermarket. Only say what the car has.
- The name must be the same thing the evidence words name. A brand name does not tell what the part is: "HKS" before a suspension word is suspension, not an exhaust; a camber arm is not a spoiler. If you are not sure what the printed words name, leave the feature out.
- Only this car: use only what is written on its auction sheet and its listing text. Never list a feature because of how the car looks in a photo.
- Keep the evidence words exactly as printed. English names only. Do not mention any company, auction house or website name.`

const slug = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '').slice(0, 40)

/** Takes out claims about whether a part is original: "Aftermarket 19-inch wheels" -> "19-inch wheels". */
export function plainText(text: string): string {
  const out = String(text || '').replace(/\(?\b(after[\s-]?market|non[\s-]?(genuine|original|factory|oem)|dealer[\s-]?(fitted|installed|option(al)?))\b\)?[ \t-]*/gi, '').replace(/[ \t]{2,}/g, ' ').replace(/[ \t]+([,.;:)])/g, '$1').trim()
  return out && out !== text ? out.charAt(0).toUpperCase() + out.slice(1) : out
}

// A feature outside the catalog keeps Claude's own name. For the parts that were seen named wrongly, the printed words must name that part too.
const PARTS: [RegExp, RegExp][] = [
  [/spoiler|\bwing\b/i, /SPOILER|WING|スポイラ|(リア|リヤ|フロント|ルーフ|トランク)スポ(?!ーツ)|ウイング|ウィング|エアロ/i],
  [/exhaust|muffler/i, /EXHAUST|MUFFLER|マフラー|エキゾースト/i],
  // "20AW" is how a sheet writes 20-inch alloy wheels; "wheel drive" and a steering wheel are not road wheels
  [/(?<!steering )\bwheels?\b(?![ -]?drive)/i, /WHEEL|TIRE|TYRE|(?<![A-Z])AW(?![A-Z])|アルミ|ホイー?ル|タイヤ|スペア|インチ|INCH|RAYS|レイズ|ENKEI|エンケイ|BBS|WORK|WEDS|TE37|RPF/i],
  [/camera/i, /CAMERA|カメラ|モニター|VIEW|ビュー|ドラレコ|レコーダー/i],
]
/** Do the printed words name the same kind of part as the feature's name? */
export const namesSamePart = (name: string, evidence: string): boolean =>
  PARTS.every(([part, proof]) => !part.test(name) || proof.test(String(evidence || '').normalize('NFKC')))

const PHRASE_PARTS = /[・\/、,&+☆★◆◇●■□|]|\s{1,}/
const BASIC_WORDS = /\b(navi(gation)?|tv|television|air[\s-]?con(dition(er|ing))?|a\/?c|power (steering|windows?)|alloy wheels?|air ?bags?|abs|sun ?roof|leather)\b/i

// written words that name nothing a buyer can use: a bare option code ("Y68T"), or one part with nothing said about it ("フェンダー",
// "マフラーC"). No tag and no dictionary word comes from them.
const BARE_CODE = /^(?=.*\d)(?=.*[A-Z])[A-Z0-9\-]+$/
const LONE_PART = /^(純正|社外)?(フロント|リア|リヤ)?(フェンダー|マフラー ?(C|カッター)?|グリル|バンパー|ドア|ミラー|ホイー?ル|シート|ルーフ|ハンドル|ステップ|ライト|ランプ|ガーニッシュ|モール|パネル|カバー)$/
// sent or handed over later: not on the car
const SENT_LATER = /後送|後日|別送/
export const namesNothing = (evidence: string | null | undefined): boolean => { const w = wordKey(evidence); return BARE_CODE.test(w) || LONE_PART.test(w) }

/** Takes out the free tags whose words the sheet only writes together with "sent later" ("スペアキー 後送"). */
export function dropSentLater(features: Feature[], writtenLines: (string | null | undefined)[] | null | undefined): Feature[] {
  const pieces = (writtenLines || []).flatMap((l) => String(l || '').normalize('NFKC').split(/[☆★◆◇●■□◎。、,\n]+/)).map((p) => wordKey(p))
  return features.filter((f) => {
    if (!f.key.startsWith('x:')) return true
    const word = wordKey(f.evidence), at = word ? pieces.filter((p) => p.includes(word)) : []
    return !at.length || !at.every((p) => SENT_LATER.test(p))
  })
}

/** Map Claude's list onto the catalog. A catalog match on the name or the evidence gives the catalog key; anything else is kept as a free tag. */
export function normalizeFeatures(list: { name: string; source?: FeatureSource; evidence?: string }[]): Feature[] {
  const out = new Map<string, Feature>()
  for (const f of list || []) {
    // The sheet is the truth: a feature counts only when the words printed on the sheet (the evidence) show it. A name with no printed proof is dropped.
    const ev = String(f.evidence || '').normalize('NFKC').trim(), source: FeatureSource = 'unknown'      // origin is not recorded
    const name = plainText(f.name || '')
    const hits = CATALOG.filter((d) => d.re.test(ev))
    if (!hits.length && (!ev || CATALOG.some((d) => !d.common && d.re.test(String(f.name || '').normalize('NFKC'))))) continue      // no proof, or it names a known feature the printed words do not show (a JBL guess)
    if (hits.length) {
      hits.forEach((h) => { if (!out.has(h.key)) out.set(h.key, { key: h.key, label: h.label, group: h.group, source, evidence: f.evidence }) })
      // the phrase may hold something more than the dictionary knows: kept when a part of it is unknown and the name is none of the known or basic things
      const parts = ev.split(PHRASE_PARTS).map((x) => x.trim()).filter((x) => x.length > 1)
      const named = String(f.name || '').normalize('NFKC')
      if (name && slug(name) && parts.length > 1 && parts.some((x) => !CATALOG.some((d) => d.re.test(x))) && !CATALOG.some((d) => d.re.test(named) || named.toLowerCase().includes(d.label.toLowerCase())) && !BASIC_WORDS.test(named) && !namesNothing(ev) && !SENT_LATER.test(ev) && namesSamePart(name, ev)) {
        const k = 'x:' + slug(name); if (!out.has(k)) out.set(k, { key: k, label: name, group: 'Other', source, evidence: f.evidence })
      }
    } else if (name && slug(name) && !namesNothing(ev) && !SENT_LATER.test(ev) && namesSamePart(name, ev)) { const k = 'x:' + slug(name); if (!out.has(k)) out.set(k, { key: k, label: name, group: 'Other', source, evidence: f.evidence }) }
  }
  return [...out.values()]
}

// a written part that says something is missing, broken or damaged names no feature
const NOT_FITTED = /欠品|欠損|なし|無し|ナシ|不良|故障|不可|不灯|キズ|傷|汚れ|ヨゴレ|割れ|ワレ|劣化|取外|取り外|後日|別送/

/** The features named in the lines the sheet reading copied word for word (selling points, notes, grade box). The code finds them itself,
 *  so one that the reading forgot to list, or wrote together with others in one phrase, is not lost. The evidence is the written part. */
export function writtenFeatures(lines: (string | null | undefined)[] | null | undefined): Feature[] {
  const out = new Map<string, Feature>()
  // a sheet may break a word over two printed lines: each line is read, then each pair of neighbours put together
  const all = (lines || []).map((l) => String(l || ''))
  for (const line of [...all, ...all.slice(1).map((next, i) => all[i] + next)]) {
    for (const part of String(line || '').normalize('NFKC').split(/[☆★◆◇●■□!。、,\n|]+/)) {
      if (!part.trim() || NOT_FITTED.test(part)) continue
      for (const d of CATALOG) if (!out.has(d.key) && d.re.test(part)) out.set(d.key, { key: d.key, label: d.label, group: d.group, source: 'unknown', evidence: part.trim().slice(0, 100) })
    }
  }
  if (out.has('adaptive_cruise')) out.delete('cruise_control')
  return [...out.values()]
}

// ── THE DICTIONARY GROWS: a written feature the catalog does not know, listed by a sheet reading, is shown on its car and saved with its
// printed words (table feature_dictionary). From then on the code finds those words itself on every car, always under the same name.
// No waiting for a second car (agreed 1 Dec 2026, "direct add it"). A wrong entry, e.g. from a word copied wrongly, is switched off or
// renamed by staff in the table. ──
export interface LearnedWord { word: string; key: string; label: string; grp?: string | null; active?: boolean | null }

const EDGES = /^[\s☆★◆◇●○◎■□▲△▼▽※・!\-.~*#:]+|[\s☆★◆◇●○◎■□▲△▼▽※・!\-.~*#:。、]+$/g
/** printed words as the dictionary keeps them */
export const wordKey = (s: string | null | undefined): string => String(s || '').normalize('NFKC').replace(EDGES, '').replace(/\s+/g, ' ').toUpperCase()
// papers, history, condition: written on sheets, but nothing fitted to the car
const NOT_A_FEATURE = /保証|取説|説明書|手帳|記録|リサイクル|車検|出品|買取|下取|オークション|初度|走行|距離|修復|書類|名義|抹消|登録|整備|点検|納車|現車|詳細|参照|別途|スペアキー|キー後|オーディオレス|レス穴|外品|NOT STATED|UNKNOWN|AUDIO ?(DELETE|LESS)|シミ|スレ|凹|ヘコ|焼け|ハゲ|錆|サビ|腐|穴|臭|タバコ|ペット|交換|修理|必要|注意|WARRANTY|MANUAL|AUCTION|LISTING|CIRCLED|MARKED/i
// basic equipment: the listing's own equipment line shows it
const BASIC_PRINTED = /^(純正)?(ナビ(ゲーション)?|NAVI|TV|テレビ|エアコン|AAC|AC|WAC|PS|PW|AW|SR|アルミ(ホイー?ル)?|エア(バッグ|B)|ABS|キーレス|革|カワ|パワステ|パワーウインドウ?|冷房|CD|DVD|オーディオ|ラジオ|グレード|セールスポイント|装備|純正?(AW|アルミ(ホイー?ル)?)|TRC|VSC|VDC|VSA|ASC|ESC|LED|W?SRS|[0-9]SRS|IAT|FAT|CVT|AT|MT|ハイブリッド|ターボ)$/
const SEVERAL = /[・\/、,&+☆★◆◇●■□|【】\[\]\n]/

/** The printed words worth keeping for a feature the catalog does not know, and what it is. null: not to be learned. */
export function learnableWord(evidence: string | null | undefined, label: string | null | undefined): LearnedWord | null {
  const word = wordKey(evidence), name = plainText(String(label || '')).trim()
  // one thing only, short, with letters in it
  if (word.length < 3 || word.length > 30 || SEVERAL.test(word) || !/[A-Zぁ-んァ-ヶ一-龠]/.test(word)) return null
  if (!name || name.length > 60 || !slug(name) || BASIC_PRINTED.test(word) || BASIC_WORDS.test(name) || NOT_FITTED.test(word) || NOT_A_FEATURE.test(word) || NOT_A_FEATURE.test(name)) return null
  if (namesNothing(word) || CATALOG.some((d) => d.re.test(word)) || !namesSamePart(name, word)) return null
  const named = CATALOG.filter((d) => d.re.test(name) || d.label.toLowerCase() === name.toLowerCase())
  // a brand or kit the printed words do not show is never learned; another spelling of common equipment teaches the catalog's own key
  if (named.some((d) => !d.common)) return null
  const as = named[0]
  return as ? { word, key: as.key, label: as.label, grp: as.group } : { word, key: 'x:' + slug(name), label: name, grp: 'Other' }
}

/** the written lines in the pieces a dictionary word is looked for in */
function writtenParts(lines: (string | null | undefined)[] | null | undefined): { part: string; raw: string }[] {
  const out: { part: string; raw: string }[] = []
  for (const line of lines || []) {
    const text = String(line || '').normalize('NFKC')
    for (const raw of [...text.split(/[☆★◆◇●■□!。、,\n|・\/【】()]+/), ...text.split(/[☆★◆◇●■□!。、,\n|・\/【】()\s]+/)]) {
      const part = wordKey(raw)
      if (part && !NOT_FITTED.test(part)) out.push({ part, raw: raw.trim() })
    }
  }
  return out
}
// short words must be the whole piece: "ルーフ" must not be found inside "サンルーフ"
const holds = (part: string, word: string) => part === word || (word.length >= 6 && part.includes(word))

/** The new words of one car: listed by the reading, really in the copied written lines, and not in the dictionary yet (kept or switched off). */
export function learnWords(features: Feature[], writtenLines: (string | null | undefined)[] | null | undefined, dictionary: LearnedWord[]): LearnedWord[] {
  const printed = wordKey((writtenLines || []).join('\n')), known = new Set(dictionary.map((d) => d.word)), out = new Map<string, LearnedWord>()
  for (const f of features) {
    if (!f.key.startsWith('x:')) continue
    const w = learnableWord(f.evidence, f.label)
    if (w && !known.has(w.word) && printed.includes(w.word)) out.set(w.word, w)
  }
  return [...out.values()]
}

/** A car's features with the dictionary: its words are found in the written lines, under the dictionary's name. A word switched off
 *  (active = false) is not a feature. */
export function applyDictionary(features: Feature[], writtenLines: (string | null | undefined)[] | null | undefined, dictionary: LearnedWord[]): Feature[] {
  const byWord = new Map(dictionary.map((d) => [d.word, d])), out = new Map<string, Feature>()
  const as = (d: LearnedWord, evidence: string): Feature => ({ key: d.key, label: d.label, group: d.grp || 'Other', source: 'unknown', evidence })
  for (const f of features) {
    const d = f.key.startsWith('x:') ? byWord.get(wordKey(f.evidence)) : undefined
    if (d && d.active === false) continue
    const g = d ? as(d, f.evidence || '') : f
    if (!out.has(g.key)) out.set(g.key, g)
  }
  const active = dictionary.filter((d) => d.active !== false)
  for (const { part, raw } of writtenParts(writtenLines)) for (const d of active) if (!out.has(d.key) && holds(part, d.word)) out.set(d.key, as(d, raw.slice(0, 100)))
  return [...out.values()]
}

/** Takes the parts of a short buyer text that name a feature which is not shown (a name not confirmed yet). */
export function dropNamed(text: string, names: string[]): string {
  const key = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim()
  const bad = names.map(key).filter((n) => n.length > 2)
  const has = (s: string) => bad.some((n) => (' ' + key(s) + ' ').includes(' ' + n + ' '))
  if (!bad.length) return String(text || '')
  return String(text || '').split('\n').map((line) => (has(line) ? line.split(/\s*[,;]\s*/).filter((s) => !has(s)).join(', ') : line)).filter((l) => l.trim()).join('\n')
}

/** The free fallback: catalog keys found in plain text (no AI). */
export function textFeatures(...texts: (string | null | undefined)[]): string[] {
  const hay = texts.filter(Boolean).join(' \n ')
  return CATALOG.filter((d) => d.re.test(hay)).map((d) => d.key)
}

// BASIC EQUIPMENT comes from the listing page (the "equipment" line), never from reading the sheet: the sheet's printed checkbox grid
// was misread (an unmarked "sunroof" reported, circled leather missed). Decided 30 Nov 2026.
const PAGE_SUNROOF = /(?<![A-Z])SR(?![A-Z])|(SUN|MOON)\s*ROOF|サンルーフ|ムーンルーフ/i
const PAGE_LEATHER = /LEATHER|レザー|革/i
/** a free tag that is only a basic item (the equipment line shows these): "Navigation system", "TV tuner", "alloy wheels". Anything more
 *  ("14-inch alloy wheels", "memory navigation") is an extra and stays. */
const BASIC_TAG = /^(air[\s-]?condition(er|ing)?|a\/?c|aac|power steering|ps|power windows?|pw|(alloy|alumini?um) wheels?|aw|sun ?roof|moon ?roof|sr|leather( seats?)?|(car )?navi(gation)?( system)?|tv( tuner)?|television|((driver'?s?|passenger|side|curtain) )?air ?bags?|abs|keyless( entry)?)$/i

export function pageEquipment(equipment: string | null | undefined): { sunroof: boolean; leather: boolean } {
  const t = String(equipment || '').normalize('NFKC')
  return { sunroof: PAGE_SUNROOF.test(t), leather: PAGE_LEATHER.test(t) }
}

/** The features of a car, with sunroof and leather exactly as the listing's equipment says, and no other basic item from the reading.
 *  Extras written by the seller stay. A sunroof or leather the listing does not list is removed. */
export function applyPageEquipment(features: Feature[], equipment: string | null | undefined): Feature[] {
  const has = pageEquipment(equipment)
  const out = features.filter((f) => f.key !== 'sunroof' && f.key !== 'leather' && !(f.key === 'panoramic_roof' && !has.sunroof) && !(f.key === 'nappa_leather' && !has.leather) && !(f.key.startsWith('x:') && BASIC_TAG.test(f.label.trim())))
  for (const key of ['sunroof', 'leather'] as const) {
    const d = CATALOG.find((c) => c.key === key)!
    if (has[key]) out.push({ key, label: d.label, group: d.group, source: 'unknown', evidence: 'text match' })
  }
  return out
}

/** Takes the parts of a short buyer text that speak of a sunroof or leather the listing does not list (or of what is not marked). */
export function dropUnlisted(text: string, equipment: string | null | undefined): string {
  const has = pageEquipment(equipment)
  const bad = (s: string) => /not (marked|circled|ticked)/i.test(s) || (!has.sunroof && /(sun|moon)[\s-]*roof/i.test(s)) || (!has.leather && /leather/i.test(s))
  return String(text || '').split('\n').map((line) => (bad(line) ? line.split(/\s*[,;\/]\s*/).filter((s) => !bad(s)).join(', ') : line)).filter((l) => l.trim()).join('\n')
}

/** Does a car (its feature keys) have ALL the wanted features? `aftermarket` can be excluded or required per search. */
export function hasAllFeatures(have: Feature[], wanted: string[], opts: { sources?: FeatureSource[] } = {}): boolean {
  return wanted.every((k) => have.some((f) => f.key === k && (!opts.sources || opts.sources.includes(f.source))))
}

/** Search a list of cars by features (all wanted must be present) and rank by how many extra catalog features they carry. */
export function searchByFeatures<T extends { features: Feature[] }>(cars: T[], wanted: string[], opts: { sources?: FeatureSource[] } = {}): T[] {
  return cars.filter((c) => hasAllFeatures(c.features, wanted, opts)).sort((a, b) => b.features.length - a.features.length)
}

export const featureLabel = (key: string): string => CATALOG.find((d) => d.key === key)?.label || key.replace(/^x:/, '').replace(/_/g, ' ')
