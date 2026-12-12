import AppKit

/// 键盘猫和漫游猫共用同一套脸。以双眼中点为原点，半脸宽为 50，纵轴向下。
struct CatRig {
    let fur: NSColor
    let shade: NSColor
    let ink: NSColor
    let iris: NSColor

    let spec: PetSpec
    let breed: CatBreed
    let art: BreedArt?
    let customEye: NSColor?

    init?(_ pet: PetSpec?, eye: EyeColorTheme? = nil) {
        guard let pet, let breed = pet.breedArt else { return nil }
        spec = pet
        self.breed = breed
        art = breed == .blue ? nil : BreedArt.load(pet.id)
        fur = breed.isPoint ? pet.secondaryColor : pet.mainColor
        ink = breed == .blue ? pet.accentColor : breed.outline
        shade = breed == .blue ? pet.secondaryColor : HexColor.mix(fur, ink, 0.22)
        if let classic = breed.classic, let eye, eye != classic.signatureEye {
            iris = eye.primaryColor
            customEye = eye.primaryColor
        } else {
            iris = pet.eyeColor
            customEye = nil
        }
        deskHeadScale = Self.deskHeadScale(for: pet)
    }

    struct Expression {
        var gait = false
        var yaw: CGFloat = 0
        var pitch: CGFloat = 0
        var fold: CGFloat = 0
        var twitch: CGFloat = 0
        var closure: CGFloat = 0
        var smiling = false
        var pupils: CGVector = .zero
        var dilation: CGFloat = 1
        var mouth: CGFloat = 0

        init() {}

        init(_ physics: CatPhysics) {
            gait = true
            yaw = physics.headYaw.value
            pitch = physics.headPitch.value
            fold = physics.earFold.value
            twitch = physics.earTwitch.value
            closure = physics.isBlissfulSquint ? 0.86 : physics.effectiveEyeClosure
            smiling = physics.isHappyClosedEyes
            let down = max(0, pitch) * 0.9
            pupils = CGVector(dx: physics.eyeGaze.point.x, dy: min(1, physics.eyeGaze.point.y + down))
            dilation = physics.pupilScale.value + physics.huntIntensity.value * 0.25
            mouth = physics.mouthOpen.value
        }
    }

    // 桌面使用屏幕点，漫游窗口还会放大一次。只在这里换算两套坐标。
    static let headAspect = CGSize(width: 1.02, height: 1.17)
    static func deskHeadScale(for pet: PetSpec) -> CGSize {
        let unit = CatRenderer.walkerHeadRadius(for: pet) / 46 * CatRenderer.walkerArtScale
        return CGSize(width: unit * headAspect.width, height: unit * headAspect.height)
    }

    let deskHeadScale: CGSize
    static let seatedHeight = (CatPhysics.seatAnchor.y + 11 - eyeLine) / CatRenderer.walkerArtScale
    static let eyeLine: CGFloat = 120

