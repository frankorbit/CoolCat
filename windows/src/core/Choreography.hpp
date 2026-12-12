#pragma once
// 从 Sources/Choreography.swift 翻译：跳舞导演（跟拍编舞）和空闲小动作导演。
// 不 include CatPhysics.hpp（CatPhysics 按值持有 DanceDirector / IdleDirector，互相 include 会成环）：
// 用到的 CatPhysics 静态锚点抄在下面 CatPhysicsAnchors 里，数值必须和 CatPhysics.swift 保持一致。
#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <vector>
#include "Geometry.hpp"
#include "KeyMap.hpp"
#include "Platform.hpp"

namespace coolcat {

/// CatPhysics.leftPawRest / rightPawRest / mouseBaseCenter 的副本（见文件头：避免循环 include）
struct CatPhysicsAnchors {
    static constexpr Pt leftPawRest{164, 235};
    static constexpr Pt rightPawRest{204, 235};
    static constexpr Pt mouseBaseCenter{78, 258};
};

/// 叠加在基础姿态上的偏移。导演只产出它，CatPhysics 负责把它揉进各个弹簧目标里。
struct PoseOverlay {
    float bodyShiftX = 0;
    float bodyTilt = 0;
    /// 正值 = 压扁（蹲），负值 = 拉长（伸）
    float squash = 0;
    float headOffsetY = 0;
    float headTilt = 0;
    float headYaw = 0;
    float headPitch = 0;
    /// 非 nil 时覆盖爪子目标（画布坐标）；权重 0..1 表示从默认位置往这里拉多少，用于淡入淡出
    std::optional<Pt> leftPaw;
    std::optional<Pt> rightPaw;
    float leftPawWeight = 1;
    float rightPawWeight = 1;
    float earFold = 0;
    /// 0..1 张嘴（唱歌 / 打哈欠）
    float mouthOpen = 0;
    /// 尾巴摆幅倍数增量
    float tailBoost = 0;
    /// 0..1 额外的闭眼程度（> 0.6 时画成弯弯的笑眼）
    float eyeClosure = 0;
    /// 是否接管视线（转头看尾巴、东张西望）
    bool overridesGaze = false;
    /// 爪子按键时点亮的键
    std::optional<PhysicalKey> pressedKey;

    static const PoseOverlay none;

    /// 进出舞蹈时按比例淡入；爪子按权重从默认位置平滑拉过去，不会突然跳
    PoseOverlay scaled(float k) const {
        PoseOverlay p = *this;
        p.bodyShiftX *= k; p.bodyTilt *= k; p.squash *= k;
        p.headOffsetY *= k; p.headTilt *= k; p.headYaw *= k; p.headPitch *= k;
        p.earFold *= k; p.mouthOpen *= k; p.tailBoost *= k; p.eyeClosure *= k;
        p.leftPawWeight *= k; p.rightPawWeight *= k;
        if (k < 0.5f) p.pressedKey = std::nullopt;
        return p;
    }

