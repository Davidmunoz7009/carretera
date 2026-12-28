import SwiftUI
import SceneKit
import CoreMotion

typealias V = SIMD3<Float>
let S: Float = 90          // distancia entre calles
let R: Float = 8           // media anchura de calle

func mat(_ c: UIColor, metal: CGFloat = 0, rough: CGFloat = 0.6, glow: UIColor? = nil) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = c
    m.metalness.contents = metal
    m.roughness.contents = rough
    if let g = glow { m.emission.contents = g }
    return m
}
@discardableResult
func add(_ g: SCNGeometry, _ m: SCNMaterial, _ p: V, to parent: SCNNode) -> SCNNode {
    g.materials = [m]
    let n = SCNNode(geometry: g)
    n.simdPosition = p
    parent.addChildNode(n)
    return n
}
func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ r: CGFloat = 0) -> SCNBox {
    SCNBox(width: w, height: h, length: l, chamferRadius: r)
}

let black = mat(.init(white: 0.03, alpha: 1), rough: 0.8)
let chrome = mat(.init(white: 0.8, alpha: 1), metal: 1, rough: 0.15)
let glass = mat(.init(red: 0.03, green: 0.06, blue: 0.1, alpha: 1), metal: 0.9, rough: 0.05)
let headM = mat(.white, glow: .init(white: 0.9, alpha: 1))
let tailM = mat(.red, glow: .red)

// Carrocería: perfil lateral extruido y biselado
func shape(_ pts: [(CGFloat, CGFloat)], depth: CGFloat, _ m: SCNMaterial, to parent: SCNNode) {
    let p = UIBezierPath()
    p.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
    for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
    p.close()
    p.flatness = 0.01
    let s = SCNShape(path: p, extrusionDepth: depth)
    s.chamferRadius = 0.12
    let n = add(s, m, V(0, 0, 0), to: parent)
    n.simdEulerAngles.y = -.pi / 2
}

final class Car {
    let node = SCNNode()
    var wheels: [SCNNode] = []
    var front: [SCNNode] = []
    var flames = SCNNode()
    init(_ color: UIColor, spoiler: Bool = false) {
        let paint = mat(color, metal: 0.6, rough: 0.22)
        paint.clearCoat.contents = 1.0
        paint.clearCoatRoughness.contents = 0.03
        shape([(-2.3,0.4),(2.2,0.4),(2.35,0.7),(2.1,0.95),(0.9,1.1),(-1.8,1.15),(-2.35,1.0)], depth: 2.0, paint, to: node)
        shape([(-1.5,1.1),(0.95,1.08),(0.2,1.65),(-0.8,1.68)], depth: 1.7, glass, to: node)
        add(box(1.6, 0.08, 1.0, 0.04), paint, V(0, 1.7, -0.3), to: node)
        for x: Float in [-0.65, 0.65] {
            add(box(0.45, 0.14, 0.08, 0.03), headM, V(x, 0.75, 2.36), to: node)
            add(box(0.55, 0.14, 0.08, 0.03), tailM, V(x, 0.92, -2.4), to: node)
            let f = SCNCone(topRadius: 0, bottomRadius: 0.14, height: 1.2)
            let fn = add(f, mat(.cyan, glow: .cyan), V(x, 0.5, -3.0), to: flames)
            fn.simdEulerAngles.x = -.pi / 2
        }
        flames.isHidden = true
        node.addChildNode(flames)
        if spoiler {
            add(box(2.3, 0.08, 0.5, 0.03), black, V(0, 1.55, -2.1), to: node)
            for x: Float in [-0.7, 0.7] { add(box(0.08, 0.45, 0.2), black, V(x, 1.3, -2.05), to: node) }
        }
        for (x, z) in [(Float(-1.05), Float(1.45)), (1.05, 1.45), (-1.05, -1.45), (1.05, -1.45)] {
            let pivot = SCNNode()
            pivot.simdPosition = V(x, 0.48, z)
            let spin = SCNNode()
            pivot.addChildNode(spin)
            let t = add(SCNTorus(ringRadius: 0.34, pipeRadius: 0.14), black, V(0,0,0), to: spin)
            t.simdEulerAngles.z = .pi / 2
            for i in 0..<5 {
                let sp = add(box(0.12, 0.66, 0.09, 0.02), chrome, V(0,0,0), to: spin)
                sp.simdEulerAngles.x = Float(i) * .pi / 5
            }
            node.addChildNode(pivot)
            wheels.append(spin)
            if z > 0 { front.append(pivot) }
        }
    }
    func roll(_ d: Float) { for w in wheels { w.simdEulerAngles.x += d / 0.48 } }
}

