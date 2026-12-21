import AppKit
import SwiftUI

/// The ticket and medal collection occupy the same spot as the dock's menu.
/// A nonactivating panel can take number input without activating the whole app.
final class ArcadeCardPanel: NSPanel {
    static let size = NSSize(width:356,height:456)
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    private var anchor: NSRect?
    private var area: NSRect?
    private var onLeft = false
    private var outside: Any?
    var back: (() -> Void)?

    init() {
        super.init(contentRect:NSRect(origin:.zero,size:Self.size),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
    }
    static func placement(anchor: NSRect, left: Bool, area: NSRect) -> NSRect {
        let margin: CGFloat = 6
        let room = area.insetBy(dx:margin,dy:margin)
        let scale = min(1,room.width/size.width,room.height/size.height)
        let w = scale*size.width, h = scale*size.height
        let x = left ? anchor.maxX-w : anchor.minX
        return NSRect(x:max(room.minX,min(x,room.maxX-w)),y:max(room.minY,min(anchor.minY,room.maxY-h)),
                      width:w,height:h)
    }
    func attach(menu: NSRect, rail: NSWindow, visible: NSRect) {
        anchor = menu
        area = visible
        onLeft = menu.midX < rail.frame.midX
        if level != rail.level { level = rail.level }
        if collectionBehavior != rail.collectionBehavior { collectionBehavior = rail.collectionBehavior }
        if isVisible { place() }
    }
    private func place() {
        let mouse = NSEvent.mouseLocation
        guard let bounds = area ?? NSScreen.screens.first(where: { $0.frame.contains(mouse) })?.visibleFrame else { return }
        let position = anchor ?? NSRect(x:mouse.x,y:mouse.y-Self.size.height,width:0,height:0)
        let next = Self.placement(anchor:position,left:onLeft,area:bounds)
        if frame != next { setFrame(next,display:false) }
        if contentView?.bounds.size != Self.size { contentView?.setBoundsSize(Self.size) }
    }
    func present<V: View>(_ view: V, title: String, returning: @escaping () -> Void) {
        dismiss()
        self.title = title
        back = returning
        contentView = NSHostingView(rootView:view)
        place()
        orderFrontRegardless()
        makeKey()
        outside = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
    }
    override func cancelOperation(_ sender: Any?) { dismiss() }
    func dismiss() {
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
        if isVisible { orderOut(nil) }
        contentView = nil
        back = nil
    }
    func returnToMenu() {
        let action = back
        dismiss()
        action?()
    }
}

extension Color {
    static let night = Color(red:0.115,green:0.10,blue:0.235)
    static let plum = Color(red:0.18,green:0.13,blue:0.25)
    static let cocoa = Color(red:0.44,green:0.32,blue:0.33)
    static let butter = Color(red:1,green:0.83,blue:0.42)
    static let cream = Color(red:1,green:0.976,blue:0.91)
    static let berry = Color(red:0.79,green:0.23,blue:0.22)
}

struct CardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct CardShell<Content: View>: View {
    let title, link: String
    var back: () -> Void
    var action: (() -> Void)?
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing:0) {
            ZStack {
                Text(title).font(.system(size:19,weight:.heavy)).tracking(1.5)
                HStack {
                    Button(action:back) {
                        Image(systemName:"chevron.left").font(.system(size:15,weight:.bold))
                            .frame(width:32,height:32).background(Color.white.opacity(0.12)).clipShape(Circle())
                    }.accessibilityLabel("返回")
                    Spacer()
                    if let action {
                        Button(action:action) {
                            HStack(spacing:4) {
                                Text(link)
                                Image(systemName:"chevron.right").font(.system(size:10,weight:.bold))
                            }.padding(.horizontal,10).frame(height:29).background(Color.white.opacity(0.12)).clipShape(Capsule())
                        }
                    } else { Text(link).foregroundColor(.butter) }
                }
            }.foregroundColor(.white).padding(.horizontal,17).frame(height:56)
            content()
        }
        .font(.system(size:13,weight:.semibold,design:.rounded)).foregroundColor(.plum)
        .frame(width:356,height:456,alignment:.top)
        .background(RadialGradient(gradient:Gradient(colors:[Color(red:0.38,green:0.29,blue:0.64),.night]),
                                   center:UnitPoint(x:0.5,y:0.36),startRadius:8,endRadius:224))
        .clipShape(RoundedRectangle(cornerRadius:26,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:26,style:.continuous).strokeBorder(Color.white.opacity(0.23),lineWidth:1.5))
        .buttonStyle(CardPress()).environment(\.colorScheme,.light)
    }
}

