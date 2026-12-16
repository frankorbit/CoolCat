// A receiver built without any CatRenderer, Siamese, PetSpec or application sources.
import AppKit
let args = CommandLine.arguments
let directory = URL(fileURLWithPath: args[1], isDirectory: true)
let remote = args[2] == "-" ? nil : URL(string: args[2])
let mode = args[3]
let store = VisitPackStore(remote: remote, bundled: nil, directory: directory)
let id = "siamese-v2"
var delivered = [VisitPack?]()
func waitFor(_ predicate: () -> Bool, timeout: Double = 12) {
    let end = Date().addingTimeInterval(timeout)
    while !predicate() && Date() < end {
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
    }
    precondition(predicate(), "Timeout in " + mode)
}
func render(_ pack: VisitPack, _ name: String, _ u: CGFloat, _ mirror: Bool = false) -> CGImage {
    let g = CGContext(data: nil, width: 380, height: 380, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.translateBy(x: 0, y: 380)
    g.scaleBy(x: 2, y: -2)
    precondition(pack.draw(in: g, name: name, progress: u, loop: false, mirrored: mirror))
    return g.makeImage()!
}
func write(_ image: CGImage, _ path: String) throws {
    let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: path))
}
func pixels(_ image: CGImage) -> Data { image.dataProvider!.data! as Data }
if mode == "invalid" {
    for key in ["../cat", "file:///x", "x.y", "", String(repeating: "x", count: 49)] {
        store.load(id: key) { delivered.append($0) }
    }
    waitFor { delivered.count == 5 }
    precondition(delivered.allSatisfy { $0 == nil })
} else {
    store.load(id: id) { delivered.append($0) }
    if mode == "cold" { store.load(id: id) { delivered.append($0) } }
    waitFor { delivered.count >= (mode == "cold" || mode == "upgrade" ? 2 : 1) }
    switch mode {
    case "miss":
        precondition(delivered[0] == nil)
    case "cold":
        let pack = delivered[0]!
        precondition(pack === delivered[1] && pack.entry.revision == 1)
        let clips = pack.names
        precondition(clips.count == 23 && pack.frame("unknown", progress: 0, loop: true) == nil)
        var total = 0
        for clip in clips {
            let count = pack.count(clip)
            let a = render(pack, clip, 0.25)
            let b = render(pack, clip, 0.65)
            precondition(pixels(a) != pixels(b), "static clip " + clip)
            precondition(pixels(a) != pixels(render(pack, clip, 0.25, true)), "mirror " + clip)
            for i in 0..<count {
                autoreleasepool {
                    let frame = render(pack, clip, CGFloat(i) / CGFloat(count - 1))
                    let bytes = pixels(frame)
                    precondition(bytes[3] == 0 && bytes.contains(where: { $0 != 0 }), "empty or opaque " + clip)
                    total += 1
                }
            }
            if args.count > 4 { try write(b, args[4] + "/" + clip + ".png") }
        }
        if args.count > 4 {
            let sequence = ["walk","run","air","sit","climb","wave","curl"]
            for (index,name) in sequence.enumerated() {
                for i in 0..<48 {
                    try autoreleasepool {
                        let u = CGFloat(i) / 47
                        let time = name == "run" ? (u * 3).truncatingRemainder(dividingBy: 1)
                            : name == "walk" ? (u * 2).truncatingRemainder(dividingBy: 1) : u
                        try write(render(pack, name, time), args[4] + String(format: "/preview-%03d.png", index*48+i))
                    }
                }
            }
        }
        print("validated", clips.count, "animated clips,", total, "transparent frames")
    case "upgrade":
        precondition(delivered.compactMap { $0?.entry.revision } == [1,2])
    case "stale":
        precondition(delivered[0]?.entry.revision == 2)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        precondition(delivered.count == 1)
    default:
        precondition(delivered[0]?.entry.revision == Int(mode))
    }
}
print("PASS", mode)
