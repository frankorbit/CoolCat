import Foundation
import CoreGraphics

/// Pose in the portrait's original 512-point coordinates, projected onto the live keyboard.
struct XiaoheiDeskMotion {
    static let scale: CGFloat = 0.59
    static let top: CGFloat = 28
    static let center: CGFloat = 190
    struct Hand {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lift: CGFloat = 0
        var curl: CGFloat = 0
        var roll: CGFloat = 0
    }

    var shoulder = CGPoint.zero
    var neck = CGPoint.zero
    var roll: CGFloat = 0
    var yaw: CGFloat = 0
    var pitch: CGFloat = 0
    var blink: CGFloat = 0
    var gaze = CGPoint.zero
    var flutter: CGFloat = 0
    var mouth: CGFloat = 0
    var left = Hand()
    var right = Hand()

    init() {}

    private static func unit(_ v: CGFloat) -> CGFloat { min(1, max(0, v)) }

    // A raised wrist peaks just before the fingers fall. A held key stays down.
    private static func lift(_ age: CGFloat) -> CGFloat {
        guard age > 0 && age < 0.125 else { return 0 }
        let t = age < 0.05 ? age/0.05 : (0.125-age)/0.075
        return t*t*(3-2*t)
    }

    private static func rebound(_ age: CGFloat) -> CGFloat {
        guard age > 0 && age < 0.23 else { return 0 }
        return 1.6 * sin(age * 36) * exp(-age * 12) * (1 - age / 0.23)
    }

    init(_ p: CatPhysics) {
        let a = p.time - p.leftStrikeTime, b = p.time - p.rightStrikeTime
        func shock(_ delay: CGFloat) -> CGFloat {
            min(1, max(-0.55, Self.rebound(a-delay) + Self.rebound(b-delay)))
        }
        let breath = sin(p.time * 2.1)
        let lean = p.bodyTilt.value
        let squash = max(-3, min(8, (1 - p.bodySquash.value) * 30))
        shoulder.x = (p.bodyShiftX.value + lean * 14) / Self.scale
        shoulder.y = breath * 1.55 + squash + 4.4 * shock(0.095)
        neck.x = shoulder.x + lean * 18
        neck.y = breath * 2.3 + squash + 4.1 * shock(0.122) + p.headOffsetY.value * 0.95
        roll = min(0.19, max(-0.19, p.headTilt.value * 0.64 + lean * 0.22))
        yaw = min(1, max(-1, p.headYaw.value))
        pitch = min(1, max(-1, p.headPitch.value))
        blink = Self.unit(max(p.effectiveEyeClosure * 1.12, p.petHeadIntensity * 1.45))
        gaze = p.eyeGaze.point
        mouth = Self.unit(p.mouthOpen.value)
        flutter = shock(0.15) * 2.8 + min(2, max(-2, p.earTwitch.value * 5))

        // Separate hands on adjacent keys. Keep the midpoint when both hands converge.
        let l = p.leftPaw.point, r = p.rightPaw.point
        func hand(_ side: CGFloat, _ target: CGPoint, _ age: CGFloat) -> Hand {
            let rest = side < 0 ? CatPhysics.leftPawRest : CatPhysics.rightPawRest
            let d = hypot(target.x-rest.x, target.y-rest.y)
            let reach = 1 - exp(-d*d / 170)
            let raise = Self.lift(age)
            let click = side < 0 && p.leftPawOnMouse ? max(p.mousePressLeft.value,p.mousePressRight.value) : 0
            let press = Self.rebound(age - 0.097) + click * 0.6
            let homeX = Self.center + side * 55 * Self.scale
            let x = target.x - rest.x + (rest.x - homeX) * reach
            let y = target.y - rest.y - (side < 0 ? 20 : 17) * reach
            let travel = min(1, abs(x)/70)
            let liftHeight = -41 + 8*travel
            let offset = (y / Self.scale) * (1-raise) + liftHeight*raise + 5*press
            let tilt = min(0.53,max(-0.53,-x*0.006))
            return Hand(x: x / Self.scale, y: offset, lift: raise, curl: press,
                        roll: tilt*(1-raise) + side*raise*0.33)
        }
        left = hand(-1,l,a)
        right = hand(1,r,b)
        let separation = 110 + right.x - left.x
        let spread = max(0, 66 - separation) * Self.unit(1 - abs(left.y-right.y)/72)
        left.x -= spread/2
        right.x += spread/2
    }

    var headCenter: CGPoint {
        CGPoint(x: Self.center + neck.x * Self.scale, y: Self.top + (126 + neck.y)*Self.scale)
    }

    var mouthCenter: CGPoint {
        let x = (21*yaw + (-1.5 + 6*yaw)*(1-abs(yaw)*0.1))*Self.scale
        let y = (69 + pitch*4)*Self.scale
        return CGPoint(x: headCenter.x + x*cos(roll) - y*sin(roll),
                       y: headCenter.y + x*sin(roll) + y*cos(roll))
    }

    func handCenter(rightSide: Bool) -> CGPoint {
        let hand = rightSide ? right : left
        return CGPoint(x: Self.center + ((rightSide ? 55 : -55)+hand.x)*Self.scale,
                       y: Self.top + ((rightSide ? 365 : 369)+hand.y)*Self.scale)
    }
}
