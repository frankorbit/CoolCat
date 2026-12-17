import AppKit

extension Demo {
    func checkMouse(_ p: PondView, shot: (String) -> Void) {
        let initial = p.store.profile
        let box = point(265, 165)
        func tick(_ dt: Double) { p.tick(p.now + dt) }
        func click(_ at: P) {
            p.updateCapture(at)
            precondition(!panel.ignoresMouseEvents)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(
                    with: type, location: p.convert(at, to: nil), modifierFlags: [], timestamp: p.now,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                panel.sendEvent(event)
            }
        }
        func finish() {
            tick(1.5)
            tick(1.05)
            precondition(p.mouse.stage == .idle)
        }
        p.reduced = false
        tick(60)
        precondition(p.mouse.stage == .rustle)
        tick(0.65)
        precondition(p.mouse.stage == .peek)
        tick(6)
        tick(0.3)
        precondition(p.mouse.stage == .idle && p.store.profile == initial)
        p.updateCapture(point(198, 100))
        precondition(panel.ignoresMouseEvents)
        shot("home")
        if ProcessInfo.processInfo.environment["DESKTOP_MOUSE_FRAMES"] == "1" {
            // Render the native animation with a separate disposable save.
            let temp = p.store.url.deletingLastPathComponent().appendingPathComponent("animation")
            try! FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
            try! FileManager.default.copyItem(
                at: p.store.url, to: temp.appendingPathComponent(p.store.url.lastPathComponent))
            let preview = PondView(store: try! HomeStore(directory: temp))
            preview.reduced = false
            preview.welcome = 0
            preview.mouse = DesktopMouse(now: 0)
            let out = URL(fileURLWithPath: CommandLine.arguments.last!).appendingPathComponent("frames")
            try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let host = NSPanel(
                contentRect: preview.bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                defer: false)
            host.isOpaque = false
            host.backgroundColor = .clear
            host.contentView = preview
            for frame in 0..<144 {
                autoreleasepool {
                    preview.tick(Double(frame) / 24)
                    if frame == 9 || frame == 52 { preview.action(.box) }
                    let bm = NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: 860, pixelsHigh: 424, bitsPerSample: 8, samplesPerPixel: 4,
                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                    bm.size = preview.bounds.size
                    preview.cacheDisplay(in: preview.bounds, to: bm)
                    try! bm.representation(using: .png, properties: [:])!.write(
                        to: out.appendingPathComponent(String(format: "%03d.png", frame)))
                }
            }
            precondition(preview.store.profile.miceCaught == 1 && preview.mouse.stage == .idle)
        }
        click(box)
        tick(0.19)
        shot("rustle")
        tick(0.5)
        precondition(p.mouse.stage == .peek)
        shot("peek")
        click(p.mouse.peekPoint(p.now, reduced: false))
        precondition(p.mouse.stage == .leap)
        p.action(.bowl)
        p.action(.box)
        precondition(!p.showing)
        tick(0.6)
        shot("pounce")
        precondition(p.mouse.cat(p.now, reduced: false).height > 80 && p.store.profile == initial)
        tick(0.37)
        tick(0.28)
        shot("caught-mouse")
        precondition(p.mouse.stage == .outcome && p.store.profile.miceCaught == 1)
        precondition(p.store.profile.revision == initial.revision + 1 && p.store.profile.inventory[.board] == 1)
        finish()
        click(box)
        tick(0.6)
        p.mouse.tap(at: p.now, first: false, roll: 0)
        tick(1.0)
        shot("ran-away")
        precondition(p.store.profile.miceCaught == 1 && p.store.profile.inventory[.board] == 2)
        finish()
        p.reduced = true
        tick(60)
        precondition(p.mouse.stage == .idle)
        click(box)
        tick(0.6)
        click(box)
        tick(0.6)
        precondition(p.mouse.cat(p.now, reduced: true).height == 0)
        tick(0.4)
        finish()
        precondition(p.store.profile.miceCaught == 2 && p.store.profile.inventory[.board] == 3)
        p.reduced = false
        click(box)
        tick(0.6)
        click(point(57, 150))
        p.action(.box)
        tick(60)
        precondition(p.showing && p.mouse.stage == .idle && p.cast?.phase == .bite)
        shot("fishing")
        p.action(.bowl)
        precondition(!p.showing)
        let saved = try! HomeStore(directory: p.store.url.deletingLastPathComponent()).profile
        precondition(saved == p.store.profile && saved.fish == initial.fish && saved.residents == initial.residents)
        print(
            "Passed: ambient visit, box and mouse clicks, leap, single settlement, escape, retry, reduced motion, fishing exclusion and restore"
        )
    }
}
