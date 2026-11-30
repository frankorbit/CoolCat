import AppKit
import CoreGraphics

// MARK: - Brawl Animation

/// 扭打那团烟尘的动画，照漫画的打法编排：
/// - 每一下命中都定格一小下（hitstop），烟尘被打得一扁一鼓、往旁边一滚；
/// - 「啪！」的爆炸星先冲过头，再抖两下缩回去；重击还有三道爪痕划过，白热冷却成橙红；
/// - 爪子尾巴从烟里一伸一缩，两双生气的眼睛在烟里打转，挨打那一下挤成「> <」；
/// - 毛和火星往外飞、带重力落下，地上扬起小尘团；最后「噗」地散开，撒一把小星星。
/// 节奏参考 pixelfx 的卡通 POW、爪击和定格（https://github.com/patch-gg/pixelfx ，MIT），画法全部重写成矢量 Q 版。
/// 整段只由时间算出来（不存状态）：屏幕上实时画、预览拼帧是同一套
struct BrawlFX {
    struct Hit {
        let time: CGFloat
        /// 打在烟尘边上的哪个方向
        let angle: CGFloat
        let label: String
        /// 重击：爆炸星更大、带三道爪痕
        let heavy: Bool
    }

    struct Poke {
        let start: CGFloat
        let angle: CGFloat
        /// 哪只猫的爪子（0 = 自家猫，1 = 客人）
        let fighter: Int
    }

    let duration: CGFloat
    let hits: [Hit]
    let pokes: [Poke]

    /// 命中定格多久
    static let hitStop: CGFloat = 0.07
    /// 爆炸星从冲出来到缩没的时长
    static let burstLife: CGFloat = 0.42
    /// 最后散开的那一下
    static let poofTime: CGFloat = 0.3
    private static let labels = ["啪！", "砰！", "喵！", "嗷！", "嘭！"]

    init(seed: UInt64, duration: CGFloat) {
        self.duration = duration
        var rng = SplitMix(seed: seed)
        var hits: [Hit] = []
        var time: CGFloat = 0.12
        var index = 0
        while time < duration - Self.poofTime - 0.2 {
            let heavy = index % 3 == 2
            hits.append(Hit(time: time, angle: rng.next() * 2 * .pi, label: Self.labels[Int(rng.next() * 5) % 5],
                            heavy: heavy))
            time += 0.3 + rng.next() * 0.16
            index += 1
        }
        self.hits = hits
        var pokes: [Poke] = []
        var pokeTime: CGFloat = 0.05
        while pokeTime < duration - Self.poofTime {
            pokes.append(Poke(start: pokeTime, angle: rng.next() * 2 * .pi, fighter: pokes.count % 2))
            pokeTime += 0.08 + rng.next() * 0.07
        }
        self.pokes = pokes
    }

    /// 动作时间：命中那一下停住（定格），之后接着走
    func motionTime(_ time: CGFloat) -> CGFloat {
        hits.reduce(time) { $0 - min(max(0, time - $1.time), Self.hitStop) }
    }

    /// 正在定格吗（挨打那一下眼睛挤成「> <」）
    func isFrozen(_ time: CGFloat) -> Bool {
        hits.contains { time >= $0.time && time < $0.time + Self.hitStop }
    }

    /// 最近一下命中过去多久了（烟尘被打扁、回弹用）
    func sinceLastHit(_ time: CGFloat) -> (since: CGFloat, hit: Hit)? {
        guard let hit = hits.last(where: { $0.time <= time }) else { return nil }
        return (time - hit.time, hit)
    }
}

/// 很小的确定性随机数：同一个种子每次排出同一场架（预览和屏幕上一致）
struct SplitMix {
    private var state: UInt64

    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> CGFloat {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return CGFloat(mixed >> 11) / CGFloat(1 << 53)
    }

    /// 不用存状态的随机数：同样的几个数进来，同样的数出去（边缘「沸腾」、火星方向用）
    static func hash(_ values: Int...) -> CGFloat {
        var generator = SplitMix(seed: values.reduce(UInt64(1469)) { $0 &* 31 &+ UInt64(bitPattern: Int64($1)) })
        return generator.next()
    }
}
