import AppKit

// Run as a standalone executable with a private defaults domain, never inside CoolCat.app.
let settings = CatSettings.shared
let library = PetLibrary.shared
let original = CoatOption.classic(.siamese)
let updated = CoatOption.pet(SiamesePet.id)
let options = CoatOption.all
precondition(options.filter { $0 == original }.count == 1)
precondition(options.filter { $0 == updated }.count == 1)
precondition(options.firstIndex(of: original)! + 1 == options.firstIndex(of: updated)!)
let spec = library.pet(id: SiamesePet.id)!
precondition(library.isBuiltIn(id: spec.id) && spec.validate().isEmpty)
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func save(_ image: CGImage, _ name: String) throws {
    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    try png.write(to: output.appendingPathComponent(name + ".png"))
}
func canvas(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.translateBy(x: 0, y: CGFloat(h))
    g.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
    draw(g)
    NSGraphicsContext.restoreGraphicsState()
    return g.makeImage()!
}
func seated(_ physics: CatPhysics = CatPhysics()) -> CGImage {
    canvas(360, 320) { CatRenderer.draw(in: $0, physics: physics, showPermissionPill: false) }
}
func pixels(_ image: CGImage) -> Data { image.dataProvider!.data! as Data }
func checkSelection(_ option: CoatOption) {
    precondition(CoatOption.current == option)
    precondition(UserDefaults.standard.string(forKey: "CoolCat.CustomPetID") == settings.customPetID)
    precondition(UserDefaults.standard.string(forKey: "CoolCat.CoatTheme") == CatCoatTheme.siamese.rawValue)
}
settings.accessory = .none
settings.coatTheme = .siamese
settings.eyeTheme = .siameseBlue
library.select(nil)
checkSelection(original)
precondition(!settings.supportsRoamTricks)
let before = seated()
try save(before, "classic")
try save(CoatThumbnails.shared.image(for: updated)!, "new-thumb")
checkSelection(original)
library.select(spec)
checkSelection(updated)
try save(CoatThumbnails.shared.image(for: original)!, "classic-thumb")
checkSelection(updated)
precondition(settings.supportsRoamTricks)
let after = seated()
precondition(pixels(before) != pixels(after))
try save(after, "new")
let physics = CatPhysics()
physics.debugHoliday = HolidaySeason.none
precondition(CatRenderer.hitTest(point: .init(x: 145, y: 104), physics: physics, showPermissionPill: false) == .head)
physics.triggerKeyDown(.j, at: 100)
for i in 0..<7 {
    let input = ScriptedFrameInput(now: 100 + Double(i)/60, activeKeys: [.j], orderedKeys: [.j],
                                   mouseScreenPos: .zero, mouseVelocity: .zero, leftMouseDown: false,
                                   rightMouseDown: false, lastMouseMoveTime: 0, lastMouseClickTime: 0, lastKeyActivityTime: 100)
    physics.step(dt: 1/60, windowFrameInScreen: .zero, scripted: input)
}
try save(seated(physics), "typing")
for action in IdleAction.allCases {
    let idle = CatPhysics()
    idle.debugForceIdle(action, age: action.duration * 0.48)
    let input = ScriptedFrameInput(now: 101, activeKeys: [], orderedKeys: [], mouseScreenPos: .zero,
                                   mouseVelocity: .zero, leftMouseDown: false, rightMouseDown: false,
                                   lastMouseMoveTime: 0, lastMouseClickTime: 0, lastKeyActivityTime: 0)
    idle.step(dt: 1/60, windowFrameInScreen: .zero, scripted: input)
    let frame = seated(idle)
    precondition(idle.currentIdleAction == action)
    try save(frame, action.rawValue)
}
let guest = CatProfile(name: "", breed: spec.name, coat: settings.coatTheme.rawValue,
                       eye: settings.eyeTheme.rawValue, petID: spec.id, accessory: CatAccessory.none.rawValue, petSpec: spec)
let poses: [RoamPose] = [.stand, .walk, .run, .crouch, .air, .land, .sit, .peek, .stalk, .wiggle,
                         .climb, .sign, .curl, .pawShake, .bodyShake, .knockTap, .kick]
func walker(_ p: CatRenderer.WalkerPose, guest: CatProfile? = nil) -> CGImage {
    canvas(190,190) { ctx in
        CatRenderer.drawing(as: guest) { CatRenderer.drawWalker(in: ctx, pose: p) }
    }
}
let basic = CatRenderer.WalkerPose(pose: .walk, phase: 2, facing: 1, air: 0, time: 2, blink: false)
let local = walker(basic)
library.select(nil)
checkSelection(original)
precondition(pixels(before) == pixels(seated()))
precondition(pixels(local) == pixels(walker(basic, guest: guest)))
precondition(pixels(local) != pixels(walker(basic)))
for i in 0..<(poses.count + RoamDirector.Trick.allCases.count) {
    var p = basic
    p.pose = i < poses.count ? poses[i] : .stand
    p.poseAge = 1.8
    p.peekEdge = .left
    p.peekReveal = 1
    p.signLines = ["CoolCat"]
    p.curl = 1
    p.air = 0.5
    p.shake = 0.5
    p.tap = 0.5
    p.kickTime = RoamDirector.Kick.contact
    if i >= poses.count {
        let trick = RoamDirector.Trick.allCases[i - poses.count]
        p.trick = (trick, trick.duration * 0.5)
    }
    let image = walker(p, guest: guest)
    precondition(pixels(image).contains { $0 != 0 })
    try save(image, "pose-\(i)")
}
checkSelection(original)
print("PASS: two gallery entries, thumbnail isolation, selection persistence, classic round trip, guest identity, 22 poses")

