import AppKit
import CoreGraphics

/// 生活陪伴的道具：睡帽、手里的咖啡/奶瓶/水杯、电量小图标。单独放一个文件，避免 CatRenderer 继续膨胀。
extension CatRenderer {
    // MARK: - Night Cap

    /// 睡帽 / 圣诞帽：按头部椭球做成 3D，小巧地斜戴在两耳之间的头顶，保留完整双耳轮廓。
    /// - 帽檐是头顶一圈 3D 点，只画朝前的半圈，转头时跟着弧度绕过去
    /// - 帽身从帽檐两端收成圆顶，再拉到垂向一侧的帽尖；帽尖带软弹簧惯性，歪头/跳舞时慢半拍地甩
    static func drawNightCap(in ctx: CGContext, center: CGPoint, physics: CatPhysics) {
        let on = physics.nightCap.value
        guard on > 0.02 else { return }
        let tilt = physics.headTilt.value
        let yawRad = physics.headYaw.value * 0.50
        let pitchRad = physics.headPitch.value * 0.36
        let drop = -(1 - min(1, on)) * 26            // 戴上时从上方落下
        let k = headSize
        func P(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> (pt: CGPoint, z: CGFloat) {
            projectHead3D(x: x, y: y, z: z, yawRad: yawRad, pitchRad: pitchRad)
        }

        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y + drop)
        ctx.rotate(by: tilt)
        ctx.setAlpha(min(1, on * 1.4))

        // 帽檐的一圈：落在两耳之间的头顶，微微斜戴
        let ringY: CGFloat = -28.0, rx: CGFloat = 19.0, rz: CGFloat = 15.0
        let samples = 28
        var frontTop: [CGPoint] = [], frontBottom: [CGPoint] = []
        for i in 0...samples {
            let theta = CGFloat.pi * CGFloat(i) / CGFloat(samples)   // 0 = 右侧，π = 左侧，经过正前方
            let x = rx * cos(theta), z = rz * sin(theta)
            let skewY = x * 0.08
            let top = P(x, ringY + skewY - 3.5, z), bottom = P(x, ringY + skewY + 3.0, z)
            guard top.z > -4 else { continue }                       // 转到脑后的部分被挡住
            frontTop.append(top.pt)
            frontBottom.append(bottom.pt)
        }
        guard let rightEdge = frontTop.first, let leftEdge = frontTop.last else { ctx.restoreGState(); return }

        // 帽尖：垂向右侧、略往后；加上惯性甩动和一点呼吸感
        let lagX = (physics.capSway.value - tilt) * -42
        let lagY = (physics.capBob.value - physics.headOffsetY.value) * -0.8
        let breathe = sin(physics.time * 1.6) * 1.1
        let tip = P(26 + lagX + breathe, -44 + lagY, -4).pt
        let domeLeft = P(-16, -50, 4).pt
        let domeTop = P(4, -60, 2).pt
        let shoulder = P(23, -55, -2).pt

        let body = CGMutablePath()
        body.move(to: leftEdge)
        body.addCurve(to: domeTop, control1: domeLeft, control2: CGPoint(x: domeTop.x - 12 * k, y: domeTop.y))
        body.addCurve(to: tip, control1: CGPoint(x: domeTop.x + 10 * k, y: domeTop.y), control2: shoulder)
        body.addQuadCurve(to: rightEdge, control: CGPoint(x: (tip.x + rightEdge.x) / 2 + 4 * k, y: (tip.y + rightEdge.y) / 2))
        for pt in frontTop.dropFirst() { body.addLine(to: pt) }
        body.closeSubpath()

        // 帽身：左上受光的渐变
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        // 圣诞季是红色的圣诞帽，平时是深蓝色带星星的睡帽（同一套 3D 形状）
        let santa = physics.capIsSanta
        let colors = (santa ? [rgb(0xE9434B).cgColor, rgb(0xC0242D).cgColor, rgb(0x8E141B).cgColor]
                            : [rgb(0x5162A8).cgColor, rgb(0x2F3B73).cgColor, rgb(0x232C57).cgColor]) as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: leftEdge.x, y: domeTop.y), end: CGPoint(x: tip.x, y: rightEdge.y), options: [])
        }
        // 布料褶皱
        ctx.setStrokeColor(NSColor(calibratedWhite: 0, alpha: 0.22).cgColor)
        ctx.setLineWidth(1.0)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: domeTop.x - 2 * k, y: domeTop.y + 7 * k))
        ctx.addQuadCurve(to: CGPoint(x: tip.x - 4 * k, y: tip.y + 2 * k), control: CGPoint(x: shoulder.x - 5 * k, y: shoulder.y + 7 * k))
        ctx.strokePath()
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.12).cgColor)
        ctx.move(to: CGPoint(x: leftEdge.x + 5 * k, y: leftEdge.y - 4 * k))
        ctx.addQuadCurve(to: CGPoint(x: domeTop.x - 4 * k, y: domeTop.y + 4 * k), control: CGPoint(x: domeLeft.x + 4 * k, y: domeLeft.y + 3 * k))
        ctx.strokePath()
        // 小星星（贴在帽面上）
        ctx.setFillColor(rgb(0xFFE07A).cgColor)
        let starR = 1.15 * k
        for (x, y, z) in santa ? [] : [(-8.0, -40.0, 9.0), (2.0, -50.0, 7.0), (11.0, -41.0, 7.0)] {
            let star = P(CGFloat(x), CGFloat(y), CGFloat(z))
            guard star.z > -2 else { continue }
            ctx.fillEllipse(in: CGRect(x: star.pt.x - starR, y: star.pt.y - starR, width: starR * 2, height: starR * 2))
        }
        ctx.restoreGState()

        // 帽檐压在头上的一道淡影
        ctx.setStrokeColor(NSColor(calibratedWhite: 0, alpha: 0.16).cgColor)
        ctx.setLineWidth(2.6 * k)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addLines(between: frontBottom.map { CGPoint(x: $0.x, y: $0.y + 1.6 * k) })
        ctx.strokePath()
        // 毛绒帽檐：宽带子 + 上下沿密集重叠的小毛球（连成一圈蓬松的边，不是一颗颗珠子）
        let brim = CGMutablePath()
        brim.addLines(between: frontTop)
        for pt in frontBottom.reversed() { brim.addLine(to: pt) }
        brim.closeSubpath()
        ctx.setFillColor(rgb(0xF5F3EE).cgColor)
        ctx.addPath(brim)
        ctx.fillPath()
        let puffTop = 2.4 * k, puffBot = 2.2 * k
        for pt in frontTop { ctx.fillEllipse(in: CGRect(x: pt.x - puffTop, y: pt.y - puffTop, width: puffTop * 2, height: puffTop * 2)) }
        for pt in frontBottom { ctx.fillEllipse(in: CGRect(x: pt.x - puffBot, y: pt.y - puffBot * 0.93, width: puffBot * 2, height: puffBot * 1.86)) }
        // 帽檐上沿一点高光，下沿一点暗部，做出毛绒的体积感
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.9).cgColor)
        ctx.setLineWidth(1.0)
        ctx.addLines(between: frontTop.map { CGPoint(x: $0.x, y: $0.y - 1) })
        ctx.strokePath()
        ctx.setStrokeColor(rgb(0xD8D2C6, 0.8).cgColor)
        ctx.setLineWidth(1.1)
        ctx.addLines(between: frontBottom.map { CGPoint(x: $0.x, y: $0.y + 1.2) })
        ctx.strokePath()

        // 帽尖绒球
        let pomR = 4.8 * k
        ctx.setFillColor(rgb(0xF5F3EE).cgColor)
        ctx.fillEllipse(in: CGRect(x: tip.x - pomR, y: tip.y - pomR, width: pomR * 2, height: pomR * 2))
        ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.9).cgColor)
        ctx.fillEllipse(in: CGRect(x: tip.x - 2.8 * k, y: tip.y - 3.2 * k, width: 3.2 * k, height: 2.6 * k))
        ctx.restoreGState()
    }

    // MARK: - Held Prop

    /// 爪子捧着的道具：画在右爪位置上方；抿一口时杯口朝嘴边倾斜
    static func drawHeldProp(in ctx: CGContext, physics: CatPhysics, grip: CGPoint? = nil) {
        guard physics.isHoldingProp, let prop = physics.heldProp else { return }
        let paw = grip ?? (pet?.id == XiaoheiVector.petID ? XiaoheiDeskMotion(physics).handCenter(rightSide: true) : physics.rightPaw.point)
        let tilt: CGFloat = physics.isSipping ? -0.55 : -0.08
        ctx.saveGState()
        ctx.translateBy(x: paw.x - 1, y: paw.y - 9)
        ctx.rotate(by: tilt)
        switch prop {
        case .coffee:
            // 奶白马克杯 + 深咖啡液面 + 把手 + 两缕热气
            let body = CGPath(roundedRect: CGRect(x: -7, y: -8, width: 14, height: 15), cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.setLineWidth(2)
            ctx.setStrokeColor(rgb(0xE9DCC8).cgColor)
            ctx.addEllipse(in: CGRect(x: 5, y: -4, width: 7, height: 7))
            ctx.strokePath()
            ctx.setFillColor(rgb(0xF6EFE3).cgColor)
            ctx.addPath(body)
            ctx.fillPath()
            ctx.setStrokeColor(rgb(0xC9B79C).cgColor)
            ctx.setLineWidth(0.8)
            ctx.addPath(body)
            ctx.strokePath()
            ctx.setFillColor(rgb(0x6B4226).cgColor)
            ctx.fillEllipse(in: CGRect(x: -6, y: -9, width: 12, height: 3.5))
            // 小爱心杯标
            ctx.setFillColor(rgb(0xE8828F).cgColor)
            ctx.fillEllipse(in: CGRect(x: -2.4, y: -1.5, width: 2.6, height: 2.6))
            ctx.fillEllipse(in: CGRect(x: -0.2, y: -1.5, width: 2.6, height: 2.6))
            if !physics.isSipping {
                ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.65).cgColor)
                ctx.setLineWidth(1.1)
                ctx.setLineCap(.round)
                for (i, x) in [CGFloat(-2.5), 2.5].enumerated() {
                    let wobble = sin(physics.time * 3 + CGFloat(i) * 1.7) * 1.5
                    ctx.move(to: CGPoint(x: x, y: -11))
                    ctx.addCurve(to: CGPoint(x: x + wobble, y: -21),
                                 control1: CGPoint(x: x + 2.5, y: -14), control2: CGPoint(x: x - 2.5, y: -18))
                    ctx.strokePath()
                }
            }
        case .milk:
            // 奶瓶：白瓶身 + 刻度 + 橙色瓶盖 + 奶嘴
            let body = CGPath(roundedRect: CGRect(x: -5, y: -7, width: 10, height: 16), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.96).cgColor)
            ctx.addPath(body)
            ctx.fillPath()
            ctx.setStrokeColor(rgb(0x9CC9E8).cgColor)
            ctx.setLineWidth(0.8)
            for y in [CGFloat(-1), 2, 5] {
                ctx.move(to: CGPoint(x: -4, y: y)); ctx.addLine(to: CGPoint(x: -1.5, y: y))
            }
            ctx.strokePath()
            ctx.setFillColor(rgb(0xF4A247).cgColor)
            ctx.fill(CGRect(x: -5.5, y: -10, width: 11, height: 3.5))
            ctx.setFillColor(rgb(0xF2C9A0).cgColor)
            ctx.fillEllipse(in: CGRect(x: -2.5, y: -15, width: 5, height: 6))
        case .water:
            // 透明水杯：杯身、水面、高光
            let glass = CGMutablePath()
            glass.move(to: CGPoint(x: -6.5, y: -9)); glass.addLine(to: CGPoint(x: 6.5, y: -9))
            glass.addLine(to: CGPoint(x: 5, y: 8)); glass.addLine(to: CGPoint(x: -5, y: 8)); glass.closeSubpath()
            ctx.setFillColor(rgb(0xDDF1FF, 0.55).cgColor)
            ctx.addPath(glass)
            ctx.fillPath()
            let water = CGMutablePath()
            water.move(to: CGPoint(x: -6, y: -3)); water.addLine(to: CGPoint(x: 6, y: -3))
            water.addLine(to: CGPoint(x: 5, y: 8)); water.addLine(to: CGPoint(x: -5, y: 8)); water.closeSubpath()
            ctx.setFillColor(rgb(0x6EC3F2, 0.75).cgColor)
            ctx.addPath(water)
            ctx.fillPath()
            ctx.setStrokeColor(rgb(0x7FB5D6).cgColor)
            ctx.setLineWidth(0.9)
            ctx.addPath(glass)
            ctx.strokePath()
            ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.8).cgColor)
            ctx.setLineWidth(1)
            ctx.move(to: CGPoint(x: -3.5, y: -6)); ctx.addLine(to: CGPoint(x: -2.8, y: 5))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // MARK: - Fish Treat & Swat

    /// 小鱼干：金黄鱼身 + 条纹 + 尾鳍 + 鱼眼；被咬掉的一端是一排圆弧缺口
    static func drawFishTreat(in ctx: CGContext, physics: CatPhysics) {
        guard let center = physics.fishPoint else { return }
        drawFish(in: ctx, at: center, bites: physics.fishBites)
    }

    static func drawFish(in ctx: CGContext, at center: CGPoint, bites: Int,
                         scale: CGFloat = 1, angle: CGFloat = -0.12, flipX: Bool = false) {
        let eaten = CGFloat(bites) / 3        // 0..1 从鱼头一侧往后啃
        guard eaten < 0.99 else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        if flipX || scale != 1 {
            ctx.scaleBy(x: flipX ? -scale : scale, y: scale)
        }
        let length: CGFloat = 30, height: CGFloat = 12
        // 只保留没被吃掉的部分：左边界是三个向右鼓的咬痕
        if eaten > 0 {
            let cut = -length / 2 + length * eaten * 0.8
            let clip = CGMutablePath()
            clip.move(to: CGPoint(x: cut, y: -height))
            let r = height * 2 / 6
            for i in 0..<3 {
                let cy = -height + r + CGFloat(i) * 2 * r
                clip.addArc(center: CGPoint(x: cut, y: cy), radius: r, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
            }
            clip.addLine(to: CGPoint(x: length, y: height))
            clip.addLine(to: CGPoint(x: length, y: -height))
            clip.closeSubpath()
            ctx.addPath(clip)
            ctx.clip()
        }
        // 尾鳍
        let tail = CGMutablePath()
        tail.move(to: CGPoint(x: length / 2 - 3, y: 0))
        tail.addLine(to: CGPoint(x: length / 2 + 7, y: -7))
        tail.addQuadCurve(to: CGPoint(x: length / 2 + 7, y: 7), control: CGPoint(x: length / 2 + 3, y: 0))
        tail.closeSubpath()
        ctx.setFillColor(rgb(0xE08A2E).cgColor)
        ctx.addPath(tail)
        ctx.fillPath()
        // 鱼身
        let body = CGMutablePath()
        body.move(to: CGPoint(x: -length / 2, y: 0))
        body.addQuadCurve(to: CGPoint(x: length / 2 - 2, y: 0), control: CGPoint(x: 0, y: -height))
        body.addQuadCurve(to: CGPoint(x: -length / 2, y: 0), control: CGPoint(x: 0, y: height))
        body.closeSubpath()
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        let colors = [rgb(0xFFD27A).cgColor, rgb(0xF2A93B).cgColor, rgb(0xC97A22).cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: -height / 2), end: CGPoint(x: 0, y: height / 2), options: [])
        }
        ctx.setStrokeColor(rgb(0xB8681C, 0.55).cgColor)
        ctx.setLineWidth(1)
        for x in [CGFloat(-3), 2, 7] {
            ctx.move(to: CGPoint(x: x, y: -5)); ctx.addQuadCurve(to: CGPoint(x: x, y: 5), control: CGPoint(x: x + 2.5, y: 0))
        }
        ctx.strokePath()
        ctx.restoreGState()
        // 鱼眼
        ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.95).cgColor)
        ctx.fillEllipse(in: CGRect(x: -length / 2 + 4, y: -2.6, width: 4, height: 4))
        ctx.setFillColor(rgb(0x2A1C10).cgColor)
        ctx.fillEllipse(in: CGRect(x: -length / 2 + 5, y: -1.8, width: 2.2, height: 2.2))
        ctx.restoreGState()
    }

    /// 出爪：爪尖后面两道速度线（黑猫的黑爪子拍出去也看得清）
    static func drawSwatStreak(in ctx: CGContext, physics: CatPhysics) {
        guard let streak = physics.swatStreak, streak.extension > 0.35 else { return }
        let paw = pet?.id == XiaoheiVector.petID ? XiaoheiDeskMotion(physics).handCenter(rightSide: streak.paw.x >= CatPhysics.seatAnchor.x) : streak.paw
        let shoulderX = CatPhysics.seatAnchor.x + physics.bodyShiftX.value + (paw.x < CatPhysics.seatAnchor.x ? -20 : 20)
        let dir = CGPoint(x: paw.x - shoulderX, y: paw.y - 182)
        let len = max(1, hypot(dir.x, dir.y))
        let back = CGPoint(x: -dir.x / len, y: -dir.y / len)
        let normal = CGPoint(x: -back.y, y: back.x)
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.75 * streak.extension).cgColor)
        ctx.setLineWidth(1.6)
        ctx.setLineCap(.round)
        for offset in [CGFloat(-6), 0, 6] {
            let start = CGPoint(x: paw.x + back.x * 9 + normal.x * offset, y: paw.y + back.y * 9 + normal.y * offset)
            let end = CGPoint(x: start.x + back.x * 14, y: start.y + back.y * 14)
            ctx.move(to: start); ctx.addLine(to: end)
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - Battery Badge

    /// 身体左下方的电量小图标：低电量红色、充电绿色带闪电
    static func drawBatteryBadge(in ctx: CGContext, physics: CatPhysics) {
        guard let battery = physics.batteryBadge else { return }
        // 放在身体左下外侧，宽身材的皮肤也压不到肩膀
        let origin = CGPoint(x: 84, y: 208)
        let low = !battery.onAC && battery.percent <= 20
        let color = battery.onAC ? rgb(0x4CC46A) : (low ? rgb(0xE5484D) : rgb(0xF2B63D))
        ctx.saveGState()
        // 低电量时一闪一闪
        if low { ctx.setAlpha(0.65 + 0.35 * abs(sin(physics.time * 2.5))) }
        let pill = CGPath(roundedRect: CGRect(x: origin.x - 4, y: origin.y - 3, width: 48, height: 16),
                          cornerWidth: 8, cornerHeight: 8, transform: nil)
        ctx.setFillColor(NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.13, alpha: 0.85).cgColor)
        ctx.addPath(pill)
        ctx.fillPath()
        let shell = CGRect(x: origin.x, y: origin.y + 1, width: 16, height: 8)
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.95, alpha: 1).cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(shell)
        ctx.setFillColor(NSColor(calibratedWhite: 0.95, alpha: 1).cgColor)
        ctx.fill(CGRect(x: shell.maxX, y: shell.midY - 1.5, width: 1.6, height: 3))
        let level = max(0.08, CGFloat(battery.percent) / 100)
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: shell.minX + 1.2, y: shell.minY + 1.2, width: (shell.width - 2.4) * level, height: shell.height - 2.4))
        let text = (battery.onAC ? "⚡" : "") + "\(battery.percent)%"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8.5, weight: .bold),
            .foregroundColor: NSColor(calibratedWhite: 0.97, alpha: 1)
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        PaperArt.attributed(string: text, attributes: attrs).draw(at: CGPoint(x: shell.maxX + 4, y: origin.y - 0.5))
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }
}
