// Остров без внешних данных: тектонический подъём + речная эрозия + капли. Возвращает Float32Array M×M (высота в условных метрах).
export const DOM = 200; // сторона карты
const hs = x => { x = Math.imul(x ^ x >>> 16, 0x7feb352d); x = Math.imul(x ^ x >>> 15, 0x846ca68b); return (x ^ x >>> 16) >>> 0; };
const h2 = (x, y, s) => (hs(Math.imul(x, 73856093) ^ Math.imul(y, 19349663) ^ Math.imul(s, 83492791)) & 0xffffff) / 16777215;
const sst = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };
function vn(x, y, s) { const xi = Math.floor(x), yi = Math.floor(y), fx = x - xi, fy = y - yi, u = fx * fx * fx * (fx * (fx * 6 - 15) + 10), v = fy * fy * fy * (fy * (fy * 6 - 15) + 10);
  const g = (a, b) => { const an = h2(xi + a, yi + b, s) * 6.2831853; return Math.cos(an) * (fx - a) + Math.sin(an) * (fy - b); };
  return ((g(0, 0) * (1 - u) + g(1, 0) * u) * (1 - v) + (g(0, 1) * (1 - u) + g(1, 1) * u) * v) * 1.5; }
function fbm(x, y, o, s) { let a = .5, r = 0; for (let i = 0; i < o; i++) { r += a * vn(x, y, s + i); x = x * 2.03 + 13.1; y = y * 2.01 + 7.7; a *= .5; } return r; }
function ridged(x, y, o, s) { let a = .5, r = 0, w = 1; for (let i = 0; i < o; i++) { let n = 1 - Math.abs(vn(x, y, s + i)); n *= n * w; w = Math.min(1, n); r += a * n; x = x * 2.03 + 3.1; y = y * 2.01 + 5.7; a *= .5; } return r; }
// ---- МЕНЯТЬ ЗДЕСЬ: где вершины. x, z, ширина по x, ширина по z, сила. +z смотрит на камеру
export const VERSHINY = [[12, -26, 24, 20, 1.55], [-33, -12, 20, 18, .95], [46, -2, 15, 18, .7]];
// RADIUS больше 80 нельзя: берег упрётся в край карты. Один пик: [[8, -20, 17, 16, 2.6]]
export const RADIUS = 73, VYSOTA = 44, BUHTA = [10, 60, 17, 26, 52];
export function ostrov(M = 1024, N = 288, IT = 130) {
  const n2 = N * N, h = new Float32Array(n2), U = new Float32Array(n2), A = new Float32Array(n2), rcv = new Int32Array(n2), stk = new Int32Array(n2), cl = new Uint8Array(n2), dx = DOM / N;
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) { const X = (x + .5) * dx - 100, Z = (y + .5) * dx - 100, wx = X + 14 * fbm(X * .018, Z * .018, 4, 11), wz = Z + 14 * fbm(X * .018, Z * .018, 4, 31);
    let m = Math.min(80, RADIUS) - Math.sqrt(wx * wx * .92 + (wz + 8) ** 2 * 1.12) + 16 * fbm(X * .022 + 4, Z * .022, 5, 51); const [bx, bz, bw, bd, bs] = BUHTA; m -= bs * Math.exp(-(((wx - bx) / bw) ** 2 + ((wz - bz) / bd) ** 2));
    let peak = 0; for (const [px, pz, w, d, s] of VERSHINY) peak += s * Math.exp(-(((X - px) / w) ** 2 + ((Z - pz) / d) ** 2));
    U[y * N + x] = m > 0 ? .05 + sst(2, 34, m) * (.10 + peak * (.62 + .85 * ridged(X * .021 + 2, Z * .021 + 9, 4, 71))) : 0; h[y * N + x] = m > 0 ? .02 * h2(x, y, 5) : -.01; }
  const nb = [1, -1, N, -N, N + 1, -N + 1, N - 1, -N - 1], hk = new Float32Array(n2 * 2), hi = new Int32Array(n2 * 2); let hn = 0;
  const push = (k, i) => { let c = hn++; while (c) { const p = (c - 1) >> 1; if (hk[p] <= k) break; hk[c] = hk[p]; hi[c] = hi[p]; c = p; } hk[c] = k; hi[c] = i; };
  const pop = () => { const r = hi[0], lk = hk[--hn], li = hi[hn]; let c = 0; for (;;) { let k = 2 * c + 1; if (k >= hn) break; if (k + 1 < hn && hk[k + 1] < hk[k]) k++; if (hk[k] >= lk) break; hk[c] = hk[k]; hi[c] = hi[k]; c = k; } hk[c] = lk; hi[c] = li; return r; };
  const sea = i => { const x = i % N, y = (i / N) | 0; return U[i] <= 0 || x === 0 || y === 0 || x === N - 1 || y === N - 1; };
  const S = new Uint8Array(n2); for (let i = 0; i < n2; i++) S[i] = sea(i) ? 1 : 0;
  for (let it = 0; it < IT; it++) { // вода стекает в море: обход от берега вверх даёт порядок решения без петель
    hn = 0; let cnt = 0; cl.fill(0); for (let i = 0; i < n2; i++) if (S[i]) { cl[i] = 1; rcv[i] = i; h[i] = Math.min(h[i], 0); const x = i % N, y = (i / N) | 0; let e = false; if (x && y && x < N - 1 && y < N - 1) for (const d of nb) if (!S[i + d]) e = true; if (e) push(h[i], i); }
    while (hn) { const i = pop(); stk[cnt++] = i; const x = i % N, y = (i / N) | 0; if (!x || !y || x === N - 1 || y === N - 1) continue; for (const d of nb) { const j = i + d; if (cl[j]) continue; cl[j] = 1; rcv[j] = i; h[j] = Math.max(h[j], h[i] + 3e-5); push(h[j], j); } }
    A.fill(dx * dx); for (let q = 0; q < cnt; q++) { const i = stk[q]; if (S[i]) continue; let best = 0, bj = -1; for (let k = 0; k < 8; k++) { const j = i + nb[k]; let s = (h[i] - h[j]) / (k < 4 ? 1 : 1.41421); if (s > 0) s *= .75 + .5 * h2(i, k, it); if (s > best) { best = s; bj = j; } } if (bj >= 0) rcv[i] = bj; }
    for (let q = cnt - 1; q >= 0; q--) { const i = stk[q]; if (rcv[i] !== i) A[rcv[i]] += A[i]; }
    for (let q = 0; q < cnt; q++) { const i = stk[q]; if (S[i]) continue; const j = rcv[i], df = Math.abs(i - j), d = (df === 1 || df === N) ? dx : 1.41421 * dx, f = .0036 * 40 * (170 / IT) * Math.pow(A[i], .46) / d; h[i] = Math.min((h[i] + U[i] * 170 / IT + f * h[j]) / (1 + f), h[j] + d * (.34 + 1.05 * sst(.12, .95, U[i]))); }
    if (it % 4 === 3) for (let i = N; i < n2 - N; i++) if (!S[i]) h[i] += .045 * (h[i - 1] + h[i + 1] + h[i - N] + h[i + N] - 4 * h[i]); }
  let mx = 0; for (let i = 0; i < n2; i++) mx = Math.max(mx, h[i]); for (let i = 0; i < n2; i++) h[i] *= VYSOTA / mx;
  const D = new Float32Array(n2); for (let i = 0; i < n2; i++) D[i] = U[i] > 0 ? 0 : 1e9; // дно: глубина растёт с расстоянием от берега
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) { const i = y * N + x; if (x) D[i] = Math.min(D[i], D[i - 1] + dx); if (y) { D[i] = Math.min(D[i], D[i - N] + dx); if (x) D[i] = Math.min(D[i], D[i - N - 1] + 1.414 * dx); if (x < N - 1) D[i] = Math.min(D[i], D[i - N + 1] + 1.414 * dx); } }
  for (let y = N - 1; y >= 0; y--) for (let x = N - 1; x >= 0; x--) { const i = y * N + x; if (x < N - 1) D[i] = Math.min(D[i], D[i + 1] + dx); if (y < N - 1) { D[i] = Math.min(D[i], D[i + N] + dx); if (x < N - 1) D[i] = Math.min(D[i], D[i + N + 1] + 1.414 * dx); if (x) D[i] = Math.min(D[i], D[i + N - 1] + 1.414 * dx); } }
  for (let i = 0; i < n2; i++) if (U[i] <= 0) h[i] = -.10 - .17 * D[i] - 7.5 * sst(3, 26, D[i]);
  const H = new Float32Array(M * M), B = t => t < 1 ? (4 - 6 * t * t + 3 * t * t * t) / 6 : t < 2 ? (2 - t) ** 3 / 6 : 0, q = N / M;
  for (let y = 0; y < M; y++) for (let x = 0; x < M; x++) { const fx = (x + .5) * q - .5, fy = (y + .5) * q - .5, ix = Math.floor(fx), iy = Math.floor(fy); let s = 0; for (let b = -1; b < 3; b++) { const wy = B(Math.abs(b - fy + iy)), Y = Math.min(N - 1, Math.max(0, iy + b)) * N; for (let a = -1; a < 3; a++) s += B(Math.abs(a - fx + ix)) * wy * h[Y + Math.min(N - 1, Math.max(0, ix + a))]; }
    const X = (x + .5) * DOM / M - 100, Z = (y + .5) * DOM / M - 100, k = sst(-1, 6, s); if (k > 0) s += k * ((ridged(X * .16, Z * .16, 4, 91) - .45) * 1.1 + .35 * fbm(X * .7, Z * .7, 3, 111)) * (.35 + .65 * sst(4, 24, s)); H[y * M + x] = s; }
  let sd = 12345; const rnd = () => (sd = (Math.imul(sd, 1664525) + 1013904223) >>> 0) / 4294967296; // капли точат промоины
  for (let n = 0; n < 260000; n++) { let px = 3 + rnd() * (M - 7), py = 3 + rnd() * (M - 7), vx = 0, vy = 0, sp = 1, w = 1, sed = 0; if (H[(py | 0) * M + (px | 0)] < .2) continue;
    for (let s = 0; s < 48; s++) { const ix = px | 0, iy = py | 0, u = px - ix, v = py - iy, i = iy * M + ix, a = H[i], b = H[i + 1], c = H[i + M], d = H[i + M + 1], gx = (b - a) * (1 - v) + (d - c) * v, gy = (c - a) * (1 - u) + (d - b) * u, hh = a * (1 - u) * (1 - v) + b * u * (1 - v) + c * (1 - u) * v + d * u * v;
      vx = vx * .08 - gx * .92; vy = vy * .08 - gy * .92; const l = Math.hypot(vx, vy); if (l < 1e-7) break; vx /= l; vy /= l; px += vx; py += vy; if (px < 3 || py < 3 || px > M - 5 || py > M - 5) break;
      const jx = px | 0, jy = py | 0, uu = px - jx, vv = py - jy, j = jy * M + jx, nh = H[j] * (1 - uu) * (1 - vv) + H[j + 1] * uu * (1 - vv) + H[j + M] * (1 - uu) * vv + H[j + M + 1] * uu * vv, dh = nh - hh, cap = Math.max(-dh * 10, .01) * sp * w * .22;
      const put = am => { H[i] += am * (1 - u) * (1 - v); H[i + 1] += am * u * (1 - v); H[i + M] += am * (1 - u) * v; H[i + M + 1] += am * u * v; };
      if (sed > cap || dh > 0) { const am = dh > 0 ? Math.min(dh, sed) : (sed - cap) * .3; sed -= am; put(am); } else { const am = Math.min((cap - sed) * .28, -dh); sed += am; for (let bb = -1; bb <= 1; bb++) for (let aa = -1; aa <= 1; aa++) H[i + bb * M + aa] -= am * (aa || bb ? (aa && bb ? .07 : .12) : .24); }
      sp = Math.sqrt(Math.max(0, sp * sp - dh * 3)); w *= .985; if (nh < 0) break; } }
  return H; }