// Vector art is cached at the display's native backing scale.
enum CardArt {
    static let kitten = kittenImage(happy:false)
    static let happy = kittenImage(happy:true)
    private static func kittenImage(happy: Bool) -> NSImage {
        NSImage(size:NSSize(width:324,height:100),flipped:true) { _ in
            func color(_ hex:Int) -> NSColor {
                NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
            }
            let ink = 0x402337, orange = 0xffaa50, cream = 0xfff2d5
            func paint(_ path:NSBezierPath,_ fill:Int,_ stroke:Int? = nil,_ line:CGFloat = 2.5) {
                color(fill).setFill()
                path.fill()
                if let stroke { color(stroke).setStroke(); path.lineWidth = line; path.lineJoinStyle = .round; path.stroke() }
            }
            func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ fill:Int,_ stroke:Int? = nil) {
                paint(NSBezierPath(ovalIn:NSRect(x:x,y:y,width:w,height:h)),fill,stroke)
            }
            func curve(_ a:CGPoint,_ b:CGPoint,_ c:CGPoint,_ d:CGPoint,_ shade:Int,_ line:CGFloat) {
                let p = NSBezierPath()
                p.move(to:a); p.curve(to:d,controlPoint1:b,controlPoint2:c)
                p.lineCapStyle = .round; p.lineWidth = line; color(shade).setStroke(); p.stroke()
            }
            func spark(_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ tint:Int) {
                let p = NSBezierPath()
                for i in 0..<8 {
                    let r = size*(i%2 == 0 ? 1 : 0.34)
                    let a = CGFloat(i)*CGFloat.pi/4
                    let point = CGPoint(x:x+cos(a)*r*0.79,y:y+sin(a)*r)
                    if i == 0 { p.move(to:point) } else { p.line(to:point) }
                }
                p.close(); paint(p,tint)
            }
            for (x,y,s) in [(26,53,6),(53,14,9),(105,8,4),(222,13,6),(287,32,11),(243,67,5),(95,65,7),(303,63,4)] {
                spark(CGFloat(x),CGFloat(y),CGFloat(s),x%2 == 0 ? 0xffdb77 : 0xfff1bc)
            }
            for (x,y) in [(15,26),(84,28),(47,73),(224,57),(267,8),(312,42),(122,5),(269,74)] {
                oval(CGFloat(x),CGFloat(y),3,3,0xe5bdff)
            }
            for (x,y,r) in [(63,48,-24),(255,34,18)] {
                NSGraphicsContext.saveGraphicsState()
                var t = AffineTransform()
                t.translate(x:CGFloat(x),y:CGFloat(y)); t.rotate(byDegrees:CGFloat(r))
                (t as NSAffineTransform).concat()
                oval(-16,-16,32,35,0xdc7621,ink)
                oval(-16,-17,32,32,0xffdb57,ink)
                oval(-12,-13,24,24,0xe88d28)
                oval(-11,-11,22,21,0xffbe37)
                let fish = NSBezierPath()
                fish.move(to:CGPoint(x:-8,y:-5)); fish.line(to:CGPoint(x:-1,y:0))
                fish.line(to:CGPoint(x:-8,y:5)); fish.close()
                paint(fish,0xfff6ac)
                oval(-4,-5,13,10,0xfff6ac); oval(4,-2,2,2,0xa45124)
                curve(.init(x:-10,y:-11),.init(x:-7,y:-14),.init(x:-3,y:-15),.init(x:1,y:-15),0xfff9d9,2.5)
                NSGraphicsContext.restoreGraphicsState()
            }
            // Rounded silhouette, tabby forehead stripes and chin.
            let head = NSBezierPath()
            head.move(to:.init(x:162,y:18))
            for (x1,y1,x2,y2,x3,y3) in [
                (155,18,150,19,145,20),(136,13,121,3,117,9),(113,16,114,31,115,39),
                (98,69,121,83,162,83),(203,83,226,69,209,39),(210,31,211,16,207,9),
                (203,3,188,13,179,20),(174,19,169,18,162,18)] {
                head.curve(to:.init(x:x3,y:y3),controlPoint1:.init(x:x1,y:y1),controlPoint2:.init(x:x2,y:y2))
            }
            paint(head,orange,ink,3)
            NSGraphicsContext.saveGraphicsState()
            head.addClip()
            oval(106,58,112,39,cream)
            for dx in [-12,0,12] { oval(CGFloat(158+dx),12,8,dx == 0 ? 21:16,0xe07935) }
            for x in [106,205] {
                oval(CGFloat(x),44,13,5,0xe07935); oval(CGFloat(x),53,13,5,0xe07935)
            }
            NSGraphicsContext.restoreGraphicsState()
            if happy {
                oval(155,56,14,15,ink)
                oval(157,64,10,6,0xff8490)
            }
            for side: CGFloat in [-1,1] {
                func at(_ x:CGFloat,_ y:CGFloat) -> CGPoint { .init(x:162+x*side,y:y) }
                let ear = NSBezierPath()
                ear.move(to:at(40,32)); ear.curve(to:at(39,15),controlPoint1:at(42,24),controlPoint2:at(42,16))
                ear.curve(to:at(26,24),controlPoint1:at(36,14),controlPoint2:at(31,20))
                ear.close(); paint(ear,0xff7775)
                oval(162+side*31-8,55,16,7,0xff8173)
                if happy {
                    curve(at(13,50),at(16,41),at(24,41),at(27,50),ink,3.5)
                } else {
                    oval(162+side*20-5,40,10,14,ink)
                    oval(162+side*20-3,42,3.6,4,0xfffefa)
                }
                oval(162+side*9-11,50,22,happy ? 11 : 18,cream)
                curve(at(0,56),at(0,63),at(8,63),at(10,59),ink,2)
                for y:CGFloat in [58,65] {
                    curve(at(40,y),at(47,y),at(50,y),at(57,y+(y-61)*0.85),0xffe8ba,1.6)
                }
            }
            oval(158.5,52,7,5,ink)
            for x: CGFloat in [117,178] {
                oval(x,72,29,21,cream,ink)
                oval(x+3,74,23,8,orange)
                for i:CGFloat in [10,19] {
                    curve(.init(x:x+i,y:86),.init(x:x+i-1,y:87),.init(x:x+i-1,y:89),.init(x:x+i,y:92),0xcf8457,1.4)
                }
            }
            return true
        }
    }
}
