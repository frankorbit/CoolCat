import AppKit
import ImageIO

/// 原画的坐标从左上角开始。头、躯干、尾巴分别绑定，四肢独立求解。
struct BreedArt {
    struct Guide: Decodable {
        let frame: [CGFloat]
        let eyes: [CGFloat]
        let jaw: [CGFloat]
        let tail: [CGFloat]
        let legs: [CGFloat]
        let feet: [CGFloat]
        let seat: [CGFloat]
        let drop: CGFloat

        var valid: Bool {
            frame.count == 4 && eyes.count == 4 && jaw.count >= 6 && tail.count >= 6 &&
                jaw.count.isMultiple(of: 2) && tail.count.isMultiple(of: 2) && legs.count == 11 && feet.count == 4
        }
    }

    let seated: BreedSeat
    let guide: Guide
    let image: CGImage
    let box: CGRect
    let headMask: CGPath
    let tailMask: CGPath
    let rumpColor: NSColor
    let baseColor: NSColor
    let bellyColor: NSColor
    let frontColor: NSColor
    let hindColor: NSColor
    let lidColors: [NSColor]
    let ground: CGFloat
    let center: CGFloat
    let eyeLine: CGPoint
    let eyeSize: CGFloat

    private static let library: [String: BreedArt] = {
        guard let root = PetLibrary.builtInDirectoryURL?.deletingLastPathComponent() else { return [:] }
        let source = root.appendingPathComponent("characters/breed-art.png")
        let sitting = root.appendingPathComponent("characters/breed-seated.png")
        let manifest = root.appendingPathComponent("rigs/breeds.json")
        do {
            let guides = try JSONDecoder().decode([String: Guide].self, from: Data(contentsOf: manifest))
            guard let reader = CGImageSourceCreateWithURL(source as CFURL, nil),
                  let atlas = CGImageSourceCreateImageAtIndex(reader, 0, nil),
                  let seatReader = CGImageSourceCreateWithURL(sitting as CFURL, nil),
                  let front = CGImageSourceCreateImageAtIndex(seatReader, 0, nil),
                  front.width == 1774, front.height == 887,
                  atlas.width == 1774, atlas.height == 887
            else {
                NSLog("无法读取品种原画，沿用矢量外观")
                return [:]
            }
            var library: [String: BreedArt] = [:]
            for (key, guide) in guides {
                guard let breed = CatBreed(rawValue: key),
                      let art = BreedArt(guide: guide, atlas: atlas, front: front, breed: breed)
                else {
                    NSLog("无效的品种骨点，沿用矢量外观 %@", key)
                    continue
                }
                library[key] = art
            }
            return library
        } catch {
            NSLog("无法读取猫咪骨点，沿用矢量外观 %@", error.localizedDescription)
            return [:]
        }
    }()

    static func load(_ id: String) -> BreedArt? {
        library[id]
    }

    private init?(guide: Guide, atlas: CGImage, front: CGImage, breed: CatBreed) {
        guard guide.valid else { return nil }
        let bounds = guide.frame
        let rect = CGRect(x: bounds[0], y: bounds[1], width: bounds[2] - bounds[0], height: bounds[3] - bounds[1])
        guard let crop = atlas.cropping(to: rect), let texture = Self.texture(crop, breed: breed) else { return nil }
        let point = breed.isPoint
        guard let seat = BreedSeat(guide.seat, atlas: front, drop: guide.drop, point: point) else { return nil }
        seated = seat
        self.guide = guide
        image = texture
        box = rect
        let eyes = guide.eyes
        eyeLine = CGPoint(x: (eyes[0] + eyes[2]) / 2 - 10, y: (eyes[1] + eyes[3]) / 2)
        eyeSize = (eyes[2] - eyes[0]) * 0.29
        let legs = guide.legs
        center = (legs[0] + legs[6]) / 2
        ground = bounds[3]
        let pixels = NSBitmapImageRep(cgImage: crop)
        func sample(_ posX: CGFloat, _ posY: CGFloat) -> NSColor {
            pixels.colorAt(x: Int(posX - rect.minX), y: Int(posY - rect.minY))?.usingColorSpace(.sRGB) ?? .gray
        }
        // 从同一张侧身原画取臀侧底色，尾根和背部共享毛色。
        rumpColor = sample(legs[0] + 24, legs[1] - 16)
        baseColor = sample(center, legs[8] - 27)
        bellyColor = sample(center, legs[8] - 9)
        frontColor = sample(guide.feet[2], bounds[3] - 9)
        hindColor = sample(guide.feet[0], bounds[3] - 9)
        // 重点色的额头比眼圈浅很多，取鼻梁两侧的毛色。
        if point {
            let bridge = (eyes[0] + eyes[2]) / 2
            lidColors = [sample(bridge - 2, eyes[1] - 2), sample(bridge + 2, eyes[3] + 2)]
        } else {
            lidColors = [sample(eyes[0], eyes[1] - 14), sample(eyes[2], eyes[3] - 14)]
        }
        headMask = Self.mask(guide.jaw, box: rect, facingRight: true)
        tailMask = Self.mask(guide.tail, box: rect, facingRight: false)
    }

    private static func mask(_ line: [CGFloat], box: CGRect, facingRight: Bool) -> CGPath {
        let shape = CGMutablePath()
        let end = line.count - 2
        shape.begin(line[0], facingRight ? box.minY : line[1])
        for index in Swift.stride(from: 0, through: end, by: 2) {
            shape.edge(line[index], line[index + 1])
        }
        if facingRight {
            shape.edge(box.maxX, line[end + 1])
            shape.edge(box.maxX, box.minY)
        } else {
            shape.edge(line[end] - 7, line[end + 1] - 10)
            shape.edge(line[end] + 45, line[end + 1] - 19)
            shape.edge(line[end] + 45, box.minY)
            shape.edge(box.minX, box.minY)
            shape.edge(box.minX, line[1])
            shape.edge(line[0], line[1])
        }
        shape.closeSubpath()
        return shape
    }

