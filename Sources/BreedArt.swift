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
        guard let crop = atlas.cropping(to: rect), let texture = Self.texture(crop) else { return nil }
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
    private static func texture(_ crop: CGImage) -> CGImage? {
        let width = crop.width
        let height = crop.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = ctx.data else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        let rgba = raw.assumingMemoryBound(to: UInt8.self)
        for pixel in 0 ..< width * height {
            let pos = pixel * 4
            let red = Int(rgba[pos])
            let green = Int(rgba[pos + 1])
            let blue = Int(rgba[pos + 2])
            guard red > 134, green < 230, green > blue, green >= red else { continue }
            let distance = max(abs(green - red - 6), abs(green - blue - 8))
            let alpha = max(0, min(255, (distance - 3) * 51))
            for offset in 0 ... 3 {
                rgba[pos + offset] = UInt8(Int(rgba[pos + offset]) * alpha / 255)
            }
        }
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
