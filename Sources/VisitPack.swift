import Foundation
import CoreGraphics
import ImageIO
import CryptoKit

/// v1 is data only. The four-byte big-endian header length is followed by JSON
/// and a sequence of standalone, transparent WebP frames in sorted clip order.
final class VisitPack {
    struct Entry: Codable, Equatable {
        let revision: Int
        let bytes: Int
        let sha256: String

        var valid: Bool {
            (1...Int(Int32.max)).contains(revision) && (5...VisitPack.maxBytes).contains(bytes)
                && sha256.utf8.count == 64 && sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
    }
    // Arena packs share the transport, integrity checks and decoder with visitors.
    // Separate format and cache roots keep a visitor clip out of a fight and vice versa.
    enum Kind { case visitor, arena }
    struct Skill: Codable, Equatable {
        enum Slot: String, Codable { case opening, attack, finish }
        let id, title, front: String
        let back: String?
        let slot: Slot
        let contact, chance, damageWeight: Int
        let counter: Bool?
        let closeUp: Bool?  // Expanded mat coordinates and synchronized defender reaction.
        // One row per front frame: head, hip, wrist, elbow (tenths of a
        // mat unit), size and pitch (thousandths). Earlier packs omit this.
        let anchors: [[Int]]?
        // Optional 64px WebP badge and mono S16LE, 16 kHz. No file names or executable formats.
        let icon, pcm: Data?

        func valid(_ clips: [String: [Int]]) -> Bool {
            guard VisitPack.validID(id), !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  title.utf8.count <= 30, title.rangeOfCharacter(from: .controlCharacters) == nil,
                  let count = clips[front]?.count, count >= 3, contact > 0, contact < count - 1,
                  (0...100).contains(chance), (25...400).contains(damageWeight) else { return false }
            if let anchors {
                guard anchors.count == count, anchors.allSatisfy({ row in
                    row.count == 10 && row.allSatisfy { (-16000...16000).contains($0) }
                        && (1...1200).contains(row[8])
                }) else { return false }
            }
            if let pcm, !(2...16000).contains(pcm.count) || !pcm.count.isMultiple(of: 2) { return false }
            if let icon, !(16...8192).contains(icon.count) {
                return false
            }
            if let back { return clips[back]?.count == count }
            return true
        }
    }

    private struct Header: Decodable {
        let format: Int
        let id: String
        let revision: Int
        let size: Int
        let clips: [String: [Int]]
        let walkStride, runStride: Double?
        let height: Int?
        let skills: [Skill]?
    }
    static let maxBytes = 16 * 1024 * 1024
    static func validID(_ id: String) -> Bool {
        func alnum(_ c: UInt8) -> Bool { (48...57).contains(c) || (97...122).contains(c) }
        return (1...48).contains(id.utf8.count) && id.utf8.first.map(alnum) == true
            && id.utf8.allSatisfy { alnum($0) || $0 == 45 || $0 == 95 }
    }
    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    let id: String
    let entry: Entry
    let walkStride, runStride: CGFloat
    let size, height: Int
    let skills: [Skill]
    let icons: [String: CGImage]
    typealias FrameProvider = (VisitPack, String, Int) -> CGImage?
    private let provider: FrameProvider?
    private let data: Data
    private let clips: [String: [Range<Int>]]
    private let cache = NSCache<NSNumber, CGImage>()
    var names: [String] { clips.keys.sorted() }
    func count(_ clip: String) -> Int { clips[clip]?.count ?? 0 }

    // Only the signed application bundle may supply a header without WebP data.
    // Downloaded files and the writable cache always use the full initializer.
    static func bundled(in folder: URL, id: String, entry: Entry, kind: Kind, provider: @escaping FrameProvider) -> VisitPack? {
        guard entry.valid else { return nil }
        let native = folder.appendingPathComponent(entry.sha256 + ".native")
        if let header = try? Data(contentsOf: native) {
            return VisitPack(id: id, entry: entry, bytes: header, kind: kind, provider: provider)
        }
        let blob = folder.appendingPathComponent(entry.sha256 + ".ccpack")
        guard (try? blob.resourceValues(forKeys: [.fileSizeKey]).fileSize) == entry.bytes,
              let bytes = try? Data(contentsOf: blob) else { return nil }
        return VisitPack(id: id, entry: entry, data: bytes, kind: kind)
    }