    /// 仅在载入时解算底色遮罩，地面投影由漫游引擎实时生成。
    private static func texture(_ crop: CGImage, breed: CatBreed) -> CGImage? {
        let width = crop.width
        let height = crop.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = ctx.data else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        let rgba = raw.assumingMemoryBound(to: UInt8.self)
        let dark = breed == .maine || breed == .black || breed == .tortie
        BreedMatte(width: width, height: height, pixels: rgba, dark: dark).apply()
        return ctx.makeImage()
    }

    func draw(in ctx: CGContext, clip: CGPath) {
        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.translateBy(x: box.minX, y: box.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: box.size))
        ctx.restoreGState()
    }
}

/// 侧身图集带有浅灰绿底。按色度排除底色与地面投影，描边混色单独还原。
private struct BreedMatte {
    let width: Int
    let height: Int
    let pixels: UnsafeMutablePointer<UInt8>
    let dark: Bool

    func apply() {
        var opaque = [Bool](repeating: true, count: width * height)
        for index in opaque.indices {
            let offset = index * 4
            let red = Int(pixels[offset])
            let green = Int(pixels[offset + 1])
            let blue = Int(pixels[offset + 2])
            // 图集底色约为 (209, 217, 208)，亮度随纸纹和投影变化。
            let delta = max(abs(green - red - 8), abs(green - blue - 9))
            // 深色毛发的尖端带有偏暖的反光边，白毛品种需保留同色的绒毛。
            let halo = dark && green >= 143 && red - green <= 16 && green - blue <= 20
            if halo || (green >= 187 && delta <= 9) || (green >= 140 && delta <= 5) {
                opaque[index] = false
            }
        }
        var body = silhouette(opaque)
        for index in body.indices where !body[index] {
            for channel in 0 ... 3 {
                pixels[index * 4 + channel] = 0
            }
        }
        // 深色尾毛的窄缝有时混入两层亮边，每层使用上一次的轮廓，避免扫描方向影响结果。
        for _ in 0 ..< (dark ? 2 : 1) {
            var cleared = [Int]()
            for index in body.indices where body[index] && isEdge(index, body) {
                let offset = index * 4
                guard pixels[offset + 3] == 255 else { continue }
                unmix(offset)
                if pixels[offset + 3] < 64 { cleared.append(index) }
            }
            for index in cleared {
                body[index] = false
            }
        }
    }

    /// 先从画面边缘连通到底色，避免改动被轮廓包住的眼睛和浅色毛发。
    /// 再保留最大的八连通区域，避免裁入邻格的碎片，同时保留斜向的细毛。
    private func silhouette(_ opaque: [Bool]) -> [Bool] {
        var visited = [Bool](repeating: false, count: opaque.count)
        var queue = [Int]()
        for index in opaque.indices where !opaque[index] {
            if index < width || index >= opaque.count - width || index % width == 0 || index % width == width - 1 {
                queue.append(index)
                visited[index] = true
            }
        }
        expand(&queue, visited: &visited, barrier: opaque)
        var largest = [Int]()
        for start in opaque.indices where !visited[start] {
            queue.removeAll(keepingCapacity: true)
            queue.append(start)
            visited[start] = true
            expand(&queue, visited: &visited)
            if queue.count > largest.count { largest = queue }
        }
        var mask = [Bool](repeating: false, count: opaque.count)
        for index in largest {
            mask[index] = true
        }
        return mask
    }

    private func expand(_ queue: inout [Int], visited: inout [Bool], barrier: [Bool]? = nil) {
        var cursor = 0
        while cursor < queue.count {
            let index = queue[cursor]
            cursor += 1
            let col = index % width
            let row = index / width
            for line in max(row - 1, 0) ... min(row + 1, height - 1) {
                for column in max(col - 1, 0) ... min(col + 1, width - 1) {
                    let next = line * width + column
                    if !visited[next], barrier?[next] != true {
                        visited[next] = true
                        queue.append(next)
                    }
                }
            }
        }
    }

    private func isEdge(_ index: Int, _ body: [Bool]) -> Bool {
        let col = index % width
        let row = index / width
        for line in max(row - 1, 0) ... min(row + 1, height - 1) {
            for column in max(col - 1, 0) ... min(col + 1, width - 1) where !body[line * width + column] {
                return true
            }
        }
        return false
    }

    /// 边缘已经与图集底色合成过，直接乘透明度会在深色桌面留下亮边。
    private func unmix(_ offset: Int) {
        let red = Int(pixels[offset])
        let green = Int(pixels[offset + 1])
        let blue = Int(pixels[offset + 2])
        guard green > 65, blue - green < 12 else { return }
        if dark {
            guard red - green < 24 else { return }
        } else {
            guard red - green < 14, green < 225 || green >= red - 4 else { return }
        }
        let coverage = min(255, max(0, (213 - green) * 255 / 151))
        let clear = 255 - coverage
        pixels[offset] = UInt8(clamping: min(coverage, red - 209 * clear / 255))
        pixels[offset + 1] = UInt8(clamping: min(coverage, green - 217 * clear / 255))
        pixels[offset + 2] = UInt8(clamping: min(coverage, blue - 208 * clear / 255))
        pixels[offset + 3] = UInt8(coverage)
    }
}
