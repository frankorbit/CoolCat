// Regenerate the two 3x assets directly from the shipping Mac vector drawings.
// swiftc Sources/ArcadeCard.swift tools/windows-pack/lottery-art.swift -o /tmp/cc-ticket-art && /tmp/cc-ticket-art
import AppKit
@main struct ExportLotteryArt {
    static func main() throws {
        for (name, art) in [("kitten",CardArt.kitten), ("happy",CardArt.happy)] {
            let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:972,pixelsHigh:300,
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            rep.size = art.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
            art.draw(in:NSRect(origin:.zero,size:art.size))
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"windows/src/lottery/\(name).png"))
        }
    }
}
