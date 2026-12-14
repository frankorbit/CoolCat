import AppKit
import SwiftUI

/// The UI owns these markers. Keep the original strings for menu actions, messages and history.
enum PaperArt {
    private static let cache = NSCache<NSString, NSImage>()
    private static let symbols = Set("🥊🐟🪢⚡🦾🏠💌🤕🔔👊⚔🚨😈🚪💬🎯🐾🍅🏆🙈🌙🎄🎧💧🎰🖼🐱☕💞⚠🎙🩹🔑😮💨😼📜🧣🎀🕶💢✉😾✨💸🗑👋🤖♥👀🪟🔒☀🪫🤫😖🐼👂🩼😿😋👟🎉🪶🎁📷🙋💤🚫💃✌🔋📶🙀🔌🍜👌🟢🆕📒☮🍬💝📸👑♪♫♬♩✦✧✢✳✶✻🎲✓⚙⚛⭐⏱⏳⌨🎨👆📹".unicodeScalars.map(\.value))
    static let available = Bundle.main.url(forResource: "card", withExtension: "png", subdirectory: "PaperKit") != nil

    static func asset(_ name: String) -> NSImage? {
        guard available else { return nil }
        if let cached = cache.object(forKey: name as NSString) { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "PaperKit"),
              let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }

    static func icon(_ ch: Character) -> NSImage? {
        if ch == "😮‍💨" { return asset("sigh") }
        if ch == "✽" { return asset("273b") }
        if ch == "⋆" { return asset("2726") }
        let scalars = ch.unicodeScalars
        guard let start = scalars.first, scalars.dropFirst().allSatisfy({ $0.value == 0xfe0f }) else { return nil }
        let code = start.value == 0x2764 ? 0x2665 : start.value
        guard symbols.contains(code) else { return nil }
        return asset(String(code, radix: 16))
    }

    static func fit(_ image: NSImage, in size: CGSize) -> CGSize {
        let ratio = min(size.width / image.size.width, size.height / image.size.height)
        return CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
    }

    static func draw(_ image: NSImage, in rect: CGRect) {
        let size = fit(image, in: rect.size)
        let dest = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        image.draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// Standalone and inline controls can contain more than one symbol.
    static func label(_ string: String, size: CGFloat = 15) -> Text {
        guard available else { return Text(verbatim: string) }
        var result = Text("")
        var start = string.startIndex
        for i in string.indices {
            guard let icon = icon(string[i]), let copy = icon.copy() as? NSImage else { continue }
            result = Text("\(result)\(String(string[start..<i]))")
            copy.size = fit(icon, in: CGSize(width: size, height: size))
            let picture = Text(Image(nsImage: copy).renderingMode(.original)).baselineOffset(-size * 0.17)
            result = Text("\(result)\(picture)")
            start = string.index(after: i)
        }
        return Text("\(result)\(String(string[start...]))")
    }

    static func attributed(string: String, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        guard available, let font = attributes[.font] as? NSFont,
              string.unicodeScalars.contains(where: { symbols.contains($0.value) || [0x2764, 0x22c6, 0x273d].contains($0.value) }) else {
            return NSAttributedString(string: string, attributes: attributes)
        }
        let out = NSMutableAttributedString(string: string, attributes: attributes)
        for i in string.indices.reversed() {
            guard let art = icon(string[i]) else { continue }
            let side = ceil(font.pointSize * 1.12)
            let size = fit(art, in: CGSize(width: side, height: side))
            let attachment = NSTextAttachment()
            attachment.image = art
            attachment.bounds = CGRect(x: 0, y: (font.capHeight - size.height) / 2, width: size.width, height: size.height)
            let run = NSMutableAttributedString(attachment: attachment)
            run.addAttributes(attributes, range: NSRange(location: 0, length: 1))
            out.replaceCharacters(in: NSRange(i..<string.index(after: i), in: string), with: run)
        }
        return out
    }

    static func decorate(_ menu: NSMenu) {
        guard available else { return }
        for item in menu.items {
            if let submenu = item.submenu { decorate(submenu) }
            let title = item.title.drop(while: { $0.isWhitespace })
            guard let ch = title.first, let art = icon(ch), let copy = art.copy() as? NSImage else { continue }
            copy.size = fit(art, in: CGSize(width: 18, height: 18))
            item.image = copy
            // macOS 27 normally hides menu images. We remove the matching text marker below.
            #if compiler(>=6.4)
            if #available(macOS 27.0, *) {
                item.preferredImageVisibility = .visible
            }
            #endif
            item.title = String(title.dropFirst().drop(while: { $0 == " " }))
            if ch != "💌", ch != "🖼", item.title.contains(where: { icon($0) != nil }) {
                item.attributedTitle = attributed(string: item.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
            }
        }
    }
}
