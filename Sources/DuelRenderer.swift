import CoreGraphics
import Foundation
import ImageIO
import Metal

/// One offscreen rig per active group of arenas. The UI draws serially.
/// Keep GPU allocations out of idle desktop sessions.
final class DuelRenderer {
    private static weak var cached: DuelRenderer?
    static func acquire() -> DuelRenderer? {
        if let cached { return cached }
        guard let root = Bundle.main.resourceURL,
            let renderer = try? DuelRenderer(root.appendingPathComponent("Duel"))
        else { return nil }
        cached = renderer
        return renderer
    }

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline, lights: MTLRenderPipelineState
    private let ref, stage, canvas, wakes, stencils: MTLTexture
    private let vb, ib: MTLBuffer
    private let count: Int
    private let W = 1672, H = 941, stride4 = 6688
    private let departures: [Float] = [362, 386, 424, 451]

    private init?(_ base: URL) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        let W = self.W
        let H = self.H
        let stride4 = self.stride4
        func load(_ name: String) -> MTLTexture? {
            guard let source = CGImageSourceCreateWithURL(base.appendingPathComponent(name) as CFURL, nil),
                let im = CGImageSourceCreateImageAtIndex(source, 0, nil), im.width == W, im.height == H,
                let c = CGContext(
                    data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: stride4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                let tex = device.makeTexture(
                    descriptor: .texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false))
            else { return nil }
            c.draw(im, in: CGRect(x: 0, y: 0, width: W, height: H))
            tex.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: stride4)
            return tex
        }
        guard let ref = load("Reference.png"), let stage = load("Stage.png") else { return nil }
        self.ref = ref
        self.stage = stage
        let md = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: W, height: H, mipmapped: false)
        md.textureType = .type2DArray
        md.arrayLength = 15
        guard let mask = device.makeTexture(descriptor: md) else { return nil }
        stencils = mask
        var verts = [SIMD4<Float>]()
        var tris = [UInt32]()
        func patch(_ id: Int, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ step: Int) {
            let nx = (w + step - 1) / step
            let ny = (h + step - 1) / step
            let offset = verts.count
            for j in 0...ny {
                for i in 0...nx {
                    verts.append(
                        SIMD4(Float(x) + Float(i * w) / Float(nx), Float(y) + Float(j * h) / Float(ny), Float(id), 0))
                    if i < nx && j < ny {
                        let v = UInt32(offset + j * (nx + 1) + i)
                        let b = v + UInt32(nx + 1)
                        tris.append(contentsOf: [v, v + 1, b, b, v + 1, b + 1])
                    }
                }
            }
        }
        patch(0, 0, 0, W, H, W)
        for p in Patch.all {
            guard
                let c = CGContext(
                    data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
            else { return nil }
            c.translateBy(x: 0, y: CGFloat(H))
            c.scaleBy(x: 1, y: -1)
            c.setFillColor(gray: 1, alpha: 1)
            p.trace(c)
            stencils.replace(
                region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, slice: p.id == 18 ? 14 : p.id - 1,
                withBytes: c.data!, bytesPerRow: W, bytesPerImage: W * H)
            if p.id <= 10 || p.id == 18 { patch(p.id, p.x, p.y, p.w, p.h, 2) }
        }
        // Three whisker ribbons with tapered edges in front of the face.
        for i in 0..<3 { patch(15 + i, 0, 0, 120, 6, 1) }
        patch(19, 247, 261, 752, 470, 752)
        guard let vb = device.makeBuffer(bytes: verts, length: verts.count * 16),
            let ib = device.makeBuffer(bytes: tris, length: tris.count * 4)
        else { return nil }
        self.vb = vb
        self.ib = ib
        count = tris.count
        let library = try device.makeLibrary(
            source: String(contentsOf: base.appendingPathComponent("Jab.metal"), encoding: .utf8), options: nil)
        let pipe = MTLRenderPipelineDescriptor()
        pipe.vertexFunction = library.makeFunction(name: "pose")
        pipe.fragmentFunction = library.makeFunction(name: "paint")
        let fmt = pipe.colorAttachments[0]!
        fmt.pixelFormat = .rgba8Unorm
        fmt.isBlendingEnabled = true
        fmt.sourceRGBBlendFactor = .sourceAlpha
        fmt.destinationRGBBlendFactor = .oneMinusSourceAlpha
        fmt.sourceAlphaBlendFactor = .one
        fmt.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: pipe)
        pipe.vertexFunction = library.makeFunction(name: "fx")
        pipe.fragmentFunction = library.makeFunction(name: "emission")
        fmt.sourceRGBBlendFactor = .one
        fmt.destinationRGBBlendFactor = .oneMinusSourceAlpha
        lights = try device.makeRenderPipelineState(descriptor: pipe)
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false)
        desc.usage = .renderTarget
        desc.storageMode = .shared
        guard let target = device.makeTexture(descriptor: desc) else { return nil }
        canvas = target
        let wd = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false)
        wd.textureType = .type2DArray
        wd.arrayLength = departures.count + 2
        guard let layers = device.makeTexture(descriptor: wd) else { return nil }
        wakes = layers

        for (i, f) in departures.enumerated() {
            guard render(Jab.score(Double(f) / 60), slice: i) else { return nil }
        }
    }

    func image(_ pose: [Jab.V], mirrored: Bool) -> CGImage? {
        guard render(pose, mirrored: mirrored) else { return nil }
        var data = Data(count: stride4 * H)
        data.withUnsafeMutableBytes {
            canvas.getBytes($0.baseAddress!, bytesPerRow: stride4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
        }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func render(_ pose: [Jab.V], mirrored: Bool = false, slice: Int? = nil) -> Bool {
        var k = pose
        let t = Double(k[10].x) / 60
        let waterOn = slice == nil
        k[10].w = waterOn ? 0 : 2
        var wake = SIMD4<Float>.zero
        if waterOn {
            let f = k[10].x
            for (j, a) in departures.enumerated() {
                let b: [Float] = [386, 413, 451, 478]
                if f > a && f < b[j] {
                    let phase = (f - a) / (b[j] - a)
                    let gain = Jab.smooth(0, 0.31, phase) * (1 - Jab.smooth(0.48, 1, phase))
                    wake = SIMD4(Float(j), phase, gain * (j == 3 ? 0.66 : 1), j % 2 == 0 ? 1 : -1)
                }
            }
        }
        k[39] = wake
        if !waterOn {
            k[37] = .zero
            k[18] = SIMD4<Float>(1, 0, 0, 0)
            k[34].x = 0
            k[34].y = 0
            k[35] = .zero
        }
        // Each double runs a separate articulated windup, flight and follow-through.
        // Re-render its silhouette on each frame so joints never leave interior seams.
        k.append(.zero)
        k.append(.zero)
        if !waterOn {
            k[40].y = 0
            k[40].z = 0
            k[41].x = -1
        }
        if waterOn && k[10].x > 480 && k[10].x < 548 {
            let f = k[40].x
            let path = Jab.Vault(f: f)
            for i in 0..<2 {
                let high = i == 0
                let progress = high ? path.g(482, 498, 514, 525) : path.g(488, 505, 526, 537)
                if progress <= 0 { continue }
                let poseTime = high ? 540 + (f - 514) * 0.68 : 540 + (f - 526) * 0.64
                let time = Double(poseTime + 3 + min(5, max(0, poseTime - 540) * 2)) / 60
                let pose = Jab.score(time)
                guard render(pose, slice: 4 + i) else { return false }
                let x =
                    high
                    ? path.curve((482, 639, 0), (499, 636, 4), (514, 890, 15), (524, 970, 0))
                    : path.curve((488, 637, 0), (511, 669, 7), (526, 929, 17), (537, 1002, 2))
                let y =
                    high
                    ? path.curve((482, 596, 0), (501, 309, 0), (514, 474, 11), (524, 532, 0))
                    : path.curve((488, 593, 0), (506, 655, 0), (518, 642, -3), (526, 614, -13), (538, 446, 0))
                let scale: Float = high ? 0.69 : 0.68
                let z = pose[7]
                k[41 + i] = SIMD4(
                    x - scale * (650 + z.x + 62 * cos(z.z)), y - scale * (677 - z.y + 62 * sin(z.z)), scale, progress)
            }
        }
        k.append(SIMD4(mirrored ? 1 : 0, 0, 0, 0))
        guard let cmd = queue.makeCommandBuffer() else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = canvas
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return false }
        enc.setRenderPipelineState(pipeline)
        enc.setVertexBuffer(vb, offset: 0, index: 0)
        k.withUnsafeBytes { b in
            enc.setVertexBytes(b.baseAddress!, length: b.count, index: 1)
            enc.setFragmentBytes(b.baseAddress!, length: b.count, index: 1)
        }
        enc.setFragmentTexture(ref, index: 0)
        enc.setFragmentTexture(stage, index: 1)
        enc.setFragmentTexture(stencils, index: 2)
        enc.setFragmentTexture(wakes, index: 3)
        let f = k[10].x
        let echoes =
            Jab.smooth(217, 225, f) * (1 - Jab.smooth(230, 239, f)) + 0.54 * Jab.smooth(239, 245, f)
            * (1 - Jab.smooth(247, 253, f))
        let energy = echoes + 0.74 * Jab.Vault(f: f).g(281, 295, 301, 310)
        let motion = Jab.Finale(f)
        let path = motion.f
        let smears =
            motion.g(596, 603, 606, 612) + motion.g(618, 623, 626, 632) + motion.g(639, 646, 650, 660)
            + motion.g(822, 829, 836, 847) + motion.g(992, 1002, 1015, 1026) + motion.g(1035, 1040, 1060, 1071)
        let echo = energy + smears > 0 && waterOn
        if waterOn && f >= 357 && path <= 1255 {
            // Radiance on the mat and streaks from the far paws stay behind
            // the fighters. Spray and the passing claws are drawn over them.
            enc.drawIndexedPrimitives(
                type: .triangle, indexCount: 6, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 0)
            var water = Effects()
            water.water(k, behind: true)
            if path > 474 { water.finishing(k, true) }
            if !water.points.isEmpty, let buf = device.makeBuffer(bytes: water.points, length: water.points.count * 16)
            {
                enc.setRenderPipelineState(lights)
                enc.setVertexBuffer(buf, offset: 0, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: water.points.count / 2)
                enc.setRenderPipelineState(pipeline)
                enc.setVertexBuffer(vb, offset: 0, index: 0)
            }
            if smears > 0 {
                for lag in [8, 5, 3] {
                    var past = Jab.score(t - Double(lag) / 60)
                    past[18] = k[18]
                    past[34].w = smears * (0.254 - Float(lag) * 0.023)
                    past.withUnsafeBytes { b in
                        enc.setVertexBytes(b.baseAddress!, length: b.count, index: 1)
                        enc.setFragmentBytes(b.baseAddress!, length: b.count, index: 1)
                    }
                    enc.drawIndexedPrimitives(
                        type: .triangle, indexCount: count - 6, indexType: .uint32, indexBuffer: ib,
                        indexBufferOffset: 24)
                }
                k.withUnsafeBytes { b in
                    enc.setVertexBytes(b.baseAddress!, length: b.count, index: 1)
                    enc.setFragmentBytes(b.baseAddress!, length: b.count, index: 1)
                }
            }
            enc.drawIndexedPrimitives(
                type: .triangle, indexCount: count - 6, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 24)
        } else if echo {
            enc.drawIndexedPrimitives(
                type: .triangle, indexCount: 6, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 0)
            for lag in [7, 4, 2, 0] {
                var past = Jab.score(t - Double(lag) / 60)
                past[18] = k[18]
                past[34].w = lag == 0 ? 0 : (energy + smears * 0.78) * (0.29 - Float(lag) * 0.028)
                past.withUnsafeBytes { p in
                    enc.setVertexBytes(p.baseAddress!, length: p.count, index: 1)
                    enc.setFragmentBytes(p.baseAddress!, length: p.count, index: 1)
                }
                enc.drawIndexedPrimitives(
                    type: .triangle, indexCount: count - 6, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 24)
            }
        } else {
            enc.drawIndexedPrimitives(
                type: .triangle, indexCount: count, indexType: .uint32, indexBuffer: ib, indexBufferOffset: 0)
        }
        if waterOn {
            var fx = Effects()
            fx.make(k)
            if !fx.points.isEmpty, let buf = device.makeBuffer(bytes: fx.points, length: fx.points.count * 16) {
                enc.setRenderPipelineState(lights)
                enc.setVertexBuffer(buf, offset: 0, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: fx.points.count / 2)
            }
        }
        enc.endEncoding()
        if let slice {
            guard let copy = cmd.makeBlitCommandEncoder() else { return false }
            copy.copy(
                from: canvas, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(),
                sourceSize: MTLSize(width: W, height: H, depth: 1), to: wakes,
                destinationSlice: slice, destinationLevel: 0, destinationOrigin: MTLOrigin())
            copy.endEncoding()
        }
        cmd.commit()
        cmd.waitUntilCompleted()
        return cmd.status == .completed
    }
}