final class Traffic {
    let car: Car
    var axis = 0
    var dir: Float = 1
    var speed: Float = 12
    var hit: Float = 0
    init(_ c: UIColor) { car = Car(c) }
}

struct Input {
    var wheel: Float = 0
    var gas = false, brake = false, nitro = false, tilt = false
}

final class Game: NSObject, ObservableObject, SCNSceneRendererDelegate {
    let scene = SCNScene()
    let camera = SCNNode()
    var input = Input()
    var restart = false
    @Published var speedText = 0
    @Published var metres = 0
    @Published var health = 100
    @Published var nitro = 100
    @Published var message = ""
    @Published var over = ""

    private let motion = CMMotionManager()
    private let player = Car(.init(red: 0.02, green: 0.2, blue: 0.85, alpha: 1), spoiler: true)
    private let police = Car(.init(white: 0.04, alpha: 1))
    private let sun = SCNNode()
    private var chunks: [SIMD2<Int32>: SCNNode] = [:]
    private var traffic: [Traffic] = []
    private var lamps: [[SCNMaterial]] = []
    private let beacons = [mat(.red), mat(.blue)]
    private let beaconLight = SCNNode()
    private var heading: Float = 0, speed: Float = 0, dist: Float = 0, hp: Float = 100, boost: Float = 100
    private var clock: Float = 0, hudClock: Float = 0, msgTime: Float = 0, stuck: Float = 0
    private var chasing = false, dead = false, inCrossing = false
    private var trail: [V] = []
    private var target = 0
    private var last: TimeInterval = 0

    private let asphalt = mat(.init(white: 0.07, alpha: 1), metal: 0.3, rough: 0.28)
    private let walk = mat(.init(white: 0.4, alpha: 1), rough: 0.8)
    private let paintW = mat(.init(white: 0.85, alpha: 1))
    private let paintY = mat(.systemYellow)
    private let leaves = mat(.init(red: 0.08, green: 0.3, blue: 0.1, alpha: 1), rough: 0.9)
    private let windows: [SCNMaterial] = [UIColor.systemTeal, .systemBrown, .systemGray, .systemIndigo].map { Game.facade($0) }

    static func facade(_ c: UIColor) -> SCNMaterial {
        let img = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { x in
            c.setFill(); x.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            UIColor(red: 0.08, green: 0.14, blue: 0.22, alpha: 1).setFill()
            for i in 0..<4 { for j in 0..<4 { x.fill(CGRect(x: i*16+3, y: j*16+3, width: 10, height: 11)) } }
        }
        let m = mat(.white, metal: 0.5, rough: 0.25)
        m.diffuse.contents = img
        m.diffuse.wrapS = .repeat; m.diffuse.wrapT = .repeat
        m.diffuse.contentsTransform = SCNMatrix4MakeScale(3, 5, 1)
        return m
    }

