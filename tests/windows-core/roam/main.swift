// 漫游逻辑的行为对照测试（Swift 一侧）：和 main.cpp 跑同一组脚本，逐行比输出。
// 和 Sources/CatRoam.swift、Trinkets.swift、Snowpack.swift 一起编译（run.sh），不改 Sources 里的代码：
// 随机数从 RoamDirector(random:) / Snowpack(random:) 注入同一个 LCG。
// 步长 1/64 秒：二进制里精确，float / double 两边累加的时刻完全一样，不会差一帧。
import CoreGraphics
import Foundation

/// 64 位 LCG（Knuth MMIX 常数），取高 53 位成 [0, 1)
final class Rng {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / 9_007_199_254_740_992.0
    }
}

let dt: CGFloat = 1.0 / 64.0
let stepsPerScenario = 16000

func f(_ v: CGFloat) -> String { String(format: "%.2f", Double(v)) }

func actName(_ a: RoamDirector.Activity?) -> String {
    guard let a else { return "nil" }
    switch a {
    case .trick(let kind, let t): return "trick(\(kind),\(f(t)))"
    case .walk(let toX, let run): return "walk(\(f(toX)),\(run ? 1 : 0))"
    case .peek(let p): return "peek(\(f(p.t)),\(f(p.hold)))"
    case .nap(let n): return "nap(\(f(n.t)),\(f(n.hold)))"
    case .crouch(let t, let d, _): return "crouch(\(f(t)),\(f(d)))"
    case .jump(let j): return "jump(\(f(j.t)),\(f(j.duration)))"
    case .stalk(let s): return "stalk(\(s.phase),\(f(s.t)))"
    case .pounce(let p): return "pounce(\(f(p.jump.t)),\(p.caught ? 1 : 0))"
    case .climb(let c): return "climb(\(f(c.y)))"
    case .sign: return "sign"
    case .shake(let s): return "shake(\(s.paw ? 1 : 0),\(f(s.t)))"
    case .knock(let k): return "knock(\(k.phase),\(f(k.t)))"
    case .kick(let k): return "kick(\(f(k.t)),\(f(k.angle)))"
    case .away: return "away"
    case .land(let t, let d, let skid): return "land(\(f(t)),\(f(d)),\(skid ? 1 : 0))"
    case .sit(let r): return "sit(\(f(r)))"
    case .fall(let vy): return "fall(\(f(vy)))"
    case .carried: return "carried"
    }
}

func evName(_ e: RoamEvent) -> String {
    switch e {
    case .leftSeat: return "leftSeat"
    case .arrivedHome: return "arrivedHome"
    case .landed: return "landed"
    case .caughtCursor: return "caughtCursor"
    case .missedCursor: return "missedCursor"
    case .releasedTrinket(let kind, let at, let vx): return "released(\(kind),\(f(at.x)),\(f(at.y)),\(f(vx)))"
    case .kickedFile(let angle, let dir): return "kicked(\(f(angle)),\(f(dir)))"
    case .kickTargetUnreachable: return "kickUnreachable"
    case .wentVisiting: return "wentVisiting"
    case .backFromVisit: return "backFromVisit"
    case .greeted: return "greeted"
    }
}

/// 窗口：号码 + 位置（屏幕坐标，y 向上）
struct Win {
    var no: Int
    var frame: CGRect
}

func windows(scenario: Int, step: Int) -> [Win] {
    var w1 = CGRect(x: 200, y: 60, width: 420, height: 240)
    var w2 = CGRect(x: 1250, y: 60, width: 450, height: 360)
    let w3 = CGRect(x: 1300, y: 60, width: 200, height: 760)
    // 窗口挪动：站在上面的猫跟着走或者掉下来，积雪滑落
    if scenario == 4 && step >= 6000 { w1.origin.x = 350 }
    if scenario == 1 && step >= 9000 { w2.origin.x = 1150 }
    var out = [Win(no: 1, frame: w1), Win(no: 2, frame: w2), Win(no: 3, frame: w3)]
    if scenario == 5 {
        // 窗口 2 关掉一会儿（站在上面的猫掉下来）；窗口 4 很高、没窗框可爬（上不去）
        if step >= 7000 && step < 7400 { out.remove(at: 1) }
        out.append(Win(no: 4, frame: CGRect(x: 1750, y: 60, width: 150, height: 840)))
    }
    return out
}

struct Driver {
    let scenario: Int
    var director: RoamDirector
    var trinkets = TrinketPhysics()
    var snow: Snowpack
    var kick: RoamKickTarget?
    var kickDone = false
    var lastPose: RoamPose = .stand
    var homeStreak = 0
    var demoIndex = 0
    /// 喂给 Snowpack.track 的步态相位：director.gaitPhase 在 C++ 里是 float、Swift 里是 double，一直累加下去
    /// 两边会差零点几弧度，落脚的那一帧可能差一帧（多踩一个脚印、多取一次随机数，之后雪块全对不上）。
    /// 这里用二进制精确的增量自己累加，两边一模一样
    var walkPhase: Double = 0