    /// 两个姿态之间插值（换舞步时交叉淡化）。只有一方有爪子覆盖时，用权重淡入/淡出
    static PoseOverlay blend(const PoseOverlay& a, const PoseOverlay& b, float t) {
        auto mix = [t](float x, float y) { return x + (y - x) * t; };
        struct PawMix {
            std::optional<Pt> paw;
            float weight;
        };
        auto mixPaw = [&](const std::optional<Pt>& pa, float wa, const std::optional<Pt>& pb, float wb) -> PawMix {
            if (pa && pb) return {Pt{mix(pa->x, pb->x), mix(pa->y, pb->y)}, mix(wa, wb)};
            if (pa) return {pa, wa * (1 - t)};
            if (pb) return {pb, wb * t};
            return {std::nullopt, 1};
        };
        PoseOverlay p;
        p.bodyShiftX = mix(a.bodyShiftX, b.bodyShiftX); p.bodyTilt = mix(a.bodyTilt, b.bodyTilt);
        p.squash = mix(a.squash, b.squash); p.headOffsetY = mix(a.headOffsetY, b.headOffsetY);
        p.headTilt = mix(a.headTilt, b.headTilt); p.headYaw = mix(a.headYaw, b.headYaw);
        p.headPitch = mix(a.headPitch, b.headPitch); p.earFold = mix(a.earFold, b.earFold);
        p.mouthOpen = mix(a.mouthOpen, b.mouthOpen); p.tailBoost = mix(a.tailBoost, b.tailBoost);
        p.eyeClosure = mix(a.eyeClosure, b.eyeClosure);
        const PawMix left = mixPaw(a.leftPaw, a.leftPawWeight, b.leftPaw, b.leftPawWeight);
        p.leftPaw = left.paw; p.leftPawWeight = left.weight;
        const PawMix right = mixPaw(a.rightPaw, a.rightPawWeight, b.rightPaw, b.rightPawWeight);
        p.rightPaw = right.paw; p.rightPawWeight = right.weight;
        p.pressedKey = t < 0.5f ? a.pressedKey : b.pressedKey;
        return p;
    }
};

inline const PoseOverlay PoseOverlay::none{};

// MARK: - Dance

enum class DanceMove {
    headBob,
    sway,
    raiseTheRoof,
    bounce,
    conductor,
    shimmy,
    headbang,
    // 舒缓
    gentleSway,
    dreamyCircle,
    slowNod,
    concertWave,
    rocking,
};

inline const char* rawValue(DanceMove move) {
    switch (move) {
        case DanceMove::headBob: return "点头";
        case DanceMove::sway: return "左右摇摆";
        case DanceMove::raiseTheRoof: return "举爪蹦迪";
        case DanceMove::bounce: return "原地弹跳";
        case DanceMove::conductor: return "指挥家";
        case DanceMove::shimmy: return "抖肩";
        case DanceMove::headbang: return "甩头";
        case DanceMove::gentleSway: return "轻轻摇摆";
        case DanceMove::dreamyCircle: return "梦游画圈";
        case DanceMove::slowNod: return "慢慢点头";
        case DanceMove::concertWave: return "演唱会挥手";
        case DanceMove::rocking: return "摇椅";
    }
    return "";
}

inline const std::vector<DanceMove>& DanceMoveAllCases() {
    static const std::vector<DanceMove> all = {
        DanceMove::headBob,     DanceMove::sway,         DanceMove::raiseTheRoof, DanceMove::bounce,
        DanceMove::conductor,   DanceMove::shimmy,       DanceMove::headbang,     DanceMove::gentleSway,
        DanceMove::dreamyCircle, DanceMove::slowNod,     DanceMove::concertWave,  DanceMove::rocking,
    };
    return all;
}

inline std::optional<DanceMove> DanceMoveFromRaw(const std::string& raw) {
    for (DanceMove move : DanceMoveAllCases()) {
        if (raw == rawValue(move)) return move;
    }
    return std::nullopt;
}

inline bool isCalm(DanceMove move) {
    switch (move) {
        case DanceMove::gentleSway:
        case DanceMove::dreamyCircle:
        case DanceMove::slowNod:
        case DanceMove::concertWave:
        case DanceMove::rocking:
            return true;
        default:
            return false;
    }
}

/// 冲击曲线的舞步比正弦曲线更接近阶跃，弹簧追上它要更久：在通用提前量之外再提前这么多秒，峰值才正好落在拍点上
/// （用跳舞时的弹簧参数实测：通用 50ms + 额外 50ms → 峰值误差 0ms）
inline float extraSpringLead(DanceMove move) { return isCalm(move) ? 0 : 0.05f; }

/// 卡点曲线。正弦曲线在拍点那一刻速度为零、动作最软，看不出"哪一下是拍"；
/// 这里的曲线把大部分位移集中在拍点前很短的一段里，拍点上急停到位，之后慢慢回去——弹簧再带一点过冲，就是"卡点"的那一下。
/// local = 拍内进度 0..1（0 = 刚好在拍点上）
struct BeatShape {
    /// 冲击：拍点上为 1，之后慢慢回落到 0；下一拍前 attack 拍内加速冲回 1
    static float hit(float local, float attack = 0.14f) {
        const float release = 1 - attack;
        if (local < release) return std::pow(1 - local / release, 2.2f);
        const float t = (local - release) / attack;
        return t * t;
    }

    /// 两侧切换（偶数拍在 +1 一侧、奇数拍在 -1 一侧）：大部分时间停在一侧、微微回收，
    /// 下一拍前 attack 拍内加速甩到另一侧，拍点上到位
    static float swing(float beatFloat, float attack) {
        const float beat = std::floor(beatFloat);
        const float local = beatFloat - beat;
        const float side = static_cast<int>(beat) % 2 == 0 ? 1.0f : -1.0f;
        const float release = 1 - attack;
        if (local < release) return side * (1 - 0.12f * local / release);
        const float t = (local - release) / attack;
        const float from = side * 0.88f;
        return from + (-side - from) * t * t;
    }

    /// 抬起再砸下：拍点后抬起（0 = 落着，1 = 抬到最高），停一会儿，下一拍前加速落下，拍点上砸到底
    static float liftSlam(float local, float attack = 0.16f) {
        const float release = 1 - attack;
        if (local < 0.4f) {
            const float t = local / 0.4f;
            return 1 - (1 - t) * (1 - t);
        }
        if (local < release) return 1;
        const float t = (local - release) / attack;
        return 1 - t * t;
    }

