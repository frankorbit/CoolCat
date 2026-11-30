import CoreGraphics
import Foundation

// Minimal stub so VisitProtocol.swift compiles standalone without AppKit UI dependencies.
struct PetSpec: Codable, Equatable {}

func assertTrue(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

func makeWorld(floor: RoamSurface = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 40),
               windowTops: [RoamSurface] = [],
               seat: CGPoint = CGPoint(x: 1290, y: 120),
               homeRect: CGRect = CGRect(x: 1170, y: 58, width: 242, height: 180),
               scale: CGFloat = 1.25) -> RoamWorld {
    RoamWorld(
        floor: floor,
        windowTops: windowTops,
        seat: seat,
        homeRect: homeRect,
        keyIdle: 1000,
        userActive: false,
        mustStayHome: false,
        scale: scale
    )
}

// MARK: 1. Default bottom-right host seat + 4 visitors entering from right
do {
    let world = makeWorld()
    let unit = world.scale
    var spots: [RoamSignTarget] = []
    for q in 0..<4 {
        let spot = VisitGreeting.spot(host: world, hostCat: nil, from: .right, queue: q, avoiding: spots)
        assertTrue(spot.surfaceID == 0, "Expected floor greeting spot, got \(spot.surfaceID)")
        assertTrue(spot.x < world.homeRect.minX - 60 * unit,
                   "Expected visitor \(q) flipped to left of bottom-right seat, got x=\(spot.x)")
        for prev in spots {
            assertTrue(abs(spot.x - prev.x) >= 115 * unit - 0.5,
                       "Greeting spots overlapped: \(spot.x) vs \(prev.x)")
        }
        spots.append(spot)
    }
}

// MARK: 2. Narrow window host roaming + multiple visitors greeting overflow to floor
do {
    let narrowWin = RoamSurface(id: 1, minX: 600, maxX: 740, y: 300)
    let world = makeWorld(windowTops: [narrowWin])
    let unit = world.scale
    let hostCat = (pos: CGPoint(x: 670, y: 300), surfaceID: 1)
    var spots: [RoamSignTarget] = []
    for q in 0..<3 {
        let spot = VisitGreeting.spot(host: world, hostCat: hostCat, from: .left, queue: q, avoiding: spots)
        assertTrue(spot.surfaceID == 0, "Narrow window greeting should overflow to floor, got \(spot.surfaceID)")
        for prev in spots {
            assertTrue(abs(spot.x - prev.x) >= 115 * unit - 0.5,
                       "Overflow greeting spots overlapped: \(spot.x) vs \(prev.x)")
        }
        spots.append(spot)
    }
}

// MARK: 3. Co-op spot (sign / focus): wide window splits sides, narrow window overflows to floor deterministically
do {
    let wideWin = RoamSurface(id: 2, minX: 200, maxX: 900, y: 320)
    let narrowWin = RoamSurface(id: 3, minX: 1180, maxX: 1340, y: 320)
    let world = makeWorld(windowTops: [wideWin, narrowWin])
    let unit = world.scale

    let wideTarget = RoamSignTarget(surfaceID: 2, x: 550)
    let w0 = VisitCoopSpot.spot(beside: wideTarget, in: world, slot: 0)
    let w1 = VisitCoopSpot.spot(beside: wideTarget, in: world, slot: 1)
    assertTrue(w0.surfaceID == 2 && w1.surfaceID == 2, "Wide window should fit 2 visitors on top")
    assertTrue(abs(w0.x - wideTarget.x) >= 115 * unit - 0.5, "Slot 0 too close to host")
    assertTrue(abs(w1.x - wideTarget.x) >= 115 * unit - 0.5, "Slot 1 too close to host")
    assertTrue(abs(w0.x - w1.x) >= 115 * unit - 0.5, "Slot 0 and 1 overlapped")

    // Leashing a visitor at slot 0 pushes the next active visitor past the occupied stake,
    // while a visitor leashed far away leaves slot 0 beside the host untouched.
    let avoidOccupied = VisitCoopSpot.spot(beside: wideTarget, in: world, slot: 0,
                                           avoiding: [RoamSignTarget(surfaceID: wideWin.id, x: w0.x)])
    assertTrue(abs(avoidOccupied.x - w0.x) >= 115 * unit - 0.5,
               "Co-op slot overlapped leashed visitor at \(w0.x): got \(avoidOccupied.x)")
    let avoidDistant = VisitCoopSpot.spot(beside: wideTarget, in: world, slot: 0,
                                          avoiding: [RoamSignTarget(surfaceID: 0, x: 100)])
    assertTrue(avoidDistant == w0, "Distant leashed visitor should not leave a gap beside host")

    let narrowTarget = RoamSignTarget(surfaceID: 3, x: 1260)
    var floorSpots: [RoamSignTarget] = []
    for slot in 0..<4 {
        let s = VisitCoopSpot.spot(beside: narrowTarget, in: world, slot: slot)
        assertTrue(s.surfaceID == 0, "Narrow window slot \(slot) should overflow to floor, got \(s.surfaceID)")
        for prev in floorSpots {
            assertTrue(abs(s.x - prev.x) >= 115 * unit - 0.5,
                       "Narrow window floor overflow overlapped: \(s.x) vs \(prev.x)")
        }
        floorSpots.append(s)
    }
}