    func furLight(in ctx: CGContext, center: CGPoint, radius: CGFloat) {
        let colors = [NSColor.white.withAlphaComponent(0.105).cgColor, NSColor.white.withAlphaComponent(0).cgColor]
        guard let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: colors as CFArray, locations: [0, 1]) else { return }
        ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center,
                               endRadius: radius, options: [])
    }

    func paint(_ path: CGPath, in ctx: CGContext, color: NSColor, border: CGFloat = 0) {
        ctx.setFillColor(color.cgColor)
        ctx.addPath(path)
        if border > 0 {
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(border)
            ctx.drawPath(using: .fillStroke)
        } else {
            ctx.fillPath()
        }
    }

    func stroke(_ path: CGPath, in ctx: CGContext, width: CGFloat, color: NSColor? = nil) {
        ctx.setStrokeColor((color ?? ink).cgColor)
        ctx.setLineWidth(width)
        ctx.addPath(path)
        ctx.strokePath()
    }

    func withSide(_ side: CGFloat, in ctx: CGContext, draw: () -> Void) {
        ctx.saveGState()
        ctx.scaleBy(x: side, y: 1)
        draw()
        ctx.restoreGState()
    }

    static func center(_ physics: CatPhysics, seatX: CGFloat, breath: CGFloat) -> CGPoint {
        CGPoint(x: seatX + physics.bodyTilt.value * 36 + physics.headYaw.value * 7.5,
                y: eyeLine + physics.headOffsetY.value + physics.headPitch.value * 4.8 + breath * 1.1)
    }

    /// 轮廓经过耳根而不穿过内耳，转头时两耳随头骨收放。
    static func silhouette(_ face: Expression) -> CGPath {
        let path = CGMutablePath()
        let crown = -30 + face.pitch * 2
        path.move(to: CGPoint(x: -12, y: crown + 1))
        path.addQuadCurve(to: CGPoint(x: 12, y: crown + 1), control: CGPoint(x: 0, y: crown - 1.5))
        let right = earTip(1, face)
        path.addCurve(to: right, control1: CGPoint(x: 17, y: crown - 3),
                      control2: CGPoint(x: right.x - 7, y: right.y - 1))
        path.addCurve(to: CGPoint(x: 41, y: -14), control1: CGPoint(x: right.x + 6, y: right.y + 1),
                      control2: CGPoint(x: 43, y: -24))
        path.addCurve(to: CGPoint(x: 50, y: 7), control1: CGPoint(x: 47, y: -7), control2: CGPoint(x: 50, y: 0))
        path.addCurve(to: CGPoint(x: 0, y: 37), control1: CGPoint(x: 50, y: 27), control2: CGPoint(x: 31, y: 37))
        path.addCurve(to: CGPoint(x: -50, y: 7), control1: CGPoint(x: -31, y: 37), control2: CGPoint(x: -50, y: 27))
        path.addCurve(to: CGPoint(x: -41, y: -14), control1: CGPoint(x: -50, y: 0), control2: CGPoint(x: -47, y: -7))
        let left = earTip(-1, face)
        path.addCurve(to: left, control1: CGPoint(x: -43, y: -24), control2: CGPoint(x: left.x - 6, y: left.y + 1))
        path.addCurve(to: CGPoint(x: -12, y: crown + 1), control1: CGPoint(x: left.x + 7, y: left.y - 1),
                      control2: CGPoint(x: -17, y: crown - 3))
        path.closeSubpath()
        return path
    }

    private static func earTip(_ side: CGFloat, _ face: Expression) -> CGPoint {
        CGPoint(x: side * (35 + face.fold * 6) - face.yaw * 4,
                y: -38 + face.fold * 13 + face.pitch * 2 + side * (face.twitch + face.yaw * 2))
    }

    @discardableResult
    func drawHead(in ctx: CGContext, face: Expression, lobes: [CGPath] = []) -> CGPath {
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        let shape = headPath(face)
        if lobes.isEmpty {
            paint(shape, in: ctx, color: fur, border: 1.0)
        } else {
            let parts = [shape] + lobes
            for part in parts {
                paint(part, in: ctx, color: fur)
            }
            CatRenderer.strokeOuterOutline(in: ctx, parts, color: ink, width: 1.15)
        }
        ctx.addPath(shape)
        ctx.clip()
        if breed != .blue { drawPortrait(in: ctx, face: face) }
        furLight(in: ctx, center: CGPoint(x: -5, y: -16), radius: 65)
        let rim = CGMutablePath()
        rim.move(to: CGPoint(x: -50, y: 8))
        rim.addCurve(to: CGPoint(x: 50, y: 8), control1: CGPoint(x: -45, y: 42), control2: CGPoint(x: 45, y: 42))
        rim.addLine(to: CGPoint(x: 55, y: 41))
        rim.addLine(to: CGPoint(x: -55, y: 41))
        paint(rim, in: ctx, color: shade.withAlphaComponent(0.54))
        if breed != .blue {
            drawEars(in: ctx, face: face)
            ctx.restoreGState()
            stroke(shape, in: ctx, width: 1.1)
            return shape
        }
        for side: CGFloat in [-1, 1] {
            withSide(side, in: ctx) {
                let tip = Self.earTip(side, face)
                let ear = CGMutablePath()
                let root = CGPoint(x: 21, y: -25 + face.pitch * 2)
                ear.move(to: root)
                ear.addQuadCurve(to: CGPoint(x: side * tip.x - 1, y: tip.y + 3),
                                 control: CGPoint(x: 28, y: tip.y + 2))
                ear.addQuadCurve(to: CGPoint(x: 37, y: -15), control: CGPoint(x: 40, y: tip.y + 6))
                ear.addQuadCurve(to: root, control: CGPoint(x: 28, y: -24))
                paint(ear, in: ctx, color: shade)
                let crease = CGMutablePath()
                crease.move(to: CGPoint(x: side * tip.x - 2, y: tip.y + 3))
                crease.addQuadCurve(to: root, control: CGPoint(x: 28, y: tip.y + 4))
                crease.addQuadCurve(to: CGPoint(x: 30, y: -23), control: CGPoint(x: 26, y: -25))
                stroke(crease, in: ctx, width: 0.75)
            }
        }
        ctx.restoreGState()
        return shape
    }
}