    /// 两只爪子轮流：even = true 的那只在偶数拍上冲到位，另一只在奇数拍。返回这一只当前的冲击值
    static float alternatingHit(float beatFloat, bool even, float attack) {
        const float beat = std::floor(beatFloat);
        const float local = beatFloat - beat;
        const float release = 1 - attack;
        // 回落阶段属于刚过去的这一拍，冲刺阶段属于马上要到的下一拍
        const int owner = local < release ? static_cast<int>(beat) : static_cast<int>(beat) + 1;
        if ((owner % 2 == 0) != even) return 0;
        return hit(local, attack);
    }

    /// 小节里的重拍加重：第 1 拍最重，第 3 拍次之。downbeat = 小节第一拍的拍号余数；nil = 还不知道，不加重
    static float accent(int beat, std::optional<int> downbeat) {
        if (!downbeat) return 1;
        switch (((beat - *downbeat) % 4 + 4) % 4) {
            case 0: return 1.2f;
            case 2: return 1.08f;
            default: return 0.95f;
        }
    }
};

/// 跟着节拍编舞：每 8 拍换一个舞步；能量低时动作收敛，高潮时更夸张。
///
/// 时序约定（beatPhase = k·2π 就是第 k 拍）：每个舞步的"重音"——最低点、摆到最远、爪子落桌、举到最高、
/// 指挥落点——都落在整拍上；拍与拍之间是过渡。两拍/四拍一循环的舞步，重音落在其中的某几拍上。
struct DanceDirector {
    /// Swift 里是 private(set)：外部只读，不要直接改（用 force）
    DanceMove move = DanceMove::headBob;

private:
    int moveStartBeat = 0;
    /// 换舞步时的上一个舞步及切换时的相位，用 1 拍交叉淡化（重音在整拍上，正好是切换点，硬切会跳）
    struct Previous {
        DanceMove move;
        float phase;
    };
    std::optional<Previous> previous;
    // Swift 的 SystemRandomNumberGenerator → Platform.hpp 的全局随机源
    int beatsPerMove = 8;

public:
    /// - Parameters:
    ///   - beatPhase: 累计节拍相位（每拍 2π），已含弹簧提前量
    ///   - headLead: 头部转动/俯仰额外提前的相位（这两个弹簧比身体更"肉"）（Swift 默认 0；C++ 默认参数只能放末尾，调用方显式传）
    ///   - energy: 0..1 音乐能量（响度）
    ///   - kick: 0..1 刚检测到、且落在拍上的鼓点冲击，衰减中
    ///   - seatX: 当前坐姿锚点 x（含身体位移）
    ///   - arousal: 0..1 歌曲能量感（舒缓 ↔ 激烈），决定从哪组舞步里挑
    ///   - rhythm: 0..1 节奏强度（鼓点网格有多清晰）
    ///   - downbeat: 小节第一拍的拍号余数（0..3）；nil = 还没认出来。换舞步对齐到小节开头，重拍加重
    ///   - steady: 速度稳不稳。速度乱跳时只跳平滑的舒缓舞步（连拍子都没有，有节奏的舞步只会乱点头）
    ///   - snap: 0..1 相位准不准决定的动作软硬（见 evaluate）。准 → 冲击曲线卡点；不准 → 平滑曲线，误差不显眼
    PoseOverlay pose(float beatPhase, float headLead, float energy, float kick, float seatX,
                     float arousal = 0.6f, float rhythm = 0.5f, std::optional<int> downbeat = std::nullopt,
                     float bpm = 120, bool steady = true, float snap = 1) {
        const int beat = static_cast<int>(beatPhase / (2 * kPi));
        // 认出小节后只在小节第一拍换舞步（像真人跳舞一样跟着乐句走）；没认出来就照旧每 8 拍换
        const bool barStart = downbeat ? ((beat - *downbeat) % 4 + 4) % 4 == 0 : true;
        // 情绪明显变了（安静段落 ↔ 副歌），不用等满 8 拍就换一组舞步
        const bool strongBeat = isStrongBeat(rhythm, arousal);
        const bool moodMismatch = steady
            ? (arousal < 0.3f && !isCalm(move) && !strongBeat)
                || ((arousal > 0.7f || strongBeat) && (isCalm(move) || (strongBeat && move == DanceMove::sway)))
            : !isCalm(move);
        // 相位校正可能让拍号回退一格，不当作"重新开始"；明显回退（切歌重置）才换舞步。
        // 拍子丢了要马上收成柔和舞步，不等小节开头
        if ((beat - moveStartBeat >= beatsPerMove && barStart) || beat < moveStartBeat - 1
            || (moodMismatch && (!steady || (beat != moveStartBeat && barStart)))) {
            previous = Previous{move, beatPhase};
            moveStartBeat = beat;
            move = nextMove(energy, arousal, rhythm, steady);
        }
        auto full = [&](DanceMove m) {
            // 额外提前量只给冲击曲线；软的正弦曲线用通用提前量就够了
            const float phase = beatPhase + extraSpringLead(m) * snap * bpm / 60 * 2 * kPi;
            PoseOverlay p = evaluate(m, phase, energy, kick, seatX, downbeat, snap);
            if (headLead != 0) {
                const PoseOverlay head = evaluate(m, phase + headLead, energy, kick, seatX, downbeat, snap);
                p.headYaw = head.headYaw;
                p.headPitch = head.headPitch;
            }
            return p;
        };
        PoseOverlay result = full(move);
        if (previous) {
            const float t = (beatPhase - previous->phase) / (2 * kPi);  // 切换后过了几拍
            if (t >= 1 || t < 0) {
                previous = std::nullopt;
            } else {
                const float eased = t * t * (3 - 2 * t);
                result = PoseOverlay::blend(full(previous->move), result, eased);
            }
        }
        return result;
    }