// MARK: 4. Greeting 3.2s sit is preserved and hasFinishedGreeting gates playdate
do {
    var seed: UInt64 = 12345
    let rng: () -> Double = {
        seed = seed &* 6364136223846793005 &+ 1
        return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x80000000)
    }
    var visitor = RoamDirector(random: rng)
    visitor.goOutNow()
    let floor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 40)
    var world = makeWorld(floor: floor, seat: CGPoint(x: -100, y: 40), homeRect: CGRect(x: -100, y: 40, width: 1, height: 1))
    world.returnAfterTask = false
    world.greetSpot = RoamSignTarget(surfaceID: 0, x: 300)

    var sawGreeted = false
    for _ in 0..<600 {
        let events = visitor.update(dt: 1.0 / 60.0, world: world)
        if events.contains(.greeted) {
            sawGreeted = true
            assertTrue(visitor.greeted, "greeted should be true")
            assertTrue(!visitor.hasFinishedGreeting, "hasFinishedGreeting must remain false during 3.2s sit")
            assertTrue(visitor.pose == .sit, "visitor should sit after greeting")
            break
        }
    }
    assertTrue(sawGreeted, "visitor never reached greetSpot")

    // Passing playmate immediately must not abort the greeting sit.
    world.playmate = RoamPlaymate(pos: CGPoint(x: 600, y: 40), surfaceID: 0, speed: 0, homeAfter: false)
    _ = visitor.update(dt: 1.0 / 60.0, world: world)
    assertTrue(visitor.pose == .sit && !visitor.hasFinishedGreeting,
               "updateRomp aborted greeting sit immediately")

    // After 3.5s, greeting sit completes and hasFinishedGreeting becomes true.
    for _ in 0..<210 {
        _ = visitor.update(dt: 1.0 / 60.0, world: world)
    }
    assertTrue(visitor.hasFinishedGreeting, "hasFinishedGreeting should become true after 3.2s sit")
}

