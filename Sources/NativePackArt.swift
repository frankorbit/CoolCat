import AppKit

/// Sample the same poses as the pack exporters. Both routes still go through
/// VisitPack.frame, so frame rounding, mirroring, caching and gear anchors match.
enum NativePackArt {
    private static let arenaCues = SiameseArena(ArenaPreview.siameseMatch()).cues
    private static let neutral = CatProfile(name: "", breed: "", coat: CatCoatTheme.siamese.rawValue,
                                            eye: EyeColorTheme.siameseBlue.rawValue, petID: nil,
                                            accessory: CatAccessory.none.rawValue)

    static func frame(_ pack: VisitPack, name: String, index: Int) -> CGImage? {
        guard let skin = VectorCatSkin(rawValue: pack.id),
              let g = CGContext(data: nil, width: pack.size, height: pack.height, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.translateBy(x: 0, y: CGFloat(pack.height))
        g.scaleBy(x: 2, y: -2)
        let count = pack.count(name)
        if let skill = pack.skills.first(where: { $0.front == name || $0.back == name }) {
            guard let cue = arenaCues.first(where: { $0.move.rawValue == skill.title }) else { return nil }
            let hit = skill.contact
            let t = index <= hit ? cue.start + (cue.hit - cue.start) * Double(index) / Double(hit)
                : cue.hit + (cue.end - cue.hit) * Double(index - hit) / Double(count - 1 - hit)
            let art = SiameseArenaArt(g: g, m: .init(cue: cue, time: t),
                                      layout: .init(unit: 1, size: ArenaArt.canvas), facing: 1, skin: skin)
            if name == skill.front { art.fighter() } else { art.behind() }
        } else {
            guard let pose = visitor(name, index: index, count: count) else { return nil }
            // Never bake the current user's or a visitor's accessories into a cached frame.
            CatRenderer.drawing(as: neutral) { _ = VectorCatRig.drawWalker(in: g, pose: pose, skin: skin) }
        }
        return g.makeImage()
    }

    static func visitor(_ name: String, index: Int, count: Int) -> CatRenderer.WalkerPose? {
        let loop = ["stand", "walk", "run", "climb"].contains(name)
        let u = CGFloat(index) / CGFloat(loop ? count : count - 1)
        var p = CatRenderer.WalkerPose(pose: .stand, phase: 0, facing: 1, air: 0, time: u * 3.7, blink: false)
        p.poseAge = p.time
        switch name {
        case "stand": p.poseAge += 4
        case "walk":
            p.pose = .walk
            p.phase = u * 2 * .pi * SiameseWalk.strideLength * VectorCatRig.walkerScale / RoamDirector.walkStride
            p.time = u * SiameseWalk.period
        case "run":
            p.pose = .run
            p.phase = u * 2 * .pi * SiameseRun.strideLength * VectorCatRig.walkerScale / RoamDirector.runStride
            p.time = u * SiameseRun.period
        case "sit": p.pose = .sit
        case "crouch": p.pose = .crouch; p.crouchProgress = u
        case "air": p.pose = .air; p.air = u
        case "land": p.pose = .land; p.landProgress = u
        case "climb": p.pose = .climb; p.phase = u * 2 * .pi
        case "peek", "sidePeek":
            p.pose = .peek
            p.peekEdge = name == "peek" ? .bottom : .right
            p.peekReveal = u
            p.time = 0
        case "stalk": p.pose = .stalk
        case "wiggle": p.pose = .wiggle; p.poseAge = 1.6 * u
        case "sign": p.pose = .sign; p.poseAge = 1.5 * u
        case "curl": p.pose = .curl; p.curl = u
        case "pawShake": p.pose = .pawShake; p.shake = u
        case "bodyShake": p.pose = .bodyShake; p.shake = u
        case "tap": p.pose = .knockTap; p.tap = u
        case "kick": p.pose = .kick; p.kickTime = u * RoamDirector.Kick.total
        default:
            guard let trick = RoamDirector.Trick.allCases.first(where: { String(describing: $0) == name }) else { return nil }
            p.trick = (trick, u * trick.duration)
        }
        return p
    }
}
