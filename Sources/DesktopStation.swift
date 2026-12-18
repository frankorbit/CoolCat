import AppKit

/// Keep the original artwork coordinates while giving the tank and the carton
/// independent windows. Cat, rod, water and chase effects stay in PondView.
final class DesktopStation: MovableDesktopItem {
  unowned let rest: DesktopRest
  let kind: Furniture
  let view = StationView(frame: R(x: 0, y: 0, width: 128, height: 156))
  let window: NSPanel
  var offset: CGFloat { kind == .tank ? 57 : 258 }
  var initial: P {
    let base = rest.pond.window!.frame.origin
    return point(base.x + offset - 64, base.y)
  }
  init(_ rest: DesktopRest, _ kind: Furniture) {
    self.rest = rest
    self.kind = kind
    window = DesktopItemPanel(view)
    view.item = self
    move(initial, on: nil)
  }
  func move(_ origin: P, on screen: NSScreen?) {
    let frame = FurnitureLayout.screen(at: point(origin.x + 64, origin.y + 57), preferred: screen)
    window.setFrameOrigin(
      point(
        max(frame.minX, min(origin.x, frame.maxX - 128)).rounded(),
        max(frame.minY, min(origin.y, frame.maxY - 156)).rounded()))
  }
  func save() { rest.layout?.remember(kind) }
  func activate() { rest.pond.action(kind == .tank ? .bowl : .box) }

  // Base the approach, art and hit regions on the same side of the item.
  // Only the cat moves when a game needs clearance at the screen edge.
  func reversed(forGame: Bool) -> Bool {
    let screen = FurnitureLayout.screen(at: point(window.frame.midX, window.frame.midY))
    if kind == .box { return window.frame.midX - 108 < screen.minX + 45 }
    return window.frame.midX + 93 > screen.maxX - (forGame ? 280 : 42)
  }
  func destination(forGame: Bool) -> P {
    let frame = FurnitureLayout.screen(at: point(window.frame.midX, window.frame.midY))
    let reverse = reversed(forGame: forGame)
    let x = window.frame.midX + (150 - offset) * (reverse ? -1 : 1)
    let wide: CGFloat = forGame && kind == .tank ? 280 : 45
    let left = frame.minX + (reverse ? wide : 45)
    let right = frame.maxX - (reverse ? 45 : wide)
    return point(max(left, min(x, right)), min(window.frame.minY + 24, frame.maxY - (forGame ? 188 : 90)))
  }
  private var lastDraw = -Double.infinity
  private var wasPlaying = false
  func tick() {
    view.capture(NSEvent.mouseLocation)
    let pond = rest.pond
    let playing = kind == .box ? pond.mouse.stage != .idle : pond.now - pond.result < 0.55
    if playing || wasPlaying || (kind == .tank && pond.now - lastDraw >= 1.0 / 15) {
      lastDraw = pond.now
      view.needsDisplay = true
    }
    wasPlaying = playing
  }
}

final class StationView: DesktopDragView {
  private var station: DesktopStation? { item as? DesktopStation }
  override func hit(_ p: P) -> Bool {
    guard let station else { return false }
    let pond = station.rest.pond
    if pond.store.profile.upgraded(station.kind.rawValue) {
      if station.kind == .tank && NSBezierPath(ovalIn:oval(64,93,51,43)).contains(p) { return true }
      if station.kind == .box && R(x:32,y:31,width:64,height:40).contains(p) { return true }
    }
    let local = point(p.x + station.offset - 64, p.y + 56)
    return pond.propTarget(local) == (station.kind == .tank ? .bowl : .box)
  }
  override func draw(_ rect: NSRect) {
    guard let station, let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.clear(bounds)
    defer { drawFurnitureDecor(ctx) }
    let highlight = over && !dragging
    DesktopHover.begin(ctx, active: highlight)
    defer { DesktopHover.end(ctx, active: highlight) }
    let pond = station.rest.pond
    let art = WaterArt(ctx, pond.reduced ? 0 : station.rest.time)
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: 64 - station.offset, y: -56)
    if station.kind == .tank {
      pond.drawTank(art)
    } else {
      art.cardboard(pond.mouse, now: pond.now, reduced: pond.reduced, hover: over && !dragging)
    }
  }
}