extension CatRig {
    func drawFeatures(in ctx: CGContext, face: Expression) {
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if face.gait { ctx.translateBy(x: 0, y: 4.6) }
        let turn = face.yaw
        ctx.translateBy(x: turn * 13, y: face.pitch * 9)
        for side: CGFloat in [-1, 1] {
            withSide(side, in: ctx) {
                ctx.translateBy(
                    x: (breed == .blue ? 17.6 : 19.5) - side * turn * 1.8,
                    y: -side * turn * face.pitch * 2
                )
                let width: CGFloat = face.gait ? 1.14 : 1
                ctx.scaleBy(x: width - max(0, side * turn) * 0.18, y: 1)
                let eyeSize = CGFloat(spec.shape.eyeScale)
                ctx.scaleBy(x: eyeSize, y: eyeSize * (breed.almond ? 1.03 : 1))
                drawEye(in: ctx, face: face, side: side)
            }
            withSide(side, in: ctx) {
                ctx.scaleBy(x: 1 - side * turn * 0.29, y: 1)
                let whiskers = CGMutablePath()
                whiskers.move(to: CGPoint(x: 25, y: 11))
                whiskers.addQuadCurve(to: CGPoint(x: 40, y: 12.5), control: CGPoint(x: 33, y: 9))
                whiskers.addQuadCurve(to: CGPoint(x: 25, y: 11), control: CGPoint(x: 33, y: 10.5))
                whiskers.move(to: CGPoint(x: 25, y: 14))
                whiskers.addQuadCurve(to: CGPoint(x: 37, y: 20), control: CGPoint(x: 31, y: 14))
                whiskers.addQuadCurve(to: CGPoint(x: 25, y: 14), control: CGPoint(x: 31, y: 16))
                if spec.shape.curlyWhiskers {
                    let curl = CGMutablePath()
                    curl.move(to: CGPoint(x: 23, y: 12))
                    curl.addCurve(
                        to: CGPoint(x: 36, y: 10),
                        control1: CGPoint(x: 30, y: 7),
                        control2: CGPoint(x: 39, y: 17)
                    )
                    stroke(curl, in: ctx, width: 0.8)
                } else if breed != .sphynx {
                    paint(whiskers, in: ctx, color: breed.dark ? NSColor.white.withAlphaComponent(0.58) : ink)
                }
            }
        }
        ctx.translateBy(x: turn * 2, y: breed.flatFace ? -6 : 0)
        drawMuzzle(in: ctx, face: face)
        ctx.restoreGState()
    }