    /// 纯函数：某个舞步在某个相位的姿态
    /// - Parameter snap: 0..1 动作有多"硬"。1 = 冲击曲线卡点；0 = 平滑的正弦曲线。
    ///   相位抖动大时用软的：踩在拍附近、但不把误差放大
    static PoseOverlay evaluate(DanceMove move, float phi, float energy, float kick, float seatX,
                                std::optional<int> downbeat = std::nullopt, float snapIn = 1) {
        const float beatFloat = phi / (2 * kPi);
        const int beatIndex = static_cast<int>(std::floor(beatFloat));
        const float local = beatFloat - std::floor(beatFloat);  // 0..1 拍内进度
        const float snap = std::max(0.0f, std::min(1.0f, snapIn));
        /// soft → hard 按 snap 插值
        auto blend = [snap](float soft, float hard) { return soft + (hard - soft) * snap; };
        // 重拍加重：回落阶段算刚过去的那一拍，冲刺阶段算马上要到的那一拍
        const float accent = BeatShape::accent(local < 0.86f ? beatIndex : beatIndex + 1, downbeat);
        // 拍点冲击：拍点上为 1（最低/最远），之后回落，下一拍前加速冲回来。
        // 冲刺很短，弹簧追不满（实测只到正弦曲线振幅的 77%），乘 1.3 补回原来的幅度
        const float softDip = (1 + std::cos(local * 2 * kPi)) / 2;
        const float dip = blend(softDip, BeatShape::hit(local) * 1.3f) * accent + kick * 0.2f;
        const float e = 0.55f + energy * 0.65f;
        // 两侧切换：偶数拍在 +1、奇数拍在 -1，拍点前甩过去（软的时候是两拍一个来回的余弦）
        const float softSwing = std::cos(phi * 0.5f);
        const float swing = blend(softSwing, BeatShape::swing(beatFloat, 0.3f));
        const float shoulderY = 178;
        const float restY = 235;

        PoseOverlay p;
        p.eyeClosure = 0.85f;
        switch (move) {
            case DanceMove::headBob: {
                p.headOffsetY = dip * 8 * e;
                p.headPitch = dip * 0.25f * e;
                p.headTilt = swing * 0.1f * e;
                // 两只爪子轮流：拍后抬起、拍上砸回桌面（左爪砸在奇数拍，右爪砸在偶数拍）
                const float lift = BeatShape::liftSlam(local);
                // 整个拍间抬起的都是下一拍要砸下的那只
                const bool leftTurn = (beatIndex + 1) % 2 != 0;
                const float half = std::sin(phi * 0.5f);  // 软：两拍一个来回的半正弦
                p.leftPaw = Pt{CatPhysicsAnchors::leftPawRest.x,
                               restY - 7 * blend(std::max(0.0f, -half), leftTurn ? lift : 0)};
                p.rightPaw = Pt{CatPhysicsAnchors::rightPawRest.x,
                                restY - 7 * blend(std::max(0.0f, half), leftTurn ? 0 : lift)};
                p.tailBoost = 0.4f;
                break;
            }
            case DanceMove::sway: {
                // 摇摆要有律动感：甩过去的时间长一些（半拍），不像点头那样硬
                const float swing = blend(softSwing, BeatShape::swing(beatFloat, 0.5f));
                p.bodyShiftX = swing * 11 * e;
                p.bodyTilt = swing * 0.09f * e;
                p.headTilt = -swing * 0.12f * e;
                p.headOffsetY = dip * 2.5f;
                p.tailBoost = 0.8f;
                break;
            }
            case DanceMove::raiseTheRoof: {
                // 两只爪子轮流往上顶：偶数拍左爪冲到最高，奇数拍右爪；拍点前加速顶上去、拍点上到顶
                // 爪子要从桌面举过头顶（约 110pt），冲刺给 0.35 拍，路程太长时弹簧跟不上
                const float leftUp = blend(std::pow(std::max(0.0f, softSwing), 1.5f),
                                           BeatShape::alternatingHit(beatFloat, true, 0.35f) * std::min(1.1f, accent));
                const float rightUp = blend(std::pow(std::max(0.0f, -softSwing), 1.5f),
                                            BeatShape::alternatingHit(beatFloat, false, 0.35f) * std::min(1.1f, accent));
                const float topY = shoulderY - 44 * e;
                p.leftPaw = Pt{CatPhysicsAnchors::leftPawRest.x + (seatX - 38 - CatPhysicsAnchors::leftPawRest.x) * leftUp,
                               restY + (topY - restY) * leftUp};
                p.rightPaw = Pt{CatPhysicsAnchors::rightPawRest.x + (seatX + 40 - CatPhysicsAnchors::rightPawRest.x) * rightUp,
                                restY + (topY - restY) * rightUp};
                p.headOffsetY = dip * 3;
                p.headTilt = -swing * 0.1f * e;
                p.mouthOpen = dip * 0.8f;
                p.eyeClosure = 0.7f;
                p.tailBoost = 1.0f;
                break;
            }
            case DanceMove::bounce: {
                p.squash = dip * 0.13f * e;
                p.headOffsetY = dip * 11 * e;
                p.earFold = dip * 0.4f;
                // 拍间弹起、拍上砸下
                const float lift = blend(1 - softDip, BeatShape::liftSlam(local));
                p.leftPaw = Pt{CatPhysicsAnchors::leftPawRest.x - 2, restY - lift * 10};
                p.rightPaw = Pt{CatPhysicsAnchors::rightPawRest.x + 2, restY - lift * 10};
                p.tailBoost = 1.2f;
                break;
            }
            case DanceMove::conductor: {
                // 右爪画 8 字指挥：每拍的最低点（指挥的"落点"）正好在整拍上，头跟着爪子转
                const float arc = phi * 0.5f + kPi / 4;
                // 竖直方向用冲击曲线：拍点上"啪"地落到最低，之后慢慢提起
                p.rightPaw = Pt{seatX + 36 + std::cos(arc) * 14,
                                blend(150 + std::cos(phi) * 10, 140 + BeatShape::hit(local, 0.2f) * 20)};
                p.headYaw = std::cos(arc) * 0.3f;
                p.headTilt = std::sin(arc) * 0.08f;
                p.headOffsetY = dip * 2;
                p.mouthOpen = dip * 0.5f;
                p.tailBoost = 0.5f;
                break;
            }
            case DanceMove::shimmy: {
                // 每拍抖一个来回（整拍和半拍各到一侧）：4Hz 的半拍抖动弹簧跟不上，幅度会被吃掉一半
                // 方一点的来回：两端停得久、中间过得快，抖得更利落
                const float shake = blend(std::cos(phi), std::tanh(2.2f * std::cos(phi)) / std::tanh(2.2f));
                p.bodyShiftX = shake * 8 * e;
                p.bodyTilt = shake * 0.05f * e;
                p.headTilt = -shake * 0.06f;
                p.earFold = (0.08f + shake * 0.17f) * e;
                p.headOffsetY = dip * 2;
                p.tailBoost = 1.4f;
                break;
            }
            // ---- 舒缓舞步：平滑、两拍/四拍一循环，摆到最远处落在整拍上 ----
            case DanceMove::gentleSway: {
                const float slow = std::cos(phi * 0.25f);  // 四拍一个来回，第 0、2 拍摆到最远
                const float calm = 0.8f + energy * 0.4f;
                p.bodyShiftX = slow * 7 * calm;
                p.bodyTilt = slow * 0.05f * calm;
                p.headTilt = -slow * 0.1f * calm;
                p.earFold = 0.2f;
                p.eyeClosure = 0.95f;
                p.tailBoost = 0.3f;
                break;
            }
            case DanceMove::dreamyCircle: {
                const float a = phi * 0.25f;
                p.headYaw = std::cos(a) * 0.28f;
                p.headPitch = std::sin(a) * 0.18f;
                p.headTilt = std::cos(a) * 0.07f;
                p.bodyShiftX = std::cos(a) * 3;
                p.earFold = 0.15f;
                p.eyeClosure = 0.95f;
                p.tailBoost = 0.2f;
                break;
            }
            case DanceMove::slowNod: {
                const float nod = (1 - std::cos(phi * 0.5f)) / 2;  // 两拍点一次，奇数拍点到最低
                p.headOffsetY = nod * 4.5f;
                p.headPitch = nod * 0.28f;
                p.headTilt = std::sin(phi * 0.25f) * 0.05f;
                p.earFold = 0.15f + nod * 0.1f;
                p.eyeClosure = 0.9f;
                p.tailBoost = 0.1f;
                break;
            }
            case DanceMove::concertWave: {
                // 像在演唱会举着荧光棒，慢慢左右挥，第 1、3 拍挥到最远
                const float wave = std::sin(phi * 0.25f);
                p.rightPaw = Pt{seatX + 32 + wave * 16, 148 + std::fabs(wave) * 6};
                p.headTilt = wave * 0.08f;
                p.headYaw = wave * 0.15f;
                p.bodyShiftX = wave * 3;
                p.earFold = 0.1f;
                p.eyeClosure = 0.9f;
                p.tailBoost = 0.3f;
                break;
            }
            case DanceMove::rocking: {
                const float rock = std::cos(phi * 0.5f);  // 两拍一个来回，像摇椅；整拍摇到最远
                const float breathe = (1 - std::cos(phi * 0.25f)) / 2;
                p.bodyTilt = rock * 0.07f;
                p.bodyShiftX = rock * 4;
                p.headTilt = -rock * 0.05f;
                p.squash = breathe * 0.03f;
                p.earFold = 0.2f;
                p.eyeClosure = 0.95f;
                p.tailBoost = 0.2f;
                break;
            }
            case DanceMove::headbang: {
                p.headOffsetY = dip * 14 * e;
                p.headPitch = dip * 1.0f * e;
                p.headTilt = swing * 0.12f * e;
                p.earFold = 0.3f + dip * 0.35f;
                p.squash = dip * 0.06f;
                p.eyeClosure = 1;
                p.tailBoost = 1.6f;
                break;
            }
        }
        return p;
    }

