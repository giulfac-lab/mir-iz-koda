import Foundation
import Metal
import simd
import CoreText
import CoreGraphics
import ImageIO
let base = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().path
func arg(_ k: String, _ d: String) -> String { let a = CommandLine.arguments; if let i = a.firstIndex(of: "--"+k), i+1 < a.count { return a[i+1] }; return d }
func has(_ k: String) -> Bool { CommandLine.arguments.contains("--"+k) }
let dev = MTLCreateSystemDefaultDevice()!, queue = dev.makeCommandQueue()!
let copt = MTLCompileOptions(); copt.languageVersion = .version3_2; copt.mathMode = .relaxed
let lib = try! dev.makeLibrary(source: String(contentsOfFile: base+"/engine/shaders.metal", encoding: .utf8), options: copt)
var pipes: [String: MTLComputePipelineState] = [:]
func pipe(_ n: String) -> MTLComputePipelineState { if let p = pipes[n] { return p }; let p = try! dev.makeComputePipelineState(function: lib.makeFunction(name: n)!); pipes[n] = p; return p }
func tex(_ f: MTLPixelFormat, _ w: Int, _ h: Int, arr: Int = 0, d: Int = 1, mips: Bool = false, shared: Bool = false) -> MTLTexture { let t = MTLTextureDescriptor(); t.pixelFormat = f; t.width = w; t.height = h; t.depth = d; if d > 1 { t.textureType = .type3D } else if arr > 0 { t.textureType = .type2DArray; t.arrayLength = arr }; t.usage = [.shaderRead, .shaderWrite]; t.storageMode = shared ? .shared : .private; if mips { t.mipmapLevelCount = Int(log2(Double(max(w,h))))+1 }; return dev.makeTexture(descriptor: t)! }
func buf(_ n: Int, _ s: MTLResourceOptions = .storageModeShared) -> MTLBuffer { dev.makeBuffer(length: max(16,n), options: s)! }
func bufA<T>(_ a: [T]) -> MTLBuffer { a.withUnsafeBytes { dev.makeBuffer(bytes: $0.baseAddress!, length: max(16,$0.count), options: .storageModeShared)! } }
func run(_ f: (MTLComputeCommandEncoder) -> Void) { let cb = queue.makeCommandBuffer()!; let e = cb.makeComputeCommandEncoder()!; f(e); e.endEncoding(); cb.commit(); cb.waitUntilCompleted(); if let er = cb.error { FileHandle.standardError.write("GPU \(er)\n".data(using: .utf8)!); exit(3) } }
func disp(_ e: MTLComputeCommandEncoder, _ n: String, _ w: Int, _ h: Int, _ d: Int = 1) { let p = pipe(n); e.setComputePipelineState(p); let tw = p.threadExecutionWidth; e.dispatchThreads(MTLSize(width: w, height: h, depth: d), threadsPerThreadgroup: d > 1 ? MTLSize(width: 4, height: 4, depth: 4) : MTLSize(width: min(tw,8), height: 8, depth: 1)) }
func mips(_ t: MTLTexture) { let cb = queue.makeCommandBuffer()!; let e = cb.makeBlitCommandEncoder()!; e.generateMipmaps(for: t); e.endEncoding(); cb.commit(); cb.waitUntilCompleted() }

// ---------- рельеф ----------
let M = 2048, DOM: Float = 200
let hd = try! Data(contentsOf: URL(fileURLWithPath: base+"/data/height.bin")); let hArr: [Float] = hd.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
func hAt(_ x: Float, _ z: Float) -> Float { let u = cl((x+100)/200*Float(M)-0.5, 0, Float(M-2)), v = cl((z+100)/200*Float(M)-0.5, 0, Float(M-2)); let i = Int(u), j = Int(v); let a = u-Float(i), b = v-Float(j); let k = j*M+i; return (hArr[k]*(1-a)+hArr[k+1]*a)*(1-b)+(hArr[k+M]*(1-a)+hArr[k+M+1]*a)*b }
let h0T = tex(.rg32Float, M, M, shared: true); do { var q = [Float](repeating: 0, count: M*M*2); for i in 0..<M*M { q[i*2] = hArr[i]; q[i*2+1] = hArr[M*M+i] }; h0T.replace(region: MTLRegionMake2D(0,0,M,M), mipmapLevel: 0, withBytes: q, bytesPerRow: M*8) }
let curT = tex(.rgba32Float, M, M), nzT = tex(.rgba16Unorm, 128, 128, d: 128)
run { e in e.setTexture(nzT, index: 0); disp(e, "genNoise", 128, 128, 128) }
let terV = buf(M*M*12, .storageModePrivate)
let terI: MTLBuffer = { let b = buf((M-1)*(M-1)*6*4); let p = b.contents().bindMemory(to: UInt32.self, capacity: (M-1)*(M-1)*6); var k = 0; for y in 0..<M-1 { for x in 0..<M-1 { let o = UInt32(y*M+x), m = UInt32(M); p[k]=o; p[k+1]=o+m; p[k+2]=o+1; p[k+3]=o+1; p[k+4]=o+m; p[k+5]=o+m+1; k += 6 } }; return b }()
struct TerP { var t0, dur, delay, dom: Float; var c: V4; var shake, p1, p2, p3: Float }
// ---------- океан ----------
let OR = 1000, OA = 1800
let ocV = buf(OR*OA*12, .storageModePrivate), ocAt = buf(OR*OA*16, .storageModePrivate)
let ocI: MTLBuffer = { let b = buf((OR-1)*OA*6*4); let p = b.contents().bindMemory(to: UInt32.self, capacity: (OR-1)*OA*6); var k = 0; for y in 0..<OR-1 { for x in 0..<OA { let x1 = (x+1)%OA; let a = UInt32(y*OA+x), b2 = UInt32(y*OA+x1), c = UInt32((y+1)*OA+x), d = UInt32((y+1)*OA+x1); p[k]=a; p[k+1]=b2; p[k+2]=c; p[k+3]=b2; p[k+4]=d; p[k+5]=c; k += 6 } }; return b }()
let ocD = tex(.rgba16Float, 512, 512, arr: 3, mips: true), ocS = tex(.rgba16Float, 512, 512, arr: 3, mips: true)
struct Wave { var k: V2; var amp, phase, w, p0, p1, p2: Float }
let OL = V4(41, 12.7, 3.3, 1.0); let NW = 150
let waves: [Wave] = { var g = RNG(s: 4242); var a: [Wave] = []; let bands: [(Float,Float,Float)] = [(2.6,17,0.150),(0.62,2.6,0.125),(0.07,0.62,0.135)]; let wind: Float = 0.62
  for c in 0..<3 { let L = OL[c]; for i in 0..<NW { let f = (Float(i)+g.u())/Float(NW); let lam = bands[c].0*pow(bands[c].1/bands[c].0, f); var th = (g.u()+g.u()+g.u()-1.5)*1.25; if g.u() < 0.12 { th += .pi*(g.u()-0.5) }; let k0 = 2 * .pi/lam; var n = V2(cos(wind+th), sin(wind+th))*k0*L/(2 * .pi); n = V2(n.x.rounded(), n.y.rounded()); if n == V2(0,0) { n.x = 1 }; let k = n*2 * .pi/L; let kl = simd_length(k); let sl = bands[c].2*sqrt(2/Float(NW))*(c == 0 ? (0.45+1.1*f) : 1); a.append(Wave(k: k, amp: sl/kl, phase: g.r(0,6.283), w: sqrt(0.49*kl)*3.2, p0: 0, p1: 0, p2: 0)) } }; return a }()
