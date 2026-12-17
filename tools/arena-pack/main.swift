import AppKit

// Render original choreography in mat coordinates. The opponent, title, score,
// rail and background belong to the receiver; do not bake these into either layer.
let petID = CommandLine.arguments.dropFirst(2).first ?? VectorCatSkin.siamese.rawValue
guard let skin = VectorCatSkin(rawValue: petID) else {
    FileHandle.standardError.write(Data("Unsupported vector skin: \(petID)\n".utf8))
    exit(2)
}
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let match = ArenaPreview.siameseMatch()
let names: [SiameseArena.Move: String] = [
    .dodge: "dodge", .claws: "claws", .moon: "moon", .counter: "counter", .finale: "finale"
]
let layout = ArenaArt.Layout(unit: 1, size: ArenaArt.canvas)
let width = 1200, height = 840
var skills = [[String: Any]]()
for cue in SiameseArena(match).cues {
    let id = names[cue.move]!
    let slot = cue.move == .dodge ? "opening" : (cue.move == .finale ? "finish" : "attack")
    let count = cue.move == .finale ? 75 : (cue.move == .dodge ? 33 : 25)
    let contact = Int((Double(count - 1) * (cue.hit - cue.start) / (cue.end - cue.start)).rounded())
    var spec: [String: Any] = ["id": id, "title": cue.move.rawValue, "slot": slot, "contact": contact,
                               "closeUp": true, "chance": 100, "damageWeight": 100]
    if cue.move == .counter { spec["counter"] = true }
    var anchors = [[Int]]()
    for back in [false, true] {
        if back && (cue.move == .claws || cue.move == .counter) { continue }
        let name = back ? id + "-back" : id
        spec[back ? "back" : "front"] = name
        let dir = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for i in 0..<count {
            try autoreleasepool {
                let t = i <= contact ? cue.start + (cue.hit - cue.start) * Double(i) / Double(contact)
                    : cue.hit + (cue.end - cue.hit) * Double(i - contact) / Double(count - 1 - contact)
                let moment = SiameseArena.Moment(cue: cue, time: t)
                if !back {
                    // Mat-relative landmark positions in tenths of a unit.
                    // Store pitch and scale separately to preserve the joint basis when mirrored.
                    let p = moment.pose, rig = p.rig
                    let points = [rig.head, rig.hip, rig.front.wrist, rig.front.joint].map(p.point)
                    var row = points.flatMap { [Int(($0.x * 10).rounded()), Int(($0.y * 10).rounded())] }
                    row.append(Int((p.scale * rig.size * 1000).rounded()))
                    row.append(Int(((rig.pitch + rig.rotation) * 1000).rounded()))
                    anchors.append(row)
                }
                let g = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                g.translateBy(x: 0, y: CGFloat(height))
                g.scaleBy(x: 2, y: -2)
                let art = SiameseArenaArt(g: g, m: moment, layout: layout, facing: 1, skin: skin)
                if back { art.behind() } else { art.fighter() }
                let image = NSBitmapImageRep(cgImage: g.makeImage()!)
                let data = image.representation(using: .png, properties: [:])!
                try data.write(to: dir.appendingPathComponent(String(format: "%03d.png", i)))
            }
        }
    }
    spec["anchors"] = anchors
    skills.append(spec)
}
try JSONSerialization.data(withJSONObject: skills, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("skills.json"))