    /// 高能量时才会出甩头；不重复上一个舞步
    /// 舒缓歌只挑舒缓舞步，激烈的只挑蹦迪舞步，中间的混着来；甩头只给真正的高潮
    /// "强节奏"= 鼓点网格清晰，且不是慢抒情（规整弹奏的慢歌节奏也很"清晰"，但应该跳舒缓舞步）
    static bool isStrongBeat(float rhythm, float arousal) { return rhythm > 0.5f && arousal >= 0.35f; }

private:
    /// 节奏强（鼓点清晰）时：只用蹦迪舞步，点头权重最高且可以连着来，左右摇摆压低；
    /// 节奏弱时才按能量感在舒缓/蹦迪之间选
    DanceMove nextMove(float energy, float arousal, float rhythm, bool steady = true) {
        const bool strongBeat = isStrongBeat(rhythm, arousal);
        struct Weighted {
            DanceMove move;
            double weight;
        };
        std::vector<Weighted> weights;
        for (DanceMove candidate : DanceMoveAllCases()) {
            if (candidate == DanceMove::headbang && (energy < 0.7f || arousal < 0.65f)) continue;
            if (!steady) {
                // 还在找拍子：只跳平滑的舒缓舞步；歌比较嗨时偏向两拍一循环的摇椅和慢点头，不至于显得太困
                if (!isCalm(candidate)) continue;
                const bool lively = arousal > 0.5f && (candidate == DanceMove::rocking || candidate == DanceMove::slowNod);
                const double w = candidate == move ? 0 : (lively ? 2.5 : 1);
                if (w > 0) weights.push_back({candidate, w});
                continue;
            }
            if (strongBeat) {
                // 强鼓点下身体左右晃（不论幅度）都显得软，只留点头/弹跳/甩头/举爪/指挥/抖肩
                if (isCalm(candidate) || candidate == DanceMove::sway) continue;
            } else if (arousal < 0.38f) {
                if (!isCalm(candidate)) continue;
            } else if (arousal > 0.62f) {
                if (isCalm(candidate)) continue;
            }
            double w;
            switch (candidate) {
                case DanceMove::headBob: w = strongBeat ? 5 : 2; break;
                case DanceMove::bounce: w = strongBeat ? 2.5 : 1.5; break;
                case DanceMove::headbang: w = 2; break;
                case DanceMove::raiseTheRoof: w = 1.5; break;
                case DanceMove::conductor: w = 1; break;
                case DanceMove::shimmy: w = 1; break;
                case DanceMove::sway: w = 1.2; break;
                default: w = 1; break;
            }
            // 不重复上一个舞步；点头在强节奏下允许连着来（权重减半）
            if (candidate == move) w = (candidate == DanceMove::headBob && strongBeat) ? w * 0.5 : 0;
            if (w > 0) weights.push_back({candidate, w});
        }
        double total = 0;
        for (const Weighted& item : weights) total += item.weight;
        if (!(total > 0)) {
            if (!steady) return move == DanceMove::rocking ? DanceMove::gentleSway : DanceMove::rocking;
            return arousal < 0.5f && !strongBeat ? DanceMove::gentleSway : DanceMove::headBob;
        }
        double pick = randomDouble(0, total);
        for (const Weighted& item : weights) {
            if (pick < item.weight) return item.move;
            pick -= item.weight;
        }
        return weights.empty() ? DanceMove::headBob : weights.back().move;
    }

public:
    /// 预览/测试用：直接指定舞步
    void force(DanceMove newMove, int beat) {
        move = newMove;
        moveStartBeat = beat;
        previous = std::nullopt;
    }
};

// MARK: - Idle

enum class IdleAction {
    yawn,
    stretch,
    lookAround,
    knead,
    lickPaw,
    lookAtTail,
    slowBlink,
    patMouse,
};

inline const char* rawValue(IdleAction action) {
    switch (action) {
        case IdleAction::yawn: return "打哈欠";
        case IdleAction::stretch: return "伸懒腰";
        case IdleAction::lookAround: return "东张西望";
        case IdleAction::knead: return "踩奶";
        case IdleAction::lickPaw: return "舔爪子";
        case IdleAction::lookAtTail: return "看尾巴";
        case IdleAction::slowBlink: return "慢眨眼（猫咪的爱）";
        case IdleAction::patMouse: return "拍拍小老鼠";
    }
    return "";
}

inline const std::vector<IdleAction>& IdleActionAllCases() {
    static const std::vector<IdleAction> all = {
        IdleAction::yawn,       IdleAction::stretch,   IdleAction::lookAround, IdleAction::knead,
        IdleAction::lickPaw,    IdleAction::lookAtTail, IdleAction::slowBlink, IdleAction::patMouse,
    };
    return all;
}

inline std::optional<IdleAction> IdleActionFromRaw(const std::string& raw) {
    for (IdleAction action : IdleActionAllCases()) {
        if (raw == rawValue(action)) return action;
    }
    return std::nullopt;
}

inline float duration(IdleAction action) {
    switch (action) {
        case IdleAction::yawn: return 2.4f;
        case IdleAction::stretch: return 2.8f;
        case IdleAction::lookAround: return 3.4f;
        case IdleAction::knead: return 3.6f;
        case IdleAction::lickPaw: return 2.8f;
        case IdleAction::lookAtTail: return 2.6f;
        case IdleAction::slowBlink: return 2.2f;
        case IdleAction::patMouse: return 2.2f;
    }
    return 0;
}

/// 空闲时每隔 7~15 秒随机做一个小动作，避免干坐着。
struct IdleDirector {
    /// Swift 里 action / age 是 private(set)：外部只读（改用 force）
    std::optional<IdleAction> action;
    float age = 0;

private:
    float cooldown = 6;
    std::optional<IdleAction> last;
    // Swift 的 SystemRandomNumberGenerator → Platform.hpp 的全局随机源

public:
    /// Swift 返回的具名元组 (overlay:, started:)
    struct UpdateResult {
        PoseOverlay overlay;
        std::optional<IdleAction> started;
    };

