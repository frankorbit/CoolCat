import AppKit

/// 顺序对应图鉴。四个经典选项仍可自由切换瞳色。
enum CatBreed: String, CaseIterable {
    case black = "classic-black"
    case siamese
    case silverTabby = "american-shorthair"
    case orangeWhite = "orange-white"
    case ragdoll
    case gold = "golden"
    case silver = "silver-shaded"
    case blue = "british-blue"
    case blueWhite = "british-bicolor"
    case fold = "scottish-fold"
    case orange = "orange-tabby"
    case exotic = "exotic-shorthair"
    case maine = "maine-coon"
    case persian
    case dragonLi = "dragon-li"
    case bengal
    case calico
    case tortie = "tortoiseshell"
    case tuxedo
    case white
    case cream = "cream-munchkin"
    case russian = "russian-blue"
    case devon = "devon-rex"
    case caramel = "caramel-devon"
    case smoke = "smoke-devon"
    case sphynx

    var classic: CatCoatTheme? {
        switch self {
        case .black: .classicBlack
        case .siamese: .siamese
        case .silverTabby: .shorthair
        case .orangeWhite: .orangeWhite
        default: nil
        }
    }

    var isPoint: Bool {
        self == .siamese || self == .caramel
    }

    var dark: Bool {
        self == .black || self == .tuxedo || self == .tortie
    }

    var flatFace: Bool {
        self == .persian || self == .exotic
    }

    var almond: Bool {
        [.siamese, .russian, .maine, .bengal, .dragonLi, .ragdoll, .sphynx, .devon, .smoke, .caramel].contains(self)
    }

    var bib: Bool {
        [.tuxedo, .blueWhite, .smoke, .calico, .orangeWhite, .ragdoll].contains(self)
    }

    var striped: Bool {
        [.dragonLi, .silverTabby, .orange, .exotic, .fold, .maine, .bengal, .orangeWhite, .cream].contains(self)
    }

    var tuft: Bool {
        self == .maine || self == .ragdoll || self == .persian || self == .cream
    }

    var largeEars: Bool {
        [.smoke, .devon, .caramel, .sphynx].contains(self)
    }

    var outline: NSColor {
        switch self {
        case .black, .tuxedo, .tortie: CatRenderer.rgb(0x191722)
        case .white, .persian, .silver: CatRenderer.rgb(0x877882)
        case .russian, .blueWhite, .smoke: CatRenderer.rgb(0x342E42)
        case .fold, .silverTabby: CatRenderer.rgb(0x53464B)
        case .sphynx, .devon, .cream: CatRenderer.rgb(0x9A5A49)
        case .orangeWhite, .orange, .gold, .exotic: CatRenderer.rgb(0x89472B)
        default: CatRenderer.rgb(0x432C30)
        }
    }
}

extension PetSpec {
    var breedArt: CatBreed? {
        if id == "british-blue", shape.earStyle != .round || style != .solid { return nil }
        return CatBreed(rawValue: id)
    }

    var usesBreedRig: Bool {
        breedArt != nil
    }
}

extension CatRig {
    static func resolve(_ profile: CatProfile, coat: CatCoatTheme) -> PetSpec? {
        if let spec = profile.petSpec { return spec }
        if let id = profile.petID { return PetLibrary.shared.pet(id: id) }
        return PetLibrary.shared.classicSpec(coat)
    }

    var noseTint: NSColor {
        if breed == .blue { return HexColor.mix(ink, shade, 0.45) }
        if breed.isPoint || breed == .black || breed == .russian || breed == .tortie {
            return CatRenderer.rgb(0x593946)
        }
        return CatRenderer.rgb(0xF59894)
    }

    var marking: NSColor {
        spec.accentColor
    }

    var light: NSColor {
        spec.secondaryColor
    }

    var tailTint: NSColor {
        breed.isPoint ? spec.mainColor : fur
    }

    var pawTint: NSColor {
        if breed.bib || breed == .silverTabby { return light }
        return tailTint
    }

    var walkerColors: CatRenderer.WalkerPalette {
        var palette = CatRenderer.WalkerPalette(body: fur, legs: fur, paws: pawTint, ears: tailTint,
                                                tail: tailTint, outline: ink, eye: iris, cute: true)
        if breed.striped { palette.stripe = marking; palette.tailBand = marking }
        if breed.bib || breed.striped { palette.belly = light }
        if breed == .calico { palette.calico = marking }
        return palette
    }

    func oval(_ ctx: CGContext, _ color: NSColor, _ rect: CGRect) {
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: rect)
    }

    func glow(_ ctx: CGContext, _ color: NSColor, at point: CGPoint, size: CGSize) {
        let colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors as CFArray,
            locations: [0, 1]
        ) else { return }
        ctx.saveGState()
        ctx.translateBy(x: point.x, y: point.y)
        ctx.scaleBy(x: size.width, y: size.height)
        ctx.drawRadialGradient(
            gradient,
            startCenter: .zero,
            startRadius: 0,
            endCenter: .zero,
            endRadius: 1,
            options: []
        )
        ctx.restoreGState()
    }
}
