import AppKit

// MARK: - Page Data

/// 小本本这一次要画的东西（开着时每秒从 VisitCompanion 拍一张：记仇的倒计时、伤多久好会变）
struct NotebookPage {
    var catName: String
    var date: Date
    var injuries: [FightInjury] = []
    var healMinutes: Int?
    var friends: [VisitMemory.Friend] = []
    var guests: [VisitGuestEntry] = []
    var fightsWon = 0
    var fightsLost = 0
    var diary: [VisitTripRecord] = []
    /// 同事的猫长什么样（来过我家的才知道；没来过的画个问号）
    var looks: [String: CatProfile] = [:]
    /// 自己的猫画成什么样（nil = 照设置里的；效果图里用固定的一只）
    var myLook: CatProfile?
}

// MARK: - Layout

/// 小猫的小本本：摊开的一本手账，中间一排线圈。左页是猫自己（头像、伤、记仇本记恩本、打架战绩），
/// 右页是来我家玩过的客人（拍立得）和串门日记。全部用 CoreGraphics 现画，y 朝下（和配图、侧身小猫一样）
enum NotebookArt {
    static let pageWidth: CGFloat = 372
    /// 纸外面留的阴影空白
    static let margin: CGFloat = 20
    static var width: CGFloat { pageWidth * 2 + margin * 2 }
    static let minHeight: CGFloat = 470
    /// 每页最多写几条（再多本子就太长了）
    static let friendLimit = 4
    static let guestLimit = 3
    static let diaryLimit = 4

    /// 右上角关掉的小圆钮
    static func closeRect(in size: CGSize) -> CGRect {
        CGRect(x: size.width - margin - 34, y: margin + 12, width: 22, height: 22)
    }

