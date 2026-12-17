import CoreGraphics
import Foundation

/// Bridge the live roaming state to data-only visitor clips. The clock for
/// planted feet is distance travelled, not time spent downloading the pack.
extension VisitPack {
    private typealias Walker = CatRenderer.WalkerPose
    private func sample(_ p: Walker) -> (name: String, progress: CGFloat, loop: Bool, mirror: Bool) {
        let left = p.facing < 0
        if let trick = p.trick {
            return (String(describing: trick.kind), trick.time / trick.kind.duration, false, left)
        }
        let cycles = p.phase / (2 * .pi)
        switch p.pose {
        case .stand: return ("stand", p.time / 3.7, true, left)
        case .walk: return ("walk", cycles * RoamDirector.walkStride / walkStride, true, left)
        case .run: return ("run", cycles * RoamDirector.runStride / runStride, true, left)
        case .sit: return ("sit", p.poseAge / 3.7, false, left)
        case .air: return ("air", p.air, false, left)
        case .crouch: return ("crouch", p.crouchProgress ?? 0.5, false, left)
        case .land: return ("land", p.landProgress ?? 0.5, false, left)
        case .climb: return ("climb", cycles, true, left)
        case .peek:
            return (p.peekEdge == .bottom ? "peek" : "sidePeek", p.peekReveal, false, p.peekEdge == .left)
        case .stalk: return ("stalk", p.poseAge / 3.7, false, left)
        case .wiggle: return ("wiggle", p.poseAge / 1.6, false, left)
        case .sign: return ("sign", p.poseAge / 1.5, false, left)
        case .curl: return ("curl", p.curl, false, left)
        case .pawShake: return ("pawShake", p.shake, false, left)
        case .bodyShake: return ("bodyShake", p.shake, false, left)
        case .knockTap: return ("tap", p.tap, false, left)
        case .kick: return ("kick", p.kickTime / RoamDirector.Kick.total, false, left)
        }
    }

    func drawVisitor(in ctx: CGContext, pose: CatRenderer.WalkerPose) -> Bool {
        let clip = sample(pose)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if pose.sink > 0 {
            ctx.clip(to: CGRect(x: 0, y: 0, width: CatRenderer.walkerCanvas.width, height: CatRenderer.walkerFeet.y))
            ctx.translateBy(x: 0, y: pose.sink * 110)
        }
        guard draw(in: ctx, name: clip.name, progress: clip.progress, loop: clip.loop, mirrored: clip.mirror)
        else { return false }
        if let item = pose.trinket, pose.pose != .peek, pose.pose != .climb {
            let feet = CatRenderer.walkerFeet
            let dx: CGFloat = pose.pose == .sit ? 36 : 46
            ctx.translateBy(x: feet.x + (clip.mirror ? -dx : dx), y: feet.y - 51)
            CatRenderer.drawTrinket(item, in: ctx)
        }
        return true
    }
}

extension VisitPackStore {
    private static let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ai.today.coolcat/visit-packs/v1", isDirectory: true)
    private static let resources = Bundle.main.resourceURL?.appendingPathComponent("VisitPacks")
    static let shared = VisitPackStore(
        remote: CloudVisitClient.website.appendingPathComponent("static/pet-packs/v1"),
        bundled: resources, directory: cacheURL, provider: NativePackArt.frame)
    /// The preview never contacts a public site or joins a remote session.
    static let localPreview = VisitPackStore(remote: nil, bundled: resources, directory: cacheURL, provider: NativePackArt.frame)
}