    convenience init?(id: String, entry: Entry, data: Data, kind: Kind = .visitor) {
        guard Self.validID(id), entry.valid, data.count == entry.bytes, Self.hash(data) == entry.sha256 else { return nil }
        self.init(id: id, entry: entry, bytes: data, kind: kind, provider: nil)
    }

    private init?(id: String, entry: Entry, bytes data: Data, kind: Kind, provider: FrameProvider?) {
        let native = provider != nil
        let length = data.prefix(4).reduce(0) { $0 * 256 + Int($1) }
        guard (1...65536).contains(length), (native ? 4 + length == data.count : 4 + length < data.count),
              let h = try? JSONDecoder().decode(Header.self, from: data.subdata(in: 4..<(4+length))),
              h.id == id, h.revision == entry.revision, h.clips.count <= 40 else { return nil }
        switch kind {
        case .visitor:
            guard h.format == 1, (128...512).contains(h.size), h.height == nil, h.skills == nil,
                  (8...512).contains(h.walkStride ?? 0), (8...512).contains(h.runStride ?? 0),
                  ["stand","walk","run"].allSatisfy({ h.clips[$0] != nil }) else { return nil }
        case .arena:
            guard h.format == 2, h.size == 1200, h.height == 840,
                  let specs = h.skills, (1...20).contains(specs.count),
                  Set(specs.map(\.id)).count == specs.count,
                  specs.allSatisfy({ $0.valid(h.clips) }) else { return nil }
        }
        let height = h.height ?? h.size
        var start = 4 + length
        var lookup = [String: [Range<Int>]]()
        var total = 0
        for name in h.clips.keys.sorted() {
            guard let lengths = h.clips[name], (1...100).contains(lengths.count), name.utf8.count <= 32 else { return nil }
            total += lengths.count
            guard total <= (kind == .arena ? 600 : 1000) else { return nil }
            for bytes in lengths {
                guard (16...512*1024).contains(bytes), bytes <= entry.bytes - start else { return nil }
                let range = start..<(start + bytes)
                // Validate every frame on the loader queue before replacing a working revision.
                guard native || autoreleasepool(invoking: { Self.decode(data.subdata(in: range), size: h.size, height: height) != nil }) else { return nil }
                lookup[name, default: []].append(range)
                start += bytes
            }
        }
        guard start == entry.bytes else { return nil }
        self.id = id
        self.entry = entry
        self.data = data
        self.provider = provider
        self.size = h.size
        self.height = height
        self.skills = h.skills ?? []
        var badges = [String: CGImage]()
        for skill in h.skills ?? [] {
            if let data = skill.icon {
                guard let icon = Self.decode(data, size: 64, height: 64) else { return nil }
                badges[skill.id] = icon
            }
        }
        self.icons = badges
        self.walkStride = CGFloat(h.walkStride ?? 0)
        self.runStride = CGFloat(h.runStride ?? 0)
        self.clips = lookup
        cache.totalCostLimit = 20 * 1024 * 1024
    }

    private static func decode(_ bytes: Data, size: Int, height: Int) -> CGImage? {
        guard bytes.prefix(4) == Data("RIFF".utf8), bytes[8..<12] == Data("WEBP".utf8),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              info[kCGImagePropertyPixelWidth] as? Int == size, info[kCGImagePropertyPixelHeight] as? Int == height,
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              image.width == size, image.height == height else { return nil }
        return image
    }

    func frame(_ name: String, progress: CGFloat, loop: Bool) -> CGImage? {
        guard progress.isFinite, let ranges = clips[name] else { return nil }
        let last = ranges.count - 1
        let index = loop ? min(last, Int((progress - floor(progress)) * CGFloat(ranges.count)))
                         : Int((min(1, max(0, progress)) * CGFloat(last)).rounded())
        let range = ranges[index]
        let key = NSNumber(value: range.lowerBound)
        if let hit = cache.object(forKey: key) { return hit }
        let frame: CGImage?
        if let provider {
            frame = provider(self, name, index)
        } else {
            frame = Self.decode(data.subdata(in: range), size: size, height: height)
        }
        guard let image = frame else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    /// RoamView has flipped coordinates. Mirror the artwork only, never the name or sign text.
    @discardableResult
    func draw(in ctx: CGContext, name: String, progress: CGFloat, loop: Bool, mirrored: Bool) -> Bool {
        guard let image = frame(name, progress: progress, loop: loop) else { return false }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: mirrored ? 190 : 0, y: 190)
        ctx.scaleBy(x: mirrored ? -1 : 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 190, height: 190))
        return true
    }
}
