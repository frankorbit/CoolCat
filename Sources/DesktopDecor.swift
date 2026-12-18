import AppKit

// Draw in the original flipped item coordinates. No new window, tracking area
// or input target is created by a cosmetic upgrade.
extension NSView {
    func drawFurnitureDecor(_ c: CGContext) {
        guard let panel = window as? DesktopItemPanel, let id = panel.furniture,
              let layout = panel.manager else { return }
        let p = layout.rest.pond.store.profile
        let theme = layout.previewTheme ?? p.style(id.rawValue)
        let windowStyle = (id == .bed && p.wallet.windowStyles?.contains(.cushion) == true) ||
            (id == .tunnel && p.wallet.windowStyles?.contains(.tunnel) == true)
        guard theme != nil || p.upgraded(id.rawValue) || windowStyle else { return }
        c.saveGState()
        defer { c.restoreGState() }
        let art = WaterArt(c,layout.rest.time)
        if p.upgraded(id.rawValue) { art.upgrade(id,layout.rest) }
        if windowStyle { art.windowCover(id) }
        if let theme {
            let lights = p.wallet.mutedLights != true && !layout.rest.pond.reduced &&
                (id == .tank || id == .bed) && p.style(id.rawValue) == "theme.night"
            let anchor: P?
            switch id {
            case .garden: anchor = point(113,208)
            case .scratch: anchor = point(140,110)
            case .dish: anchor = point(158,223)
            case .yarn: anchor = point(80,62)
            case .wand: anchor = point(180,142)
            case .fountain: anchor = point(132,137)
            case .tree: anchor = point(157,199)
            default: anchor = nil
            }
            art.finish(theme,layout.artworkBounds(id),winner:lights ? layout.victoryColor : nil,anchor:anchor)
        }
    }
}