    /// 要多高才写得下
    static func height(for page: NotebookPage) -> CGFloat {
        guard let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return minHeight }
        let pen = NotebookPen(ctx: ctx)
        let left = drawLeftPage(page, frame: leftFrame(height: 2000), pen: pen)
        let right = drawRightPage(page, frame: rightFrame(height: 2000), pen: pen)
        return max(minHeight, max(left, right) + 34 + margin)
    }

    /// 画整本（size 用 height(for:) 量出来的）
    static func draw(_ page: NotebookPage, size: CGSize, closeHovered: Bool, in ctx: CGContext) {
        let pen = NotebookPen(ctx: ctx)
        drawPaper(size: size, in: ctx)
        drawLeftPage(page, frame: leftFrame(height: size.height), pen: pen)
        drawRightPage(page, frame: rightFrame(height: size.height), pen: pen)
        drawRings(size: size, in: ctx)
        drawTape(at: CGPoint(x: margin + pageWidth * 1.62, y: margin - 2), angle: 0.07, in: ctx)
        drawClose(in: closeRect(in: size), hovered: closeHovered, in: ctx)
    }

    private static func leftFrame(height: CGFloat) -> CGRect {
        CGRect(x: margin + 30, y: margin + 22, width: pageWidth - 62, height: height - margin * 2 - 40)
    }

    private static func rightFrame(height: CGFloat) -> CGRect {
        CGRect(x: margin + pageWidth + 34, y: margin + 22, width: pageWidth - 64, height: height - margin * 2 - 40)
    }

    // MARK: Left Page

    /// 左页：标题、自己的头像和伤、心里记着谁、打架战绩。返回写到哪儿了
    @discardableResult
    private static func drawLeftPage(_ page: NotebookPage, frame: CGRect, pen: NotebookPen) -> CGFloat {
        var cursor = drawHeader(page, frame: frame, pen: pen)
        cursor = heading("心里记着", at: CGPoint(x: frame.minX, y: cursor), pen: pen)
        let friends = page.friends.prefix(friendLimit)
        if friends.isEmpty {
            pen.write("还没记谁的仇，也没吃过谁家的鱼～", at: CGPoint(x: frame.minX + 4, y: cursor + 4),
                      font: hand(15), color: Ink.soft)
            drawFish(at: CGPoint(x: frame.minX + 30, y: cursor + 44), size: 22, in: pen.ctx)
            drawPaw(at: CGPoint(x: frame.minX + 66, y: cursor + 42), size: 14, alpha: 0.5, in: pen.ctx)
            drawPaw(at: CGPoint(x: frame.minX + 88, y: cursor + 34), size: 14, alpha: 0.35, in: pen.ctx)
            cursor += 62
        }
        for friend in friends {
            cursor = drawFriend(friend, look: page.looks[friend.name], at: CGPoint(x: frame.minX, y: cursor),
                                width: frame.width, pen: pen)
        }
        pen.write("记仇一小时 · 一条小鱼干就能哄好 · 出门时照这个挑去谁家", at: CGPoint(x: frame.minX, y: cursor + 2),
                  font: hand(11), color: Ink.faint, width: frame.width)
        cursor += 30
        cursor = heading("打架战绩", at: CGPoint(x: frame.minX, y: cursor), pen: pen)
        return drawRecord(won: page.fightsWon, lost: page.fightsLost, at: CGPoint(x: frame.minX, y: cursor), pen: pen)
    }

    /// 标题、日期、自己的伤，右边坐着自己的猫（带着伤）
    private static func drawHeader(_ page: NotebookPage, frame: CGRect, pen: NotebookPen) -> CGFloat {
        let title = "\(page.catName)的小本本"
        let titleFont = hand(25, bold: true)
        let titleSize = pen.measure(title, font: titleFont)
        drawMarker(CGRect(x: frame.minX - 4, y: frame.minY + titleSize.height - 13, width: titleSize.width + 10,
                          height: 11), color: Ink.marker, in: pen.ctx)
        pen.write(title, at: CGPoint(x: frame.minX, y: frame.minY), font: titleFont, color: Ink.main)
        pen.write(dateLine(page.date), at: CGPoint(x: frame.minX + 2, y: frame.minY + 40), font: hand(13),
                  color: Ink.soft)
        let status: String
        if page.injuries.isEmpty {
            status = "今天毫发无伤 ✨"
        } else {
            let heal = page.healMinutes.map { "，还有 \($0) 分钟好" } ?? ""
            status = "🩹 \(FightInjury.describe(page.injuries))\(heal)"
        }
        let statusSize = pen.write(status, at: CGPoint(x: frame.minX + 2, y: frame.minY + 66), font: hand(15),
                                   color: page.injuries.isEmpty ? Ink.green : Ink.red, width: frame.width - 108)
        var pose = CatRenderer.WalkerPose(pose: .sit, phase: 0, facing: -1, air: 0, time: 0.4, blink: false)
        pose.injuries = Set(page.injuries)
        drawCat(pose, profile: page.myLook, feet: CGPoint(x: frame.maxX - 40, y: frame.minY + 104), scale: 0.52,
                in: pen.ctx)
        return max(frame.minY + 122, frame.minY + 72 + statusSize.height + 18)
    }

    private static func dateLine(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: date)
    }

    /// 一位同事：头像（来过我家才有，不然画个问号），记着仇的画导火索，吃过鱼的画小鱼和想去的爪印
    private static func drawFriend(_ friend: VisitMemory.Friend, look: CatProfile?, at origin: CGPoint,
                                   width: CGFloat, pen: NotebookPen) -> CGFloat {
        drawPortrait(look, center: CGPoint(x: origin.x + 24, y: origin.y + 28), in: pen.ctx)
        let textX = origin.x + 58
        pen.write("「\(friend.name)」", at: CGPoint(x: textX - 6, y: origin.y + 2), font: hand(16, bold: true),
                  color: Ink.main)
        if let minutes = friend.grudgeMinutes {
            drawAngerMark(at: CGPoint(x: origin.x + 44, y: origin.y + 6), in: pen.ctx)
            let fish = friend.fish > 0 ? "（\(friend.fish) 条鱼也不管用）" : ""
            pen.write("哼！还要气 \(minutes) 分钟\(fish)", at: CGPoint(x: textX, y: origin.y + 24), font: hand(13),
                      color: Ink.red, width: width - 60)
            drawFuse(left: CGFloat(minutes) / 60, from: CGPoint(x: textX, y: origin.y + 50),
                     length: min(170, width - 70), in: pen.ctx)
        } else {
            drawHeart(at: CGPoint(x: origin.x + 44, y: origin.y + 8), size: 9, in: pen.ctx)
            pen.write("喂过我 \(friend.fish) 条小鱼干", at: CGPoint(x: textX, y: origin.y + 24), font: hand(13),
                      color: Ink.main)
            for index in 0..<min(friend.fish, 5) {
                drawFish(at: CGPoint(x: textX + 8 + CGFloat(index) * 20, y: origin.y + 50), size: 15, in: pen.ctx)
            }
            let paws = min(5, Int(friend.urge.rounded()) + 1)
            pen.write("想去", at: CGPoint(x: origin.x + width - 92, y: origin.y + 26), font: hand(11), color: Ink.soft)
            for index in 0..<paws {
                drawPaw(at: CGPoint(x: origin.x + width - 62 + CGFloat(index) * 13, y: origin.y + 33), size: 10,
                        alpha: 0.85, in: pen.ctx)
            }
        }
        return origin.y + 66
    }

    /// 战绩：赢几场、输几场，写成「正」字
    private static func drawRecord(won: Int, lost: Int, at origin: CGPoint, pen: NotebookPen) -> CGFloat {
        guard won + lost > 0 else {
            pen.write("还没打过架，是只和平的猫 ☮︎", at: CGPoint(x: origin.x + 4, y: origin.y + 4), font: hand(15),
                      color: Ink.soft)
            return origin.y + 34
        }
        pen.write("赢", at: CGPoint(x: origin.x + 4, y: origin.y + 2), font: hand(16, bold: true), color: Ink.green)
        drawTally(won, at: CGPoint(x: origin.x + 30, y: origin.y + 4), color: Ink.main, in: pen.ctx)
        let lostX = origin.x + 160
        pen.write("输", at: CGPoint(x: lostX, y: origin.y + 2), font: hand(16, bold: true), color: Ink.red)
        drawTally(lost, at: CGPoint(x: lostX + 26, y: origin.y + 4), color: Ink.main, in: pen.ctx)
        return origin.y + 34
    }

    // MARK: Right Page

    /// 右页：来我家玩过的客人（拍立得）、串门日记。返回写到哪儿了
    @discardableResult
    private static func drawRightPage(_ page: NotebookPage, frame: CGRect, pen: NotebookPen) -> CGFloat {
        var cursor = heading("来我家玩过的", at: CGPoint(x: frame.minX, y: frame.minY + 2), pen: pen)
        let guests = page.guests.prefix(guestLimit)
        let gap = (frame.width - CGFloat(guestLimit) * Polaroid.width) / CGFloat(guestLimit - 1)
        if guests.isEmpty {
            // 三张空相框等着贴
            for index in 0..<guestLimit {
                let origin = CGPoint(x: frame.minX + CGFloat(index) * (Polaroid.width + gap), y: cursor + 4)
                drawEmptyPolaroid(at: origin, tilt: [-0.05, 0.035, -0.02][index], pen: pen)
            }
            pen.write("还没有客人来过，门口的鞋垫还是新的", at: CGPoint(x: frame.minX + 4, y: cursor + Polaroid.height + 12),
                      font: hand(14), color: Ink.soft, width: frame.width)
            cursor += Polaroid.height + 48
        } else {
            for (index, guest) in guests.enumerated() {
                let origin = CGPoint(x: frame.minX + CGFloat(index) * (Polaroid.width + gap), y: cursor + 4)
                drawPolaroid(guest, at: origin, tilt: [-0.05, 0.035, -0.02][index % 3], pen: pen)
            }
            if page.guests.count > guestLimit {
                pen.write("还有 \(page.guests.count - guestLimit) 位……", at: CGPoint(x: frame.maxX - 70,
                                                                                 y: cursor + Polaroid.height + 8),
                          font: hand(11), color: Ink.soft)
            }
            cursor += Polaroid.height + 26
        }
        cursor = heading("串门日记", at: CGPoint(x: frame.minX, y: cursor), pen: pen)
        let entries = page.diary.prefix(diaryLimit)
        if entries.isEmpty {
            pen.write("还没出过门，在家当宅猫", at: CGPoint(x: frame.minX + 4, y: cursor + 4), font: hand(15),
                      color: Ink.soft)
            // 自家猫蜷成一团睡觉
            let nap = CatRenderer.WalkerPose(pose: .curl, phase: 0, facing: 1, air: 0, time: 1.2, blink: false, curl: 1,
                                             asleep: true)
            drawCat(nap, profile: page.myLook, feet: CGPoint(x: frame.midX, y: cursor + 112), scale: 0.62, in: pen.ctx)
            pen.write("Zzz", at: CGPoint(x: frame.midX + 46, y: cursor + 38), font: hand(18, bold: true),
                      color: Ink.faint)
            return cursor + 124
        }
        for entry in entries {
            cursor = drawDiary(entry, at: CGPoint(x: frame.minX, y: cursor), width: frame.width, pen: pen)
        }
        return cursor
    }

    /// 一趟串门：几点去了谁家、遇到了什么，右边盖个章（吃亏红章、开心绿章）
    private static func drawDiary(_ entry: VisitTripRecord, at origin: CGPoint, width: CGFloat,
                                  pen: NotebookPen) -> CGFloat {
        let time = DateFormatter()
        time.dateFormat = "HH:mm"
        pen.write(time.string(from: entry.date), at: CGPoint(x: origin.x + 2, y: origin.y + 2), font: hand(12),
                  color: Ink.soft)
        pen.write("去「\(entry.host)」家", at: CGPoint(x: origin.x + 44, y: origin.y), font: hand(15, bold: true),
                  color: Ink.main)
        let body = entry.lines.joined(separator: "  ")
        let size = pen.write(body, at: CGPoint(x: origin.x + 44, y: origin.y + 22), font: hand(13), color: Ink.main,
                             width: width - 104)
        drawStamp(entry.gotHurt ? "吃亏" : "开心", center: CGPoint(x: origin.x + width - 28, y: origin.y + 22),
                  color: entry.gotHurt ? Ink.red : Ink.green, angle: entry.gotHurt ? -0.2 : 0.15, in: pen.ctx)
        return origin.y + max(52, 30 + size.height + 10)
    }

    // MARK: Shared

    /// 小标题：荧光笔划一道，再写字
    private static func heading(_ text: String, at origin: CGPoint, pen: NotebookPen) -> CGFloat {
        let font = hand(17, bold: true)
        let size = pen.measure(text, font: font)
        drawMarker(CGRect(x: origin.x - 3, y: origin.y + size.height * 0.45, width: size.width + 8,
                          height: size.height * 0.5), color: Ink.highlight, in: pen.ctx)
        pen.write(text, at: origin, font: font, color: Ink.main)
        return origin.y + size.height + 10
    }

    /// 手写体：手札体 → 翩翩体 → 系统圆体（朋友的 Mac 上没装手写字体也照样能看）
    static func hand(_ size: CGFloat, bold: Bool = false) -> NSFont {
        let names = bold ? ["HannotateSC-W7", "HanziPenSC-W5"] : ["HannotateSC-W5", "HanziPenSC-W3"]
        for name in names {
            if let font = NSFont(name: name, size: size) { return font }
        }
        let base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    /// 画一只侧身小猫（nil = 自己的猫）
    static func drawCat(_ pose: CatRenderer.WalkerPose, profile: CatProfile?, feet: CGPoint, scale: CGFloat,
                        in ctx: CGContext) {
        CatRenderer.drawing(as: profile) {
            ShowcaseArt.drawWalker(pose, feet: feet, k: scale, alpha: 1, in: ctx)
        }
    }
}

// MARK: - Pen

/// 在 y 朝下的画布上写字
struct NotebookPen {
    let ctx: CGContext

    func measure(_ text: String, font: NSFont) -> CGSize {
        PaperArt.attributed(string: text, attributes: [.font: font]).size()
    }

    /// 写一段字（给了宽度就折行）；返回占了多大
    @discardableResult
    func write(_ text: String, at origin: CGPoint, font: NSFont, color: NSColor, width: CGFloat? = nil) -> CGSize {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 2
        let string = PaperArt.attributed(string: text, attributes: [.font: font, .foregroundColor: color,
                                                                     .paragraphStyle: para])
        guard let width else {
            string.draw(at: origin)
            return string.size()
        }
        let bounds = string.boundingRect(with: CGSize(width: width, height: 400),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading])
        string.draw(with: CGRect(x: origin.x, y: origin.y, width: width, height: ceil(bounds.height) + 2),
                    options: [.usesLineFragmentOrigin, .usesFontLeading])
        return CGSize(width: ceil(bounds.width), height: ceil(bounds.height))
    }
}
