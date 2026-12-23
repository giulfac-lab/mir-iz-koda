import Foundation
import simd
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>
typealias V2 = SIMD2<Float>
struct RNG { var s: UInt64; mutating func u() -> Float { s = s &* 6364136223846793005 &+ 1442695040888963407; let x = UInt32(truncatingIfNeeded: (s >> 18 ^ s) >> 27); let r = UInt32(s >> 59); let v = (x >> r) | (x << ((~r &+ 1) & 31)); return Float(v >> 8) / 16777216 }
  mutating func r(_ a: Float, _ b: Float) -> Float { a + (b - a) * u() } }
struct Mesh { var p: [V3] = []; var n: [V3] = []; var a: [Float] = []; var i: [UInt32] = []
  mutating func add(_ m: Mesh, _ f: (V3) -> V3 = { $0 }, _ g: (V3) -> V3 = { $0 }) { let b = UInt32(p.count); p += m.p.map(f); n += m.n.map { simd_normalize(g($0)) }; a += m.a; i += m.i.map { $0 + b } }
  mutating func quad(_ A: V3, _ B: V3, _ C: V3, _ D: V3, _ nn: V3, _ av: Float) { let b = UInt32(p.count); p += [A,B,C,D]; n += [nn,nn,nn,nn]; a += [av,av,av,av]; i += [b,b+1,b+2,b,b+2,b+3] }
  mutating func tri(_ A: V3, _ B: V3, _ C: V3, _ nn: V3, _ a0: Float, _ a1: Float) { let b = UInt32(p.count); p += [A,B,C]; n += [nn,nn,nn]; a += [a0,a0,a1]; i += [b,b+1,b+2] }
  func moved(_ d: V3) -> Mesh { var m = self; m.p = p.map { $0 + d }; return m }
  func with(a v: Float) -> Mesh { var m = self; m.a = a.map { _ in v }; return m } }
func roundedBox(_ h: V3, _ r: Float, _ k: Int = 6, a: Float = 1) -> Mesh { var m = Mesh()
  func axis(_ H: Float) -> [Float] { var v: [Float] = []; for i in 0...k { let t = Float(i)/Float(k); v.append(-H + r*(1 - cos(t * .pi/2))) }; let c = 6; for i in 1..<c { v.append(-H + r + (2*H-2*r)*Float(i)/Float(c)) }; for i in 0...k { let t = Float(i)/Float(k); v.append(H - r + r*sin(t * .pi/2)) }; return v }
  for f in 0..<6 { let ax = f/2, s: Float = f%2==0 ? 1 : -1; let u = (ax+1)%3, w = (ax+2)%3; let U = axis(h[u]), W = axis(h[w]); let b = UInt32(m.p.count)
    for y in W { for x in U { var q = V3(repeating: 0); q[ax] = s*h[ax]; q[u] = x; q[w] = y; let inn = simd_clamp(q, -(h - r), h - r); let nn = simd_normalize(q - inn); m.p.append(inn + nn*r); m.n.append(nn); m.a.append(a) } }
    let nu = UInt32(U.count); for y in 0..<UInt32(W.count-1) { for x in 0..<nu-1 { let o = b + y*nu + x; if s > 0 { m.i += [o,o+1,o+nu+1,o,o+nu+1,o+nu] } else { m.i += [o,o+nu+1,o+1,o,o+nu,o+nu+1] } } } }
  return m }
// тело вращения: профиль (r,y), нормали по касательной, острые углы дублируются
func lathe(_ pr: [(Float, Float)], _ seg: Int = 96, a: Float = 1, sharp: Float = 0.6) -> Mesh { var m = Mesh()
  for j in 0..<pr.count-1 { let A = V2(pr[j].0, pr[j].1), B = V2(pr[j+1].0, pr[j+1].1); let d = simd_normalize(B - A); let nn = V2(d.y, -d.x); func nrm(_ k: Int) -> V2 { if k < 0 || k >= pr.count-1 { return nn }; let e = simd_normalize(V2(pr[k+1].0, pr[k+1].1) - V2(pr[k].0, pr[k].1)); let q = V2(e.y, -e.x); return simd_dot(q, nn) > sharp ? simd_normalize(q + nn) : nn }
    let n0 = nrm(j-1), n1 = nrm(j+1); let b = UInt32(m.p.count)
    for s in 0...seg { let t = Float(s)/Float(seg)*2 * .pi; let c = cos(t), z = sin(t); m.p += [V3(A.x*c, A.y, A.x*z), V3(B.x*c, B.y, B.x*z)]; m.n += [V3(n0.x*c, n0.y, n0.x*z), V3(n1.x*c, n1.y, n1.x*z)]; m.a += [a, a] }
    for s in 0..<UInt32(seg) { let o = b + s*2; m.i += [o,o+1,o+3,o,o+3,o+2] } }
  return m }
