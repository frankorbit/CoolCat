import AppKit

// The original WebP is lossy. Compare premultiplied pixels in the same color
// space, visible area and alpha. Compare timing, contacts and joints exactly.
let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let slim = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let pixels = CGColorSpace(name: CGColorSpace.sRGB)!
func raster(_ image: CGImage) -> CGContext {
    let g = CGContext(data:nil, width:image.width, height:image.height, bitsPerComponent:8, bytesPerRow:image.width*4,
                      space:pixels, bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.draw(image, in: CGRect(x:0,y:0,width:image.width,height:image.height))
    return g
}

@_silgen_name("compare_rgba")
func compare(_ a: UnsafeMutableRawPointer, _ b: UnsafeMutableRawPointer, _ count: Int,
             _ alpha: UnsafeMutablePointer<Double>) -> Double

var total = 0
for kind in [VisitPack.Kind.visitor, .arena] {
    let folder = kind == .visitor ? "VisitPacks" : "ArenaPacks"
    let full = resources.appendingPathComponent(folder)
    let local = slim.appendingPathComponent(folder)
    let index = try Data(contentsOf: full.appendingPathComponent("index.json"))
    let bundledIndex = try Data(contentsOf: local.appendingPathComponent("index.json"))
    precondition(index == bundledIndex)
    let catalog = try JSONDecoder().decode([String: VisitPack.Entry].self,from:index)
    for id in ["siamese-v2", "calico-v2"] {
        let entry = catalog[id]!
        let source = try Data(contentsOf: full.appendingPathComponent(entry.sha256+".ccpack"))
        let original = VisitPack(id:id,entry:entry,data:source,kind:kind)!
        let preserved = kind == .visitor && id == "siamese-v2"
        if preserved {
            let file = try Data(contentsOf: local.appendingPathComponent(entry.sha256+".ccpack"))
            precondition(file == source)
        } else {
            let header = try Data(contentsOf: local.appendingPathComponent(entry.sha256+".native"))
            precondition(VisitPack(id:id,entry:entry,data:header,kind:kind) == nil)
            precondition(source.starts(with: header))
        }
        let store = VisitPackStore(remote:nil, bundled:local, directory:slim.appendingPathComponent("empty"),
                                   kind:kind, provider:NativePackArt.frame)
        var loaded: VisitPack?
        store.load(id:id) { loaded = $0 }
        let deadline = Date().addingTimeInterval(5)
        while loaded == nil && Date() < deadline { RunLoop.current.run(until:Date().addingTimeInterval(0.01)) }
        let current = loaded!
        precondition(original.skills == current.skills && original.names == current.names && current.entry == original.entry)
        precondition(original.walkStride == current.walkStride && original.runStride == current.runStride)
        for name in original.names {
            let n = original.count(name)
            precondition(n == current.count(name))
            var maxRGB = 0.0, maxAlpha = 0.0, elapsed = 0.0
            for i in 0..<n {
                autoreleasepool {
                    let u = CGFloat(i)/CGFloat(n-1)
                    let a = original.frame(name, progress:u, loop:false)!
                    let start = CFAbsoluteTimeGetCurrent()
                    let b = current.frame(name, progress:u, loop:false)!
                    elapsed += CFAbsoluteTimeGetCurrent()-start
                    precondition(a.width == b.width && a.height == b.height)
                    let x = raster(a), y = raster(b)
                    var alpha = 0.0
                    let rgb = compare(x.data!,y.data!,a.width*a.height,&alpha)
                    withExtendedLifetime((x,y)) {}
                    maxRGB = max(maxRGB,rgb)
                    maxAlpha = max(maxAlpha,alpha)
                    // Lossy WebP introduces small color and edge errors even for identical poses.
                    precondition(alpha < 0.015 && rgb < 0.04, "Frame mismatch: \(id) \(name) \(i)")
                    if preserved { precondition(alpha == 0 && rgb == 0) }
                }
            }
            print(id,name,n,maxAlpha,maxRGB,elapsed*1000/Double(n))
            fflush(stdout)
            total += n
        }
    }
}
precondition(total == 1888)
print("Frames checked", total)

// A fully packaged receiver and a compact host must agree on both the wire
// hashes and the strike clock. Check the other direction as well.
func offlineLibrary(_ base: URL, id: String) -> ArenaLibrary {
    let store = VisitPackStore(remote:nil, bundled:base.appendingPathComponent("ArenaPacks"),
                               directory:slim.appendingPathComponent("empty"), kind:.arena,
                               provider:NativePackArt.frame)
    let library = ArenaLibrary(store:store)
    var ready = false
    library.load(id) { ready = $0 != nil }
    let limit = Date().addingTimeInterval(12)
    while !ready && Date() < limit { RunLoop.current.run(until:Date().addingTimeInterval(0.01)) }
    precondition(ready)
    return library
}
for id in ["siamese-v2","calico-v2"] {
    let old = offlineLibrary(resources, id:id)
    let new = offlineLibrary(slim, id:id)
    var match = ArenaPreview.siameseMatch()
    match.localCard?.petID = id
    let plan = ArenaPlayback(host:match,library:old).plan
    let compact = ArenaPlayback(host:match,library:new).plan
    precondition(plan == compact && plan.resources.map(\.pet) == [id])
    precondition(plan.casts.map(\.id) == ["dodge","claws","moon","counter","finale"])
    let fullReceiver = ArenaPlayback(receiving:compact,library:old)
    let slimReceiver = ArenaPlayback(receiving:plan,library:new)
    precondition(fullReceiver.resolve(match,time:0) && slimReceiver.resolve(match,time:0))
    print("PASS", id, "full and compact peer plans, both directions", plan.casts.map(\.hitMS))
}