let waveB = bufA(waves)
struct OcM { var c: V4; var p: V4; var R, A, mode, pad: UInt32; var L: V4 }
struct SkyP { var sun: V4; var e: V4; var c: V4 }
let skyT = tex(.rgba16Float, 2048, 1024, mips: true)
let skyC = tex(.rgba16Float, 2304, 1296)

// ---------- модели ----------
struct Proto { var vtx, idx, mat, pad: UInt32 }
var allP: [Float] = [], allA: [Float] = [], allI: [UInt32] = []; var protos: [Proto] = [], protoTri: [(Int,Int)] = []
func reg(_ m: Mesh, _ mat: Int) -> Int { protos.append(Proto(vtx: UInt32(allP.count/3), idx: UInt32(allI.count), mat: UInt32(mat), pad: 0)); protoTri.append((allI.count, m.i.count/3)); for k in 0..<m.p.count { allP += [m.p[k].x, m.p[k].y, m.p[k].z]; allA += [m.n[k].x, m.n[k].y, m.n[k].z, m.a[k]] }; allI += m.i; return protos.count-1 }
let PT = reg(Mesh(p: [V3(0,0,0)], n: [V3(0,1,0)], a: [0], i: [0,0,0]), 0), PO = reg(Mesh(p: [V3(0,0,0)], n: [V3(0,1,0)], a: [0], i: [0,0,0]), 1)
let pCon = (0..<5).map { reg(conifer(UInt64($0+1)), 2) }, pLeaf = (0..<5).map { reg(broadleaf(UInt64($0+1)), 3) }, pGr = (0..<3).map { reg(grassT(UInt64($0+1)), 4) }, pRock = (0..<4).map { reg(rockM(UInt64($0+1)), 5) }
let pLH = reg(lighthouse(), 6), pLan = reg(lathe([(0,0.822),(0.030,0.824),(0.033,0.845),(0.030,0.868),(0,0.872)], 32), 7)
let c = UC // ---- герой: простой робот. Меняй размеры (полуразмер в клетках, 1 клетка = UC) и цвет материала M_GEROY в шейдере
let kBody = reg({ var m = roundedBox(V3(4.6,3.3,3)*c, 1.15*c, 10); m.add(lathe([(0,3.2*c),(0.22*c,3.2*c),(0.16*c,4.6*c),(0,4.62*c)], 24)); m.add(sphereM(0.48*c, 48).moved(V3(0,4.95*c,0))); return m }(), 8), kArm = reg(roundedBox(V3(0.62,1.5,0.8)*c, 0.6*c, 8), 8), kLeg = reg(roundedBox(V3(0.95,1.0,1.1)*c, 0.42*c, 6), 8), kEye = reg(roundedBox(V3(0.62,0.86,0.2)*c, 0.19*c, 8), 9)
var mDesk = Mesh(); mDesk.quad(V3(-1700,DESKY,900), V3(1700,DESKY,900), V3(1700,DESKY,-640), V3(-1700,DESKY,-640), V3(0,1,0), 1); let pDesk = reg(mDesk, 10)
let MC = V3(200, 236, -330), MHW: Float = 430, MHH: Float = 242
var mScr = Mesh(); mScr.quad(MC+V3(-MHW,-MHH,0), MC+V3(MHW,-MHH,0), MC+V3(MHW,MHH,0), MC+V3(-MHW,MHH,0), V3(0,0,1), 1); let pScr = reg(mScr, 11)
var mFr = roundedBox(V3(MHW+9, MHH+9, 9), 6, 5).moved(MC + V3(0,0,-9.6)); mFr.add(roundedBox(V3(46,90,7), 5, 4).moved(V3(MC.x, 20, -352))); mFr.add(roundedBox(V3(130,4,80), 3.5, 4).moved(V3(MC.x, DESKY+4, -345))); let pFr = reg(mFr, 12)
let pLamp = reg(sphereM(33, 128).moved(LAMP), 13)
let pBaseW = reg(lathe([(0,DESKY+0.2),(111,DESKY+0.2),(113.5,DESKY+2),(114,DESKY+4.5),(113.5,DESKY+8),(109,DESKY+11),(107,DESKY+15),(106.5,DESKY+24),(105.5,DESKY+29),(102.5,DESKY+31.5)], 200), 14)
let pBaseB = reg({ var m = lathe([(100.2,DESKY+31),(103.6,DESKY+31.2),(104.4,DESKY+32.4),(104.4,DESKY+37),(103.6,DESKY+38.2),(95,DESKY+38.4)], 200); m.add(lathe([(16,DESKY+0.2),(44,DESKY+0.2),(46,DESKY+2),(46,DESKY+5),(43,DESKY+7),(6,DESKY+9),(4.2,DESKY+12),(4.2,LAMP.y-36),(9,LAMP.y-34),(13,LAMP.y-29)], 96).moved(V3(LAMP.x,0,LAMP.z))); return m }(), 15)
var mWall = Mesh(); mWall.quad(V3(-4000,-1500,-900), V3(4000,-1500,-900), V3(4000,3000,-900), V3(-4000,3000,-900), V3(0,0,1), 1); let pWall = reg(mWall, 16)
let pMug = reg({ var m = lathe([(0,DESKY+1),(30,DESKY+1),(34,DESKY+4),(35,DESKY+10),(36,DESKY+76),(35,DESKY+78),(33.4,DESKY+76),(33,DESKY+12),(0,DESKY+10)], 96); m.add(torusArc(22, 5, -1.45, 1.45).moved(V3(35,DESKY+42,0))); return m.moved(V3(-232,0,-92)) }(), 18)
let pBooks = reg({ var m = Mesh(); var y = DESKY; for (w, h, d, r, s) in [(Float(120),Float(13),Float(84),Float(0.06),Float(1)),(112,10,80,-0.10,2),(98,15,74,0.03,3)] { var b = roundedBox(V3(w,h,d), 2, 3, a: s == 2 ? 0.4 : 0.1); b.add(roundedBox(V3(w-1.5,h-3,d-1.5).self, 1, 2, a: 1).moved(V3(2.5,0,2.5))); m.add(b, { rotY($0, r) + V3(0, y+h, 0) }, { rotY($0, r) }); y += h*2 }; return m.moved(V3(-430,0,-20)) }(), 20)
let pKeys = reg({ var m = Mesh(); for r in 0..<4 { for k in 0..<13 { let big = r == 3 && k >= 3 && k <= 8; if big && k > 3 { continue }; let w: Float = big ? 9 + 5*21 : 9; let x = Float(k)*21 + (big ? 52.5 : 0) + Float(r)*4; m.add(roundedBox(V3(w,5,9), 2.4, 4, a: (r == 1 && k == 12) ? 1 : 0).moved(V3(x, DESKY+13, Float(r)*21))) } }; return m.moved(V3(150,0,-120)) }(), 19)
let pKbB = reg(roundedBox(V3(146,4.5,48), 4, 4).moved(V3(150+130, DESKY+5, -120+32)), 12)
let BIRDN = 26; let birdStart = protos.count; for _ in 0..<BIRDN { _ = reg(Mesh(p: Array(repeating: V3(0,0,0), count: 12), n: Array(repeating: V3(0,1,0), count: 12), a: Array(repeating: 1, count: 12), i: Array(0..<12).map { UInt32($0) }), 17) }
let vP = bufA(allP), vA = bufA(allA), vI = bufA(allI), prB = bufA(protos)

