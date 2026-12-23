// ===== СЦЕНА: здесь меняют времена, камеру, свет и надписи =====
export const FPS = 30, DLINA = 12; // секунды
const VREMYA = 'rassvet'; // 'rassvet' солнце встаёт из моря, 'den' ровный дневной свет, 'zakat' солнце садится за островом
const ZIMA = false;       // true: снег на острове и на деревьях
const cl = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), ss = (a, b, x) => { const t = cl((x - a) / (b - a)); return t * t * (3 - 2 * t); }, mix = (a, b, t) => a + (b - a) * t;
// плавная кривая через ключи: [[секунда, [x,y,z]], …]
function krivaya(K, t) { if (t <= K[0][0]) return K[0][1]; if (t >= K.at(-1)[0]) return K.at(-1)[1]; let i = 0; while (t >= K[i + 1][0]) i++;
  const m = j => j === 0 || j === K.length - 1 ? K[j][1].map(() => 0) : K[j][1].map((v, c) => { const h0 = K[j][0] - K[j - 1][0], h1 = K[j + 1][0] - K[j][0]; return ((v - K[j - 1][1][c]) / h0 * h1 + (K[j + 1][1][c] - v) / h1 * h0) / (h0 + h1); });
  const h = K[i + 1][0] - K[i][0], s = (t - K[i][0]) / h, s2 = s * s, s3 = s2 * s, a = m(i), b = m(i + 1); return K[i][1].map((v, c) => v * (2 * s3 - 3 * s2 + 1) + a[c] * h * (s3 - 2 * s2 + s) + K[i + 1][1][c] * (3 * s2 - 2 * s3) + b[c] * h * (s3 - s2)); }
const KAMERA = [[0, [150, 1.6, 190]], [2.5, [112, 1.9, 160]], [5, [66, 4.2, 132]], [8, [34, 10, 112]], [12, [-6, 25, 124]]];
const VZGLYAD = [[0, [58, 7, 100]], [2.5, [34, 8, 60]], [5, [8, 14, 10]], [8, [2, 14, 0]], [12, [2, 12, -6]]];
// высота и азимут солнца в градусах. Азимут от взгляда камеры: 0 солнце впереди, 90 слева, 180 за спиной
const SVET = { rassvet: t => ({ vysota: mix(1.2, 27, ss(.2, 6, t) ** .9), azimut: mix(66, 104, ss(0, 7, t)) }), den: t => ({ vysota: mix(30, 34, t / DLINA), azimut: mix(96, 112, t / DLINA) }), zakat: t => ({ vysota: mix(22, 4.5, ss(2, 11.5, t)), azimut: mix(104, 64, ss(0, 11, t)) }) };
export function sostoyanie(t) { return {
  pos: krivaya(KAMERA, t), look: krivaya(VZGLYAD, t), fov: mix(46, 40, ss(5, 12, t)),
  solnce: SVET[VREMYA](t), zima: ZIMA,
  podem: t - 1.9,          // секунды от старта подъёма гор
  rost: t - 5.4,           // секунды от старта леса
  sneg: ZIMA ? 1 : ss(5, 6.6, t), vyderzhka: VREMYA === 'zakat' ? mix(.95, 1.45, ss(6, 11.5, t)) : mix(1.0, .92, ss(0, 5, t)), zatemnenie: ss(.5, 0, t) + ss(DLINA - .5, DLINA, t) }; }
export const NADPISI = [[.6, 'Зажигаю солнце'], [1.5, 'Наливаю океан'], [2.4, 'Поднимаю горы'], [5.4, 'Сажаю лес'], [8.6, 'Мир готов']];
export function nadpisi(c, W, H, t) { // рисуется поверх кадра обычным canvas
  let k = -1; NADPISI.forEach((n, i) => { if (t >= n[0]) k = i; }); if (k < 0) return; const u = H / 1080, f = ss(DLINA - 1.2, DLINA - .7, t); c.save(); c.font = `500 ${46 * u}px "JetBrains Mono", Menlo, Consolas, monospace`; c.shadowColor = 'rgba(0,0,0,.55)'; c.shadowBlur = 18 * u;
  for (let i = Math.max(0, k - 1); i <= k; i++) { const sl = ss(0, .28, t - NADPISI[k][0]), nazad = k - i - (1 - sl) * (k > 0 ? 1 : 0), y = (990 - 66 * nazad) * u, last = i === NADPISI.length - 1; c.globalAlpha = (i === k ? sl : 1 - .45 * sl) * (1 - f); c.strokeStyle = '#fa8557'; c.lineWidth = 5 * u; c.lineCap = 'round'; const x = 104 * u, yy = y - 16 * u; c.beginPath();
    if (i < k || last) { c.moveTo(x - 14 * u, yy); c.lineTo(x - 4 * u, yy + 11 * u); c.lineTo(x + 16 * u, yy - 13 * u); } else for (let q = 0; q < 6; q++) { const a = t * 2.2 + q * Math.PI / 6, r = (15 + 3 * Math.sin(t * 9)) * u; c.moveTo(x - Math.cos(a) * r, yy - Math.sin(a) * r); c.lineTo(x + Math.cos(a) * r, yy + Math.sin(a) * r); } c.stroke(); c.fillStyle = '#fff'; c.fillText(NADPISI[i][1], 148 * u, y); } c.restore(); }