    /// 返回本帧要叠加的姿态；`allowed` 为 false 时立刻收手并重新计时
    /// - preferYawn: 深夜时更爱打哈欠
    UpdateResult update(float dt, bool allowed, float seatX, bool preferYawn = false) {
        if (!allowed) {
            action = std::nullopt;
            cooldown = std::max(cooldown, 4.0f);
            return {PoseOverlay::none, std::nullopt};
        }
        std::optional<IdleAction> started;
        if (action) {
            const IdleAction current = *action;
            age += dt;
            if (age >= duration(current)) {
                action = std::nullopt;
                last = current;
                cooldown = randomFloat(7, 15);
            }
        } else {
            cooldown -= dt;
            if (cooldown <= 0) {
                std::vector<IdleAction> pool;
                for (IdleAction candidate : IdleActionAllCases()) {
                    if (candidate != last) pool.push_back(candidate);
                }
                if (preferYawn && last != IdleAction::yawn && randomDouble(0, 1) < 0.45) {
                    action = IdleAction::yawn;
                } else {
                    action = randomElement(pool);
                }
                age = 0;
                started = action;
            }
        }
        if (!action) return {PoseOverlay::none, started};
        return {overlay(*action, age, seatX), started};
    }

    /// 预览/测试用：直接指定动作和进度
    void force(IdleAction newAction, float newAge) {
        action = newAction;
        age = newAge;
    }