// MARK: 5. 1-on-1 playdate simulation: no backward pounce, no dash moonwalk, no repeated pounce overlap
do {
    func makeRng(_ initial: UInt64) -> () -> Double {
        var s = initial
        return {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return Double((s >> 33) & 0x7FFFFFFF) / Double(0x80000000)
        }
    }
    let scale: CGFloat = 1.25
    let floor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 40)
    var host = RoamDirector(random: makeRng(7))
    var guest = RoamDirector(random: makeRng(99))
    host.goOutNow()
    guest.goOutNow()

    var hostWorld = makeWorld(floor: floor, seat: CGPoint(x: 500, y: 40),
                              homeRect: CGRect(x: 420, y: 40, width: 160, height: 120), scale: scale)
    var guestWorld = makeWorld(floor: floor, seat: CGPoint(x: 900, y: 40),
                               homeRect: CGRect(x: 899, y: 40, width: 1, height: 1), scale: scale)
    guestWorld.returnAfterTask = false
    guestWorld.greetSpot = RoamSignTarget(surfaceID: 0, x: 760)

    let dt: CGFloat = 1.0 / 60.0
    var lastHostX = host.pos.x
    var lastGuestX = guest.pos.x
    var pounceCount = 0
    var hostWasPouncing = false
    var guestWasPouncing = false
    var bothSittingTooClose = 0

    for step in 0..<2400 {
        let hostSpeed = (host.pos.x - lastHostX) / dt
        let guestSpeed = (guest.pos.x - lastGuestX) / dt
        lastHostX = host.pos.x
        lastGuestX = guest.pos.x

        if guest.hasFinishedGreeting {
            hostWorld.playmate = RoamPlaymate(
                pos: guest.pos,
                surfaceID: guest.pose == .air ? nil : guest.surfaceID,
                speed: guestSpeed,
                homeAfter: true,
                hunting: guest.isHunting
            )
            guestWorld.playmate = RoamPlaymate(
                pos: host.pos,
                surfaceID: host.pose == .air ? nil : host.surfaceID,
                speed: hostSpeed,
                homeAfter: false,
                hunting: host.isHunting
            )
        }

        let prevHostPos = host.pos
        let prevGuestPos = guest.pos
        _ = host.update(dt: dt, world: hostWorld)
        _ = guest.update(dt: dt, world: guestWorld)

        // Check no dash moonwalk (while stalking in .dash -> pose == .run while isHunting)
        if host.isHunting && host.pose == .run {
            let dx = host.pos.x - prevHostPos.x
            if abs(dx) > 0.1 {
                assertTrue(dx * host.facing > 0, "Host dash moonwalk at step \(step): dx=\(dx), facing=\(host.facing)")
            }
        }
        if guest.isHunting && guest.pose == .run {
            let dx = guest.pos.x - prevGuestPos.x
            if abs(dx) > 0.1 {
                assertTrue(dx * guest.facing > 0, "Guest dash moonwalk at step \(step): dx=\(dx), facing=\(guest.facing)")
            }
        }

        // Check pounce direction and landing spacing
        if case .pounce(let p) = host.activity {
            if !hostWasPouncing {
                pounceCount += 1
                assertTrue((p.jump.to.x - p.jump.from.x) * host.facing > 0,
                           "Host backward pounce: from=\(p.jump.from.x) to=\(p.jump.to.x) facing=\(host.facing)")
            }
            hostWasPouncing = true
        } else {
            hostWasPouncing = false
        }
        if case .pounce(let p) = guest.activity {
            if !guestWasPouncing {
                pounceCount += 1
                assertTrue((p.jump.to.x - p.jump.from.x) * guest.facing > 0,
                           "Guest backward pounce: from=\(p.jump.from.x) to=\(p.jump.to.x) facing=\(guest.facing)")
            }
            guestWasPouncing = true
        } else {
            guestWasPouncing = false
        }

        // Check steady sitting spacing on same surface
        if guest.hasFinishedGreeting, host.surfaceID == guest.surfaceID,
           host.pose == .sit && guest.pose == .sit {
            if abs(host.pos.x - guest.pos.x) < 88 * scale {
                bothSittingTooClose += 1
            }
        }
    }
    assertTrue(pounceCount > 0, "Expected at least one pounce during 40s playdate simulation")
    assertTrue(bothSittingTooClose == 0, "Cats sat overlapped on same surface for \(bothSittingTooClose) frames")
}

// MARK: 6. Hover holdStill keeps visitor stationary even when host is close
do {
    var visitor = RoamDirector()
    visitor.goOutNow()
    let floor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 40)
    var world = makeWorld(floor: floor, seat: CGPoint(x: 400, y: 40), homeRect: CGRect(x: 399, y: 40, width: 1, height: 1))
    world.returnAfterTask = false
    // Land on floor first
    for _ in 0..<120 { _ = visitor.update(dt: 1.0 / 60.0, world: world) }
    world.holdStill = true
    world.playmate = nil
    let anchor = visitor.pos
    for _ in 0..<60 {
        _ = visitor.update(dt: 1.0 / 60.0, world: world)
        assertTrue(abs(visitor.pos.x - anchor.x) < 0.01 && abs(visitor.pos.y - anchor.y) < 0.01,
                   "Hovered visitor drifted from \(anchor) to \(visitor.pos)")
    }
}

