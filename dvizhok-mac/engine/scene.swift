import Foundation
import simd
// ---------- время (секунды ролика) ----------
let FPS: Float = 30
let T_WORLD: Float = 2.9        // конец макро, начало мира
let T_RISE: Float = 5.0         // пошли горы
let T_GROW: Float = 7.9         // пошёл лес
let T_PULL: Float = 11.3        // отъезд
let T_PULL_D: Float = 3.9
let T_MSG: Float = 15.5         // новый промпт на мониторе
let T_TURN: Float = 17.75       // герой оборачивается
let T_CUT: Float = GEROY ? 20.1 : 18.8         // чёрный экран
let T_END: Float = T_CUT + 2.5
func cl(_ x: Float, _ a: Float = 0, _ b: Float = 1) -> Float { min(b, max(a, x)) }
func ss(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = cl((x-a)/(b-a)); return t*t*(3-2*t) }
func s5(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = cl((x-a)/(b-a)); return t*t*t*(t*(t*6-15)+10) }
func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b-a)*t }
func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b-a)*t }
// гладкая кривая через ключи (кубический Эрмит с неравномерным шагом)
func curve(_ k: [(Float, V3)], _ t: Float) -> V3 { if t <= k[0].0 { let d = (k[1].1-k[0].1)/(k[1].0-k[0].0); return k[0].1 + d*(t-k[0].0) }; if t >= k.last!.0 { return k.last!.1 }
  var i = 0; while i < k.count-2 && t >= k[i+1].0 { i += 1 }
  func m(_ j: Int) -> V3 { if j == 0 { return (k[1].1-k[0].1)/(k[1].0-k[0].0) }; if j == k.count-1 { return V3(0,0,0) }; let h0 = k[j].0-k[j-1].0, h1 = k[j+1].0-k[j].0; let d0 = (k[j].1-k[j-1].1)/h0, d1 = (k[j+1].1-k[j].1)/h1; return (d0*h1 + d1*h0)/(h0+h1) }
  let h = k[i+1].0-k[i].0, s = (t-k[i].0)/h, s2 = s*s, s3 = s2*s
  let a = k[i].1*(2*s3-3*s2+1) + m(i)*h*(s3-2*s2+s); let b = k[i+1].1*(-2*s3+3*s2) + m(i+1)*h*(s3-s2); return a + b }
func curve1(_ k: [(Float, Float)], _ t: Float) -> Float { if t <= k[0].0 { return k[0].1 }; if t >= k.last!.0 { return k.last!.1 }; var i = 0; while t >= k[i+1].0 { i += 1 }; return mix(k[i].1, k[i+1].1, ss(k[i].0, k[i+1].0, t)) }