    PoseOverlay overlay(IdleAction action, float age, float seatX) const {
        const float t = age / duration(action);                            // 0..1
        const float env = std::sin(std::min(1.0f, std::max(0.0f, t)) * kPi);  // 进出平滑包络
        PoseOverlay p;
        switch (action) {
            case IdleAction::yawn: {
                // 先抬头张大嘴，最后咂一下嘴
                const float open = std::max(0.0f, std::sin(std::min(1.0f, t * 1.25f) * kPi));
                p.mouthOpen = open;
                p.headPitch = -0.45f * open;
                p.headOffsetY = -3 * open;
                p.squash = -0.04f * open;
                p.earFold = 0.35f * open;
                p.eyeClosure = 0.9f * open;
                p.overridesGaze = true;
                break;
            }
            case IdleAction::stretch: {
                // 前爪往前推到键盘远端，身体压低，眯眼享受
                p.leftPaw = Pt{seatX - 34, 264};
                p.rightPaw = Pt{seatX + 32, 266};
                p.squash = 0.08f * env;
                p.headOffsetY = 9 * env;
                p.headPitch = 0.3f * env;
                p.eyeClosure = 0.95f * env;
                p.earFold = 0.25f * env;
                p.tailBoost = -0.5f * env;
                p.overridesGaze = true;
                break;
            }
            case IdleAction::lookAround: {
                p.headYaw = std::sin(t * 2 * kPi) * 0.85f;
                p.headPitch = -0.15f + std::cos(t * 2 * kPi) * 0.1f;
                p.earFold = -0.15f * env;
                p.overridesGaze = true;
                break;
            }
            case IdleAction::knead: {
                // 左右爪轮流往下踩键盘（踩奶），踩到的键会亮
                const int step = static_cast<int>(t * 10);
                const bool leftDown = step % 2 == 0;
                const float pressDepth = std::sin(std::fmod(t * 10, 1.0f) * kPi);
                // 猫面朝键盘：画面左侧的爪子（猫的右手）踩键盘右手区，反之亦然
                static const std::vector<PhysicalKey> viewerLeftKeys = {
                    PhysicalKey::j, PhysicalKey::h, PhysicalKey::k, PhysicalKey::j, PhysicalKey::h};
                static const std::vector<PhysicalKey> viewerRightKeys = {
                    PhysicalKey::f, PhysicalKey::d, PhysicalKey::g, PhysicalKey::f, PhysicalKey::d};
                const PhysicalKey leftKey = viewerLeftKeys[static_cast<size_t>((step / 2) % static_cast<int>(viewerLeftKeys.size()))];
                const PhysicalKey rightKey = viewerRightKeys[static_cast<size_t>((step / 2) % static_cast<int>(viewerRightKeys.size()))];
                const Pt leftPt = KeyboardLayout::canvasPoint(leftKey);
                const Pt rightPt = KeyboardLayout::canvasPoint(rightKey);
                // 抬起的爪子离键 7pt，踩下的贴着键
                p.leftPaw = Pt{leftPt.x, leftPt.y - (leftDown ? 7 * (1 - pressDepth) : 7)};
                p.rightPaw = Pt{rightPt.x, rightPt.y - (leftDown ? 7 : 7 * (1 - pressDepth))};
                if (pressDepth > 0.7f) p.pressedKey = leftDown ? leftKey : rightKey;
                p.eyeClosure = 0.6f * env;
                p.headOffsetY = 3 * env;
                p.tailBoost = 0.3f;
                break;
            }
            case IdleAction::lickPaw: {
                p.rightPaw = Pt{seatX + 18 + std::sin(age * 9) * 3, 136 + std::cos(age * 9) * 4};
                p.headTilt = 0.16f * env;
                p.headPitch = 0.25f * env;
                p.mouthOpen = std::max(0.0f, std::sin(age * 9)) * 0.35f * env;
                p.eyeClosure = 0.95f * env;
                break;
            }
            case IdleAction::lookAtTail: {
                p.headYaw = 0.9f * env;
                p.headPitch = 0.45f * env;
                p.headTilt = 0.12f * env;
                p.tailBoost = 1.6f * env;
                p.earFold = -0.2f * env;
                p.overridesGaze = true;
                break;
            }
            case IdleAction::slowBlink: {
                // 慢慢闭眼再睁开：猫咪表达信任
                p.eyeClosure = env;
                p.headTilt = 0.08f * env;
                p.earFold = 0.2f * env;
                p.overridesGaze = true;
                break;
            }
            case IdleAction::patMouse: {
                // 左爪拍两下小老鼠
                const float tap = std::max(0.0f, std::sin(t * 4 * kPi));
                p.leftPaw = Pt{CatPhysicsAnchors::mouseBaseCenter.x + 2, CatPhysicsAnchors::mouseBaseCenter.y - 3 - tap * 10};
                p.headYaw = -0.6f * env;
                p.headPitch = 0.55f * env;
                p.overridesGaze = true;
                break;
            }
        }
        return p;
    }
};

}  // namespace coolcat