// MARK: 7. Long-distance head-on approach (> 702 * k) brakes before crossing/overlapping
do {
    let scale: CGFloat = 1.25
    let floor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 40)
    var catA = RoamDirector(random: { 0.9 })
    var catB = RoamDirector(random: { 0.9 })
    catA.goOutNow()
    catB.goOutNow()
    var worldA = makeWorld(floor: floor, seat: CGPoint(x: 120, y: 40),
                           homeRect: CGRect(x: 119, y: 40, width: 1, height: 1), scale: scale)
    var worldB = makeWorld(floor: floor, seat: CGPoint(x: 1320, y: 40),
                           homeRect: CGRect(x: 1319, y: 40, width: 1, height: 1), scale: scale)
    worldA.returnAfterTask = false
    worldB.returnAfterTask = false
    // Let both land on floor at opposite ends (~1200pt apart > 702 * 1.25)
    for _ in 0..<90 {
        _ = catA.update(dt: 1.0 / 60.0, world: worldA)
        _ = catB.update(dt: 1.0 / 60.0, world: worldB)
    }
    assertTrue(abs(catB.pos.x - catA.pos.x) > 702 * scale,
               "Expected initial separation > 702*k, got \(abs(catB.pos.x - catA.pos.x))")

    let dt: CGFloat = 1.0 / 60.0
    var minDist = CGFloat.greatestFiniteMagnitude
    var braked = false
    for _ in 0..<300 {
        worldA.playmate = RoamPlaymate(pos: catB.pos, surfaceID: catB.surfaceID, speed: 0, homeAfter: false)
        worldB.playmate = RoamPlaymate(pos: catA.pos, surfaceID: catA.surfaceID, speed: 0, homeAfter: false)
        _ = catA.update(dt: dt, world: worldA)
        _ = catB.update(dt: dt, world: worldB)
        let d = abs(catB.pos.x - catA.pos.x)
        minDist = min(minDist, d)
        if catA.pose == .land || catB.pose == .land {
            braked = true
            break
        }
    }
    assertTrue(braked, "Long-distance head-on cats never braked")
    assertTrue(minDist >= 115 * scale,
               "Long-distance head-on cats crossed/overlapped before braking: minDist=\(minDist)")
}

// MARK: 8. Edge corner rompFlee turnaround escapes cleanly without brake-stutter loop
do {
    let scale: CGFloat = 1.25
    let floor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 40)
    var cat = RoamDirector(random: { 0.85 })
    cat.goOutNow()
    var world = makeWorld(floor: floor, seat: CGPoint(x: 45, y: 40),
                          homeRect: CGRect(x: 44, y: 40, width: 1, height: 1), scale: scale)
    world.returnAfterTask = false
    // Land right near left edge (roomAhead < 120 * k)
    for _ in 0..<60 { _ = cat.update(dt: 1.0 / 60.0, world: world) }
    // Place stationary mate inside at dx = 88 * scale (triggers mandatory rompFlee turnaround)
    let mateX = cat.pos.x + 88 * scale
    world.playmate = RoamPlaymate(pos: CGPoint(x: mateX, y: 40), surfaceID: 0, speed: 0, homeAfter: false)

    var landEntries = 0
    var prevLand = false
    var escaped = false
    for _ in 0..<150 {
        _ = cat.update(dt: 1.0 / 60.0, world: world)
        let isLand = cat.pose == .land
        if isLand && !prevLand { landEntries += 1 }
        prevLand = isLand
        if abs(cat.pos.x - mateX) >= 120 * scale && cat.pos.x > mateX {
            escaped = true
            break
        }
    }
    assertTrue(escaped, "Cornered cat failed to escape past mate via rompFlee: pos=\(cat.pos.x), mate=\(mateX)")
    assertTrue(landEntries <= 2, "Cornered rompFlee stuttered in brake loop (\(landEntries) lands)")
}

print("PASS: all 8 visit spacing & playdate regression scenarios passed.")
