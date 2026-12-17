import AppKit

// Offline export. The sender is the only part which needs the original Swift artwork.
// No letters, names, signs, visit effects or personal preferences are baked into frames.
typealias Pose = CatRenderer.WalkerPose
let petID = CommandLine.arguments.dropFirst(2).first ?? VectorCatSkin.siamese.rawValue
guard let skin = VectorCatSkin(rawValue: petID) else {
    FileHandle.standardError.write(Data("Unsupported vector skin: \(petID)\n".utf8))
    exit(2)
}
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let size = 380
func export(_ action: String, _ count: Int, _ kind: RoamPose, loop: Bool = false,
            _ configure: (inout Pose, CGFloat) -> Void = { _, _ in }) throws {
    let dir = root.appendingPathComponent(action)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for i in 0..<count {
        try autoreleasepool {
            let u = CGFloat(i) / CGFloat(loop ? count : count - 1)
            var p = Pose(pose: kind, phase: 0, facing: 1, air: 0, time: u * 3.7, blink: false)
            p.poseAge = u * 3.7
            configure(&p, u)
            let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.translateBy(x: 0, y: CGFloat(size))
            context.scaleBy(x: CGFloat(size) / 190, y: -CGFloat(size) / 190)
            VectorCatRig.drawWalker(in: context, pose: p, skin: skin)
            let image = NSBitmapImageRep(cgImage: context.makeImage()!)
            let data = image.representation(using: .png, properties: [:])!
            try data.write(to: dir.appendingPathComponent(String(format: "%03d.png", i)))
        }
    }
}
try export("stand", 36, .stand, loop: true) { p,u in p.poseAge = 4 + u * 3.7 }
try export("walk", 32, .walk, loop: true) { p,u in
    p.phase = u * 2 * .pi * SiameseWalk.strideLength * SiamesePet.walkerScale / RoamDirector.walkStride
    p.time = u * SiameseWalk.period
}
try export("run", 24, .run, loop: true) { p,u in
    p.phase = u * 2 * .pi * SiameseRun.strideLength * SiamesePet.walkerScale / RoamDirector.runStride
    p.time = u * SiameseRun.period
}
try export("sit", 42, .sit)
try export("crouch", 9, .crouch) { $0.crouchProgress = $1 }
try export("air", 18, .air) { $0.air = $1 }
try export("land", 9, .land) { $0.landProgress = $1 }
try export("climb", 32, .climb, loop: true) { $0.phase = $1 * 2 * .pi }
for (name,edge) in [("peek", RoamEdge.bottom), ("sidePeek", .right)] {
    try export(name, 16, .peek) { p,u in p.peekEdge = edge; p.peekReveal = u; p.time = 0 }
}
try export("stalk", 32, .stalk)
try export("wiggle", 24, .wiggle) { $0.poseAge = 1.6 * $1 }
try export("sign", 16, .sign) { $0.poseAge = 1.5 * $1 }
try export("curl", 24, .curl) { $0.curl = $1 }
try export("pawShake", 24, .pawShake) { $0.shake = $1 }
try export("bodyShake", 24, .bodyShake) { $0.shake = $1 }
try export("tap", 16, .knockTap) { $0.tap = $1 }
try export("kick", 24, .kick) { $0.kickTime = $1 * RoamDirector.Kick.total }
for trick in RoamDirector.Trick.allCases {
    try export(String(describing: trick), 42, .stand) { $0.trick = (trick, $1 * trick.duration) }
}