// ---------- лес ----------
struct Plant { var p: V3; var s: Float; var r: Float; var pr: Int; var d: Float; var lean: V2 }
let GRW = V4(-14, 92, 0.0225, 0.75)
func fnz(_ x: Float, _ y: Float) -> Float { (sin(x*0.13+1.7*sin(y*0.09))+sin(y*0.17+1.3*sin(x*0.11+2)))*0.25+0.5 }
let plants: [Plant] = { var g = RNG(s: 99); var a: [Plant] = []; let sp: Float = 0.36; let n = Int(180/sp); func sl(_ x: Float, _ z: Float) -> Float { let e: Float = 0.12; let dx = hAt(x+e,z)-hAt(x-e,z), dz = hAt(x,z+e)-hAt(x,z-e); return 2*e/sqrt(dx*dx+dz*dz+4*e*e) }
  for j in 0..<n { for i in 0..<n { let x = -90+(Float(i)+g.u())*sp, z = -90+(Float(j)+g.u())*sp; let h = hAt(x,z); if h < 0.42 || h > 27 { _ = g.u(); continue }; let s = sl(x,z); let f = fnz(x*1.9,z*1.9), f2 = fnz(x*0.6+30,z*0.6); let tl: Float = 21 + 6*(f2-0.5)*2; var den = ss(0.60,0.78,s)*ss(tl, tl-7, h)*(0.35+0.75*ss(0.25,0.6,f)); let dl = simd_length(V2(x-LH.x,z-LH.z)); den *= ss(2.6,6.5,dl); if x > LH.x-1 && x < LH.x+8 && z > LH.z-2 && z < LH.z+9 { den *= 0.12 }; if g.u() > den { continue }
    let con = g.u() < cl(0.28 + (h-4)*0.055 + (f2-0.5)*0.9, 0.08, 0.98); let sc = con ? g.r(0.62,1.25)*(1.05-0.35*ss(12,24,h)) : g.r(0.55,0.98); let d = simd_length(V2(x-GRW.x,z-GRW.y))*GRW.z + (fnz(x*2.3+9,z*2.1)-0.5)*0.45 + g.r(-0.12,0.12); a.append(Plant(p: V3(x,h-0.02,z), s: sc, r: g.r(0,6.28), pr: con ? pCon[Int(g.u()*4.99)] : pLeaf[Int(g.u()*4.99)], d: d, lean: V2(g.r(-0.05,0.05), g.r(-0.05,0.05)))) } }
  return a }()
let tufts: [Plant] = { var g = RNG(s: 5); var a: [Plant] = []; for _ in 0..<90000 { let r = 17*pow(g.u(),0.62), an = g.r(0,6.283); let x = LH.x+3+cos(an)*r, z = LH.z+1+sin(an)*r; let h = hAt(x,z); if h < 0.7 { continue }; let e: Float = 0.1; let dx = hAt(x+e,z)-hAt(x-e,z), dz = hAt(x,z+e)-hAt(x,z-e); if 2*e/sqrt(dx*dx+dz*dz+4*e*e) < 0.72 { continue }; let dl = simd_length(V2(x-LH.x,z-LH.z)); if dl < 0.42 { continue }; let hs = V2(x-(LH.x+0.77),z-(LH.z+0.1)); if abs(hs.x) < 0.33 && abs(hs.y) < 0.24 { continue }; a.append(Plant(p: V3(x,h-0.01,z), s: g.r(0.09,0.21), r: g.r(0,6.28), pr: pGr[Int(g.u()*2.99)], d: simd_length(V2(x-GRW.x,z-GRW.y))*GRW.z+g.r(-0.15,0.15), lean: V2(0,0))) }; return a }()
let rocks: [Plant] = { var g = RNG(s: 31); var a: [Plant] = []; var tr = 0; while a.count < 9000 && tr < 900000 { tr += 1; let x = g.r(-88,88), z = g.r(-88,88); let h = hAt(x,z); if h < -0.5 { continue }; let near = simd_length(V2(x-LH.x,z-LH.z)) < 12; let shore = h < 0.9; if !shore && !(near && g.u() < 0.6) && g.u() > 0.018 { continue }; if simd_length(V2(x-LH.x,z-LH.z)) < 0.8 { continue }; let s = pow(g.u(),3.4)*(shore ? 0.52 : 0.36)+0.04; a.append(Plant(p: V3(x,h-s*0.15,z), s: s, r: g.r(0,6.28), pr: pRock[Int(g.u()*3.99)], d: 0, lean: V2(g.r(-0.4,0.4),g.r(-0.4,0.4)))) }; return a }()

// ---------- структуры ускорения ----------
final class ASB { var a: MTLAccelerationStructure?; var s: MTLBuffer?
  func build(_ d: MTLAccelerationStructureDescriptor) { let z = dev.accelerationStructureSizes(descriptor: d); if a == nil || a!.size < z.accelerationStructureSize { a = dev.makeAccelerationStructure(size: z.accelerationStructureSize)! }; if s == nil || s!.length < z.buildScratchBufferSize { s = dev.makeBuffer(length: z.buildScratchBufferSize, options: .storageModePrivate)! }
    let cb = queue.makeCommandBuffer()!; let e = cb.makeAccelerationStructureCommandEncoder()!; if let id = d as? MTLInstanceAccelerationStructureDescriptor { for x in id.instancedAccelerationStructures! { e.useResource(x, usage: .read) } }; e.build(accelerationStructure: a!, descriptor: d, scratchBuffer: s!, scratchBufferOffset: 0); e.endEncoding(); cb.commit(); cb.waitUntilCompleted(); if let er = cb.error { print("AS", er); exit(3) } } }
