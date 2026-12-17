import AppKit

protocol MovableDesktopItem: AnyObject {
    var rest: DesktopRest { get }
    func move(_ origin: P, on preferred: NSScreen?)
    func activate()
    func save()
}

/// A transparent prop only captures its painted hit area, or a drag already in progress.
class DesktopDragView: NSView {
    weak var item: MovableDesktopItem?
    private var grab: (cursor: P, origin: P)?
    private(set) var dragging = false
    var held: Bool { grab != nil }
    private(set) var over = false
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func hit(_ p: P) -> Bool { false }
    func capture(_ cursor: P) {
        guard let w = window else { return }
        let inside = hit(convert(w.convertPoint(fromScreen: cursor), from: nil))
        if inside != over {
            over = inside
            needsDisplay = true
        }
        let ignore = !held && !inside
        if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window, hit(convert(event.locationInWindow, from: nil)) else { return }
        grab = (w.convertPoint(toScreen: event.locationInWindow), w.frame.origin)
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let grab, let w = window, let item else { return }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - grab.cursor.x
        let dy = p.y - grab.cursor.y
        guard dragging || hypot(dx, dy) > 4 else { return }
        dragging = true
        item.move(
            point(grab.origin.x + dx, grab.origin.y + dy),
            on: NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? w.screen)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        defer {
            grab = nil
            dragging = false
            needsDisplay = true
        }
        guard grab != nil, let item else { return }
        if dragging {
            item.save()
        } else if hit(convert(event.locationInWindow, from: nil)) {
            item.activate()
        }
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = item?.rest.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
}