    init(scenario: Int) {
        self.scenario = scenario
        let rng = Rng(UInt64(1000 + scenario))
        let snowRng = Rng(UInt64(5000 + scenario))
        director = RoamDirector(random: { rng.next() })
        snow = Snowpack(random: { snowRng.next() })
    }

    mutating func run() {
        for s in 0..<stepsPerScenario {
            stepOnce(s)
        }
    }

    mutating func stepOnce(_ s: Int) {
        let t = Double(s) * Double(dt)
        let wins = windows(scenario: scenario, step: s)
        let scale: CGFloat = scenario == 4 ? 1.25 : (scenario == 5 ? 0.8 : 1)
        let floor = RoamSurface(id: 0, minX: 0, maxX: 1920, y: 60)
        let tops = wins.map { RoamSurface(id: $0.no * 8 + 1, minX: $0.frame.minX, maxX: $0.frame.maxX, y: $0.frame.maxY) }
        let w3 = wins.first { $0.no == 3 }!.frame
        let walls = [
            RoamWall(x: w3.minX, windowOnRight: true, minY: w3.minY, top: w3.maxY, surfaceID: 25),
            RoamWall(x: w3.maxX, windowOnRight: false, minY: w3.minY, top: w3.maxY, surfaceID: 25),
        ]
        var world = RoamWorld(floor: floor, windowTops: tops, seat: CGPoint(x: 960, y: 250),
                              homeRect: CGRect(x: 800, y: 60, width: 320, height: 230),
                              keyIdle: 40 + t, userActive: false, mustStayHome: false)
        world.scale = scale
        world.screenTop = 1100
        world.walls = walls
        world.knockAllowed = true
        world.snowySurfaces = snow.snowySurfaces

        switch scenario {
        case 1:
            // 自己溜达；中间打一下字叫它回来，再闲下来；开一小会儿会
            if s == 0 { director.goOutNow() }
            if s >= 4000 { world.keyIdle = Double(s - 4000) * Double(dt) }
            if s == 4000 { world.userActive = true }
            if s >= 12000 && s < 12100 { world.mustStayHome = true }
            // 机械飞爪：拎起来晃一会儿松开掉下去；再拎一次拎出屏幕（算串门去了），过一阵从左边回来
            if s >= 6000 && s < 6150 { director.hang(at: CGPoint(x: 1000 + CGFloat(s - 6000), y: 700)) }
            if s == 6150 { director.dropFromClaw() }
            if s >= 9500 && s < 9600 { director.hang(at: CGPoint(x: 500, y: 800 + CGFloat(s - 9500) * 3)) }
            if s == 9600 { director.carriedAway(edge: .left) }
            if s >= 9600 && s < 10500 { world.visitExit = .left }
        case 2:
            // 光标逗猫：慢慢晃，偶尔甩一下，偶尔离开屏幕
            if s == 0 { director.goOutNow() }
            if s >= 200 && Int(t) % 40 < 35 {
                var x = 960 + 600 * sin(0.35 * t)
                var vx = 600 * 0.35 * cos(0.35 * t)
                if Int(t) % 17 == 0 {
                    x += 400 * sin(6 * t)
                    vx += 2400 * cos(6 * t)
                }
                let y = 60 + 30 + 80 * max(0, sin(0.9 * t))
                world.cursor = CGPoint(x: CGFloat(x), y: CGFloat(y))
                world.cursorSpeed = CGFloat(abs(vx))
            }
        case 5:
            // 客人猫：不回座位，一直在外面；光标逗猫、在窗口顶上一起玩、窗口关掉掉下来、踢上不去的窗口上的文件、串门
            world.returnAfterTask = false
            if s == 0 { director.goOutNow() }
            if (s >= 100 && s < 3000) || s >= 12500 {
                var x = 960 + 600 * sin(0.35 * t)
                var vx = 600 * 0.35 * cos(0.35 * t)
                if Int(t) % 17 == 0 {
                    x += 400 * sin(6 * t)
                    vx += 2400 * cos(6 * t)
                }
                let y = 60 + 30 + 80 * max(0, sin(0.9 * t))
                world.cursor = CGPoint(x: CGFloat(x), y: CGFloat(y))
                world.cursorSpeed = CGFloat(abs(vx))
            }
            if s >= 3000 && s < 6000 {
                let tp = Double(s - 3000) * Double(dt)
                let inAir = Int(tp) % 7 == 3
                world.playmate = RoamPlaymate(pos: CGPoint(x: CGFloat(1475 + 150 * sin(0.7 * tp)), y: inAir ? 470 : 420),
                                              surfaceID: inAir ? nil : 17, speed: CGFloat(105 * cos(0.7 * tp)),
                                              homeAfter: false, hunting: Int(tp) % 5 < 2)
            }
            if s == 9000 && !kickDone { kick = RoamKickTarget(surfaceID: 33, x: 1820, halfWidth: 16, ready: true) }
            world.kickTarget = kick
            if s >= 11000 && s < 12500 { world.visitExit = .left }
        case 3:
            // 任务：跳台 → 举牌 → 踢文件 → 陪番茄钟（要爬窗框）→ 串门 → 打招呼 → 一起玩 → 停住 → agent 等你
            if s == 0 { director.hopNow() }
            if s >= 1500 && s < 3000 { world.signTarget = RoamSignTarget(surfaceID: 17, x: 1400) }
            if s == 3500 && !kickDone { kick = RoamKickTarget(surfaceID: 9, x: 500, halfWidth: 20, ready: false) }
            if s == 3600 { kick?.ready = true }
            if s == 4800 && kick != nil { kick = nil }
            world.kickTarget = kick
            if s >= 5500 && s < 8000 { world.focusSpot = RoamSignTarget(surfaceID: 25, x: 1400) }
            if s >= 8500 && s < 10000 { world.visitExit = .right }
            if s >= 10200 { world.greetSpot = RoamSignTarget(surfaceID: 0, x: 600) }
            if s >= 10500 && s < 13000 {
                let tp = Double(s - 10500) * Double(dt)
                world.playmate = RoamPlaymate(pos: CGPoint(x: CGFloat(700 + 350 * sin(0.5 * tp)), y: 60), surfaceID: 0,
                                              speed: CGFloat(175 * cos(0.5 * tp)), homeAfter: true,
                                              hunting: Int(tp) % 6 < 2)
            }
            if s >= 13500 && s < 13700 { world.holdStill = true }
            if s >= 14000 { world.needsAttention = true }
            if s >= 14800 { world.wanderAllowed = false }
        default:
            // 设置里的演示按钮：在家待够一秒就按下一个
            let demos = 7
            if director.isHome { homeStreak += 1 } else { homeStreak = 0 }
            if homeStreak >= 64 && demoIndex < demos {
                switch demoIndex {
                case 0: director.napNow()
                case 1: director.knockNow()
                case 2: director.peekNow(edge: .left)
                case 3: director.peekNow(edge: .bottom)
                case 4: director.hopNow()
                case 5: director.peekNow(edge: .right)
                default: director.goOutNow()
                }
                demoIndex += 1
                homeStreak = 0
            }
            world.keyIdle = 10
        }

        let events = director.update(dt: dt, world: world)
        for e in events {
            switch e {
            case .releasedTrinket(let kind, let at, let vx):
                trinkets.release(Trinket(rawValue: kind) ?? .pen, at: at, vx: vx, spin: vx * 0.05 + 3)
            case .landed:
                snow.puff(at: director.pos, surfaceID: director.surfaceID)
            case .kickedFile:
                kick = nil
                kickDone = true
            case .kickTargetUnreachable:
                kick?.surfaceID = 0
            default:
                break
            }
        }
        trinkets.update(dt: dt, surfaces: world.surfaces, walls: world.floor.minX...world.floor.maxX)
        var frames: [Int: CGRect] = [:]
        for w in wins { frames[w.no] = w.frame }
        snow.update(dt: dt, snowing: true, growTime: Snowpack.previewGrowTime, meltTime: Snowpack.previewMeltTime,
                    surfaces: world.windowTops, frames: frames, floorY: world.floor.y)
        let pose = director.pose
        let moving = pose == .walk || pose == .run || pose == .stalk
        if moving { walkPhase += pose == .run ? 0.375 : 0.1875 }
        snow.track(Snowpack.Walker(pos: director.pos, surfaceID: director.surfaceID, moving: moving, running: pose == .run,
                                   gaitPhase: CGFloat(walkPhase), facing: director.facing), k: scale)
        if pose != lastPose {
            if pose == .pawShake { snow.shakeOff(.paw, at: director.pos, facing: director.facing, k: scale) }
            if pose == .bodyShake { snow.shakeOff(.body, at: director.pos, facing: director.facing, k: scale) }
        }
        lastPose = pose

        if !events.isEmpty || s % 16 == 0 {
            var line = "\(scenario) \(s) \(pose) \(actName(director.activity)) \(f(director.pos.x)) \(f(director.pos.y))"
            line += " \(f(director.facing)) \(director.surfaceID.map(String.init) ?? "-") \(director.isHome ? 1 : 0)"
            line += " \(director.returning ? 1 : 0) \(director.budget) \(f(director.runBlend)) \(f(director.moveBlend))"
            line += " \(f(director.turnScale)) \(director.carriedTrinket.map(String.init) ?? "-")"
            line += " | " + events.map(evName).joined(separator: " ")
            line += " | \(trinkets.items.count)"
            if let first = trinkets.items.first {
                line += " \(f(first.pos.x)) \(f(first.pos.y)) \(first.resting ? 1 : 0)"
            }
            line += " | \(snow.prints.count) \(snow.clumps.count) \(f(snow.pawSnow)) \(snow.revision)"
            print(line)
        }
    }
}

for scenario in 1...5 {
    var driver = Driver(scenario: scenario)
    driver.run()
}
