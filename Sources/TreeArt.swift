import AppKit

extension WaterArt {
    private func timber(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
        let box = R(x: x - w / 2, y: y - 5, width: w, height: 16)
        A.round(box, 7, A.color(0xd68c52), false, A.color(0x703c29))
        A.round(box.insetBy(dx: 1, dy: 1).offsetBy(dx: 0, dy: -2), 6, A.color(0xffcd87), false, A.color(0x7e4b35))
        line(point(box.minX + 6, y - 4), point(box.maxX - 7, y - 4), point(x, y - 5), 0xffedbf, 2)
        for i in [-1.0, 1.0] {
            ellipse(oval(x + i * (w / 2 - 10), y + 2, 2, 2), 0xa45c3a)
            line(point(x + i * 7, y + 2), point(x + i * (w / 2 - 20), y + 3), point(x + i * w * 0.26, y), 0xe99a5b, 1.2)
        }
    }
    private func post(_ x: CGFloat, _ y: CGFloat, _ end: CGFloat) {
        let rect = R(x: x - 12, y: y, width: 24, height: end - y)
        A.round(rect, 4, A.color(0xffdfa1), false, A.color(0x764129))
        for i in stride(from: y + 4, to: end - 3, by: 5.0) {
            line(point(x - 11, i + 2), point(x + 11, i - 2), point(x + 3, i + 2), 0xc28550, 1.3)
            line(point(x - 10, i), point(x + 10, i - 4), point(x + 3, i), 0xfff0c8, 1.2)
        }
        line(point(x + 9, y + 4), point(x + 9, end - 3), point(x + 9, (y + end) / 2), 0x9e5026, 5, 0.24)
        for v in [y, end - 7] {
            A.round(R(x: x - 13, y: v, width: 26, height: 8), 3, A.color(0xb46a40), false, A.color(0x7c432c))
        }
    }
    private func nook() {
        A.round(R(x: 125, y: 235, width: 96, height: 76), 16, A.color(0x348f8c), false, A.color(0x24505a))
        A.round(R(x: 125, y: 235, width: 84, height: 76), 15, A.color(0x78c8b5), false, A.color(0x24505a))
        for s in [-1.0, 1.0] {
            c.move(to: point(167 + s * 14, 263))
            c.addQuadCurve(to: point(167 + s * 24, 250), control: point(167 + s * 25, 241))
            c.addLine(to: point(167 + s * 25, 271))
            c.closePath()
            c.setFillColor(A.color(0x493544).cgColor)
            c.fillPath()
        }
        ellipse(oval(167, 279, 28, 25), 0xffdfb4)
        ellipse(oval(167, 279, 26, 24), 0x493544)
        ellipse(oval(167, 294, 19, 4), 0x935556)
        line(point(149, 294), point(184, 294), point(167, 288), 0xffb17e, 3)
        for i in 0..<4 {
            ellipse(oval(134 + CGFloat(i) * 21, 244, 1.6, 1.6), 0xffefca)
        }
        timber(173, 233, 104)
    }
    func tower(_ swing: CGFloat) {
        ellipse(oval(135, 322, 104, 6), 0x211934, 0.23)
        timber(132, 312, 204)
        post(184, 105, 230)
        nook()
        post(89, 206, 309)
        timber(115, 202, 119)
        A.round(R(x: 65, y: 194, width: 99, height: 9), 4, A.color(0x68bba8), false, A.color(0x366461))
        line(point(73, 197), point(155, 197), point(110, 195), 0xcaf6cb, 1.6)
        timber(170, 102, 128)
        A.round(R(x: 110, y: 80, width: 120, height: 23), 11, A.color(0x358d8e), false, A.color(0x255460))
        A.round(R(x: 111, y: 77, width: 118, height: 22), 11, A.color(0x8bdbc2), false, A.color(0x255460))
        ellipse(oval(170, 90, 49, 7), 0x4aaca3)
        line(point(119, 82), point(220, 82), point(170, 76), 0xd9ffdf, 2)
        let b = DesktopTree.ball(at: swing)
        let pivot = TreeTrip.pivot
        ellipse(oval(pivot.x, pivot.y, 4, 3), 0x874537)
        line(pivot, b, point((pivot.x + b.x) / 2, (pivot.y + b.y) / 2), 0x683f33, 2.7)
        line(pivot, b, point((pivot.x + b.x) / 2, (pivot.y + b.y) / 2), 0xffda92, 1.15)
        c.saveGState()
        c.translateBy(x: b.x, y: b.y)
        c.rotate(by: -swing)
        for i in 0..<12 {
            c.rotate(by: .pi / 6)
            ellipse(oval(0, -8, 3.5, 4), 0xa34a3d)
        }
        ellipse(oval(0, 0, 10.7, 10.7), 0xff8264)
        ellipse(oval(-2, -2, 8.2, 7.5), 0xffac72)
        A.symbol("star.fill", oval(-1, -1, 6, 6), A.color(0xfff2b6))
        c.restoreGState()
    }
    func treeCat(_ trip: TreeTrip, reduced: Bool, motion: CatRenderer.WalkerPose? = nil, scale: CGFloat = 0.49) {
        let pose = motion ?? trip.pose(t, reduced: reduced)
        let pos = trip.feet
        if [.nap, .perch, .ready, .bat, .land].contains(trip.stage) {
            ellipse(oval(pos.x, pos.y, 30, 4), 0x30152a, 0.25)
        }
        c.saveGState()
        if pose.pose == .climb {
            // Rotate about the paw contact while transferring weight to or from the rope.
            let turn = trip.stage == .catchPost ? 1 - ease(trip.u) : trip.stage == .mount ? ease(trip.u) : 0
            c.translateBy(x: pos.x, y: pos.y)
            c.rotate(by: turn * .pi / 2)
            c.translateBy(x: -pos.x, y: -pos.y)
            DesktopPetArt.draw(pose, feet: pos, scale: scale, in: c,
                               anchor: CatRenderer.climbAnchor(wallOnRight: true))
        } else {
            DesktopPetArt.draw(pose, feet: pos, scale: scale, in: c)
        }
        c.restoreGState()
    }
    func cushionSeam() {
        // Upholstered lip in front of the paws.
        line(point(115, 93), point(225, 93), point(170, 103), 0x2b7477, 7)
        line(point(115, 92), point(225, 92), point(170, 102), 0x85d6b8, 6)
        for i in -5...5 {
            let x = CGFloat(i) * 9
            ellipse(oval(170 + x, 97 - x * x / 605, 1.5, 0.85), 0xffefc9)
        }
    }
}