func sphereM(_ r: Float, _ seg: Int = 96, a: Float = 1) -> Mesh { var pr: [(Float, Float)] = []; for i in 0...seg/2 { let t = Float(i)/Float(seg/2) * .pi; pr.append((r*sin(t), -r*cos(t))) }; return lathe(pr, seg, a: a, sharp: -1) }
func torusArc(_ R: Float, _ r: Float, _ a0: Float, _ a1: Float) -> Mesh { var m = Mesh(); let A = 40, B = 20; for i in 0...A { let t = a0 + (a1-a0)*Float(i)/Float(A); let c = V3(cos(t), sin(t), 0); for j in 0...B { let u = Float(j)/Float(B)*2 * .pi; let n = c*cos(u) + V3(0,0,1)*sin(u); m.p.append(c*R + n*r); m.n.append(n); m.a.append(1) } }
  let s = UInt32(B+1); for i in 0..<UInt32(A) { for j in 0..<UInt32(B) { let o = i*s + j; m.i += [o,o+1,o+s+1,o,o+s+1,o+s] } }; return m }
func rotY(_ v: V3, _ t: Float) -> V3 { V3(v.x*cos(t) + v.z*sin(t), v.y, -v.x*sin(t) + v.z*cos(t)) }
// ель: ствол + ярусы ветвей с хвоей
func conifer(_ seed: UInt64) -> Mesh { var g = RNG(s: seed &* 977 &+ 5); var m = Mesh(); m.add(lathe([(0.022,-0.08),(0.016,0.3),(0.004,0.97)], 7, a: -1)); let L = 26; let fat = g.r(0.19, 0.27)
  for l in 0..<L { let f = Float(l)/Float(L-1); let y = 0.10 + 0.88*pow(f, 0.92); let R = fat*pow(1-f, 0.85) + 0.012; let nb = max(4, Int(10 - 5*f)); let ph = g.r(0, 6.28)
    for b in 0..<nb { let an = ph + Float(b)/Float(nb)*6.283 + g.r(-0.25, 0.25); let r = R*g.r(0.72, 1.12); let dr = g.r(0.20, 0.42)*r; let dir = V3(cos(an), 0, sin(an)); let sd = V3(-sin(an), 0, cos(an))
      let S = max(3, Int(r/0.030)); var prev = V3(0, y, 0)
      for s in 1...S { let t = Float(s)/Float(S); let q = V3(0, y, 0) + dir*r*t + V3(0, -dr*t*t*1.1 + 0.05*r*sin(t*3.1), 0); let w = (0.052*(1-t) + 0.016)*(0.6 + r*3.2)
        for side in [Float(-1), 1] { let tip = (prev + q)*0.5 + sd*side*w*g.r(0.8, 1.25) + dir*w*0.55 + V3(0, -w*0.32*g.u(), 0); let nn = simd_normalize(V3(0, 0.75, 0) + dir*0.65 + sd*side*0.25 + V3(g.r(-0.2,0.2), 0, g.r(-0.2,0.2))); m.tri(prev, q, tip, nn, 0.22 + 0.5*t, 0.72 + 0.28*t) }
        let up = (prev + q)*0.5 + V3(0, w*0.42, 0) + dir*w*0.5; m.tri(prev, q, up, simd_normalize(dir + V3(0,0.6,0)), 0.3 + 0.4*t, 0.95); prev = q } } }
  return m }
func broadleaf(_ seed: UInt64) -> Mesh { var g = RNG(s: seed &* 1319 &+ 9); var m = Mesh(); m.add(lathe([(0.034,-0.08),(0.022,0.2),(0.012,0.5)], 7, a: -1)); var blobs: [(V3, Float)] = [(V3(0,0.60,0), 0.27)]
  for _ in 0..<9 { let an = g.r(0,6.28), rr = g.r(0.10,0.24); blobs.append((V3(cos(an)*rr, g.r(0.40,0.82), sin(an)*rr), g.r(0.12,0.21))) }
  for (c, r) in blobs { let cnt = Int(2600*r*r/0.06*0.42); for _ in 0..<cnt { let z = g.r(-1,1), an = g.r(0,6.28); let q = sqrt(1-z*z); var d = V3(q*cos(an), z, q*sin(an)); if d.y < -0.55 { d.y *= -0.6; d = simd_normalize(d) }; let rad = r*(1 - 0.35*g.u()*g.u()); let p = c + d*V3(1,0.82,1)*rad; let nn = simd_normalize(d*0.8 + simd_normalize(p - V3(0,0.45,0))*0.6 + V3(0,0.15,0)); var t = simd_cross(nn, V3(g.r(-1,1), g.r(-1,1), g.r(-1,1))); t = simd_normalize(t); let b = simd_cross(nn, t); let tl = simd_normalize(b + nn*g.r(-0.6,0.6)); let s = g.r(0.016,0.030); let ao = 0.35 + 0.65*simd_clamp((rad/r - 0.6)/0.4*0.6 + 0.4*(d.y*0.5+0.5), 0, 1); m.tri(p - t*s, p + t*s, p + tl*s*1.7, nn, ao, min(1, ao + 0.15)) } }
  return m }