    override init() {
        super.init()
        // Cielo: también sirve de reflejo para coches y cristales
        let sky = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 256)).image { x in
            let cols = [UIColor(red: 0.15, green: 0.35, blue: 0.75, alpha: 1), UIColor(red: 1, green: 0.78, blue: 0.55, alpha: 1), UIColor(white: 0.2, alpha: 1)].map { $0.cgColor }
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols as CFArray, locations: [0, 0.5, 0.65])!
            x.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 256), options: [.drawsAfterEndLocation])
            UIColor.white.setFill(); x.cgContext.fillEllipse(in: CGRect(x: 120, y: 70, width: 26, height: 26))
        }
        scene.background.contents = sky
        scene.lightingEnvironment.contents = sky
        scene.lightingEnvironment.intensity = 1.3
        scene.fogColor = UIColor(red: 0.85, green: 0.72, blue: 0.62, alpha: 1)
        scene.fogStartDistance = 110; scene.fogEndDistance = 210

        let l = SCNLight()
        l.type = .directional
        l.color = UIColor(red: 1, green: 0.9, blue: 0.75, alpha: 1)
        l.intensity = 1400
        l.castsShadow = true
        l.shadowMapSize = CGSize(width: 2048, height: 2048)
        l.shadowSampleCount = 8
        l.shadowRadius = 3
        l.shadowColor = UIColor(white: 0, alpha: 0.6)
        l.automaticallyAdjustsShadowProjection = false
        l.orthographicScale = 55
        l.zFar = 300
        sun.light = l
        scene.rootNode.addChildNode(sun)

        let cam = SCNCamera()
        cam.zFar = 400; cam.fieldOfView = 65
        cam.wantsHDR = true
        cam.bloomIntensity = 0.5; cam.bloomThreshold = 0.9
        camera.camera = cam
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(player.node)

        for (i, x) in [Float(-0.4), 0.4].enumerated() {
            add(box(0.6, 0.18, 0.35, 0.05), beacons[i], V(x, 1.85, -0.3), to: police.node)
        }
        let bl = SCNLight(); bl.type = .omni; bl.attenuationEndDistance = 25
        beaconLight.light = bl
        beaconLight.simdPosition = V(0, 3, 0)
        police.node.addChildNode(beaconLight)
        police.node.isHidden = true
        scene.rootNode.addChildNode(police.node)

        for _ in 0..<2 {
            lamps.append([UIColor.red, .yellow, .green].map { mat(.init(white: 0.05, alpha: 1), glow: $0) })
        }
        let colors: [UIColor] = [.systemRed, .systemOrange, .white, .systemGreen, .systemGray, .systemPurple]
        for i in 0..<14 {
            let t = Traffic(colors[i % colors.count])
            traffic.append(t)
            scene.rootNode.addChildNode(t.car.node)
        }
        reset()
        motion.deviceMotionUpdateInterval = 1.0 / 60
        motion.startDeviceMotionUpdates()
    }

    private func reset() {
        player.node.simdPosition = V(-4, 0, 30)
        heading = 0; speed = 0; dist = 0; hp = 100; boost = 100
        dead = false; chasing = false; police.node.isHidden = true
        trail = []; inCrossing = false
        camera.simdPosition = V(-4, 5, 20)
        updateChunks()
        for t in traffic { spawn(t) }
        DispatchQueue.main.async { self.over = ""; self.message = "" }
    }

    // MARK: ciudad infinita
    private func updateChunks() {
        let p = player.node.simdPosition
        let ci = Int32(floor(p.x / S)), cj = Int32(floor(p.z / S))
        var keep = Set<SIMD2<Int32>>()
        for i in (ci-2)...(ci+2) {
            for j in (cj-2)...(cj+2) {
                let k = SIMD2<Int32>(i, j)
                keep.insert(k)
                if chunks[k] == nil {
                    let n = makeChunk(Int(i), Int(j))
                    chunks[k] = n
                    scene.rootNode.addChildNode(n)
                }
            }
        }
        for (k, n) in chunks where !keep.contains(k) {
            n.removeFromParentNode()
            chunks[k] = nil
        }
    }

    private func makeChunk(_ i: Int, _ j: Int) -> SCNNode {
        let n = SCNNode()
        n.simdPosition = V(Float(i) * S, 0, Float(j) * S)
        add(box(CGFloat(S), 0.2, CGFloat(S)), asphalt, V(S/2, -0.1, S/2), to: n)
        let side = CGFloat(S - 2*R)
        add(box(side, 0.3, side, 0.1), walk, V(S/2, 0.05, S/2), to: n)
        var z: Float = 14
        while z < S - 12 {
            for x: Float in [-0.2, 0.2] {
                add(box(0.14, 0.02, 4), paintY, V(x, 0.01, z), to: n)
                add(box(4, 0.02, 0.14), paintY, V(z, 0.01, x), to: n)
            }
            z += 7
        }
        for k in 0..<8 {                       // pasos de peatones
            let o = -7 + Float(k) * 2
            add(box(1, 0.02, 3), paintW, V(o, 0.01, 11), to: n)
            add(box(3, 0.02, 1), paintW, V(11, 0.01, o), to: n)
        }
        var seed = UInt64(bitPattern: Int64(i &* 73856093 ^ j &* 19349663)) | 1
        func rnd() -> Float {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return Float(seed % 1000) / 1000
        }
        for x: Float in [28, 62] {
            for bz: Float in [28, 62] {
                let h = 10 + rnd() * 32
                add(box(27, CGFloat(h), 27, 0.5), windows[Int(rnd() * 3.99)], V(x, h/2, bz), to: n)
                add(box(10, 2, 10, 0.3), walk, V(x, h + 1, bz), to: n)
            }
        }
        var t: Float = 16
        while t < S - 14 {
            for p in [V(t, 0, 10), V(10, 0, t)] {
                add(SCNCylinder(radius: 0.2, height: 2.4), black, p + V(0, 1.2, 0), to: n)
                let s = SCNSphere(radius: 1.3); s.segmentCount = 16
                add(s, leaves, p + V(0, 3.1, 0), to: n)
            }
            t += 18
        }
        // semáforos: axis 0 = circulando en Z, 1 = circulando en X
        let posts: [(V, Int)] = [(V(-9.5,0,-9.5), 0), (V(9.5,0,9.5), 0), (V(9.5,0,-9.5), 1), (V(-9.5,0,9.5), 1)]
        for (p, a) in posts {
            add(SCNCylinder(radius: 0.18, height: 5), chrome, p + V(0, 2.5, 0), to: n)
            add(box(0.8, 2.3, 0.8, 0.15), black, p + V(0, 5.8, 0), to: n)
            for c in 0..<3 {
                let ox: Float = a == 1 ? (p.x > 0 ? 0.35 : -0.35) : 0
                let oz: Float = a == 0 ? (p.z > 0 ? 0.35 : -0.35) : 0
                let oy: Float = 6.5 - Float(c) * 0.7
                add(SCNSphere(radius: 0.3), lamps[a][c], p + V(ox, oy, oz), to: n)
            }
        }
        return n
    }

    private func lightState(_ axis: Int) -> Int {  // 0 rojo, 1 ámbar, 2 verde
        let t = (clock + (axis == 0 ? 0 : 8)).truncatingRemainder(dividingBy: 16)
        return t < 6 ? 2 : (t < 8 ? 1 : 0)
    }

    private func spawn(_ t: Traffic) {
        let p = player.node.simdPosition
        t.axis = Int.random(in: 0...1)
        t.dir = Bool.random() ? 1 : -1
        t.speed = .random(in: 10...17); t.hit = 0
        let across = t.axis == 0 ? p.x : p.z
        let line = (across / S).rounded() * S + Float(Int.random(in: -1...1)) * S
        let along = (t.axis == 0 ? p.z : p.x) + Float.random(in: 40...180) * (Float.random(in: 0...1) < 0.75 ? 1 : -1)
        let lane = line + (t.axis == 0 ? -4 : 4) * t.dir
        t.car.node.simdPosition = t.axis == 0 ? V(lane, 0, along) : V(along, 0, lane)
        t.car.node.simdEulerAngles.y = t.axis == 0 ? (t.dir > 0 ? 0 : .pi) : t.dir * .pi / 2
    }

    private func say(_ s: String) {
        msgTime = 2.5
        DispatchQueue.main.async { self.message = s }
    }
    private func finish(_ s: String) {
        dead = true
        DispatchQueue.main.async { self.over = s }
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt = Float(min(last == 0 ? 0 : time - last, 0.05))
        last = time
        if restart { restart = false; reset() }
        if dead { return }
        clock += dt
        for a in 0..<2 {
            let s = lightState(a)
            for c in 0..<3 { lamps[a][c].emission.intensity = (2 - c) == s ? 1.5 : 0.04 }
        }
        // jugador
        var steer = input.wheel
        if input.tilt, let g = motion.deviceMotion?.gravity { steer = max(-1, min(1, Float(-g.y) * 2.2)) }
        let boosting = input.nitro && boost > 0
        boost = max(0, min(100, boost + (boosting ? -30 : 7) * dt))
        if input.gas || boosting { speed += (boosting ? 30 : 16) * dt }
        if input.brake { speed -= 28 * dt }
        speed -= speed * 0.3 * dt
        speed = max(-10, min(boosting ? 55 : 40, speed))
        heading -= steer * 1.7 * dt * max(-1, min(1, speed / 10))
        let fwd = V(sin(heading), 0, cos(heading))
        let old = player.node.simdPosition
        var pos = old + fwd * speed * dt
        let lx = pos.x - floor(pos.x / S) * S, lz = pos.z - floor(pos.z / S) * S
        if lx > R + 1 && lx < S - R - 1 && lz > R + 1 && lz < S - R - 1 {
            pos = old
            if abs(speed) > 8 { hp -= abs(speed) * 0.3; say("¡CHOQUE!") }
            speed *= -0.3
        }
        player.node.simdPosition = pos
        player.node.simdEulerAngles = V(0, heading, steer * speed * 0.0015)
        player.roll(speed * dt)
        for w in player.front { w.simdEulerAngles.y = -steer * 0.45 }
        player.flames.isHidden = !boosting
        dist += abs(speed) * dt

        // semáforo en rojo
        let kx = (pos.x / S).rounded() * S, kz = (pos.z / S).rounded() * S
        let inside = abs(pos.x - kx) < R && abs(pos.z - kz) < R
        if inside && !inCrossing && speed > 4 && lightState(abs(cos(heading)) > abs(sin(heading)) ? 0 : 1) == 0 && !chasing {
            chasing = true; stuck = 0
            var back = trail.count - 1
            while back > 0 && simd_distance(trail[back], pos) < 30 { back -= 1 }
            target = max(0, back)
            police.node.simdPosition = trail.isEmpty ? pos - fwd * 30 : trail[target]
            police.node.isHidden = false
            say("🚨 ¡Semáforo en rojo! Policía detrás")
        }
        inCrossing = inside
        if trail.isEmpty || simd_distance(trail[trail.count-1], pos) > 2 {
            trail.append(pos)
            if trail.count > 600 { trail.removeFirst(); target = max(0, target - 1) }
        }
        // policía: sigue tu rastro
        if chasing {
            var p = police.node.simdPosition
            while target < trail.count - 1 && simd_distance(p, trail[target]) < 4 { target += 1 }
            let gap = simd_distance(p, pos)
            let goal = target < trail.count - 1 ? trail[target] : pos
            let d = goal - p
            if simd_length(d) > 0.1 && gap > 4 {
                let dir = simd_normalize(d)
                p += dir * 33 * dt
                police.node.simdEulerAngles.y = atan2(dir.x, dir.z)
                police.roll(33 * dt)
            }
            police.node.simdPosition = p
            let red = Int(clock * 6) % 2 == 0
            beacons[0].emission.contents = red ? UIColor.red : UIColor.black
            beacons[1].emission.contents = red ? UIColor.black : UIColor.blue
            beaconLight.light?.color = red ? UIColor.red : UIColor.blue
            stuck = (gap < 7 && abs(speed) < 4) ? stuck + dt : 0
            if stuck > 2 { finish("ARRESTADO 🚔") }
            if gap > 130 { chasing = false; police.node.isHidden = true; say("¡Has despistado a la policía!") }
        }
        // tráfico
        for t in traffic {
            let n = t.car.node
            var p = n.simdPosition
            let along = t.axis == 0 ? p.z : p.x
            let next = t.dir > 0 ? ceil(along / S) * S : floor(along / S) * S
            let toLine = abs(next - along)
            var v = t.speed
            if lightState(t.axis) != 2 && toLine > 11 && toLine < 16 { v = 0 }
            t.hit = max(0, t.hit - dt)
            if t.hit > 0 { v = 2 }
            if t.axis == 0 { p.z += t.dir * v * dt } else { p.x += t.dir * v * dt }
            n.simdPosition = p
            t.car.roll(v * dt)
            let gap = simd_distance(p, pos)
            if gap < 3.4 && t.hit == 0 {
                hp -= 6 + abs(speed) * 0.35
                speed *= 0.3; t.hit = 2
                player.node.simdPosition = old
                say("¡CHOQUE!")
            }
            if gap > 230 { spawn(t) }
        }
        if hp <= 0 { hp = 0; finish("COCHE DESTROZADO 💥") }

        updateChunks()
        let me = player.node.simdPosition
        let want = me - fwd * 10 + V(0, 4.6, 0)
        camera.simdPosition += (want - camera.simdPosition) * min(1, dt * 6)
        camera.simdLook(at: me + fwd * 6 + V(0, 1, 0))
        camera.camera?.fieldOfView = CGFloat(62 + abs(speed) * 0.4)
        sun.simdPosition = me + V(-35, 60, -20)
        sun.simdLook(at: me)

        hudClock += dt
        if msgTime > 0 { msgTime -= dt; if msgTime <= 0 { DispatchQueue.main.async { self.message = "" } } }
        if hudClock > 0.1 || dead {
            hudClock = 0
            let a = Int(abs(speed) * 3.6), b = Int(dist), c = Int(max(0, hp)), d = Int(boost)
            DispatchQueue.main.async { self.speedText = a; self.metres = b; self.health = c; self.nitro = d }
        }
    }
}