func triD(_ v: MTLBuffer, _ vo: Int, _ i: MTLBuffer, _ io: Int, _ n: Int, fast: Bool = false) -> MTLPrimitiveAccelerationStructureDescriptor { let g = MTLAccelerationStructureTriangleGeometryDescriptor(); g.vertexBuffer = v; g.vertexBufferOffset = vo; g.vertexStride = 12; g.vertexFormat = .float3; g.indexBuffer = i; g.indexBufferOffset = io; g.indexType = .uint32; g.triangleCount = n; g.opaque = true; let d = MTLPrimitiveAccelerationStructureDescriptor(); d.geometryDescriptors = [g]; if fast { d.usage = .preferFastBuild }; return d }
let asB: [ASB] = protos.indices.map { _ in ASB() }
for k in protos.indices where k != PT && k != PO { asB[k].build(triD(vP, Int(protos[k].vtx)*12, vI, protoTri[k].0*4, protoTri[k].1)); asB[k].s = nil }
let tlas = ASB(); let instCap = plants.count + tufts.count + rocks.count + 200
let instB = buf(instCap*MemoryLayout<MTLAccelerationStructureUserIDInstanceDescriptor>.stride)
func lod0(_ t: Float) { FileHandle.standardError.write("".data(using: .utf8)!) }
var lastTerr: Float = -99
struct PTP { var W, H, spp, base, seed, maxB, flags, pad: UInt32 }
struct DNP { var W, H: UInt32; var R, F: Int32; var k, ka, kn, kz: Float }
let treeCount = plants.count
// ---------- текст ----------
func font(_ s: CGFloat, _ file: String = "mono.ttf") -> CTFont { let d = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: base+"/data/"+file) as CFURL) as! [CTFontDescriptor]; return CTFontCreateWithFontDescriptor(d[0], s, nil) }
func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
let ORANGE = (0.90, 0.45, 0.30)
final class Canvas { let w: Int, h: Int; let ctx: CGContext; init(_ w: Int, _ h: Int) { self.w = w; self.h = h; ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; ctx.setShouldSmoothFonts(false) }
  func clear(_ c: CGColor?) { ctx.clear(CGRect(x: 0, y: 0, width: w, height: h)); if let c = c { ctx.setFillColor(c); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h)) } }
  @discardableResult func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ f: CTFont, _ c: CGColor) -> CGFloat { let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): c])); ctx.textPosition = CGPoint(x: x, y: CGFloat(h)-y); CTLineDraw(l, ctx); return CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) }
  func rect(_ x: CGFloat, _ y: CGFloat, _ ww: CGFloat, _ hh: CGFloat, _ c: CGColor, _ r: CGFloat = 0) { ctx.setFillColor(c); ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: CGFloat(h)-y-hh, width: ww, height: hh), cornerWidth: r, cornerHeight: r, transform: nil)); ctx.fillPath() }
  func star(_ x: CGFloat, _ y: CGFloat, _ R: CGFloat, _ rot: CGFloat, _ c: CGColor) { ctx.setStrokeColor(c); ctx.setLineWidth(R*0.27); ctx.setLineCap(.round); for k in 0..<6 { let a = rot + CGFloat(k) * .pi/6; ctx.move(to: CGPoint(x: x-cos(a)*R, y: CGFloat(h)-y-sin(a)*R)); ctx.addLine(to: CGPoint(x: x+cos(a)*R, y: CGFloat(h)-y+sin(a)*R)) }; ctx.strokePath() }
  func upload(_ t: MTLTexture) { t.replace(region: MTLRegionMake2D(0,0,w,h), mipmapLevel: 0, withBytes: ctx.data!, bytesPerRow: w*4) } }
// --- набор текста: моменты нажатий (общие для картинки и звука)
let PROMPT1 = Array(ZAPROS), PROMPT2 = Array(ZAPROS2)
let KEYS1: [Float] = (0..<PROMPT1.count).map { let k = Float($0); return 0.62 + k*min(0.116, 1.06/Float(max(1, PROMPT1.count-1))) + 0.014*sin(k*2.3) }; let ENTER1: Float = 2.12
let KEYS2: [Float] = (0..<PROMPT2.count).map { let k = Float($0); return T_MSG + 0.10 + k*min(0.058, 1.55/Float(max(1, PROMPT2.count))) + (k > 5 ? 0.20 : 0) + 0.012*sin(k*2.7) }
func typed(_ p: [Character], _ k: [Float], _ t: Float) -> String { String(p.prefix(k.filter { $0 <= t }.count)) }
// --- монитор в комнате
let scrC = Canvas(2560, 1440); let scrT = tex(.rgba8Unorm_srgb, 2560, 1440, mips: true); let scrS = tex(.rgba8Unorm_srgb, 2560, 1440, shared: true); var scrKey = "-"
func drawScreen(_ t: Float) { let s = typed(PROMPT2, KEYS2, t); let on = t < T_MSG ? fmod(t,1.0) < 0.5 : (t < KEYS2.last!+0.3 || fmod(t - KEYS2.last!, 0.9) < 0.45); let key = "\(s)|\(on)"; if key == scrKey { return }; scrKey = key
  let C = scrC; C.clear(col(0.075,0.072,0.070)); let f = font(66), fs = font(54); let W = col(0.93,0.91,0.88), G = col(0.52,0.50,0.48), O = col(ORANGE.0,ORANGE.1,ORANGE.2)
  C.rect(0,0,2560,84,col(0.115,0.110,0.106)); for (k,cc) in [col(0.93,0.42,0.36),col(0.95,0.74,0.33),col(0.42,0.77,0.38)].enumerated() { C.ctx.setFillColor(cc); C.ctx.fillEllipse(in: CGRect(x: 44+CGFloat(k)*52, y: 1440-57, width: 30, height: 30)) }
  var y: CGFloat = 168; C.text("> ", 110, y, f, G); C.text(ZAPROS, 110+89, y, f, W); y += 92
  for (a,b) in [("Солнце","готово"),("Океан","готово"),("Горы","готово"),("Лес","\(treeCount.formattedRu) деревьев"),("Маяк","горит")] { C.ctx.setFillColor(O); C.ctx.fillEllipse(in: CGRect(x: 118, y: 1440-y+6, width: 32, height: 32)); let w = C.text(a, 199, y, fs, W); C.text("  "+b, 199+w, y, fs, G); y += 76 }
  // новое сообщение — крупно, в поле ввода
  let fb = font(106); let LN = col(0.30,0.29,0.28); C.rect(60, 716, 2440, 5, LN); C.rect(60, 926, 2440, 5, LN); C.text(">", 86, 862, fb, O); let w2 = C.text(s, 86+136, 862, fb, W); if on { C.rect(86+136+w2+6, 773, 58, 110, O) }
  scrC.upload(scrS); blitScreen() }
func blitScreen() { let cb = queue.makeCommandBuffer()!; let e = cb.makeBlitCommandEncoder()!; e.copy(from: scrS, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: 2560, height: 1440, depth: 1), to: scrT, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin()); e.generateMipmaps(for: scrT); e.endEncoding(); cb.commit(); cb.waitUntilCompleted() }
extension Int { var formattedRu: String { let s = String(self); var o = ""; for (i,ch) in s.enumerated() { if i > 0 && (s.count-i)%3 == 0 { o += "\u{00A0}" }; o.append(ch) }; return o } }