let LH = V3(-30, 4.35, 62)           // маяк
let LAMP = V3(-374, 419.5*tan(SOLNCE_VYSOTA * .pi/180), 190) // лампа на столе, она же дневное солнце острова
let GC = V3(0, 12, 0)
let DESKY: Float = -52
let KPOS = V3(172, DESKY, 138)
let CAM_FINAL = GEROY ? V3(66, 108, 640) : V3(34, 106, 620), LOOK_FINAL = GEROY ? V3(66, 45, 0) : V3(34, 47, 0)
struct Cam { var pos: V3; var look: V3; var fov: Float; var focus: Float; var ap: Float; var roll: Float = 0 }
func camera(_ t: Float) -> Cam {
  let P: [(Float, V3)] = [(2.9, V3(262,0.95,205)), (4.2, V3(186,1.05,190)), (5.3, V3(118,1.5,150)), (6.6, V3(62,3.6,122)), (7.9, V3(28,7.6,101)), (9.1, V3(10,8.4,83)), (10.2, V3(-8,7.4,75)), (11.3, V3(-24.0,6.3,69.6))]
  let K: [(Float, V3)] = [(2.9, V3(162,4.2,193)), (4.2, V3(88,5.5,166)), (5.3, V3(46,9.5,92)), (6.6, V3(14,14.0,30)), (7.9, V3(-2,11,18)), (9.1, V3(-12,8.3,22)), (10.2, V3(-24,7.0,42)), (11.3, V3(-29.6,6.45,61))]
  if t < T_PULL { var c = Cam(pos: curve(P, t), look: curve(K, t), fov: 40, focus: 60, ap: 0.0); c.fov = curve1([(2.9,44),(5.5,48),(8,46),(11.3,38)], t)
    c.focus = curve1([(2.9,60),(8.5,45),(10.2,22),(11.3,9.6)], t); c.ap = curve1([(8.5,0.004),(11.3,0.035)], t); c.roll = 0.05*sin((t-2.9)*0.75)*ss(11.3,9.5,t); return c }
  // отъезд: расстояние растёт по экспоненте
  let x = cl((t-T_PULL)/T_PULL_D); let e = x < 1 ? (x*x*(3-2*x))*0.55 + 0.45*(1-pow(1-x,2.2))*ss(0,0.35,x) : 1; let d0: Float = 9.6, d1 = simd_length(CAM_FINAL - V3(-30,6.7,62)); let f = (pow(d1/d0, e) - 1)/(d1/d0 - 1)
  let c0 = curve(P, T_PULL), l0 = curve(K, T_PULL); let drift = cl(t - (T_PULL + T_PULL_D*0.75), 0, 9); let dr = drift*drift/(drift+1.2)
  var pos = mix(c0, CAM_FINAL, f); pos += V3(1.6, 0.35, -5.2)*dr; let lk = mix(l0, LOOK_FINAL, pow(f, 0.62)); let fv = mix(38, 31, ss(0, 1, e))
  let foc: Float; let dLH = simd_length(pos - V3(-30,6,62)), dGl = simd_length(pos - V3(0,14,30)); var ff = mix(dLH, dGl, ss(0.5, 0.95, e))
  let dMon = simd_dot(V3(250,170,-330) - pos, simd_normalize(lk - pos)), dKl = simd_dot((GEROY ? KPOS + V3(0,62,36) : V3(0,14,30)) - pos, simd_normalize(lk - pos)); let dG2 = simd_dot(V3(0,14,30) - pos, simd_normalize(lk - pos)); if e > 0.95 { ff = mix(ff, dG2, ss(0.95,1,e)) }
  ff = mix(ff, dMon, ss(T_MSG-0.25, T_MSG+0.45, t)); ff = mix(ff, dKl, ss(T_TURN+0.05, T_TURN+0.75, t)); foc = ff
  var ap = 0.035*pow(simd_length(pos - V3(-30,6.7,62))/d0, 1.32); ap = min(ap, 3.9); return Cam(pos: pos, look: lk, fov: fv, focus: foc, ap: ap) }