// The new renderer is selected by the visiting card only. Route a serialized
// knock to the same RoamView used by the offline menu demo, with no network.
var message = VisitMessage.knock(profile: guest, version: VisitService.protocolVersion).encodedLine()!
guard case .knock(let received, _, _, _, _) = VisitMessage.drain(&message).first else {
    fatalError("visitor card did not survive the wire")
}
let bundled = URL(fileURLWithPath: "Resources/VisitPacks", isDirectory: true)
let sampleStore = VisitPackStore(remote: nil, bundled: bundled, directory: output.appendingPathComponent("empty"))
var sample: VisitPack?
sampleStore.load(id: received.petSpec!.id) { sample = $0 }
let deadline = Date().addingTimeInterval(8)
while sample == nil && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
}
guard let pack = sample else { fatalError("no sample") }
func viaPack(_ pose: CatRenderer.WalkerPose, profile: CatProfile?) -> CGImage {
    canvas(190, 190) { ctx in
        CatRenderer.drawing(as: profile) { CatRenderer.drawWalker(in: ctx, pose: pose, visitPack: pack) }
    }
}
let played = viaPack(basic, profile: received)
let reference = canvas(190,190) { ctx in
    precondition(pack.drawVisitor(in: ctx, pose: basic))
}
precondition(pixels(played) == pixels(reference))
precondition(pixels(played) != pixels(local))
precondition(pixels(viaPack(basic, profile: nil)) == pixels(walker(basic)))
var other = received
other.petSpec = nil
other.petID = nil
precondition(pixels(viaPack(basic, profile: other)) == pixels(walker(basic, guest: other)))
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
// No keychain lookup or saved session in the offline demo.
let visits = VisitCompanion(network: VisitNetwork(cloud: CloudVisitClient(persists: false)))
visits.demoVisitPack(pack)
precondition(visits.visitorCount == 1)
let view = visits.visitors[0].window.walkerView
precondition(view.visitPack === pack)
view.visitor = visits.visitors[0].profile
view.frame = CGRect(x: 0, y: 0, width: 190, height: 190)
view.pose = basic
let rendered = canvas(190,190) { _ in view.draw(view.bounds) }
precondition(pixels(rendered) == pixels(played))
try save(rendered, "visitor-pack")
var interaction = basic
interaction.petting = 1
interaction.trinket = .letter
let withEffects = viaPack(interaction, profile: received)
precondition(pixels(withEffects) != pixels(played))
try save(withEffects, "visitor-letter")
checkSelection(original)
print("PASS: serialized knock, pack precedence, classic isolation, demo admission, RoamView, letter and pet interaction")

// Exercise the same live settings as the Appearance pane without touching the app's domain.
for key in PhysicalKey.allCases {
    precondition(KeyboardLayout.lookup[key.visualKey] != nil, "No visible key for \(key)")
}
let savedTheme = settings.keyboardTheme
let savedLegends = settings.showKeyLegends
let desk = CatPhysics()
let away = CatPhysics()
away.catAway = true
for (kind, selected) in [("classic", nil), ("new", Optional(spec))] {
    library.select(selected)
    var themes = Set<Data>(), emptyDesks = Set<Data>()
    for theme in KeyboardTheme.allCases {
        settings.keyboardTheme = theme
        settings.showKeyLegends = true
        let labeled = seated(desk)
        let empty = seated(away)
        precondition(UserDefaults.standard.string(forKey: "CoolCat.KeyboardTheme") == theme.rawValue)
        precondition(UserDefaults.standard.bool(forKey: "CoolCat.ShowKeyLegends"))
        themes.insert(pixels(labeled))
        emptyDesks.insert(pixels(empty))
        try save(labeled, "\(kind)-\(theme.apiName)-on")
        try save(empty, "\(kind)-\(theme.apiName)-away")
        settings.showKeyLegends = false
        precondition(!UserDefaults.standard.bool(forKey: "CoolCat.ShowKeyLegends"))
        let blank = seated(desk)
        precondition(pixels(blank) != pixels(labeled))
        precondition(pixels(seated(away)) != pixels(empty))
        try save(blank, "\(kind)-\(theme.apiName)-off")
        settings.showKeyLegends = true
        precondition(pixels(seated(desk)) == pixels(labeled))
        if selected != nil {
            desk.keyGlow[.escape] = 1
            let pressed = seated(desk)
            precondition(pixels(pressed) != pixels(labeled))
            try save(pressed, "\(kind)-\(theme.apiName)-escape")
            desk.keyGlow = [:]
            let preview = canvas(600,600) { ctx in
                SiameseIdle.draw(in: ctx, bounds: CGRect(x: 0, y: 0, width: 600, height: 600), time: 0,
                                 keyboard: theme, showLegends: true)
            }
            try save(preview, "preview-\(theme.apiName)")
        }
    }
    precondition(themes.count == 3 && emptyDesks.count == 3)
}
library.select(nil)
settings.keyboardTheme = savedTheme
settings.showKeyLegends = savedLegends
precondition(pixels(seated()) == pixels(before))
print("PASS: classic and new Siamese, three keyboard themes, legends on/off, away desk, key glow and persistence")