// ---------- кадр мира ----------
var W = Int(arg("w","960"))!, H = Int(arg("h","540"))!
let SPPN = Int(arg("spp","32"))!
var accB = buf(W*H*16*4, .storageModePrivate); let hdrT = tex(.rgba16Float, W, H)
let dnb = (0..<9).map { _ in buf(W*H*16, .storageModePrivate) }
func m43(_ r: simd_float3x3, _ t: V3) -> MTLPackedFloat4x3 { var m = MTLPackedFloat4x3(); m.columns.0 = MTLPackedFloat3Make(r.columns.0.x,r.columns.0.y,r.columns.0.z); m.columns.1 = MTLPackedFloat3Make(r.columns.1.x,r.columns.1.y,r.columns.1.z); m.columns.2 = MTLPackedFloat3Make(r.columns.2.x,r.columns.2.y,r.columns.2.z); m.columns.3 = MTLPackedFloat3Make(t.x,t.y,t.z); return m }
func rY(_ a: Float) -> simd_float3x3 { simd_float3x3(V3(cos(a),0,-sin(a)), V3(0,1,0), V3(sin(a),0,cos(a))) }
func rX(_ a: Float) -> simd_float3x3 { simd_float3x3(V3(1,0,0), V3(0,cos(a),sin(a)), V3(0,-sin(a),cos(a))) }
func rZ(_ a: Float) -> simd_float3x3 { simd_float3x3(V3(cos(a),sin(a),0), V3(-sin(a),cos(a),0), V3(0,0,1)) }
func scl(_ v: V3) -> simd_float3x3 { simd_float3x3(diagonal: v) }
func birds(_ t: Float) { var g = RNG(s: 8); let p = vP.contents().bindMemory(to: Float.self, capacity: allP.count); let q = vA.contents().bindMemory(to: Float.self, capacity: allA.count); let tt = t - 9.6
  for b in 0..<BIRDN { let pr = protos[birdStart+b]; let row = Float(b/2+1), side: Float = b%2 == 0 ? -1 : 1; let ph = g.r(0,6.28), jx = g.r(-0.5,0.5), jy = g.r(-0.5,0.5), jz = g.r(-0.6,0.6); let dir = simd_normalize(V3(-0.93,0.05,-0.36)); let rt = simd_normalize(simd_cross(dir, V3(0,1,0))); let c0 = V3(-28.4,8.55,60.4) + dir*((tt-1.55)*8.5) - dir*(row*0.62+jz*0.6) + rt*(side*row*0.42+jx*0.7) + V3(0,jy*0.5+0.18*sin(tt*1.6+ph),0); let fl = sin(tt*15+ph*0.35+row*0.3); let sz: Float = 0.21; let up = V3(0,1,0)
    func P(_ f: Float, _ s: Float, _ u: Float) -> V3 { c0 + (dir*f + rt*s + up*u)*sz }
    let e = fl*0.55, tip = fl*1.15 - 0.15; let vs = [P(0.75,0,0),P(-0.8,0.07,0),P(-0.8,-0.07,0.05), P(0.28,0,0.05),P(-0.25,0,0.05),P(0.05,0.75,e), P(0.28,0,0.05),P(-0.25,0,0.05),P(0.05,-0.75,e), P(0.16,0.72,e),P(-0.2,0.5,e*0.7),P(-0.28,1.45,tip)]; var all = vs; all[9] = P(0.18,0.62,e*0.85); all[10] = P(-0.18,0.62,e*0.85); all[11] = P(-0.30,1.5,tip)
    for k in 0..<12 { let o = Int(pr.vtx)+k; p[o*3]=all[k].x; p[o*3+1]=all[k].y; p[o*3+2]=all[k].z; q[o*4]=0; q[o*4+1]=1; q[o*4+2]=0 }
    // второе крыло-кончик рисуем симметрично тем же треугольником корпуса
    asB[birdStart+b].build(triD(vP, Int(pr.vtx)*12, vI, protoTri[birdStart+b].0*4, 4, fast: true)) } }