struct State { var sun = V3(0,0,0); var sunE = V3(0,0,0); var skyMix: Float = 1; var ocean: Float = 1; var glass: Float = 0; var growT: Float = -1; var lpos = V3(0,0,0); var lrad: Float = 0; var LR = V3(0,0,0); var vis: Float = 40; var haze: Float = 0; var hazeH: Float = 14; var mist: Float = 0; var snow: Float = 0; var lant: Float = 0; var expo: Float = 0.3; var room = V3(0.010,0.013,0.019); var rim = V3(0,0,0); var mon: Float = 1; var foam: Float = 0; var spray: Float = 0; var fade: Float = 0; var fadeC = V3(0,0,0) }
func sunCol(_ el: Float) -> V3 { let e = max(el, 0.2) * 180 / .pi; let m = 1/(sin(max(el,0.0035)) + 0.50572*pow(e + 6.07995, -1.6364)); let tau = V3(0.115, 0.225, 0.430); return V3(exp(-tau.x*m), exp(-tau.y*m), exp(-tau.z*m)) }
func state(_ t: Float) -> State { var s = State(); let full = asin(simd_normalize(LAMP).y); let el = mix(0.012, full, pow(ss(2.7, 9.2, t), 0.9)); let az: Float = curve1([(2.9,83),(4.6,86),(7.4,112),(11.3,117)],t) * .pi/180
  s.sun = V3(-sin(az)*cos(el), sin(el), -cos(az)*cos(el)); var c = sunCol(el); let lo = ss(0.14, 0.0, el); c = c*(1 + 1.6*lo) + V3(0.16,0.045,0.010)*lo; s.sunE = c*27
  let x = cl((t-T_PULL)/T_PULL_D); s.skyMix = 1 - ss(0.20, 0.50, x); s.glass = ss(0.01, 0.12, x); s.ocean = 1 - ss(0.20, 0.40, x)
  s.growT = t - T_GROW; let ang = mix(0.9, 4.4, ss(0.10, 0.5, x)) * .pi/180; let D = exp(mix(log(Float(60000)), log(simd_length(LAMP)), ss(0.0, 0.42, x))); s.lpos = x >= 0.42 ? LAMP : s.sun*D; s.lrad = D*sin(ang); let om = 2 * .pi*(1 - cos(ang))
  let dim = mix(1, 0.85, ss(0.45, 1, x)); s.LR = s.sunE*dim/om; s.vis = mix(150, 13, ss(0.15, 0.5, x))
  s.haze = curve1([(2.9,0.0030),(5.2,0.0030),(7,0.0017),(11.3,0.0014),(13,0.0014),(15,0.0010)], t); s.hazeH = 12; s.mist = curve1([(6.6,0),(8.6,1),(13,0.9),(15,0.65)], t); s.snow = ZIMA ? 1 : ss(7.4, 8.8, t)
  let bl = t > 10.0 ? pow(0.5 + 0.5*sin((t-10.35)*2 * .pi/1.35), 2.2) : 0; s.lant = (1.2 + 15*bl)*ss(10.0, 10.3, t)
  s.expo = curve1([(2.9,0.62),(3.8,0.52),(5.6,0.50),(8,0.54),(11.3,0.58),(13.2,0.66),(15.2,0.80)], t)
  let rk = 1 - s.skyMix; s.rim = V3(0.45,0.66,1.0)*15*rk; s.mon = 1.25*rk; s.room = V3(0.010,0.013,0.020)
  s.foam = mix(0.10, 0.0, ss(6,9,t)); s.spray = 0.55*ss(4.6,5.2,t)*ss(8.2,7.0,t); if t < 3.35 { s.fade = 1 - ss(2.9, 3.35, t); s.fadeC = V3(1.0, 0.62, 0.38) }; return s }

// ---------- герой: поза в каждый момент ----------
struct Pose { var yaw: Float; var y: Float; var sq: Float; var lean: Float; var blink: Float; var step: Float; var arm: Float; var pitch: Float }
func geroy(_ t: Float) -> Pose { let a0: Float = -2.35, a1: Float = -0.16; let tu = t - T_TURN; var yaw = a0
  // читает промпт: чуть доворачивает голову к монитору, замирает, потом медленно к нам
  yaw += -0.42*ss(T_MSG+0.15, T_MSG+0.7, t); let y0 = yaw; yaw = mix(y0, a1, s5(0, 1.15, tu)); if tu > 0 { yaw += 0.05*sin(cl((tu-1.1)/0.35)*Float.pi)*ss(1.1,1.2,tu) }
  let stp = ss(0.05,0.2,tu)*ss(1.2,1.0,tu)*sin(tu*17); var blink: Float = 0; for b in [Float(1.50), 1.78] { let q = abs(tu - b); blink = max(blink, 1 - ss(0.03, 0.085, q)) }
  let breathe = sin(t*2.3)*0.006; let sag = ss(1.95, 2.25, tu); return Pose(yaw: yaw, y: abs(stp)*1.6, sq: 1 + breathe - 0.055*sag - 0.02*blink, lean: 0.02*stp, blink: blink, step: stp, arm: sag, pitch: -0.05*ss(0.8,1.3,tu)) }
let UC: Float = 12 // размер клетки героя