// Compare screen points rather than the raw 190 × 190 pose thumbnails.
library.select(spec)
let magnification = CatRenderer.desktopMagnification(for: settings.customPetID)
precondition(CatRenderer.desktopMagnification(for: nil) == 1)
precondition(CatRenderer.desktopMagnification(for: XiaoheiVector.petID) == 1)
let desktopUnit = CatRenderer.walkerArtScale * magnification
let panel = RoamWindow()
for zoom: CGFloat in [0.6, 1, 1.5] {
    let feet = CGPoint(x: 550.75, y: 120.25)
    panel.place(feet: feet, scale: zoom * magnification)
    let frame = panel.canvasFrame
    let unit = zoom * desktopUnit
    precondition(abs(frame.width - CatRenderer.walkerCanvas.width * unit) < 0.001)
    precondition(abs(frame.minX + CatRenderer.walkerFeet.x * unit - feet.x) < 0.001)
    precondition(abs(frame.maxY - CatRenderer.walkerFeet.y * unit - feet.y) < 0.001)
    let screen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
    let seat = CatRenderer.roamingSeat(.init(x: -20, y: 84), on: screen, scale: zoom * magnification)
    precondition(seat.x + frame.width / 2 < screen.maxX && seat.y == 84)
}
func desktopPose(_ pose: CatRenderer.WalkerPose, _ unit: CGFloat) -> CGImage {
    let side = Int(ceil(CatRenderer.walkerCanvas.width * unit))
    return canvas(side, side) { ctx in
        ctx.scaleBy(x: unit, y: unit)
        CatRenderer.drawWalker(in: ctx, pose: pose)
    }
}
func visibleRows(_ image: CGImage) -> Int {
    let data = pixels(image)
    var rows = 0
    for y in 0..<image.height {
        let offset = y * image.bytesPerRow
        let visible = (0..<image.width).filter { data[offset + $0 * 4 + 3] > 128 }
        if let l = visible.first, let r = visible.last {
            precondition(l > 0 && r < image.width - 1 && y > 0 && y < image.height - 1)
            rows += 1
        }
    }
    return rows
}
// The visitor and desktop use the same floor and settle before lifting off.
for side: CGFloat in [-1,1] {
    var pose = basic
    pose.facing = side
    pose.moveBlend = 0
    let rest = pixels(walker(pose))
    pose.pose = .land
    pose.landProgress = 1
    precondition(pixels(walker(pose)) == rest)
    pose.pose = .stand
    for trick in RoamDirector.Trick.allCases {
        for t in [CGFloat.zero,trick.duration] {
            pose.trick = (trick,t)
            precondition(SiamesePet.needsLivePose(pose))
            precondition(pixels(walker(pose)) == rest)
        }
    }
}
let oldHeight = visibleRows(desktopPose(basic, CatRenderer.walkerArtScale))
var heights = [Int]()
for facing: CGFloat in [-1, 1] {
    for step in 0..<12 {
        var walk = basic
        walk.facing = facing
        walk.phase = CGFloat(step) / 12 * 2 * .pi * SiamesePet.walkerScale * SiameseWalk.strideLength / RoamDirector.walkStride
        let height = visibleRows(desktopPose(walk, desktopUnit))
        precondition((195...235).contains(height), "Unexpected walk height \(height)")
        heights.append(height)
    }
}
// Probe the actual reversal and both joints of the action handoff, not
// just the ends of the route or the old walk / run blend threshold.
do {
    func delta(_ a: CatRenderer.WalkerPose, _ b: CatRenderer.WalkerPose) -> Int {
        let left = pixels(walker(a)), right = pixels(walker(b))
        return stride(from: 3, to: left.count, by: 4).reduce(0) { n, i in
            n + (abs(Int(left[i]) - Int(right[i])) >= 64 ? 1 : 0)
        }
    }
    for side: CGFloat in [-1, 1] {
        var p = basic
        p.facing = side
        for k in [RoamPose.walk, .run] {
            p.pose = k
            for injury in [false,true] {
                p.injuries = injury ? [.limp] : []
                for n in 0..<8 {
                    p.phase = CGFloat(n) * .pi / 4
                    var left = p, right = p
                    left.turnScale = -0.0001
                    right.turnScale = 0.0001
                    let a = SiamesePet.transition(left, cycles: p.phase/(2 * .pi), scale: SiamesePet.walkerScale)
                    let b = SiamesePet.transition(right, cycles: p.phase/(2 * .pi), scale: SiamesePet.walkerScale)
                    for (l, r) in [(a.head,b.head), (a.front.toe,b.front.toe), (a.farFront.toe,b.farFront.toe),
                                   (a.rear.toe,b.rear.toe), (a.farRear.toe,b.farRear.toe), (a.tailTip,b.tailTip)] {
                        precondition(hypot(l.x+r.x,l.y-r.y) < 0.2, "Pivot swapped a joint")
                    }
                    precondition(delta(left,right) < 50, "Pivot flipped the silhouette")
                }
            }
        }
        p.injuries = []
        p.pose = .stand
        for kind in RoamDirector.Trick.allCases {
            for start in [false,true] {
                var a = p, b = p
                a.trick = (kind, start ? 0.0499 : kind.duration-0.0499)
                b.trick = (kind, start ? 0.0501 : kind.duration-0.0501)
                precondition(delta(a,b) < 50, "Changed leg shape at \(kind) handoff")
            }
        }
        for brake in [false,true] {
            var a = p, b = p
            a.pose = .land
            a.skidding = brake
            a.landProgress = 0.9499
            b = a
            b.landProgress = 0.9501
            precondition(delta(a,b) < 50)
        }
        var s = p
        s.pose = .sit
        s.poseAge = 4
        s.sitRemaining = 0.01
        precondition(delta(s,p) < 50)
        s.pose = .crouch
        s.crouchProgress = 0
        precondition(delta(s,p) < 50)
    }
    // A completed turn must not unwind through a second revolution
    // when the landing joins the planted pose.
    for i in 0...16 {
        let edge = CGFloat(i) / 60
        let duration = RoamDirector.Trick.backflip.duration
        var f = SiameseAction.flip.frame(at: (1-edge/duration)*SiameseAction.flip.duration)
        f.gather(at: edge)
        f.joinSupport(SiamesePet.support(basic), at: edge, clock: 2)
        precondition(abs(f.rotation) < 0.01, "Backflip rewound on landing")
    }
    var steps = 0
    for i in 0..<296 {
        let a = SiameseActionFrame.prowl(distance: CGFloat(i), age: 4)
        let b = SiameseActionFrame.prowl(distance: CGFloat(i+1), age: 4.01)
        for (l,r) in [(a.front,b.front),(a.farFront,b.farFront),(a.rear,b.rear),(a.farRear,b.farRear)] {
            if l.toe.y == r.toe.y && l.toe.y >= 451 {
                precondition(abs(r.toe.x - l.toe.x - 1) < 0.001, "Sliding support paw")
                steps += 1
            }
        }
    }
    precondition(steps > 750)
    print("PASS: projected turn, stand / sit, jump, five trick seams and prowl support")
}