var stats = ""
func renderWorld(_ t: Float, spp: Int, denoise: Bool) {
  let s = state(t), cm0 = camera(t), cm1 = camera(t + 0.5/FPS); drawScreen(t)
  var u = [V4](repeating: V4(0,0,0,0), count: 96); let asp = Float(W)/Float(H)
  func putCam(_ o: Int, _ c: Cam) { let f = simd_normalize(c.look - c.pos); var r = simd_normalize(simd_cross(f, V3(0,1,0))); var up = simd_cross(r, f); let cr = cos(c.roll), sr = sin(c.roll); let r2 = r*cr + up*sr; up = up*cr - r*sr; r = r2; u[o] = V4(c.pos, tan(c.fov * .pi/360)); u[o+1] = V4(r, asp); u[o+2] = V4(up, c.ap); u[o+3] = V4(f, c.focus) }
  putCam(0, cm0); putCam(4, cm1)
  u[8] = V4(s.sun, 0.62 * .pi/180); u[9] = V4(s.sunE, s.skyMix); u[10] = V4(t, Float(Int(t*FPS)), Float(W), Float(H)); u[11] = V4(s.growT, s.ocean, s.glass, 0); u[12] = V4(s.lpos, s.lrad); u[13] = V4(s.LR, s.vis); u[14] = V4(MC, MHW); u[15] = V4(1,0,0,MHH); u[16] = V4(0,1,0,s.mon); u[17] = V4(s.haze, s.hazeH, s.mist, t*0.55); u[18] = OL; u[19] = V4(s.lant, s.spray, 1-s.skyMix, s.foam); u[20] = V4(s.room, s.snow); u[21] = V4(V3(560,360,-160), 150); u[22] = V4(s.rim, ZIMA ? 1 : 0); u[23] = V4(GC, 100); u[24] = GRW
  let uB = bufA(u)
  // рельеф
  let settle = T_RISE + 3.6; let tk = min(t, settle)
  if lastTerr != tk { lastTerr = tk; var P = TerP(t0: T_RISE - 0.35, dur: 2.3, delay: 0.75, dom: DOM, c: V4(6,-20,tk,0), shake: 0.03, p1: 0, p2: 0, p3: 0); run { e in e.setTexture(h0T, index: 0); e.setTexture(curT, index: 1); e.setTexture(nzT, index: 2); e.setBuffer(terV, offset: 0, index: 0); e.setBytes(&P, length: MemoryLayout<TerP>.stride, index: 1); disp(e, "terrainUpdate", M, M) }; asB[PT].build(triD(terV, 0, terI, 0, (M-1)*(M-1)*2, fast: tk < settle)) }
  // океан
  var op = V4(OL.x, OL.y, OL.z, t); var oc = SIMD4<UInt32>(UInt32(NW),0,0,0)
  run { e in e.setTexture(ocD, index: 0); e.setTexture(ocS, index: 1); e.setBuffer(waveB, offset: 0, index: 0); e.setBytes(&op, length: 16, index: 1); e.setBytes(&oc, length: 16, index: 2); disp(e, "oceanTiles", 512, 512) }; mips(ocD); mips(ocS)
  let discMode = s.ocean <= 0; let amp: Float = mix(1.45, 0.75, ss(6, 9, t))
  var om = OcM(c: V4(discMode ? 0 : cm0.pos.x, discMode ? 0 : cm0.pos.z, amp, 0), p: V4(0.12, discMode ? 97.3 : 4200, 0, 0), R: UInt32(OR), A: UInt32(OA), mode: discMode ? 1 : 0, pad: 0, L: OL)
  run { e in e.setTexture(ocD, index: 0); e.setTexture(curT, index: 1); e.setBuffer(ocV, offset: 0, index: 0); e.setBuffer(ocAt, offset: 0, index: 1); e.setBytes(&om, length: MemoryLayout<OcM>.stride, index: 2); disp(e, "oceanMesh", OA, OR) }
  asB[PO].build(triD(ocV, 0, ocI, 0, (OR-1)*OA*2, fast: true))
  // небо
  if s.skyMix > 0 { var sk = SkyP(sun: V4(s.sun,0), e: V4(15, 0, curve1([(2.9,-0.035),(5,-0.05),(6.5,-0.09),(11,-0.08)],t), t*1.0), c: V4(1,0,0,0)); run { e in e.setTexture(skyT, index: 0); e.setTexture(nzT, index: 1); e.setBytes(&sk, length: MemoryLayout<SkyP>.stride, index: 0); disp(e, "skyUpdate", 2048, 1024) }; run { e in e.setTexture(skyC, index: 0); e.setTexture(nzT, index: 1); e.setBytes(&sk, length: MemoryLayout<SkyP>.stride, index: 0); e.setBuffer(uB, offset: 0, index: 1); disp(e, "skyCamera", 2304, 1296) }; mips(skyT) }
  // экземпляры
  let ip = instB.contents().bindMemory(to: MTLAccelerationStructureUserIDInstanceDescriptor.self, capacity: instCap); var n = 0
  func inst(_ pr: Int, _ m: MTLPackedFloat4x3, _ mask: UInt32) { ip[n].transformationMatrix = m; ip[n].options = [.opaque, .disableTriangleCulling]; ip[n].mask = mask; ip[n].intersectionFunctionTableOffset = 0; ip[n].accelerationStructureIndex = UInt32(pr); ip[n].userID = UInt32(pr); n += 1 }
  let I3 = matrix_identity_float3x3, id = m43(I3, V3(0,0,0)); let grown = t > T_GROW - 0.2
  if grown { for (li, list) in [plants, tufts].enumerated() { for q in list { let x = cl((s.growT - q.d - (li == 1 ? 0.25 : 0))/0.62); if x <= 0 && t < T_GROW+4.2 { inst(q.pr, m43(I3*0.0005, q.p - V3(0,0.4,0)), 0); continue }; let y = x - 1; let k = x >= 1 ? 1 : max(0.02, 1 + 2.4*y*y*y + 1.4*y*y); let sw = 0.012*sin(t*2.1 + q.p.x*0.6 + q.p.z*0.35); let R = rZ(q.lean.x + sw)*rX(q.lean.y)*rY(q.r); let w = q.s*k; inst(q.pr, m43(R*scl(V3(w*(0.75+0.25*k),w,w*(0.75+0.25*k))), q.p), 2) } } }
  if t > T_RISE + 2.6 { let rs = ss(T_RISE+2.6, T_RISE+3.3, t); for q in rocks { inst(q.pr, m43(rX(q.lean.x)*rZ(q.lean.y)*rY(q.r)*q.s, q.p - V3(0,(1-rs)*q.s*2,0)), 2) } }
  let lb = cl((t - 9.35)/0.75); if lb > 0 { let y = lb - 1; let k = lb >= 1 ? 1 : 1 + 2.2*y*y*y + 1.2*y*y; let sc: Float = 3.2; inst(pLH, m43(scl(V3(sc,sc*k,sc)), LH + V3(0,-0.02,0)), 2); inst(pLan, m43(scl(V3(sc,sc*k,sc)), LH), 8) }
  if t > 9.4 && t < 12.6 { birds(t); for b in 0..<BIRDN { inst(birdStart+b, id, 2) } }
  inst(PT, id, 2); inst(PO, id, 1)
  if s.skyMix < 1 { for p in [pDesk,pScr,pFr,pBaseW,pBaseB,pWall,pMug,pBooks,pKeys,pKbB] { inst(p, id, 4) }; inst(pLamp, id, 8)
    if GEROY { let k = geroy(t); let R = rY(k.yaw)*rZ(k.lean)*rX(k.pitch)*scl(V3(1/sqrt(k.sq), k.sq, 1/sqrt(k.sq))); let O = KPOS + V3(0, k.y, 0); func part(_ p: Int, _ of: V3, _ L: simd_float3x3) { inst(p, m43(R*L, O + R*of), 4) }
      part(kBody, V3(0,5.1,0)*UC, I3); for sd in [Float(-1), 1] { part(kArm, V3(sd*5.35, 4.7 - 0.35*k.arm, 0)*UC, rZ(sd*(0.12 - 0.10*k.arm + 0.05*sin(t*2.3)))); part(kEye, V3(sd*1.75, 5.5, 2.95)*UC, scl(V3(1, max(0.06, 1 - 0.94*k.blink), 1))) }
      for (q, lx) in [Float(-2.1), 2.1].enumerated() { let lift = max(0, (q%2 == 0 ? 1 : -1)*k.step)*0.5; part(kLeg, V3(lx, 1.0 + lift, 0)*UC, I3) } } }
  let id2 = MTLInstanceAccelerationStructureDescriptor(); id2.instancedAccelerationStructures = asB.map { $0.a! }; id2.instanceCount = n; id2.instanceDescriptorBuffer = instB; id2.instanceDescriptorType = .userID; id2.instanceDescriptorStride = MemoryLayout<MTLAccelerationStructureUserIDInstanceDescriptor>.stride; tlas.build(id2)
  // трассировка
  do { let cb = queue.makeCommandBuffer()!; let e = cb.makeBlitCommandEncoder()!; e.fill(buffer: accB, range: 0..<accB.length, value: 0); e.endEncoding(); cb.commit() }
  let chunk = max(1, min(8, 8*960*540*2/(W*H))); var done = 0; let blas = asB.compactMap { $0.a }
  var cbs: [MTLCommandBuffer] = []
  while done < spp { let c = min(chunk, spp-done); var P = PTP(W: UInt32(W), H: UInt32(H), spp: UInt32(c), base: UInt32(done), seed: UInt32(Int(t*FPS+0.5)), maxB: 20, flags: 0, pad: 0); let cb = queue.makeCommandBuffer()!; let e = cb.makeComputeCommandEncoder()!; e.useResources(blas, usage: .read); e.setAccelerationStructure(tlas.a!, bufferIndex: 0); e.setBuffer(uB, offset: 0, index: 1); e.setBytes(&P, length: MemoryLayout<PTP>.stride, index: 2); for (i,b) in [accB,vP,vA,vI,prB,ocI,ocAt].enumerated() { e.setBuffer(b, offset: 0, index: 3+i) }; for (i,x) in [nzT,curT,ocS,skyT,scrT,skyC].enumerated() { e.setTexture(x, index: i) }; disp(e, "pathtrace", W, H); e.endEncoding(); cb.commit(); cbs.append(cb); if cbs.count > 2 { cbs.removeFirst().waitUntilCompleted() }; done += c }
  cbs.last?.waitUntilCompleted(); if let er = cbs.last?.error { print("GPU", er); exit(3) }
  // шумодав
  var D = DNP(W: UInt32(W), H: UInt32(H), R: 5, F: 1, k: denoise ? Float(arg("dnk","0.55"))! : 0, ka: 90, kn: 14, kz: 400)
  run { e in e.setBuffer(accB, offset: 0, index: 0); e.setBytes(&D, length: MemoryLayout<DNP>.stride, index: 1); for k in 0..<5 { e.setBuffer(dnb[k], offset: 0, index: 2+k) }; disp(e, "dnPrep", W, H)
    if denoise { e.setBuffer(dnb[4], offset: 0, index: 0); e.setBuffer(dnb[5], offset: 0, index: 2); disp(e, "dnVar", W, H); for (x,y,o) in [(0,1,6),(1,0,7)] { e.setBuffer(dnb[x], offset: 0, index: 0); e.setBuffer(dnb[y], offset: 0, index: 2); e.setBuffer(dnb[5], offset: 0, index: 3); e.setBuffer(dnb[2], offset: 0, index: 4); e.setBuffer(dnb[3], offset: 0, index: 5); e.setBuffer(dnb[o], offset: 0, index: 6); disp(e, "dnNLM", W, H) } }
    e.setBuffer(dnb[denoise ? 6 : 0], offset: 0, index: 0); e.setBuffer(dnb[denoise ? 7 : 1], offset: 0, index: 2); e.setTexture(hdrT, index: 0); disp(e, "dnMerge", W, H) } }

