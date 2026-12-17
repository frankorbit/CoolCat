// Offline only. swift tools/arena-titles/main.swift MaShanZheng-Regular.ttf Resources/ArenaTitles
// Ma Shan Zheng (OFL) https://github.com/google/fonts/tree/main/ofl/mashanzheng
import AppKit
import CoreText

let file = URL(fileURLWithPath: CommandLine.arguments[1])
let out = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let font = CTFontCreateWithGraphicsFont(CGFont(CGDataProvider(url: file as CFURL)!)!, 180, nil, nil)
let names = ["凌波微步","影分身","如来神掌","金刚不坏","大威天龙","灵巧闪避","幻影连爪","月牙突袭","极限反击","星夜狂舞"]
let space = CGColorSpaceCreateDeviceRGB()
func color(_ rgb: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(rgb >> 16)/255, green: CGFloat(rgb >> 8 & 255)/255,
            blue: CGFloat(rgb & 255)/255, alpha: a)
}
for (index, name) in names.enumerated() {
    let g = CGContext(data: nil, width: 800, height: 220, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var seed = UInt64(215 + index)
    func random() -> CGFloat {
        seed = seed &* 6364136223846793005 &+ 1
        return CGFloat(seed >> 48)/65536
    }
    let count = name.utf16.count
    let span = CGFloat(count) * 164
    let left = 400 - span/2
    // Tapered dry brush with stray bristles at each edge.
    for _ in 0..<75 {
        let x = left - random()*53
        let y = 22 + random()*110
        let w = span + random()*94
        let h = random()*15
        g.setFillColor(color(0x130b09, 0.2 + random()*0.28))
        g.move(to: CGPoint(x: x, y: y))
        g.addQuadCurve(to: CGPoint(x: x+w, y: y+52), control: CGPoint(x: 400, y: y+38+h))
        g.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: 410, y: y+6-h))
        g.fillPath()
    }
    for _ in 0..<12 {
        let x = left + 5 + random()*100
        let w = span*0.7 + random()*90
        g.setFillColor(color(0xffb321,0.56))
        g.move(to: CGPoint(x:x, y:random()*15))
        g.addQuadCurve(to: CGPoint(x:x+w,y:32+random()*14),control: CGPoint(x:380,y:49))
        g.addQuadCurve(to: CGPoint(x:x,y:9),control: CGPoint(x:380,y:42))
        g.fillPath()
    }
    let letters = CGMutablePath()
    for (i, code) in name.utf16.enumerated() {
        var ch = code, glyph: CGGlyph = 0
        precondition(CTFontGetGlyphsForCharacters(font,&ch,&glyph,1))
        let path = CTFontCreatePathForGlyph(font,glyph,nil)!
        let b = path.boundingBoxOfPath
        let height: CGFloat = i == 0 ? 178 : i == count-1 ? 170 : 152
        var t = CGAffineTransform(translationX: left+82+164*CGFloat(i), y: 104+CGFloat(i)*5)
        t = t.rotated(by: [0.08,-0.035,0.065,0.08][i])
        t = t.concatenating(CGAffineTransform(a: 1,b: 0,c: 0.17,d: 1,tx: 0,ty: 0))
        t = t.scaledBy(x: min(181/b.width,height/b.height*1.1), y: height/b.height)
        letters.addPath(path,transform:t.translatedBy(x:-b.midX,y:-b.midY))
    }
    g.setLineJoin(.round)
    for (width,col,dy) in [(14,0x100805,-5),(9,0x522306,0),(4,0xfff1a3,0)] {
        g.saveGState()
        g.translateBy(x:0,y:CGFloat(dy))
        g.setStrokeColor(color(col))
        g.setLineWidth(CGFloat(width))
        g.addPath(letters)
        g.strokePath()
        g.restoreGState()
    }
    g.saveGState()
    g.addPath(letters)
    g.clip()
    let palette = [0xd67403,0xffc635,0xffec8b,0xffb31a,0xffed94,0xfffadd].map { color($0) }
    let gradient = CGGradient(colorsSpace:space, colors:palette as CFArray, locations:nil)!
    g.drawLinearGradient(gradient,start:CGPoint(x:394,y:14),end:CGPoint(x:406,y:201),
                         options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    for _ in 0..<5200 {
        g.setFillColor(color(random()>0.4 ? 0xfff7bc : 0x874308,random()*0.48))
        g.fillEllipse(in:CGRect(x:random()*800,y:random()*220,width:random()*4,height:random()*3))
    }
    g.restoreGState()
    for _ in 0..<96 {
        let offset = random()*64
        let x = random()>0.5 ? left+span+offset : left-offset
        let r = 1+random()*4
        g.setFillColor(color(0xffcc49,0.38+random()*0.62))
        g.fillEllipse(in:CGRect(x:x,y:24+random()*164,width:r,height:r))
    }
    let png = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".png")
    defer { try? FileManager.default.removeItem(at:png) }
    try NSBitmapImageRep(cgImage:g.makeImage()!).representation(using:.png,properties:[:])!.write(to:png)
    let encoder = Process()
    encoder.executableURL = URL(fileURLWithPath:"/usr/bin/env")
    encoder.arguments = ["cwebp","-quiet","-q","92",png.path,"-o",out.appendingPathComponent("\(index).webp").path]
    try encoder.run()
    encoder.waitUntilExit()
    precondition(encoder.terminationStatus == 0)
}