var route = RoamDirector(random: { 0.72 })
route.artMagnification = magnification
let testFloor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 24)
let scene = RoamWorld(floor: testFloor, windowTops: [], seat: CGPoint(x: 1240, y: 120),
                      homeRect: CGRect(x: 1060, y: 26, width: 360, height: 320),
                      keyIdle: 10, userActive: false, mustStayHome: false, scale: CatRenderer.walkerArtScale)
route.goOutNow()
var walked = 0
for _ in 0..<900 {
    let previous = route
    _ = route.update(dt: 1/60, world: scene)
    if route.pose == .walk && previous.pose == .walk {
        let displacement = abs(route.pos.x - previous.pos.x)
        let stride = (route.artPhase - previous.artPhase) / (2 * .pi) * RoamDirector.walkStride * desktopUnit
        precondition(abs(displacement - stride) < 0.001)
        if displacement > 0 { walked += 1 }
        if walked == 30 { break }
    }
}
precondition(walked == 30, "Failed to exercise roaming gait")
try save(desktopPose(basic, desktopUnit), "roam-walk")
let comparison = canvas(960, 300) { ctx in
    ctx.setFillColor(NSColor(calibratedRed: 0.92, green: 0.94, blue: 0.96, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: 960, height: 300))
    ctx.setFillColor(NSColor(white: 0.76, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 250, width: 960, height: 1))
    CatRenderer.draw(in: ctx, physics: CatPhysics(), showPermissionPill: false)
    for (x, unit) in [(466.0, CatRenderer.walkerArtScale), (756.0, desktopUnit)] {
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(x) - CatRenderer.walkerFeet.x * unit, y: 250 - CatRenderer.walkerFeet.y * unit)
        ctx.scaleBy(x: unit, y: unit)
        CatRenderer.drawWalker(in: ctx, pose: basic)
        ctx.restoreGState()
    }
}
try save(comparison, "roam-comparison")
print("PASS: walk height \(oldHeight) -> \(heights.min()!)...\(heights.max()!) pt, 24 poses, 3 zooms, 30 stride samples")
library.select(nil)