// ---------- макро экрана (первая сцена) ----------
let MW = 420, MHt = 120; let macC = Canvas(MW, MHt); let macT = tex(.rgba8Unorm, MW, MHt, shared: true)
let ADV: Float = 15.6, CX0: Float = 60, CY0: Float = 74 // шаг символа, начало, базовая линия (в пикселях экрана)
func drawMacro(_ t: Float) { let C = macC; C.clear(col(0,0,0)); let f = font(26); let s = typed(PROMPT1, KEYS1, t); C.text(">", CGFloat(CX0), CGFloat(CY0), f, col(0.62,0.60,0.58)); for (i,ch) in s.enumerated() { let age = t - KEYS1[i]; let g = Double(ss(0.18, 0.0, age)); C.text(String(ch), CGFloat(CX0 + ADV*Float(i+2)), CGFloat(CY0), f, col(0.93, 0.92 - 0.25*g, 0.90 - 0.45*g)) }
  let last = KEYS1.filter { $0 <= t }.last ?? -9; let on = t > ENTER1 - 0.35 || t - last < 0.35 || fmod(t, 0.62) < 0.36; if on { let fl = Double(ss(ENTER1, ENTER1+0.25, t)); C.rect(CGFloat(CX0 + ADV*Float(s.count+2)), CGFloat(CY0-24), 15, 30, col(0.90+0.1*fl, 0.45+0.25*fl, 0.30+0.18*fl)) }
  C.upload(macT) }
struct MacP { var cp, cr, cu, cf, cp1, cr1, cu1, cf1, q, g: V4 }
func macroCam(_ t: Float) -> Cam { let cur = curve1([(0,2),(0.55,2.2),(1.75,Float(PROMPT1.count+2))], t); let cx = CX0 + ADV*(cur+0.5); let mid = CX0 + ADV*(1.2 + Float(PROMPT1.count)*0.5); let foc = V3(mix(cx, mid, ss(0.5,1.7,t)*0.80), -(CY0-9), 0); let dv = s5(ENTER1+0.02, 2.95, t); let endC = V3(CX0 + ADV*Float(PROMPT1.count+2) + 7.5, -(CY0-9), 0)
  let look = mix(foc, endC, ss(ENTER1-0.1, ENTER1+0.42, t)); let d = mix(curve1([(0,120),(1.8,250),(2.2,262)], t), 3.0, 1-pow(1-dv, 2.6)); let k = ss(ENTER1, 2.75, t); let dir = simd_normalize(V3(mix(-0.46+0.10*t,0,k), mix(-0.44+0.03*t,0,k), 1)); return Cam(pos: look + dir*d, look: look, fov: 34, focus: d, ap: mix(d*0.030, 0.05, k), roll: mix(-0.055,0,k)) }
func renderMacro(_ t: Float, spp: Int) { drawMacro(t); func pk(_ c: Cam) -> [V4] { let f = simd_normalize(c.look - c.pos); var r = simd_normalize(simd_cross(f, V3(0,1,0))); var up = simd_cross(r, f); let cr = cos(c.roll), sr = sin(c.roll); let r2 = r*cr + up*sr; up = up*cr - r*sr; r = r2; return [V4(c.pos, tan(c.fov * .pi/360)), V4(r, Float(W)/Float(H)), V4(up, c.ap), V4(f, c.focus)] }
  let a = pk(macroCam(t)), b = pk(macroCam(t + 0.5/FPS)); let gl = 0.85 + 5*ss(ENTER1, 2.8, t); var P = MacP(cp: a[0], cr: a[1], cu: a[2], cf: a[3], cp1: b[0], cr1: b[1], cu1: b[2], cf1: b[3], q: V4(t, 32, Float(MW), Float(MHt)), g: V4(1, gl, 0, Float(Int(t*FPS))))
  let n = max(1, spp/32); if n == 1 { run { e in e.setTexture(macT, index: 0); e.setTexture(hdrT, index: 1); e.setTexture(nzT, index: 2); e.setBytes(&P, length: MemoryLayout<MacP>.stride, index: 0); disp(e, "macro", W, H) } } else { P.q.y = Float(min(256, spp)); run { e in e.setTexture(macT, index: 0); e.setTexture(hdrT, index: 1); e.setTexture(nzT, index: 2); e.setBytes(&P, length: MemoryLayout<MacP>.stride, index: 0); disp(e, "macro", W, H) } } }

// ---------- плёнка + надписи ----------
let ovC = Canvas(1920, 1080); let ovT = tex(.rgba8Unorm, 1920, 1080, shared: true); let outT = tex(.rgba8Unorm, W, H, shared: true)
let bT: [MTLTexture] = (0..<8).map { tex(.rgba16Float, max(4, W >> ($0+1)), max(4, H >> ($0+1))) }
struct PoP { var e, bl, gr, fade, lift, ov: V4 }
let LOGS = NADPISI
func overlay(_ t: Float) -> Float { ovC.clear(nil); var used: Float = 0; let W1 = col(1,1,1), G1 = col(1,1,1,0.62), O = col(0.98,0.52,0.34)
  ovC.ctx.setShadow(offset: CGSize(width: 0, height: 0), blur: 22, color: col(0,0,0,0.55))
  if t > 3.3 && t < 11.75 { used = 1; let f = font(46); let fade = Double(ss(3.35, 3.6, t)*ss(11.7, 11.35, t)); let cur = LOGS.lastIndex { $0.0 <= t } ?? 0; let slide = ss(0, 0.28, t - LOGS[cur].0)
    for k in max(0,cur-2)...cur { let L = LOGS[k]; let back = Float(cur - k) - (1 - slide)*(1); let yy = 990 - 66*(back); let al = fade * (k == cur ? Double(slide) : Double(back > 1 ? max(0, 0.55*(2-back)) : 1 - 0.45*back)); if al <= 0.01 { continue }; ovC.ctx.saveGState(); ovC.ctx.setAlpha(al); let done = t > L.1
      if done { let cx: CGFloat = 104, cy = CGFloat(yy)-16; ovC.ctx.setStrokeColor(O); ovC.ctx.setLineWidth(6); ovC.ctx.setLineCap(.round); ovC.ctx.setLineJoin(.round); let q = CGFloat(ss(L.1, L.1+0.16, t)); let a = CGPoint(x: cx-14, y: 1080-cy), b = CGPoint(x: cx-4, y: 1080-cy-11), d = CGPoint(x: cx+16, y: 1080-cy+13); ovC.ctx.move(to: a); let q1 = min(1, q/0.35), q2 = max(0, (q-0.35)/0.65); ovC.ctx.addLine(to: CGPoint(x: a.x+(b.x-a.x)*q1, y: a.y+(b.y-a.y)*q1)); if q2 > 0 { ovC.ctx.addLine(to: CGPoint(x: b.x+(d.x-b.x)*q2, y: b.y+(d.y-b.y)*q2)) }; ovC.ctx.strokePath() }
      else { let br = CGFloat(15 + 3*sin(t*9)); ovC.star(104, CGFloat(yy)-16, br, CGFloat(t*2.2), O) }
      let w = ovC.text(L.2, 148, CGFloat(yy), f, W1); var ex = L.3; if ex == "@" { let kk = ss(8.05, 9.75, t); ex = "\(Int(Float(treeCount)*kk).formattedRu) деревьев" } else if ex == "#" { let kk = ss(5.4, 7.6, t); ex = "\(Int(Float(4194304)*kk).formattedRu) точек" }; if !ex.isEmpty { ovC.text(ex, 148+w+30, CGFloat(yy), f, G1) }; ovC.ctx.restoreGState() } }
  if t >= T_CUT { used = 1; let q = t - T_CUT; ovC.ctx.setShadow(offset: .zero, blur: 0, color: nil); let f = font(92), f2 = font(58); let s1 = Array(TITR1); let n = min(s1.count, max(0, Int((q-0.45)/min(0.055, 0.6/Float(max(1,s1.count)))))); let tot = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: "> " + TITR1, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f])), nil, nil, nil); let x0 = 960 - CGFloat(tot)/2 - 20; ovC.text(">", x0, 520, f, col(0.55,0.53,0.51)); let w = ovC.text("> " + String(s1.prefix(n)), x0, 520, f, col(0,0,0,0)); ovC.text(String(s1.prefix(n)), x0 + 2*92*0.6, 520, f, col(0.96,0.94,0.91)); _ = w
    let on = q < 1.2 || fmod(q, 0.62) < 0.36; if on { ovC.rect(x0 + CGFloat(2+n)*92*0.6 + 6, 520-76, 50, 94, col(0.92,0.46,0.30)) }
    let a = Double(ss(1.05, 1.4, q)); let l2 = TITR2; let w2 = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: l2, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f2])), nil, nil, nil); ovC.text(l2, 960-CGFloat(w2)/2, 646, f2, col(0.96,0.94,0.91,0.72*a)) }
  ovC.upload(ovT); return used }