func grassT(_ seed: UInt64) -> Mesh { var g = RNG(s: seed &* 717 &+ 3); var m = Mesh(); for _ in 0..<34 { let an = g.r(0,6.28), r = 0.5*sqrt(g.u()); let b = V3(cos(an)*r, 0, sin(an)*r); let h = g.r(0.45,1.1); let l = g.r(0,6.28); let ln = V3(cos(l), 0, sin(l))*g.r(0.05,0.45); let w = V3(-sin(l), 0, cos(l))*0.035; let mid = b + V3(0,h*0.6,0) + ln*0.35, tip = b + V3(0,h,0) + ln; let nn = simd_normalize(V3(cos(l), 0.8, sin(l)))
    let o = UInt32(m.p.count); m.p += [b-w, b+w, mid+w*0.7, mid-w*0.7, tip]; m.n += [nn,nn,nn,nn,nn]; m.a += [0.1,0.1,0.6,0.6,1]; m.i += [o,o+1,o+2,o,o+2,o+3,o+3,o+2,o+4] }; return m }
func rockM(_ seed: UInt64) -> Mesh { var g = RNG(s: seed &* 331 &+ 1); var m = sphereM(1, 28); var pl: [(V3, Float)] = []; for _ in 0..<16 { let z = g.r(-1,1), an = g.r(0,6.28), q = sqrt(1-z*z); pl.append((V3(q*cos(an), z, q*sin(an)), g.r(0.55,0.9))) }
  for k in 0..<m.p.count { var p = m.p[k]; var nb = m.n[k]; for (n, d) in pl { let e = simd_dot(p, n) - d; if e > 0 { p -= n*e*0.92; nb = simd_normalize(nb*0.4 + n) } }; m.p[k] = p*V3(1.2,0.75,1); m.n[k] = nb }; return m }
func lighthouse() -> Mesh { var m = Mesh(); m.add(lathe([(0.098,-0.05),(0.098,0.02),(0.090,0.03),(0.082,0.10),(0.070,0.35),(0.060,0.60),(0.055,0.775),(0.068,0.790),(0.068,0.800)], 64)); m.add(lathe([(0.055,0.79),(0.082,0.795),(0.082,0.810),(0.045,0.811)], 64, a: 2))
  for k in 0..<18 { let t = Float(k)/18*6.283; m.add(roundedBox(V3(0.0016,0.018,0.0016), 0.0006, 1, a: 2).moved(V3(cos(t)*0.079, 0.828, sin(t)*0.079))) }; m.add(lathe([(0.0800,0.845),(0.0805,0.849),(0.0775,0.849),(0.0780,0.845)], 64, a: 2))
  for k in 0..<8 { let t = Float(k)/8*6.283; m.add(roundedBox(V3(0.0022,0.036,0.0022), 0.0006, 1, a: 2).moved(V3(cos(t)*0.043, 0.845, sin(t)*0.043))) }
  m.add(lathe([(0.0,0.880),(0.058,0.882),(0.054,0.892),(0.030,0.922),(0.008,0.945),(0.006,0.975),(0.0,0.985)], 48, a: 2))
  for (y, t) in [(Float(0.17), Float(0.9)), (0.33, 1.5), (0.52, 1.2), (0.70, 0.8)] { let r = 0.082 - 0.030*y/0.7 + 0.001; var b = roundedBox(V3(0.007,0.012,0.004), 0.002, 2, a: 0); b = b.moved(V3(0,y,r)); var c = Mesh(); let an = Float.pi/2 - t; c.add(b, { rotY($0, an) }, { rotY($0, an) }); m.add(c) }
  // домик смотрителя
  let hx: Float = 0.24, hz: Float = 0.03; m.add(roundedBox(V3(0.085,0.045,0.055), 0.003, 2).moved(V3(hx,0.03,hz))); let y0: Float = 0.073, y1: Float = 0.128; let x0 = hx-0.094, x1 = hx+0.094, z0 = hz-0.066, z1 = hz+0.066
  let nf = simd_normalize(V3(0, 0.066, 0.055)), nb = simd_normalize(V3(0, 0.066, -0.055)); m.quad(V3(x0,y0,z1), V3(x1,y0,z1), V3(x1,y1,hz), V3(x0,y1,hz), nf, 2); m.quad(V3(x0,y0,z0), V3(x1,y0,z0), V3(x1,y1,hz), V3(x0,y1,hz), nb, 2)
  m.tri(V3(hx-0.085,y0,z0+0.011), V3(hx-0.085,y0,z1-0.011), V3(hx-0.085,y1-0.004,hz), V3(-1,0,0), 1, 1); m.tri(V3(hx+0.085,y0,z0+0.011), V3(hx+0.085,y0,z1-0.011), V3(hx+0.085,y1-0.004,hz), V3(1,0,0), 1, 1)
  m.add(roundedBox(V3(0.010,0.024,0.010), 0.002, 2).moved(V3(hx+0.045,0.122,hz-0.02)))
  for dx in [Float(-0.05), 0.0, 0.05] { m.add(roundedBox(V3(0.012,0.014,0.003), 0.001, 1, a: 0).moved(V3(hx+dx,0.035,hz+0.055))) }
  m.add(roundedBox(V3(0.003,0.014,0.014), 0.001, 1, a: 0).moved(V3(hx+0.085,0.035,hz))); return m }