// Same-frame comparisons prevent optional reactions from degenerating into a
// neutral loop. The normal visitor clip still wins for a neutral walking pose.
library.select(spec)
let reactions: [(String, RoamPose, (inout CatRenderer.WalkerPose) -> Void)] = [
    ("turn", .walk, { $0.turnScale = 0.2 }),
    ("brake", .land, { $0.skidding = true }),
    ("blend", .walk, { $0.runBlend = 0.52; $0.moveBlend = 0.9 }),
    ("hunt", .stand, { $0.hunting = true }),
    ("snow", .walk, { $0.pawSnow = 1 }),
    ("hat", .sit, { $0.santaHat = true }),
    ("earphones", .sit, { $0.headphones = true }),
    ("beat", .sit, { $0.musicBeat = 1.4 }),
    ("notes", .sit, { $0.musicBeat = 1.4; $0.musicNotes = true }),
    ("pet", .sit, { $0.petting = 1 }),
    ("feed", .sit, { $0.feedAge = 1.2 }),
    ("kick", .kick, { $0.kickAngle = 0.8 })
]
for (name, kind, apply) in reactions {
    var pose = basic
    pose.pose = kind
    pose.poseAge = 1.7
    pose.landProgress = 0.37
    pose.kickTime = RoamDirector.Kick.contact
    let neutral = walker(pose)
    apply(&pose)
    let frame = walker(pose)
    precondition(pixels(neutral) != pixels(frame), "\(name) has no effect")
    precondition(pixels(viaPack(pose, profile: received)) == pixels(frame), "\(name) lost on visit")
    try save(frame, "reaction-\(name)")
}
for injury in FightInjury.allCases {
    var pose = basic
    pose.injuries = [injury]
    precondition(pixels(walker(pose)) != pixels(local), "missing \(injury)")
}
func advance(_ model: CatPhysics, _ i: Int, mouse: Bool = false, keys: [PhysicalKey] = []) {
    let t = 100 + Double(i)/60
    let input = ScriptedFrameInput(now: t, activeKeys: Set(keys), orderedKeys: keys,
        mouseScreenPos: CGPoint(x: 480, y: 500), mouseVelocity: mouse ? CGVector(dx: 400, dy: 70) : .zero,
        leftMouseDown: mouse, rightMouseDown: false, lastMouseMoveTime: mouse ? t : 0,
        lastMouseClickTime: mouse ? t : 0, lastKeyActivityTime: keys.isEmpty ? 90 : t)
    model.step(dt: 1/60, windowFrameInScreen: .zero, scripted: input)
}
// Exercise the integrated rig. Testing the gesture curves independently
// misses a dropped release, a stale hit ellipse or a renderer swap.
do {
    func changedAlpha(_ a: CGImage, _ b: CGImage) -> Int {
        let lhs = pixels(a), rhs = pixels(b)
        precondition(lhs.count == rhs.count)
        var count = 0
        for i in stride(from: 3, to: lhs.count, by: 4) {
            if abs(Int(lhs[i]) - Int(rhs[i])) >= 64 { count += 1 }
        }
        return count
    }
    let phases: [(IdleAction, CGFloat)] = [
        (.stretch, 0.41), (.lookAtTail, 0.37), (.lickPaw, 0.28), (.patMouse, 0.32),
        (.knead, 0.215), (.lookAround, 0.38), (.slowBlink, 0.28), (.yawn, 0.325)
    ]
    for (action, phase) in phases {
        let model = CatPhysics()
        model.debugNight = false
        model.debugHoliday = HolidaySeason.none
        model.debugForceIdle(action, age: action.duration * phase)
        for i in 0...2 { advance(model, i) }
        let old = seated(model)
        if action == .stretch {
            func hit(_ x: CGFloat, _ y: CGFloat) -> CatHitZone {
                CatRenderer.hitTest(point: CGPoint(x: x, y: y), physics: model, showPermissionPill: false)
            }
            precondition(hit(150, 190) == .head && hit(152, 100) == .none)
        }
        model.debugAllowIdle = false
        model.triggerKeyDown(.j, at: 100.05)
        advance(model, 3, keys: [.j])
        let first = seated(model)
        precondition(model.currentIdleAction == nil && (model.keyGlow[.j] ?? 0) > 0)
        precondition(changedAlpha(old, first) < 1500, "Dropped gesture: \(action)")
        for i in 4...49 { advance(model, i, keys: [.j]) }
        precondition(changedAlpha(old, seated(model)) > 1500, "Stuck gesture: \(action)")
    }
    for direction: CGFloat in [-1, 1] {
        for phase: CGFloat in [0, 1.5, 3, 4.5] {
            var p = basic
            p.facing = direction
            p.phase = phase
            p.moveBlend = 1
            p.pose = .run
            p.runBlend = 0.1249
            let slow = walker(p)
            p.runBlend = 0.1251
            precondition(changedAlpha(slow, walker(p)) < 40, "Walk/run contour jump")
            p.runBlend = 1
            precondition(changedAlpha(slow, walker(p)) > 300, "Missing gallop")
        }
    }
    let url = output.appendingPathComponent("siamese-preview.png")
    try CustomPetPreviewRenderer.render(spec, to: url.path)
    let sheet = NSBitmapImageRep(data: try Data(contentsOf: url))!.cgImage!
    func tile(_ i: Int) -> CGImage {
        sheet.cropping(to: CGRect(x: i * 720 + 100, y: 365, width: 430, height: 200))!
    }
    // Exclude labels and headphones. A resting paw must not pass as typing.
    func tileData(_ i: Int) -> Data {
        let image = tile(i)
        return pixels(canvas(430, 200) { $0.draw(image, in: CGRect(x: 0, y: 0, width: 430, height: 200)) })
    }
    let neutral = tileData(0), typing = tileData(2)
    let shifted = zip(neutral, typing).filter { abs(Int($0.0) - Int($0.1)) > 12 }.count
    precondition(shifted > 5000, "Typing preview did not reach the keys")
    print("PASS: 8 gesture releases, stretch hit zones, mirrored speed transitions and typing preview")
}
// A visiting Siamese must use its own look even when a neutral sprite
// pack is present and the host's accessory setting differs.
for accessory in CatAccessory.allCases where accessory != .none {
    var visitor = received
    visitor.accessory = accessory.rawValue
    let dressed = viaPack(basic, profile: visitor)
    precondition(pixels(dressed) != pixels(local), "missing \(accessory)")
    precondition(pixels(dressed) == pixels(walker(basic, guest: visitor)), "wrong guest look")
}
physics.nightCap.value = 0
let bare = seated(physics)
for injury in FightInjury.allCases {
    MyInjuries.shared.state = InjuryState()
    MyInjuries.shared.state.add([injury], at: Date())
    precondition(pixels(seated(physics)) != pixels(bare), "missing desk injury \(injury)")
    var pose = basic
    pose.injuries = [injury]
    precondition(pixels(viaPack(pose, profile: received)) == pixels(walker(pose)))
}
MyInjuries.shared.state = InjuryState()
// Exercise the fold at the cheek. A whole-frame difference alone can
// pass on a shoulder shift even if the gauze was drawn off the canvas.
do {
    let clock = CatPhysics()
    var cat = SiamesePet()
    cat.update(at: 0, idle: nil, age: 0, nuzzle: true, stroke: nil)
    func draw() -> CGImage {
        canvas(360, 320) { cat.draw(in: $0, physics: clock) }
    }
    for frame in 0..<375 {
        advance(clock, frame)
        if frame % 6 != 0 { continue }
        cat.update(at: clock.time, idle: nil, age: 0, nuzzle: true, stroke: nil)
        let base = pixels(draw())
        MyInjuries.shared.state.add([.limp], at: Date())
        let bandaged = draw()
        let data = pixels(bandaged)
        var gauze = 0
        for y in 151..<246 {
            for x in 63..<154 {
                let i = y * bandaged.bytesPerRow + x * 4
                if data[i] > 202 && data[i+1] > 189 && data[i+2] > 178 && data[i+3] > 220
                    && Int(data[i+2]) - Int(base[i+2]) > 50 { gauze += 1 }
            }
        }
        precondition(gauze > 25, "Lost wrist cuff at nuzzle frame \(frame), pixels \(gauze)")
        MyInjuries.shared.state = InjuryState()
    }
    let hurt = SiameseJump(at: SiameseJump.touchdown, limp: true).pose
    let base = SiameseJump(at: SiameseJump.touchdown).pose
    precondition(!hurt.front.planted && hurt.front.toe.y < base.front.toe.y)
    precondition(hurt.farFront.planted && hurt.farFront.toe == base.farFront.toe)
    var turn = basic
    turn.turnScale = 0
    turn.injuries = [.limp]
    let pivot = SiamesePet.transition(turn, cycles: 1, scale: 1)
    precondition(pivot.front.toe.y < pivot.farFront.toe.y)
    // A tiny change across the old 0.99 cutoff must not switch rigs.
    for direction: CGFloat in [1, -1] {
        for limp in [false, true] {
            for step in 0..<8 {
                func silhouette(_ magnitude: CGFloat) -> Data {
                    var p = CatRenderer.WalkerPose(pose: .walk,
                        phase: 2 * CGFloat.pi * CGFloat(step) / 8 * 59.28 / 44,
                        facing: direction, air: 0, time: 2, blink: false)
                    p.turnScale = direction * magnitude
                    p.moveBlend = 1
                    p.runBlend = 0
                    p.injuries = limp ? [.limp] : []
                    return pixels(canvas(190, 190) { CatRenderer.drawWalker(in: $0, pose: p) })
                }
                let a = silhouette(0.991), b = silhouette(0.989)
                var changed = 0
                for i in stride(from: 3, to: a.count, by: 4) {
                    if abs(Int(a[i]) - Int(b[i])) >= 64 { changed += 1 }
                }
                precondition(changed < 100, "Turn discontinuity at step \(step), \(changed) pixels")
            }
        }
    }
    var combination = SiameseDress(turn)
    combination.injuries = Set(FightInjury.allCases)
    var r = SiameseIdle.Interaction()
    var look = SiameseLookAround.Pose()
    combination.expression(&r)
    combination.desk(&r)
    combination.rest(at: 2.8, reaction: &r, look: &look)
    precondition(!r.touchFace && r.leftLid > r.rightLid && r.rightLid > 0)
    precondition(r.earGear != nil && r.wristGear != nil && r.cheek == 1)
    // Run the live idle clock. Use the hit target to check the actual head
    // movement independently of the drawing of the bump itself.
    let oldPreference = settings.idleAnimations
    defer {
        settings.idleAnimations = oldPreference
        MyInjuries.shared.state = InjuryState()
    }
    for enabled in [true, false] {
        settings.idleAnimations = enabled
        let model = CatPhysics()
        model.debugNight = false
        MyInjuries.shared.state.add([.bump], at: Date())
        for i in 0..<174 { advance(model, i) }
        // Measure the injury relative to the same frame's breathing/tilt.
        let injured = MyInjuries.shared.state
        let injuredY = SiamesePet.head(in: model).y
        MyInjuries.shared.state = InjuryState()
        let offset = injuredY - SiamesePet.head(in: model).y
        MyInjuries.shared.state = injured
        precondition(enabled ? offset > 12 : abs(offset) < 1, "idle reflex, enabled=\(enabled), y=\(offset)")
        model.triggerKeyDown(.j, at: 102.9)
        advance(model, 174, keys: [.j])
        precondition(SiamesePet.head(in: model).y < 135, "typing must interrupt the reflex")
    }
    print("PASS: 63 nuzzle samples, protected landing and turn, stacked injuries, idle clock and key interrupt")
}
for accessory in CatAccessory.allCases where accessory != .none {
    settings.accessory = accessory
    precondition(pixels(seated(physics)) != pixels(bare))
}
settings.accessory = .none
physics.nightCap.value = 1
let cap = seated(physics)
precondition(pixels(cap) != pixels(bare))
let festive = CatPhysics()
festive.debugHoliday = HolidaySeason(christmas: true, snow: false, christmasDay: false)
advance(festive, 0)
festive.nightCap.value = 1
precondition(festive.capIsSanta && !physics.capIsSanta)
let redCap = seated(festive)
festive.nightCap.value = 0
precondition(pixels(redCap) != pixels(seated(festive)))
physics.nightCap.value = 0
physics.debugHoliday = nil
physics.crownPop.value = 1
precondition(pixels(seated(physics)) != pixels(bare))
physics.crownPop.value = 0
physics.headphonesOn.value = 1
precondition(pixels(seated(physics)) != pixels(bare))
let meal = CatPhysics()
meal.feed()
for i in 0..<244 {
    advance(meal, i)
    if [34, 80, 125, 165, 215].contains(i) {
        let r = meal.siamese.reactions(meal)
        if i <= 165 { precondition(r.left > 0.98 && r.right > 0.98) }
        if i == 215 { precondition(r.tongue > 0.5 && r.bites == 3) }
        try save(seated(meal), "snack-\(i)")
    }
}
for prop in [CatPhysics.HeldProp.coffee, .water, .milk] {
    let model = CatPhysics()
    model.offerProp(prop, duration: 6)
    for i in 0..<156 { advance(model, i) }
    let r = model.siamese.reactions(model)
    precondition(r.drink && r.right > 0.95 && r.toMouth > 0.85)
    try save(seated(model), "drink-\(prop)")
}
let onMouse = CatPhysics()
let chord = CatPhysics()
settings.footEasterEgg = true
for i in 0..<30 {
    advance(onMouse, i, mouse: true)
    advance(chord, i, keys: [.a, .j, .k])
}
precondition(onMouse.siamese.reactions(onMouse).left > 0.98)
// Exercise the actual desk renderer. A translucent shoulder used to leave
// a wide band outside the torso. Allow a few pixels for edge antialiasing.
func mouseFrame() -> CGImage {
    canvas(720, 640) { g in
        g.scaleBy(x: 2, y: 2)
        CatRenderer.draw(in: g, physics: onMouse, showPermissionPill: false)
    }
}
func checkShoulder(_ image: CGImage) {
    let data = pixels(image)
    for y in 403..<431 {
        var width = 0
        for x in 154..<217 {
            let alpha = data[y * image.bytesPerRow + x * 4 + 3]
            width = (30...224).contains(alpha) ? width + 1 : 0
            precondition(width < 6, "Translucent strip on the mouse shoulder at row \(y)")
        }
    }
}
// Measure the actual shoulder. The randomly tilted floating mouse badge
// crosses this crop and its antialiased edge would invalidate the alpha test.
let savedMouseBadges = settings.showMouseBadges
settings.showMouseBadges = false
for button in [0, 1] {
    onMouse.triggerMouseClick(button: button, isDown: true)
    for i in 0..<9 { advance(onMouse, 30 + 10 * button + i, mouse: true) }
    let held = mouseFrame()
    checkShoulder(held)
    try save(held, "mouse-held-\(button)")
    onMouse.triggerMouseClick(button: button, isDown: false)
}
// A held mouse used to paint the gauze in toe space. Compare the same
// frame with and without the wrap. It belongs above and behind the toes.
let savedInjuries = MyInjuries.shared.state
MyInjuries.shared.state = InjuryState()
MyInjuries.shared.state.add([.limp], at: Date())
let control = canvas(720, 640) { g in
    g.scaleBy(x: 2, y: 2)
    onMouse.siamese.draw(in: g, physics: onMouse, paintWristWrap: false)
}
try save(control, "mouse-no-wrap")
let mouseBare = pixels(control)
let wrapped = mouseFrame()
checkShoulder(wrapped)
try save(wrapped, "mouse-injured")
let wrappedBytes = pixels(wrapped)
var forearmGauze = 0, toeGauze = 0
for y in 435..<535 {
    for x in 95..<236 {
        let i = y * wrapped.bytesPerRow + x * 4
        if wrappedBytes[i+1] > 183 && wrappedBytes[i+2] > 165 &&
           Int(wrappedBytes[i+2]) - Int(mouseBare[i+2]) > 50 {
            if x > 155 && y < 492 { forearmGauze += 1 }
            if x < 148 && y > 495 { toeGauze += 1 }
        }
    }
}
print("Same-pose cuff: forearm=\(forearmGauze) toes=\(toeGauze)")
precondition(forearmGauze > 180 && toeGauze < 20, "Bandage slipped onto mouse toes")
MyInjuries.shared.state = savedInjuries
settings.showMouseBadges = savedMouseBadges
// The resting wrist must not pop when the last fraction of reach disappears.
var previous: CGImage?
var checkedReturn = false
for i in 49..<206 {
    advance(onMouse, i)
    let r = onMouse.siamese.reactions(onMouse)
    if r.left >= 0.003 { continue }
    let frame = mouseFrame()
    if let previous {
        let a = pixels(previous), b = pixels(frame)
        var changed = 0
        for y in 416..<517 {
            for x in 182..<315 {
                let offset = y * frame.bytesPerRow + 4 * x
                if abs(Int(a[offset]) - Int(b[offset])) > 32 { changed += 1 }
            }
        }
        precondition(changed < 250, "Mouse wrist popped on release")
        if r.left == 0 { checkedReturn = true; break }
    }
    previous = frame
}
precondition(checkedReturn)
print("PASS: mouse shoulder opacity, both buttons, continuous wrist return")
precondition(chord.siamese.reactions(chord).foot != nil)
for i in 30..<90 {
    advance(chord, i)
}
precondition(chord.siamese.reactions(chord).foot == nil)
let dancing = CatPhysics()
settings.musicHeadphones = true
settings.musicDance = true
dancing.setListening(true, musicApp: true)
for i in 0..<150 { advance(dancing, i) }
precondition(dancing.currentDanceMove != nil && dancing.danceAmount > 0.5)
try save(seated(dancing), "music")
library.select(nil)
print("PASS: live and packed visitors, 7 injuries, three bites, 3 drinks, mouse, hind foot and music")