func grade(_ t: Float) { let ex: Float = t < T_WORLD ? 1.0 : state(t).expo; let s = t < T_WORLD ? State() : state(t); var src = hdrT
  for i in 0..<8 { var p = V4(i == 0 ? 1 : 0, 220/ex, 0, 0); let a = src, b = bT[i]; run { e in e.setTexture(a, index: 0); e.setTexture(b, index: 1); e.setBytes(&p, length: 16, index: 0); disp(e, "bloomDown", b.width, b.height) }; src = b }
  let ov = overlay(t); let room = ss(T_PULL+1, T_PULL+2.6, t); var P = PoP(e: V4(ex, 0.42, 0.030, Float(Int(t*FPS))), bl: V4(t < T_WORLD ? 0.20 : mix(mix(0.15, 0.085, ss(4.6,6.4,t)), 0.11, room), 0, 0.0028, 0.22), gr: V4(1.15, 0.014, 0, 0), fade: V4(s.fadeC, s.fade), lift: V4(0.0006,0.0010,0.0018,0), ov: V4(ov,0,0,0)); if t < T_WORLD { let f = ss(2.62, 2.9, t); P.fade = V4(1.0,0.62,0.38,f); P.bl.w = 0.1 }; if t >= T_CUT { P.fade = V4(0,0,0,1); P.e.z = 0.012 }
  run { e in e.setTexture(hdrT, index: 0); for i in 0..<8 { e.setTexture(bT[i], index: 1+i) }; e.setTexture(ovT, index: 10); e.setTexture(outT, index: 11); e.setBytes(&P, length: MemoryLayout<PoP>.stride, index: 0); disp(e, "post", W, H) } }
func savePNG(_ p: String) { var d = [UInt8](repeating: 0, count: W*H*4); outT.getBytes(&d, bytesPerRow: W*4, from: MTLRegionMake2D(0,0,W,H), mipmapLevel: 0); let c = CGContext(data: &d, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W*4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; let u = URL(fileURLWithPath: p) as CFURL; let ty = p.hasSuffix("jpg") ? "public.jpeg" : "public.png"; let ds = CGImageDestinationCreateWithURL(u, ty as CFString, 1, nil)!; CGImageDestinationAddImage(ds, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.96] as CFDictionary); CGImageDestinationFinalize(ds) }
func scene(_ t: Float, _ spp: Int, _ dn: Bool) { if t < T_WORLD { renderMacro(t, spp: max(32, spp)) } else if t < T_CUT { renderWorld(t, spp: spp, denoise: dn) } }
let mode = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "shot"
func now() -> Double { Date().timeIntervalSince1970 }
FileHandle.standardError.write("деревьев \(plants.count), травы \(tufts.count), камней \(rocks.count), треугольников моделей \(allI.count/3)\n".data(using: .utf8)!)
if mode == "shot" { for ts in arg("t","7").split(separator: ",") { let t = Float(ts)!; let a = now(); scene(t, SPPN, !has("raw")); grade(t); let dir = arg("out", base+"/proby"); try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true); let p = dir + "/" + arg("name","s") + "_\(ts).jpg"; savePNG(p); print(ts, String(format: "%.1f с", now()-a)) } }
else if mode == "kadry" { // кадры ролика по порядку; готовые пропускает, поэтому прерванный рендер продолжается с места
  let f0 = Int(arg("from","0"))!, f1 = Int(arg("to","\(Int(T_END*FPS))"))!, st = Int(arg("step","1"))!; let dir = arg("out", base+"/kadry"); try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true); let lim = Double(arg("limit","1e9"))!; let a0 = now(); var f = f0
  while f < f1 { let p = dir + String(format: "/%04d.jpg", f); if !FileManager.default.fileExists(atPath: p) { if now()-a0 > lim { print("пауза на кадре \(f)"); exit(9) }; autoreleasepool { let t = Float(f)/FPS; scene(t, SPPN, !has("raw")); grade(t); let q = dir + "/_\(f).jpg"; savePNG(q); try? FileManager.default.moveItem(atPath: q, toPath: p) }; if f % 30 == 0 { print("кадр \(f) из \(f1), прошло \(Int(now()-a0)) с"); fflush(stdout) } }; f += st }; print("ГОТОВО") }
else if mode == "klavishi" { print("{\"zapros\": \(KEYS1), \"enter\": \(ENTER1), \"zapros2\": \(KEYS2), \"titr\": \(TITR1.count), \"geroy\": \(GEROY), \"povorot\": \(T_TURN), \"titr_s\": \(T_CUT), \"konec\": \(T_END)}") }
else if mode == "vysota" { let x = Float(arg("x","-30"))!, z = Float(arg("z","62"))!; print(String(format: "в точке x=%.1f z=%.1f высота %.2f (0 = уровень моря, маяк стоит на LH.y=%.2f)", x, z, hAt(x, z), LH.y)) }
else { print("режимы: shot --t 4,7,9 | kadry | klavishi | vysota --x -30 --z 62"); exit(2) }