    private func drawMuzzle(in ctx: CGContext, face: Expression) {
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: -4, y: 6))
        nose.addCurve(to: CGPoint(x: 4, y: 6), control1: CGPoint(x: -4, y: 4), control2: CGPoint(x: 4, y: 4))
        nose.addCurve(to: CGPoint(x: 0, y: 9.5), control1: CGPoint(x: 4, y: 8), control2: CGPoint(x: 1.5, y: 9.5))
        nose.addCurve(to: CGPoint(x: -4, y: 6), control1: CGPoint(x: -1.5, y: 9.5), control2: CGPoint(x: -4, y: 8))
        paint(nose, in: ctx, color: noseTint, border: 0.55)
        let smile = CGMutablePath()
        smile.move(to: CGPoint(x: 0, y: 9))
        smile.addLine(to: CGPoint(x: 0, y: 12))
        for side: CGFloat in [-1, 1] {
            smile.move(to: CGPoint(x: 0, y: 12))
            smile.addQuadCurve(to: CGPoint(x: side * 9.5, y: breed.flatFace ? 18 : 14),
                               control: CGPoint(x: side * 4.5, y: breed.flatFace ? 10 : 18.6))
        }
        if face.mouth > 0.04 {
            let height = 3 + face.mouth * 8
            let rect = CGRect(x: -4, y: 13, width: 8, height: height)
            paint(CGPath(ellipseIn: rect, transform: nil), in: ctx, color: ink)
            ctx.setFillColor(CatRenderer.rgb(0xEB909C).cgColor)
            ctx.fillEllipse(in: CGRect(x: -3, y: rect.midY, width: 6, height: height * 0.46))
        }
        stroke(smile, in: ctx, width: 0.95)
    }

    private func drawEye(in ctx: CGContext, face: Expression, side: CGFloat) {
        // 半眨眼时上眼睑掠过虹膜，保留眼球弧度。
        let close = pow(min(1, max(0, face.closure)), 2.4)
        if face.smiling || close > 0.78 {
            let lid = CGMutablePath()
            lid.move(to: CGPoint(x: -7, y: 1))
            lid.addQuadCurve(to: CGPoint(x: 7, y: 1), control: CGPoint(x: 0, y: face.smiling ? -5 : 5))
            stroke(lid, in: ctx, width: 1.3)
            return
        }
        clipEyelid(in: ctx, close: close)
        let rect = CGRect(x: -8.3, y: -8.3, width: 16.6, height: 16.6)
        let eye = eyeContour(rect)
        let lash = CGMutablePath()
        lash.move(to: CGPoint(x: -6, y: rect.midY))
        lash.addQuadCurve(to: CGPoint(x: 9.6, y: rect.midY - rect.height * 0.24),
                          control: CGPoint(x: -1, y: rect.midY - rect.height * 0.96))
        lash.addLine(to: CGPoint(x: 6, y: rect.midY + 1))
        let iris = side > 0 ? spec.secondEyeColor ?? iris : iris
        paint(lash, in: ctx, color: ink)
        paint(eye, in: ctx, color: iris, border: 1.05)
        ctx.addPath(eye)
        ctx.clip()
        let colors = [HexColor.mix(iris, ink, 0.4).cgColor, iris.cgColor, HexColor.mix(iris, .white, 0.33).cgColor]
        let space = CGColorSpaceCreateDeviceRGB()
        if let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 0.48, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -8.4), end: CGPoint(x: 0, y: 8.4), options: [])
        }
        let radius = max(4.5, min(6.24, 5.65 * face.dilation))
        let pupilX = -0.75 + side * face.pupils.dx * 2.24
        let pupilY = (breed.almond ? 0.1 : -0.6) + face.pupils.dy * 2.18
        ctx.setFillColor(CatRenderer.rgb(0x211B26).cgColor)
        ctx.fillEllipse(in: CGRect(x: pupilX - radius, y: pupilY - radius, width: radius * 2, height: radius * 2))
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: pupilX + 3.1 - 1.45, y: pupilY - 4.4, width: 2.9, height: 2.9))
    }

    private func eyeContour(_ rect: CGRect) -> CGPath {
        guard breed.almond else { return CGPath(ellipseIn: rect, transform: nil) }
        let eye = CGMutablePath()
        eye.begin(-9, 3)
        eye.addCurve(to: CGPoint(x: 10, y: -4), control1: CGPoint(x: -7, y: -8),
                     control2: CGPoint(x: 1, y: -10))
        eye.addCurve(to: CGPoint(x: -9, y: 3), control1: CGPoint(x: 9, y: 8),
                     control2: CGPoint(x: -1, y: 10))
        eye.closeSubpath()
        return eye
    }

    private func clipEyelid(in ctx: CGContext, close: CGFloat) {
        guard close > 0.03 else { return }
        let opening = CGMutablePath()
        opening.move(to: CGPoint(x: -9, y: 0))
        opening.addQuadCurve(to: CGPoint(x: 9, y: 0), control: CGPoint(x: 0, y: -20 + close * 26))
        stroke(opening, in: ctx, width: 1.15)
        opening.addQuadCurve(to: CGPoint(x: -9, y: 0), control: CGPoint(x: 0, y: 22 * (1 - close)))
        ctx.addPath(opening)
        ctx.clip()
    }
}