// The shared rig must take its skin from the rendered pet, not global selection.
for skin in [VectorCatSkin.calico, .tiger] {
    let name = skin == .tiger ? "tiger" : "calico"
    let pet = library.pet(id: skin.rawValue)!
    let option = CoatOption.pet(pet.id)
    precondition(pet.validate().isEmpty && library.isBuiltIn(id: pet.id))
    precondition(options.filter { $0 == option }.count == 1 && options.contains(.pet("calico")))
    precondition(!VectorCatSkin.supports("calico"))
    settings.accessory = .none
    library.select(spec)
    let siamese = pixels(seated())
    let empty = pixels(seated(away))
    let thumbnail = CoatThumbnails.shared.image(for: option)!
    checkSelection(updated)
    try save(thumbnail, name + "-thumb")
    library.select(pet)
    precondition(CoatOption.current == option && settings.supportsRoamTricks)
    precondition(UserDefaults.standard.string(forKey: "CoolCat.CustomPetID") == pet.id)
    precondition(pixels(seated(away)) == empty)
    precondition(pixels(seated()) != siamese)
    // The cub rests just above the keycaps, then raises its head to yawn.
    let restingHead = skin == .tiger ? CGPoint(x: 166, y: 192) : CGPoint(x: 145, y: 104)
    let resting = CatPhysics()
    precondition(CatRenderer.hitTest(point: restingHead, physics: resting, showPermissionPill: false) == .head)
    if skin == .tiger {
        let raised = CatPhysics()
        raised.debugForceIdle(.yawn, age: IdleAction.yawn.duration * 0.48)
        advance(raised, 1)
        let center = VectorCatRig.head(in: raised)
        precondition(center.y < restingHead.y - 36)
        precondition(CatRenderer.hitTest(point: center, physics: raised, showPermissionPill: false) == .head)
        precondition(CatRenderer.hitTest(point: center, physics: resting, showPermissionPill: false) != .head)
    }
    try save(seated(), name)
    let profile = CatProfile(name: "", breed: pet.name, coat: settings.coatTheme.rawValue,
                             eye: settings.eyeTheme.rawValue, petID: pet.id, accessory: CatAccessory.none.rawValue, petSpec: pet)
    precondition(pixels(walker(basic)) != pixels(walker(basic, guest: guest)))
    for action in IdleAction.allCases {
        let model = CatPhysics()
        model.debugForceIdle(action, age: action.duration * 0.48)
        advance(model, 1)
        try save(seated(model), name + "-" + action.rawValue)
    }
    for i in 0..<(poses.count + RoamDirector.Trick.allCases.count) {
        var p = basic
        if i < poses.count {
            p.pose = poses[i]
        } else {
            p.pose = .stand
            let trick = RoamDirector.Trick.allCases[i - poses.count]
            p.trick = (trick, trick.duration * 0.5)
        }
        p.poseAge = 1.8
        p.peekEdge = .left
        p.peekReveal = 1
        p.signLines = ["CoolCat"]
        p.curl = 1
        p.air = 0.5
        p.shake = 0.5
        p.tap = 0.5
        p.kickTime = RoamDirector.Kick.contact
        for facing: CGFloat in [-1, 1] {
            p.facing = facing
            let frame = walker(p)
            precondition(pixels(frame) == pixels(walker(p, guest: profile)))
            precondition(pixels(frame) != pixels(walker(p, guest: guest)), "wrong skin at pose \(i)")
            try save(frame, name + "-\(facing < 0 ? "left" : "right")-\(i)")
        }
    }
    if skin == .tiger {
        // Keep all other input fixed across the old renderer switch and the
        // turn midpoint. Large silhouette or gear jumps are visible at 1x.
        for heading: CGFloat in [-1,1] {
            for hurt in [false,true] {
                var p = basic
                p.facing = heading
                p.injuries = hurt ? [.tornEar,.limp] : []
                for running in [false,true] {
                    p.pose = running ? .run : .walk
                    p.runBlend = running ? 0.125 : 0
                    p.turnScale = running ? heading : 0
                    let before = pixels(walker(p))
                    if running { p.runBlend = 0.12501 } else { p.turnScale = heading * 0.001 }
                    let after = pixels(walker(p))
                    let changed = zip(before,after).filter { abs(Int($0.0) - Int($0.1)) >= 32 }.count
                    precondition(changed < 600, "tiger gait discontinuity: \(changed) colour channels")
                }
            }
        }
    }
    let visiting = pixels(walker(basic))
    library.select(spec)
    precondition(pixels(seated()) == siamese && pixels(walker(basic, guest: profile)) == visiting)
    print("PASS: \(name), desk, thumbnail, local/visitor identity, both directions")
}