extension WaterArt {
    private func stroke(_ x: CGFloat,_ y: CGFloat,_ u: CGFloat,_ v: CGFloat,_ color: Int,_ width: CGFloat) {
        line(point(x,y),point(u,v),point((x+u)/2,(y+v)/2),color,width)
    }
    private func bar(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ color: Int,_ edge: Int) {
        A.round(R(x:x,y:y,width:w,height:h),min(5,h/2),A.color(color),false,A.color(edge))
    }
    private func sparkle(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat,_ color: Int) {
        for i in 0..<4 {
            let a = CGFloat(i)*CGFloat.pi/2
            leaf(x,y,a,r*0.23,r,color)
        }
    }
    func finish(_ theme: String,_ crop: R,winner: Int?,anchor: P? = nil) {
        let night = theme == "theme.night"
        let forest = theme == "theme.forest"
        let tint = night ? (winner ?? 0x433881) : forest ? 0x2d9267 : 0xffb95f
        // Preserve the transparent edges and the original texture.
        c.saveGState()
        c.setBlendMode(.sourceAtop)
        c.setFillColor(A.color(tint,night ? 0.42 : 0.28).cgColor)
        c.fill(c.boundingBoxOfClipPath)
        c.restoreGState()
        let x = anchor?.x ?? (crop.midX + crop.width * 0.28)
        let y = anchor?.y ?? (crop.midY - crop.height * 0.20)
        let s = min(1.2,max(0.65,crop.width/126))
        c.saveGState()
        c.translateBy(x:x,y:y)
        c.scaleBy(x:s,y:s)
        if night {
            let gold = winner ?? 0xffda77
            c.setShadow(offset:.zero,blur:6,color:A.color(gold).cgColor)
            sparkle(0,0,10,gold)
            sparkle(10,-9,4,0xfff6cf)
            sparkle(-12,5,4,0xfff6cf)
            if let winner {
                for i in 0..<5 { ellipse(oval(-CGFloat(i)*15,17+sin(CGFloat(i))*3,3,3),winner) }
            }
        } else if forest {
            leaf(0,1,0.8,5,17,0x276744)
            leaf(0,1,-0.7,5,16,0x89ca50)
            ellipse(oval(-2,0,4,4),0xc33434)
            ellipse(oval(4,2,3.4,3.4),0xe55832)
            ellipse(oval(-3,-1.5,1,1),0xffeed1)
        } else {
            for i in 0..<6 { leaf(0,0,CGFloat(i)*CGFloat.pi/3,4,11,0xfff9dc) }
            ellipse(oval(0,0,4,4),0xff9232)
            ellipse(oval(-1,-1,1.5,1.5),0xffed98)
        }
        c.restoreGState()
    }
    func windowCover(_ id: Furniture) {
        if id == .bed {
            bar(25,120,100,19,0x82c5c2,0x416879)
            for x in stride(from: CGFloat(33), through: 119, by: 12) {
                stroke(x,123,x+4,135,0xfff5da,2)
            }
            bar(28,117,94,6,0xd4f3de,0x416879)
        } else {
            for x in [CGFloat(124),254] {
                bar(x,106,19,51,0xdd9953,0x874d2b)
                for y in [CGFloat(112),148] { stroke(x+1,y,x+18,y,0xffda8b,3) }
            }
            bar(146,100,104,9,0xf4bd7f,0x82502d)
        }
    }
    func upgrade(_ id: Furniture,_ rest: DesktopRest) {
        let cocoa = 0x693d27
        switch id {
        case .tank:
            bar(30,49,68,7,0x2e6171,0x123e53)
            bar(34,53,60,4,0xaffffa,0x388e99)
            for i in 0..<5 {
                ellipse(oval(40+12*CGFloat(i),55,2,1.5),0xffffff)
            }
            sparkle(112,82,5,0xfffcdb)
        case .box:
            bar(35,38,58,30,0xd98e4a,cocoa)
            for i in 0..<4 { bar(35+16*CGFloat(i),31,10,14,0xf7bb71,cocoa) }
            bar(30,61,68,7,0xffd290,cocoa)
            for x in [CGFloat(50),78] { bar(x-4,47,8,11,0x71422b,cocoa) }
            stroke(64,39,64,16,cocoa,2)
            bar(64,15,16,9,0xef6541,0xaa4226)
            let mouse = rest.pond.mouse
            let open = mouse.reveal(rest.pond.now, reduced: rest.pond.reduced)
            if open > 0 {
                A.sprite(7, oval(64 + mouse.side*9, 60 - 17*open, 21*open, 21*open), flip: true)
            }
        case .bed:
            bar(27,119,96,19,0xd67188,0x843853)
            for i in 0..<7 {
                stroke(32+12*CGFloat(i),132,40+12*CGFloat(i),123,0xffb9a3,2)
            }
            bar(27,117,96,7,0xffe8c6,0xaa6344)
            if rest.phase != .inBed {
                bar(44,76,62,18,0xffedcb,0xa96539)
                stroke(57,85,93,85,0xf5b79d,2)
            }
        case .dish:
            ellipse(oval(184,221,18,10),0x844c37)
            ellipse(oval(184,219,18,9),0xffedc4)
            ellipse(oval(185,219,10,5),0xf48658)
            ellipse(oval(190,218,1,1),0x582d34)
            for a in [CGFloat(-1),1] { leaf(178,219,-1.57+0.6*a,2,7,0xf48658) }
        case .yarn:
            let velocity = rest.yarn?.ball.velocity ?? .zero
            let side: CGFloat = velocity.x > 0 ? -1 : 1
            let rise = rest.pond.reduced ? 0 : max(-18,min(18,velocity.y*0.035))
            for (i,color) in [0xe85073,0xffc34e,0x48c5bd].enumerated() {
                let y = 68 + CGFloat(i)*4
                line(point(68+side*20,y),point(68+side*53,y-4+rise),point(68+side*34,y+8+rise/2),color,3)
            }
            sparkle(68+side*51,58+rise,5,0xffbd59)
        case .garden:
            line(point(77,180),point(45,112),point(40,148),0x38713a,4)
            leaf(54,144,-0.95,7,23,0x72ad42)
            leaf(47,132,0.8,6,21,0x88c755)
            for i in 0..<7 { leaf(45,111,CGFloat(i)*0.898,6,17,0xff7796) }
            ellipse(oval(45,111,7,7),0xffd454)
            let w = 5+sin(6*t)*1.8
            leaf(68,102,0.8,w,14,0x7660d5)
            leaf(68,102,-0.8,w,14,0xb06eea)
            stroke(68,96,68,104,0x472951,2)
        case .scratch:
            bar(53,50,18,65,0xe5b170,cocoa)
            for i in 0..<10 {
                let y = 57+CGFloat(i)*5.5
                stroke(54,y,70,y-4,0xb97742,2)
            }
            bar(49,46,26,9,0xe27859,cocoa)
        case .fountain:
            for side in [CGFloat(-1),1] {
                let end = point(108+25*side,124)
                let control = point(108+22*side,44+sin(t*3)*4)
                line(point(108,89),end,control,0x4fbfee,5,0.8)
                line(point(108,88),end,control,0xdfffff,2,0.9)
                ring(oval(end.x,124,4+sin(t*6),1.8),0xcaffff,0.8,1)
                sparkle(end.x,89,4,0xf2ffff)
            }
        case .litter:
            for x in [CGFloat(81),207] { bar(x,66,8,53,0xd29a59,cocoa) }
            for side in [CGFloat(-1),1] {
                let x = 148+side*76
                stroke(148,29,x,72,cocoa,15)
                stroke(148,28,x,71,0xd66c48,11)
                stroke(148,25,x,68,0xffb777,3)
            }
            sparkle(148,47,7,0xffcf49)
        case .wand:
            // The feathers themselves follow the live bell in WandArt.
            sparkle(119,85,6,0xffcf49)
        case .tunnel:
            let start = point(184,86), end = point(228,73), bend = point(188,48)
            line(start,end,bend,0x744229,37)
            line(start,end,bend,0xe7975a,32)
            ellipse(oval(228,73,13,17),0x854532)
            ring(oval(228,73,13,17),0xffc980,1,4)
            ellipse(oval(184,82,8,7),0x733e29)
            ring(oval(184,82,8,7),0xffdd95,1,2)
        case .tree:
            bar(181,66,15,29,0xf4ba79,cocoa)
            bar(156,131,65,12,0xfcb074,cocoa)
            bar(151,59,76,13,0xfbbd77,cocoa)
            bar(154,53,70,10,0xffdd98,cocoa)
            stroke(222,53,222,32,cocoa,2)
            bar(222,32,19,11,0xf57648,cocoa)
        }
    }
}
