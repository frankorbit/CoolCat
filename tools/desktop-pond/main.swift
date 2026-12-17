import AppKit
import QuartzCore

final class Demo: DesktopHomeController, NSApplicationDelegate {
    var item: NSStatusItem?
    var timer: Timer?
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NSScreen.main else {
            NSApp.terminate(nil)
            return
        }
        let testing = CommandLine.arguments.contains("--test")
        let fm = FileManager.default
        let directory =
            testing
            ? fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            : fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
                "CoolCatDesktopPond")
        defer { if testing { try? fm.removeItem(at: directory) } }
        do {
            let store = try HomeStore(directory: directory)
            if !store.profile.opened { try store.apply(.open, revision: store.profile.revision) }
            panel = PondPanel(display: screen, store: store)
        } catch {
            if testing { fatalError("Failed to open test aquarium: \(error)") }
            let alert = NSAlert(error: error)
            alert.messageText = "无法打开桌面小家，已保留原存档"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let pond = panel.pond
        let menu = makeMenu()
        if testing {
            let catches = menu.items[2]
            let hunts = menu.items[3]
            precondition(catches.submenu == nil)
            check(pond)
            precondition(hunts.title.contains("捉到 2 只") && hunts.title.contains("纸板 3/6"))
            precondition(catches.title.contains("累计钓到 4 条"))
            precondition(catches.submenu?.items.map(\.title) == ["蜜橘鱼 × 1", "蓝莓鱼 × 1", "星斑鱼 × 2（星尾 1）"])
            print("Passed: collection counts and star tails in menu")
            checkBed(pond)
            checkYarn(pond)
            checkGarden(pond)
            checkDish(pond)
            checkTree(pond)
            checkWand(pond)
            checkScratch(pond)
            checkTunnel(pond)
            checkFountain(pond)
            checkLitter(pond)
            checkRoutine(menu)
            checkFurniture()
            checkIntegration()
            NSApp.terminate(nil)
            return
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item?.button?.image =
            NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "桌面小家")
            ?? NSImage(systemSymbolName: "fish.fill", accessibilityDescription: "桌面小家")
        item?.menu = menu
        install(on: screen, menu: menu)
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in
            guard let p = self?.panel.pond else { return }
            p.tick(CACurrentMediaTime())
        }
    }
    func check(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        func shot(_ name: String) {
            let r = p.bounds
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(r.width * 3), pixelsHigh: Int(r.height * 3), bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                bitsPerPixel: 0)!
            bitmap.size = r.size
            p.cacheDisplay(in: r, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(
                to: out.appendingPathComponent(name + ".png"))
        }
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        panel.orderFrontRegardless()
        precondition(!panel.isKeyWindow && panel.styleMask.contains(.nonactivatingPanel) && !panel.isOpaque)
        precondition(foreground == NSWorkspace.shared.frontmostApplication?.processIdentifier)
        precondition(A.sprites != nil)
        p.updateCapture(point(57, 150))
        precondition(!panel.ignoresMouseEvents)
        p.updateCapture(point(319, 177))
        precondition(panel.ignoresMouseEvents)
        p.welcome = 0
        p.now = 55
        precondition(p.residents.isEmpty)
        shot("rest")
        let initialOrigin = panel.frame.origin
        if let display = panel.screen {
            p.place(point(display.visibleFrame.maxX, display.visibleFrame.maxY), display)
            p.action(.bowl)
            precondition(
                display.visibleFrame.contains(panel.frame),
                "screen \(display.visibleFrame) panel \(panel.frame) view \(p.bounds)")
            p.action(.bowl)
            precondition(!p.showing && !p.landed)
            p.place(initialOrigin, display)
        }
        p.action(.bowl)
        p.chooseFish(zone: .deep, roll: 0, tail: 99)
        p.tick(p.cast!.biteAt + 6)
        p.updateCapture(point(319, 177))
        precondition(!panel.ignoresMouseEvents)
        p.updateCapture(point(260, 125))
        precondition(panel.ignoresMouseEvents)
        shot("bite")
        precondition(p.target(point(318, 141)) == .water)
        p.action(.water)
        p.tick(p.now + 0.35)
        shot("reel")
        p.tick(p.now + 1)
        precondition(p.residents.map(\.species) == [2] && !p.showing)
        let first = p.store.profile
        shot("caught")
        p.action(.bowl)
        p.chooseFish(zone: .night, roll: 0, tail: 99)
        p.cast = HomeCast(start: p.now, beginner: false, escapeRoll: 0)
        p.tick(p.cast!.biteAt + 1)
        p.action(.water)
        p.tick(p.now + 0.4)
        precondition(p.retry && p.store.profile == first && p.residents == first.residents)
        shot("escaped")
        p.action(.water)
        p.tick(p.cast!.biteAt + 1)
        p.action(.water)
        p.tick(p.now + 1)
        precondition(p.residents.map(\.species) == [2, 4] && !p.retry && !p.showing)
        p.tick(p.now + 2)
        shot("pair")
        func land(_ zone: HomeProfile.Zone, _ tail: Int) {
            p.action(.bowl)
            p.chooseFish(zone: zone, roll: 0, tail: tail)
            p.cast = HomeCast(start: p.now, beginner: false, escapeRoll: 99)
            p.tick(p.cast!.biteAt + 1)
            p.action(.water)
            p.tick(p.now + 1)
            p.tick(p.now + 0.6)
            precondition(p.residents == Array(p.store.profile.fish.suffix(3)))
        }
        land(.shallow, 99)
        precondition(p.residents.map(\.species) == [2, 4, 0])
        shot("three")
        p.tick(p.now + 2)
        shot("tank")
        land(.night, 0)
        precondition(p.residents.map(\.species) == [4, 0, 4] && p.residents.last!.special)
        shot("duplicate")
        let restored = try! HomeStore(directory: p.store.url.deletingLastPathComponent())
        let reopened = PondView(store: restored)
        precondition(reopened.residents == p.residents && restored.profile.fish.count == 4)
        print("Passed: empty, one, two, three, duplicate, rotation, reload")
        checkMouse(p, shot: shot)
        panel.orderOut(nil)
        print(
            "Passed: nonactivating panel, foreground unchanged, hit zones, empty-space pass-through flag, one tap, landing, escape, retry"
        )
    }
}
let app = NSApplication.shared
let demo = Demo()
app.delegate = demo
app.setActivationPolicy(.accessory)
app.run()
