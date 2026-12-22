import AppKit
import ArcadeArt

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
let dst = URL(fileURLWithPath: CommandLine.arguments[1])
let bounds = NSRect(x:0,y:0,width:Int(CCWatchWidth),height:Int(CCWatchHeight))
let window = NSWindow(contentRect:bounds, styleMask:.borderless, backing:.buffered, defer:false)
let view = ArcadeView(frame:bounds)
window.contentView = view
window.setFrameOrigin(NSPoint(x:-3200,y:-3200))
window.orderFrontRegardless()
precondition(PaperArt.asset("arena-night") != nil)
func capture(_ card:CCWatchCard, _ name:String) {
    autoreleasepool {
        view.watch = ("example","栗子","小满",card)
        view.needsDisplay = true
        view.displayIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in:bounds)!
        view.cacheDisplay(in:bounds,to:rep)
        try! rep.representation(using:.png,properties:[:])!.write(to:dst.appendingPathComponent(name+".png"))
    }
}
var card=CCWatchCard()
card.watchDraw=1
card.watchFish = -1
card.odds=5000
card.seconds=16
card.fish=20
card.amount=1
card.hasSupport=1
card.redFans=2
card.blueFans=1
card.redFish=3
card.blueFish=2
card.paw=2
for i in 0..<60 {
    card.frame=ccWatchFrame(Double(i)/30,1)
    if i==24 { card.watching=1; card.seconds=0 }
    capture(card,String(format:"frame-%03d",i))
}
for bonus in 0...2 {
    card.winner=1
    card.watchFish=Int32(bonus)
    card.stake=bonus==1 ? 2 : 0
    card.side=1
    card.reward=card.stake>0 ? 2 : 0
    card.frame=0
    card.fish=20+Int32(bonus)-card.stake
    for i in 0...90 {
        card.resultFrame=Int32(i)
        capture(card, String(format:"case-%d-%03d",bonus,i))
    }
}
window.orderOut(nil)
print("PASS · 333 native frames, free seat, lost bet, zero, one and two fish")
