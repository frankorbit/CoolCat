#pragma once
// 桌面猫主渲染器：Sources/CatRenderer.swift 逐函数翻译。
// 数值常量、绘制顺序、控制流都和 Swift 一致（要和 Swift 版逐像素对比），函数先后顺序也照 Swift。
// 别的 Swift 文件里 extension CatRenderer 的成员：声明在 CatRendererExtensions.inc（class 里 include），
// 定义在 CatAccessories.hpp / CatProps.hpp / HolidayArt.hpp（class 定义之后 include）。
#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdio>
#include <functional>
#include <initializer_list>
#include <optional>
#include <string>
#include <utility>
#include <vector>
#include "../../../shared/CoatPatterns.hpp"
#include "AudioSpectrumSnapshot.hpp"
#include "Canvas.hpp"
#include "CatBond.hpp"
#include "CatPhysics.hpp"
#include "ClaudeTypes.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Holiday.hpp"
#include "KeyMap.hpp"
#include "Path.hpp"
#include "PetSpec.hpp"
#include "Platform.hpp"
#include "VisitProtocol.hpp"
// 侧身小猫（CatRendererWalker.inc）的成员声明要用到的类型：class CatRenderer 之前就得看得见
#include "CatRoam.hpp"
#include "FightArt.hpp"
#include "Trinkets.hpp"
#include "VisitFight.hpp"
#include "VisitInteraction.hpp"

namespace coolcat {

// CatHitZone（Swift 里定义在 CatRenderer.swift 开头）：CatPhysics.step 也要用命中测试，所以定义挪到 CatPhysics.hpp

/// 渲染器内部的小工具：画布没有、但 Swift 里靠 AppKit 拿到的东西
namespace catrenderer_detail {

/// NSFont.Weight 的数值
namespace weight {
constexpr float regular = 0;
constexpr float medium = 0.23f;
constexpr float semibold = 0.3f;
constexpr float bold = 0.4f;
constexpr float heavy = 0.56f;
constexpr float black = 0.62f;
}  // namespace weight

/// NSColor.black / NSColor.white（换到 RGB 后）
constexpr Color kBlack{0, 0, 0, 1};
constexpr Color kWhite{1, 1, 1, 1};

/// NSColor(calibratedHue:saturation:brightness:alpha:)：标准 HSB → RGB，色相 0...1（1 和 0 一样是红）
inline Color calibratedHSB(float hue, float saturation, float brightness, float alpha) {
    float h = std::fmod(hue, 1.0f);
    if (h < 0) h += 1;
    h *= 6;
    const float sector = std::floor(h);
    const float f = h - sector;
    const float v = brightness;
    const float s = saturation;
    const float p = v * (1 - s);
    const float q = v * (1 - s * f);
    const float t = v * (1 - s * (1 - f));
    switch (static_cast<int>(sector) % 6) {
        case 0: return Color{v, t, p, alpha};
        case 1: return Color{q, v, p, alpha};
        case 2: return Color{p, v, t, alpha};
        case 3: return Color{p, q, v, alpha};
        case 4: return Color{t, p, v, alpha};
        default: return Color{v, p, q, alpha};
    }
}

/// NSAttributedString 里字体、颜色一致的一段
struct TextRun {
    std::string text;
    Font font;
    Color color;
};

/// 多段富文本（NSMutableAttributedString）：画布一次只画一种字体和颜色，所以按段拼
using AttributedRow = std::vector<TextRun>;

/// NSAttributedString.size()：各段宽度相加，高度取最高的一段
inline Size rowSize(Canvas& ctx, const AttributedRow& row) {
    Size total{0, 0};
    for (const TextRun& run : row) {
        const Size s = ctx.measureText(run.text, run.font);
        total.width += s.width;
        total.height = std::max(total.height, s.height);
    }
    return total;
}

/// NSAttributedString.draw(at:)：一段接一段往右画，顶边对齐（同字号的各字重上沿一致，基线也就对齐）
inline void drawRow(Canvas& ctx, const AttributedRow& row, Pt at) {
    float x = at.x;
    for (const TextRun& run : row) {
        ctx.drawText(run.text, run.font, run.color, Pt{x, at.y});
        x += ctx.measureText(run.text, run.font).width;
    }
}

/// ClaudeActivityTracker.label(forTool:)：工具名 → 小猫气泡里的中文动作
/// （ClaudeBridge.swift 的会话跟踪第四期才移植；这两个纯函数先放这里，移植时挪过去）
inline std::string claudeToolLabel(const std::optional<std::string>& toolName) {
    if (!toolName) return "思考中";
    const std::string& tool = *toolName;
    auto isAny = [&](std::initializer_list<const char*> names) {
        for (const char* name : names) {
            if (tool == name) return true;
        }
        return false;
    };
    auto hasPrefix = [&](const std::string& prefix) { return tool.compare(0, prefix.size(), prefix) == 0; };
    // String.components(separatedBy:)
    auto components = [&](const std::string& separator) {
        std::vector<std::string> parts;
        size_t start = 0;
        while (true) {
            const size_t found = tool.find(separator, start);
            if (found == std::string::npos) {
                parts.push_back(tool.substr(start));
                break;
            }
            parts.push_back(tool.substr(start, found - start));
            start = found + separator.size();
        }
        return parts;
    };
    if (isAny({"Bash", "BashOutput", "KillShell", "KillBash", "shell", "exec_command", "unified_exec", "run_command",
               "command_status", "send_command_input", "manage_task"})) {
        return "跑命令";
    }
    if (isAny({"Edit", "MultiEdit", "Write", "NotebookEdit", "apply_patch", "edit_file", "write_file", "write_to_file",
               "replace_file_content", "multi_replace_file_content"})) {
        return "写代码";
    }
    if (isAny({"Read", "read_file", "view_file", "view_file_outline", "view_code_item", "read_resource"})) return "读代码";
    if (isAny({"Grep", "Glob", "LS", "grep_search", "find_by_name", "list_dir", "list_resources"})) return "翻文件";
    if (isAny({"WebFetch", "WebSearch", "search_web", "read_url_content", "browser_subagent"})) return "上网查";
    if (isAny({"Task", "Agent", "invoke_subagent", "define_subagent", "manage_subagents", "send_message", "run_workflow",
               "swarm"})) {
        return "派小弟";
    }
    if (isAny({"TodoWrite", "update_steps", "enter_plan_mode", "exit_plan_mode"})) return "列计划";
    if (isAny({"AskUserQuestion", "ask_question"})) return "有问题问你";
    if (isAny({"call_mcp_tool"})) return "用工具";
    if (hasPrefix("browser_")) {
        return "上网查";
    }
    if (hasPrefix("mcp__")) {
        // mcp__server__tool → 显示 server 名
        const std::vector<std::string> parts = components("__");
        return parts.size() >= 2 ? "用 " + parts[1] : "用工具";
    }
    if (hasPrefix("mcp_")) {
        const std::vector<std::string> parts = components("_");
        return parts.size() >= 2 && !parts[1].empty() ? "用 " + parts[1] : "用工具";
    }
    return tool;
}

/// ClaudeActivityTracker.formatElapsed：「12s」「3m」「1h05m」
inline std::string formatElapsed(double seconds) {
    const int s = static_cast<int>(std::max(0.0, seconds));
    if (s < 60) return std::to_string(s) + "s";
    if (s < 3600) return std::to_string(s / 60) + "m";
    char buffer[32];
    std::snprintf(buffer, sizeof(buffer), "%dh%02dm", s / 3600, (s % 3600) / 60);
    return buffer;
}

inline std::vector<CoatPoint> toCoatPoints(const std::vector<Pt>& points) {
    std::vector<CoatPoint> out;
    out.reserve(points.size());
    for (const Pt& p : points) out.push_back(CoatPoint{p.x, p.y});
    return out;
}

}  // namespace catrenderer_detail

class CatRenderer {
public:
    // 别的文件里 extension CatRenderer 的成员声明要用到的嵌套类型，先声明；定义位置照 Swift
    struct NeckSilhouette;
    enum class HeadphoneLayer;

#include "CatRendererExtensions.inc"
#include "CatRendererWalker.inc"
#include "CatRendererVisits.inc"

    static bool patterned(CatCoatTheme coat) {
        return coat == CatCoatTheme::shorthair || coat == CatCoatTheme::orangeWhite;
    }
    static Color rgb(int hex, float alpha = 1) {
        return Color{static_cast<float>((hex >> 16) & 255) / 255, static_cast<float>((hex >> 8) & 255) / 255,
                     static_cast<float>(hex & 255) / 255, alpha};
    }
    // MARK: Custom Pet

    /// 当前自定义宠物：每次 draw 开头取一次（nil = 内置猫，走原来的配色，画面逐像素不变）
    /// Swift 里是 private(set)：只在本类里写
    static inline std::optional<PetSpec> pet;

    /// 每帧开头：按当前选择取一次自定义宠物（主画面和漫游的侧身小猫共用）
    static void refreshActivePet(CatCoatTheme coat) {
        std::optional<PetSpec> active = PetLibrary::shared().active();
        if (active && baseCoat(active->style) == coat) {
            pet = std::move(active);
        } else {
            pet = std::nullopt;
        }
    }

    /// 正在画的是串门来的客人猫：毛色、瞳色、品种、装扮都换成它的（只在画它的那一下有效，不碰你自己的设置）
    /// Swift 里是 private(set)
    static inline std::optional<CatProfile> visitorLook;

    /// 用客人的样子画一只侧身小猫；画完换回来
    static void drawing(const std::optional<CatProfile>& profile, const std::function<void()>& body) {
        // defer：不管 body 怎么退出都换回来
        struct Restore {
            std::optional<CatProfile>& slot;
            std::optional<CatProfile> saved;
            ~Restore() { slot = std::move(saved); }
        };
        Restore restore{visitorLook, visitorLook};
        visitorLook = profile;
        body();
    }

    /// walkerLook 的三元组
    struct WalkerLook {
        CatCoatTheme coat;
        EyeColorTheme eye;
        CatAccessory accessory;
    };

    /// 侧身小猫这一下用谁的样子：客人的，或者你自己设置里的
    static WalkerLook walkerLook() {
        const auto& settings = CatSettings::shared();
        if (!visitorLook) return WalkerLook{settings.coatTheme, settings.eyeTheme, settings.accessory};
        const CatProfile& look = *visitorLook;
        return WalkerLook{CatCoatThemeFromRaw(look.coat).value_or(CatCoatTheme::classicBlack),
                          EyeColorThemeSaved(look.eye),
                          CatAccessoryFromRaw(look.accessory).value_or(CatAccessory::none)};
    }

    /// 侧身小猫每帧开头：取这一下要画的品种（客人的，或者你自己选的）
    static void refreshWalkerPet(CatCoatTheme coat) {
        if (!visitorLook) {
            refreshActivePet(coat);
            return;
        }
        const CatProfile& look = *visitorLook;
        std::optional<PetSpec> resolved = look.petSpec;
        if (!resolved && look.petID) resolved = PetLibrary::shared().pet(*look.petID);
        if (resolved && baseCoat(resolved->style) == coat) {
            pet = std::move(resolved);
        } else {
            pet = std::nullopt;
        }
    }

private:
    /// 身体宽度系数（自定义体型）
    static float bodyScale() { return static_cast<float>(pet ? pet->shape.bodyWidth : 1); }

    /// 斑纹/尾巴条纹里写死的几种颜色，按自定义宠物的配色重映射
    /// 三花额外色块的占位色：画的时候换成 pet.accentColor
    static constexpr int tricolorPatchRGB = 0x010203;

public:
    /// 浅色/花色猫的「可爱化」：粉鼻子 ω 嘴、腮红、粉耳朵、圆瞳高光、描边和下巴分界、小口鼻白斑。
    /// 经典小黑猫（剪影风）和暹罗系（自带面罩）保持原样
    static bool isCute(CatCoatTheme coat) {
        if (pet) return pet->style != PetSpec::Style::colorpoint;
        return coat == CatCoatTheme::shorthair || coat == CatCoatTheme::orangeWhite;
    }

    /// 口鼻处的底色（决定嘴线的深浅）
    static Color muzzleColor(CatCoatTheme coat) { return patterned(coat) ? coatRGB(0xF2EEE4) : bodyColor(coat); }

    /// 可爱化描边：比身体深一截的同色系，浅色猫轮廓清楚、深色猫也不突兀
    static Color cuteOutline(CatCoatTheme coat, float alpha = 0.7f) {
        const Color body = bodyColor(coat);
        return HexColor::luminance(body) < 0.2f ? HexColor::mix(body, catrenderer_detail::kWhite, 0.22f, alpha)
                                                : HexColor::mix(body, catrenderer_detail::kBlack, 0.38f, alpha);
    }

    /// 可爱化的口鼻白斑：嘴边一小块 + 额头一道细白线（代替从额头贯穿到胸口的大白条）
    /// 大白脸：额头一道细白线，往下在两眼之间张开，盖住眼睛下方、两颊和下巴
    static inline const std::vector<Pt> whiteFaceMask = {
        Pt{0, -31}, Pt{3.2f, -22}, Pt{6, -12}, Pt{10, -6},
        Pt{19, 1}, Pt{30, 3}, Pt{38, 9}, Pt{37, 18},
        Pt{29, 29}, Pt{18, 42}, Pt{0, 48}, Pt{-18, 42},
        Pt{-29, 29}, Pt{-37, 18}, Pt{-38, 9}, Pt{-30, 3},
        Pt{-19, 1}, Pt{-10, -6}, Pt{-6, -12}, Pt{-3.2f, -22}};

    static inline const std::vector<Pt> cuteMuzzle = {
        Pt{0, -24}, Pt{2.6f, -14}, Pt{4.5f, -6}, Pt{10.5f, -2.5f},
        Pt{16.5f, 3}, Pt{20, 11}, Pt{18, 20}, Pt{10, 27},
        Pt{0, 30}, Pt{-10, 27}, Pt{-18, 20}, Pt{-20, 11},
        Pt{-16.5f, 3}, Pt{-10.5f, -2.5f}, Pt{-4.5f, -6}, Pt{-2.6f, -14}};

    static Color coatRGB(int hex, float alpha = 1) {
        if (!pet) return rgb(hex, alpha);
        if (hex == tricolorPatchRGB) return pet->accentColor().withAlpha(alpha);
        const PetSpec::Style style = pet->style;
        if ((style == PetSpec::Style::tabby && hex == 0x363536) || (style == PetSpec::Style::tabby && hex == 0x55595A) ||
            (style == PetSpec::Style::bicolor && hex == 0xA57543)) {
            return pet->accentColor().withAlpha(alpha);
        }
        if ((style == PetSpec::Style::tabby && hex == 0xF2EEE4) || (style == PetSpec::Style::bicolor && hex == 0xF2EEE4)) {
            return pet->secondaryColor().withAlpha(alpha);
        }
        if ((style == PetSpec::Style::tabby && hex == 0xC2C5C1) || (style == PetSpec::Style::bicolor && hex == 0xD8AA73)) {
            return pet->mainColor().withAlpha(alpha);
        }
        return rgb(hex, alpha);
    }

    static Color bodyColor(CatCoatTheme coat) {
        if (pet) {
            return pet->style == PetSpec::Style::solid || pet->style == PetSpec::Style::tabby ? pet->mainColor()
                                                                                              : pet->secondaryColor();
        }
        return coat == CatCoatTheme::shorthair ? rgb(0xC2C5C1)
                                               : (coat == CatCoatTheme::orangeWhite ? rgb(0xF2EEE4) : catBlack);
    }
    static Color limbColor(CatCoatTheme coat) {
        if (pet) return pet->style == PetSpec::Style::colorpoint ? pet->secondaryColor() : pet->mainColor();
        return coat == CatCoatTheme::orangeWhite ? rgb(0xD8AA73) : bodyColor(coat);
    }
    static Color pawColor(CatCoatTheme coat) {
        if (pet) return pet->style == PetSpec::Style::colorpoint ? pet->mainColor() : pet->secondaryColor();
        return patterned(coat) ? rgb(0xF2EEE4) : (coat == CatCoatTheme::siamese ? siamesePoint() : catBlack);
    }
    static Color earTailColor(CatCoatTheme coat) {
        if (pet && pet->style == PetSpec::Style::colorpoint) return pet->mainColor();
        return coat == CatCoatTheme::siamese ? siamesePoint() : limbColor(coat);
    }
    static Color creaseColor(CatCoatTheme coat) {
        if (pet) {
            // 深色身体用浅色描线，浅色身体用加深的同色系描线
            const Color body = bodyColor(coat);
            return HexColor::luminance(body) < 0.35f ? contourMint
                                                     : HexColor::mix(body, catrenderer_detail::kBlack, 0.45f, 0.6f);
        }
        return patterned(coat) ? rgb(0x8B8171, 0.60f) : contourMint;
    }

    static inline const Color catBlack{0.085f, 0.085f, 0.095f, 1.0f};
    static inline const Color contourMint{0.82f, 0.92f, 0.89f, 0.76f};
    static inline const Color whiskerColor{0.88f, 0.90f, 0.92f, 0.72f};

    // 暹罗重点色配色（小豆泥风暖奶白躯干 + 柔和丝绒焦糖可可重点色）
    static inline const Color siameseCreamBase{0.965f, 0.937f, 0.894f, 1.0f};     // #F6EFE4
    static inline const Color siameseLatteBase{0.918f, 0.859f, 0.784f, 1.0f};     // #EADBC8
    static inline const Color siameseMochaBase{0.416f, 0.314f, 0.255f, 1.0f};     // #6A5041
    static inline const Color siamesePointBase{0.208f, 0.149f, 0.122f, 1.0f};     // #35261F
    static inline const Color siameseInnerEarBase{0.365f, 0.275f, 0.228f, 1.0f};  // #5D463A
    static inline const Color siameseOutlineBase{0.68f, 0.59f, 0.50f, 0.42f};     // 柔和的绒毛边
    static inline const Color siameseCreaseBase{0.553f, 0.471f, 0.404f, 0.54f};   // #8D7867
    static inline const Color siameseWhiskerBase{0.478f, 0.388f, 0.325f, 0.62f};  // #7A6353

private:
    /// 自定义的重点色宠物：身体 = secondary，重点色 = main，其余由两者混出来
    /// （Swift 返回 PetSpec?；这里返回指向 pet 的指针，免得每次取色都拷一份）
    static const PetSpec* pointPet() {
        return (pet && pet->style == PetSpec::Style::colorpoint) ? &*pet : nullptr;
    }

public:
    static Color siameseCream() {
        const PetSpec* p = pointPet();
        return p ? p->secondaryColor() : siameseCreamBase;
    }
    static Color siameseLatte() {
        const PetSpec* p = pointPet();
        return p ? HexColor::mix(p->secondaryColor(), catrenderer_detail::kBlack, 0.07f) : siameseLatteBase;
    }
    static Color siameseMocha() {
        const PetSpec* p = pointPet();
        return p ? HexColor::mix(p->mainColor(), p->secondaryColor(), 0.3f) : siameseMochaBase;
    }
    static Color siamesePoint() {
        const PetSpec* p = pointPet();
        return p ? p->mainColor() : siamesePointBase;
    }
    static Color siameseInnerEar() {
        const PetSpec* p = pointPet();
        return p ? HexColor::mix(p->mainColor(), p->secondaryColor(), 0.14f) : siameseInnerEarBase;
    }
    static Color siameseOutline() {
        const PetSpec* p = pointPet();
        return p ? HexColor::mix(p->secondaryColor(), p->mainColor(), 0.4f, 0.42f) : siameseOutlineBase;
    }
    static Color siameseCrease() {
        const PetSpec* p = pointPet();
        return p ? HexColor::mix(p->secondaryColor(), p->mainColor(), 0.5f, 0.54f) : siameseCreaseBase;
    }
    static Color siameseWhisker() {
        const PetSpec* p = pointPet();
        return p ? HexColor::mix(p->mainColor(), p->secondaryColor(), 0.35f, 0.62f) : siameseWhiskerBase;
    }

    static inline const Rect permissionPillRect{92, 294, 176, 22};

    /// 在 360x320 的逻辑画布坐标里做命中测试：智能点击穿透、摸头摸背
    /// CatPhysics.step 也要用，逐行翻译放在 CatPhysics.hpp 的 catHitTest（CatPhysics.hpp 不能 include 本文件），这里转过去
    static CatHitZone hitTest(Pt p, const CatPhysics& physics, bool showPermissionPill) {
        return catHitTest(p, physics, showPermissionPill);
    }

    /// 每帧 60fps 的主绘制：翻转的 360x320 逻辑坐标
    static void draw(Canvas& ctx, const CatPhysics& physics, bool showPermissionPill,
                     const std::string& permissionPillText = "点击开启全局/游戏键盘监听 🔑") {
        namespace weight = catrenderer_detail::weight;
        ctx.saveGState();
        // ctx.setAllowsAntialiasing(true)：画布本来就允许抗锯齿，没有对应调用
        ctx.setShouldAntialias(true);

        const auto& settings = CatSettings::shared();
        const CatCoatTheme coat = settings.coatTheme;
        refreshActivePet(coat);
        const float breath = std::sin(physics.time * 2.1f) * 1.6f;
        const float seatX = CatPhysics::seatAnchor.x + physics.bodyShiftX.value;
        const float seatY = CatPhysics::seatAnchor.y;

        // 0. 听歌时猫身后的频谱墙（最先画，压在所有东西下面）
        if (physics.spectrumVisibility.value > 0.01f) {
            drawSpectrumWall(ctx, physics);
        }

        // 1. 迷你白鼠标（键盘左边）
        drawMouse(ctx, physics, settings.keyboardTheme);

        // 2. 斜放的迷你 65% 机械键盘 + 按键发光
        drawKeyboard(ctx, physics, settings.keyboardTheme, settings.eyeTheme, settings.showKeyLegends);

        // 小猫出门溜达了：座位空着，只画键盘、鼠标、按键气泡和授权提示
        if (physics.catAway) {
            if (!physics.floatingKeycaps.empty()) drawFloatingKeycaps(ctx, physics);
            // Claude / Codex 的状态气泡留在空座位上方，出门时也看得到进度
            // 雪在状态气泡底下，别盖住 Claude 的进度
            drawSnow(ctx, physics.snow);
            if (physics.claudeBubble.value > 0.02f) {
                drawClaudeBubble(ctx, physics, Pt{seatX, 126});
            }
            if (showPermissionPill) drawPermissionPill(ctx, permissionPillText);
            ctx.restoreGState();
            return;
        }

        // 2b. 冬天的小雪：飘在小猫身后
        drawSnow(ctx, physics.snow);

        // 3. 尾巴（在身体后面）
        drawTail(ctx, seatX, seatY, physics, coat);

        // 4. 3D 投影的耳朵（画在头顶轮廓后面，暹罗的重点色耳朵才能从奶白头骨里干净地长出来）
        const float siameseLift = (coat == CatCoatTheme::siamese) ? -3.0f : 0.0f;
        const Pt headCenter{
            seatX + physics.bodyTilt.value * 36 + physics.headYaw.value * 7.5f,
            126 + siameseLift + physics.headOffsetY.value + physics.headPitch.value * 4.8f + breath * 1.1f
                - (1 - headSize()) * 40  // 小脑袋往上抬，露出细脖子
        };
        drawEarsLayer(ctx, headCenter, physics, coat);

        // 4b. 转头时远侧耳机罩被脑袋挡住，先画在头后面
        const float headphones = std::max(0.0f, physics.headphonesOn.value);
        if (headphones > 0.01f) {
            drawHeadphones(ctx, headCenter, physics, coat, settings.eyeTheme, HeadphoneLayer::back);
        }

        // 5. 一笔连成的头 + 脖子 + 梨形躯干轮廓，暹罗的 2.5D 面罩
        const NeckSilhouette neck = drawUnifiedSilhouette(ctx, seatX, seatY, headCenter, breath, physics, coat);

        // 5b. 亲密度装扮：项圈 / 围巾（贴合实际脖子轮廓，压在前爪下）
        drawNeckAccessory(ctx, headCenter, neck, physics);

        // 6. 后脚（同时按第三个键的彩蛋）
        if (physics.hindFootActive.value > 0.03f) {
            drawHindFoot(ctx, seatX, seatY, physics, coat);
        }

        // 7. 2.5D 转头的五官：发光的眼睛和胡须
        drawHeadFeatures(ctx, headCenter, physics, settings.eyeTheme, coat);

        // 7b. 头梁 + 近侧耳机罩盖在头上
        if (headphones > 0.01f) {
            drawHeadphones(ctx, headCenter, physics, coat, settings.eyeTheme, HeadphoneLayer::front);
        }

        // 7b2. 亲密度装扮：墨镜 / 蝴蝶结
        drawShades(ctx, headCenter, physics);
        drawBow(ctx, headCenter, physics);

        // 7c. 头上的小配件：KPM 皇冠、狂删冒汗
        if (physics.crownPop.value > 0.02f || physics.sweatTimer > 0) {
            drawHeadAccessories(ctx, headCenter, physics);
        }
        // 7d. 深夜睡帽（皇冠戴着时让位）
        if (physics.crownPop.value < 0.3f) {
            drawNightCap(ctx, headCenter, physics);
        }

        // 7e. 小猫送的礼物（在桌面上，被前爪推出来）
        drawGift(ctx, physics);

        // 8. 前爪（压在躯干和键盘/鼠标上，带清楚的分界描边 / 暹罗的巧克力袜子）
        drawFrontPaws(ctx, seatX, seatY, breath, physics, coat);

        // 8a. 爪子捧着的咖啡 / 奶瓶 / 水杯，电量小图标
        drawHeldProp(ctx, physics);
        drawFishTreat(ctx, physics);
        drawSwatStreak(ctx, physics);
        drawBatteryBadge(ctx, physics);

        // 8b. 嘘：嘴边冒一个"嘘~"（黑猫捂嘴时爪子和脸同色，需要文字点题）
        if (physics.shushTimer > 0) {
            const Pt m = physics.mouthCanvasPoint();
            const float a = std::min(1.0f, physics.shushTimer / 0.4f) * std::min(1.0f, (2.4f - physics.shushTimer) / 0.2f);
            const Font font{9.5f, weight::bold};
            const Color textColor = Color::white(1, 1);
            const std::string str = "嘘~";
            const Size size = ctx.measureText(str, font);
            // 小深色胶囊垫底：黑猫/浅色猫上都清晰，小字号描边会糊
            const Rect pill{m.x + 16, m.y - 7 + static_cast<float>(std::sin(physics.time * 5)) * 1.5f, size.width + 8,
                            size.height + 2};
            ctx.saveGState();
            ctx.setAlpha(std::max(0.0f, a));
            ctx.setFillColor(Color{0.11f, 0.11f, 0.13f, 0.88f});
            ctx.addPath(Path::roundedRectIn(pill, pill.height / 2, pill.height / 2));
            ctx.fillPath();
            ctx.drawText(str, font, textColor, Pt{pill.minX() + 4, pill.minY() + 1});
            ctx.restoreGState();
        }

        // 8. 飘起来的机械键帽气泡（键盘 + 鼠标点击）
        if (!physics.floatingKeycaps.empty()) {
            drawFloatingKeycaps(ctx, physics);
        }

        // 9. 摸摸时的小闪光 / 睡觉的 Z
        drawSparkles(ctx, physics, settings.eyeTheme);

        // 9b. Claude Code 状态气泡（右上角）
        const bool claudeVisible = physics.claudeBubble.value > 0.02f;
        if (claudeVisible) {
            drawClaudeBubble(ctx, physics, headCenter);
        }

        // 9c. 歌名 / 会议提醒气泡（和 Claude 气泡同时出现时挪到最上面）
        if (physics.toast) {
            const Toast& toast = *physics.toast;
            Color accent;
            switch (toast.style) {
                case Toast::Style::track: accent = primaryColor(settings.eyeTheme); break;
                case Toast::Style::meeting: accent = Color{0.96f, 0.36f, 0.36f, 1}; break;
                case Toast::Style::camera:
                case Toast::Style::habit:
                case Toast::Style::visit: accent = Color{1.0f, 0.82f, 0.35f, 1}; break;
                case Toast::Style::bond: accent = Color{0.96f, 0.48f, 0.65f, 1}; break;
            }
            drawToastBubble(ctx, toast.text, toast.age, headCenter, accent, claudeVisible);
        }

        // 9d. ⌘S 印章、截图比耶手势、闪光灯
        if (physics.saveStampAge) {
            drawSaveStamp(ctx, *physics.saveStampAge);
        }
        if (physics.peaceTimer > 0) {
            drawPeaceSign(ctx, physics);
        }
        if (physics.cameraFlash > 0.01f) {
            drawRadialGlow(ctx, Pt{seatX, 160}, 175, Color::white(1, physics.cameraFlash * 0.8f));
        }

        // 10. 还没拿到全局键盘监听权限时，底部一颗不打扰的授权提示
        if (showPermissionPill) {
            drawPermissionPill(ctx, permissionPillText);
        }

        ctx.restoreGState();
    }

private:
    // MARK: - Mini White Mouse

    static void drawMouse(Canvas& ctx, const CatPhysics& physics, KeyboardTheme theme) {
        const Pt center{CatPhysics::mouseBaseCenter.x + physics.mouseOffset.point().x,
                        CatPhysics::mouseBaseCenter.y + physics.mouseOffset.point().y};
        const float pressShift = std::max(physics.mousePressLeft.value, physics.mousePressRight.value) * 1.6f;

        ctx.saveGState();
        ctx.translateBy(center.x, center.y + pressShift);
        ctx.rotate(0.22f);  // 自然地斜向猫的右爪（朝着猫）

        // 底下柔和的影子
        ctx.saveGState();
        ctx.setFillColor(Color::white(0.0f, 0.24f));
        ctx.fillEllipse(Rect{-13.5f, -13.5f + 4.0f, 27, 31});
        ctx.restoreGState();

        const Rect bodyRect{-13.5f, -16.5f, 27, 33};
        Color bodyColor;
        Color borderColor;
        Color wheelColor;
        switch (theme) {
            case KeyboardTheme::classicMilk:
                bodyColor = Color{0.955f, 0.950f, 0.925f, 1.0f};
                borderColor = Color{0.14f, 0.14f, 0.16f, 1.0f};
                wheelColor = Color{0.96f, 0.69f, 0.16f, 1.0f};
                break;
            case KeyboardTheme::midnightHacker:
                bodyColor = Color{0.20f, 0.21f, 0.24f, 1.0f};
                borderColor = Color{0.08f, 0.08f, 0.10f, 1.0f};
                wheelColor = Color{0.78f, 0.95f, 0.25f, 1.0f};
                break;
            case KeyboardTheme::retroCream:
                bodyColor = Color{0.89f, 0.87f, 0.82f, 1.0f};
                borderColor = Color{0.20f, 0.19f, 0.18f, 1.0f};
                wheelColor = Color{0.88f, 0.42f, 0.24f, 1.0f};
                break;
        }

        // 鼠标身体（掌托朝猫在上，按键和滚轮背着猫在下）
        ctx.setFillColor(bodyColor);
        ctx.fillEllipse(bodyRect);

        // 点击时的高光（猫视角：左键 = 内侧右边，右键 = 外侧左边）
        if (physics.mousePressLeft.value > 0.05f) {
            ctx.saveGState();
            ctx.addEllipse(bodyRect);
            ctx.clip();
            ctx.setFillColor(Color{0.79f, 0.95f, 0.25f, 0.38f * physics.mousePressLeft.value});
            ctx.fill(Rect{0, 0, 14, 17});
            ctx.restoreGState();
        }
        if (physics.mousePressRight.value > 0.05f) {
            ctx.saveGState();
            ctx.addEllipse(bodyRect);
            ctx.clip();
            ctx.setFillColor(Color{0.79f, 0.95f, 0.25f, 0.38f * physics.mousePressRight.value});
            ctx.fill(Rect{-14, 0, 14, 17});
            ctx.restoreGState();
        }

        // 左右键的分缝朝前（下方，背着猫）
        ctx.setStrokeColor(borderColor.withAlpha(0.32f));
        ctx.setLineWidth(1.05f);
        ctx.move(Pt{0, 16});
        ctx.addLine(Pt{0, 1.5f});
        ctx.strokePath();

        // 前半边（下方）的标志性琥珀色滚轮
        const Rect wheelRect{-1.9f, 2.5f, 3.8f, 8.5f};
        const Path wheelPath = Path::roundedRectIn(wheelRect, 1.9f, 1.9f);
        ctx.setFillColor(wheelColor);
        ctx.addPath(wheelPath);
        ctx.fillPath();

        // 外圈清楚的描边
        ctx.setStrokeColor(borderColor);
        ctx.setLineWidth(1.7f);
        ctx.strokeEllipse(bodyRect);

        ctx.restoreGState();
    }

    // MARK: - Mini Angled 65% Mechanical Keyboard (facing the cat!)

    static void drawKeyboard(Canvas& ctx, const CatPhysics& physics, KeyboardTheme theme, EyeColorTheme eyeTheme,
                             bool showLegends) {
        namespace weight = catrenderer_detail::weight;
        const Pt tl = KeyboardLayout::screenQuadPoint(-0.012f, -0.04f);
        const Pt tr = KeyboardLayout::screenQuadPoint(1.012f, -0.04f);
        const Pt bl = KeyboardLayout::screenQuadPoint(-0.016f, 1.04f);
        const Pt br = KeyboardLayout::screenQuadPoint(1.016f, 1.04f);

        const float caseDepth = 4.5f;

        // 键盘底下柔和的环境投影
        ctx.saveGState();
        const Path shadowPath = roundedQuadPath(Pt{tl.x, tl.y + caseDepth + 2}, Pt{tr.x, tr.y + caseDepth + 2},
                                                Pt{br.x, br.y + caseDepth + 3}, Pt{bl.x, bl.y + caseDepth + 3}, 6);
        ctx.setFillColor(Color::white(0, 0.22f));
        ctx.addPath(shadowPath);
        ctx.fillPath();
        ctx.restoreGState();

        // 深色 3D 机壳下沿
        Color baseColor;
        Color deckColor;
        Color keyColor;
        Color keyBorderColor;
        Color accentColor;

        switch (theme) {
            case KeyboardTheme::classicMilk:
                baseColor = Color{0.10f, 0.10f, 0.12f, 1.0f};
                deckColor = Color{0.14f, 0.14f, 0.16f, 1.0f};
                keyColor = Color{0.968f, 0.964f, 0.942f, 1.0f};
                keyBorderColor = Color{0.78f, 0.77f, 0.74f, 0.75f};
                accentColor = Color{0.97f, 0.70f, 0.16f, 1.0f};
                break;
            case KeyboardTheme::midnightHacker:
                baseColor = Color{0.06f, 0.06f, 0.08f, 1.0f};
                deckColor = Color{0.10f, 0.11f, 0.13f, 1.0f};
                keyColor = Color{0.21f, 0.22f, 0.25f, 1.0f};
                keyBorderColor = Color{0.11f, 0.11f, 0.13f, 0.95f};
                accentColor = Color{0.77f, 0.94f, 0.25f, 1.0f};
                break;
            case KeyboardTheme::retroCream:
                baseColor = Color{0.25f, 0.24f, 0.22f, 1.0f};
                deckColor = Color{0.38f, 0.36f, 0.33f, 1.0f};
                keyColor = Color{0.90f, 0.88f, 0.82f, 1.0f};
                keyBorderColor = Color{0.68f, 0.65f, 0.60f, 0.85f};
                accentColor = Color{0.88f, 0.42f, 0.24f, 1.0f};
                break;
        }

        const Path lowerChassis = roundedQuadPath(Pt{tl.x, tl.y + caseDepth}, Pt{tr.x, tr.y + caseDepth},
                                                  Pt{br.x, br.y + caseDepth}, Pt{bl.x, bl.y + caseDepth}, 5.5f);
        ctx.setFillColor(baseColor);
        ctx.addPath(lowerChassis);
        ctx.fillPath();

        const Path topChassis = roundedQuadPath(tl, tr, br, bl, 5.0f);
        ctx.setFillColor(deckColor);
        ctx.addPath(topChassis);
        ctx.fillPath();

        // 一颗颗键帽：紧凑干净的机械键盘间距，和参考视频一致
        const float padU = 0.0028f;
        const float padV = 0.014f;
        const Color glowBaseColor = glowColor(eyeTheme);

        for (const VisualKeycap& cap : KeyboardLayout::keycaps()) {
            const auto found = physics.keyGlow.find(cap.key);
            const float glow = found != physics.keyGlow.end() ? found->second : 0.0f;
            // 转 180° 朝着猫：su = 1 - u，sv = 1 - v
            const float su0 = (1.0f - (cap.xUnits + cap.widthUnits)) + padU;
            const float su1 = (1.0f - cap.xUnits) - padU;
            const float sv0 = (1.0f - static_cast<float>(cap.row + 1) / 5.0f) + padV;
            const float sv1 = (1.0f - static_cast<float>(cap.row) / 5.0f) - padV;

            const float pressDy = glow * 1.9f;
            const Pt kTL = offsetY(KeyboardLayout::screenQuadPoint(su0, sv0), pressDy);
            const Pt kTR = offsetY(KeyboardLayout::screenQuadPoint(su1, sv0), pressDy);
            const Pt kBR = offsetY(KeyboardLayout::screenQuadPoint(su1, sv1), pressDy);
            const Pt kBL = offsetY(KeyboardLayout::screenQuadPoint(su0, sv1), pressDy);

            const Path kPath = roundedQuadPath(kTL, kTR, kBR, kBL, 1.6f);

            Color fill = cap.isAmberAccent ? accentColor : keyColor;
            if (glow > 0.02f) {
                fill = blendColor(fill, glowBaseColor, glow * 0.55f);
            }

            ctx.setFillColor(fill);
            ctx.addPath(kPath);
            ctx.fillPath();

            ctx.setStrokeColor(keyBorderColor);
            ctx.setLineWidth(0.65f);
            ctx.addPath(kPath);
            ctx.strokePath();

            if (showLegends) {
                const bool isSpace = cap.key == PhysicalKey::space;
                const std::string legend = isSpace ? std::string("space") : keycapLegend(cap.key);
                if (!legend.empty()) {
                    float cx = (kTL.x + kTR.x + kBR.x + kBL.x) * 0.25f;
                    float cy = (kTL.y + kTR.y + kBR.y + kBL.y) * 0.25f;
                    if (isSpace) {
                        // 空格键就在猫身下：腿挡住了中间，露出来的一头不写字像块空白补丁。
                        // 把字写在露出来的那一头
                        const Pt sp = KeyboardLayout::screenQuadPoint(su0 + (su1 - su0) * 0.82f, (sv0 + sv1) * 0.5f);
                        cx = sp.x;
                        cy = sp.y + pressDy;
                    }
                    Color textColor;
                    if (cap.isAmberAccent || theme != KeyboardTheme::midnightHacker) {
                        textColor = Color{0.14f, 0.14f, 0.16f, 0.78f};
                    } else {
                        textColor = Color{0.88f, 0.90f, 0.92f, 0.82f};
                    }
                    const float fontSize = utf8Count(legend) <= 1 ? 5.2f : 4.2f;
                    const Font font{fontSize, weight::semibold};
                    const Size sz = ctx.measureText(legend, font);
                    ctx.saveGState();
                    ctx.translateBy(cx, cy);
                    // 键盘朝着猫（转了 180°），键帽字从猫的座位看是正的
                    ctx.rotate(kPi + 0.052f);
                    ctx.drawText(legend, font, textColor, Pt{-sz.width * 0.5f, -sz.height * 0.5f});
                    ctx.restoreGState();
                }
            }
        }

        // 按下的键：标志性的柔和黄绿背光光晕
        for (const auto& entry : physics.keyGlow) {
            const float glow = entry.second;
            if (!(glow > 0.05f)) continue;
            const Pt center = KeyboardLayout::canvasPoint(entry.first);
            drawRadialGlow(ctx, center, 17.0f + glow * 6.0f, glowBaseColor.withAlpha(0.36f * glow));
        }
    }

    // MARK: - Tail

    static void drawTail(Canvas& ctx, float seatX, float seatY, const CatPhysics& physics, CatCoatTheme coat) {
        const float p = physics.tailPhase;
        const float hunt = std::max(0.0f, std::min(1.0f, physics.huntIntensity.value));
        // 跳舞/看尾巴时摆幅加大
        const float amp = std::max(0.3f, physics.tailAmplitude);
        const float wag1 = std::sin(p) * (8.0f + hunt * 5.5f) * amp;
        const float wag2 = std::cos(p * 1.3f) * (6.0f + hunt * 4.5f) * amp;
        // 潜伏/捕猎时尾巴放低、绷紧地甩
        const float huntDrop = hunt * 14.0f;

        // 标志性的低扫：先往右下扫出去，尾尖俏皮地往上卷
        const Pt root{seatX + 34, seatY - 6};
        const Pt c1{seatX + 64, seatY + 2 + wag1 * 0.35f + huntDrop * 0.4f};
        const Pt c2{seatX + 66 + wag2 * 0.4f, seatY - 26 + wag1 * 0.7f + huntDrop};
        const Pt tip{seatX + 91 + wag2 * 0.5f, seatY - 30 + wag1 * 0.85f + huntDrop};

        ctx.saveGState();
        const Color tailColor = earTailColor(coat);
        ctx.setStrokeColor(tailColor);
        const float tailScale = static_cast<float>(pet ? pet->shape.tailWidth : 1);
        ctx.setLineWidth((coat == CatCoatTheme::siamese ? 9.5f : 11.0f) * tailScale);
        ctx.setLineCap(LineCap::Round);
        ctx.setLineJoin(LineJoin::Round);
        // Swift 用 ctx.path 取回当前路径；画布不提供，这里把同一条线先建成 Path 再加进当前路径（CTM 没变，结果一样）
        Path tailLine;
        tailLine.move(root);
        tailLine.addCurve(tip, c1, c2);
        ctx.addPath(tailLine);
        ctx.strokePath();
        if (patterned(coat)) {
            const Path& line = tailLine;
            ctx.saveGState();
            ctx.addPath(line.strokedOutline(StrokeStyle{11 * tailScale, LineCap::Round, LineJoin::Round, 10}));
            ctx.clip();
            ctx.setStrokeColor(coatRGB(coat == CatCoatTheme::shorthair ? 0x55595A : 0xA57543, 0.50f));
            ctx.setLineWidth(3.5f * tailScale);
            ctx.setLineCap(LineCap::Butt);
            for (const float t : {0.50f, 0.78f}) {
                const float u = 1 - t;
                const Pt pt{u * u * u * root.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * tip.x,
                            u * u * u * root.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * tip.y};
                const float dx = 3 * u * u * (c1.x - root.x) + 6 * u * t * (c2.x - c1.x) + 3 * t * t * (tip.x - c2.x);
                const float dy = 3 * u * u * (c1.y - root.y) + 6 * u * t * (c2.y - c1.y) + 3 * t * t * (tip.y - c2.y);
                const float length = std::max(0.001f, std::hypot(dx, dy));
                const float nx = -dy / length * 8;
                const float ny = dx / length * 8;
                ctx.move(Pt{pt.x + nx, pt.y + ny});
                ctx.addLine(Pt{pt.x - nx, pt.y - ny});
                ctx.strokePath();
            }
            ctx.restoreGState();
        }
        ctx.restoreGState();
    }

public:
    // MARK: - Unified C1-Continuous Cat Silhouette (Crown -> Cheeks -> Plush Neck -> Pear Hips)

    struct NeckSilhouette {
        /// Swift 的四元组 (CGPoint, CGPoint, CGPoint, CGPoint)
        std::array<Pt, 4> leftCurve;
        std::array<Pt, 4> rightCurve;
        bool isWedge;
    };

private:
    static NeckSilhouette drawUnifiedSilhouette(Canvas& ctx, float seatX, float seatY, Pt headCenter, float breath,
                                                const CatPhysics& physics, CatCoatTheme coat) {
        const float yaw = physics.headYaw.value;
        const float pitch = physics.headPitch.value;
        const float hTilt = physics.headTilt.value;
        const float bTilt = physics.bodyTilt.value;

        const float cH = std::cos(hTilt), sH = std::sin(hTilt);
        const float hk = headSize();
        auto H = [&](float lx, float ly) -> Pt {
            return Pt{headCenter.x + (lx * cH - ly * sH) * hk, headCenter.y + (lx * sH + ly * cH) * hk};
        };

        const float cB = std::cos(bTilt), sB = std::sin(bTilt);
        const float sy = physics.bodySquash.value;
        const float sx = (1.0f + (1.0f - sy) * 0.55f) * bodyScale();
        auto B = [&](float lx, float ly) -> Pt {
            const float rx = lx * sx;
            const float ry = ly * sy;
            return Pt{seatX + rx * cB - ry * sB, seatY + rx * sB + ry * cB};
        };

        const bool isSiamese = (coat == CatCoatTheme::siamese);
        const float cheekShift = yaw * 3.0f;
        const float crownDrop = pitch * 2.0f;
        // 自定义脸宽：胖脸猫（英短、大橘）两颊更鼓
        const float headScale = static_cast<float>(pet ? pet->shape.headWidth : 1);
        // 楔形头（德文）：头顶平而宽，颧骨在眼睛高度最宽，往下急收成小尖下巴
        const bool wedge = pet && pet->shape.headShape == PetSpec::HeadShape::wedge;
        // 楔形头另画一块（见下方 wedgeHead），这里身体轮廓的「头」只是藏在它后面的细脖子
        const float cheekHalfW = wedge ? 24.0f : (isSiamese ? 42.5f : 42.5f) * headScale;
        const float crownCtrlW = wedge ? 14.0f : (isSiamese ? 25.0f : 26.0f) * headScale;
        const float crownBaseY = isSiamese ? -29.5f : (wedge ? -10.0f : -30.0f);
        const float cheekY = isSiamese ? 6.5f : (wedge ? 14.0f : 5.0f);
        // 可爱化：脖子收一点，头从身体上鼓出来，不再是一整块墓碑形
        const float neckPinchX = isSiamese ? 6.5f : (wedge ? 2.0f : (isCute(coat) ? 8.5f : 2.5f));
        const float neckCtrlY = isSiamese ? 27.5f : 24.0f;
        const float hipHalfW = isSiamese ? 44.5f : 49.0f;
        const float waistCtrlW = isSiamese ? 41.0f : 51.5f;
        const float waistCtrlY = isSiamese ? -50.0f : -48.0f;
        const float botOuterW = isSiamese ? 42.0f : 47.0f;
        const float botInnerW = isSiamese ? 32.0f : 36.0f;
        const float botHalfW = isSiamese ? 22.0f : 24.0f;
        const float leftCheekX = -cheekHalfW + cheekShift * 0.4f;
        const float rightCheekX = cheekHalfW + cheekShift * 0.4f;

        // 一整条切线连续的闭合三次贝塞尔：不可能出现台阶或凸起
        const Pt crown = H(cheekShift * 0.2f, crownBaseY + crownDrop);
        const Pt rCheek = H(rightCheekX, cheekY);
        const Pt rHip = B(hipHalfW, -14);
        const Pt rBot = B(botHalfW, 12);
        const Pt lBot = B(-botHalfW, 12);
        const Pt lHip = B(-hipHalfW, -14);
        const Pt lCheek = H(leftCheekX, cheekY);

        const float cheekCtrlTopY = isSiamese ? -13.0f : (wedge ? 0.0f : -14.0f);
        const Pt rightCtrl1 = H(rightCheekX - neckPinchX, neckCtrlY);
        const Pt rightCtrl2 = B(waistCtrlW, waistCtrlY + breath * 0.5f);
        const Pt leftCtrl1 = B(-waistCtrlW, waistCtrlY + breath * 0.5f);
        const Pt leftCtrl2 = H(leftCheekX + neckPinchX, neckCtrlY);
        Path path;
        path.move(crown);
        path.addCurve(rCheek, H(crownCtrlW + cheekShift * 0.3f, crownBaseY + crownDrop),
                      H(rightCheekX + 1.5f, cheekCtrlTopY));
        path.addCurve(rHip, rightCtrl1, rightCtrl2);
        path.addCurve(rBot, B(botOuterW, 5), B(botInnerW, 12));
        path.addLine(lBot);
        path.addCurve(lHip, B(-botInnerW, 12), B(-botOuterW, 5));
        path.addCurve(lCheek, leftCtrl1, leftCtrl2);
        path.addCurve(crown, H(leftCheekX - 1.5f, cheekCtrlTopY), H(-crownCtrlW + cheekShift * 0.3f, crownBaseY + crownDrop));
        path.closeSubpath();

        // 楔形头（德文）：头顶平、两侧颧骨在眼睛高度最宽，往下收成小尖下巴；和身体合成一块填色
        const Path bodyOnly = path;
        std::optional<Path> wedgeHead;
        if (wedge) {
            const float sx = cheekShift * 0.4f;
            Path head;
            head.move(H(cheekShift * 0.2f, -31 + crownDrop));
            head.addCurve(H(44 + sx, -4), H(27, -32 + crownDrop), H(43 + sx, -22));
            head.addCurve(H(8 + sx, 31), H(45 + sx, 10), H(22 + sx, 26));
            head.addQuadCurve(H(-8 + sx, 31), H(sx, 35));
            head.addCurve(H(-44 + sx, -4), H(-22 + sx, 26), H(-45 + sx, 10));
            head.addCurve(H(cheekShift * 0.2f, -31 + crownDrop), H(-43 + sx, -22), H(-27, -32 + crownDrop));
            head.closeSubpath();
            path.addPath(head);
            wedgeHead = head;
        }

        ctx.saveGState();
        if (coat != CatCoatTheme::siamese) {
            ctx.setFillColor(bodyColor(coat));
            ctx.addPath(path);
            ctx.fillPath();
            if (patterned(coat)) {
                ctx.saveGState();
                ctx.addPath(path);
                ctx.clip();
                drawCoatMarks(ctx, seatX, seatY, headCenter, physics, coat);
                ctx.restoreGState();
            }
        } else {
            // 暹罗：暖燕麦奶白渐变 + 背上柔和的烘焙色阴影 + 2.5D 转动的重点色面罩
            ctx.addPath(path);
            ctx.clip();

            const std::vector<GradientStop> bodyColors = {{0.15f, siameseCream()}, {1.0f, siameseLatte()}};
            ctx.drawLinearGradient(bodyColors, Pt{seatX, headCenter.y - 34}, Pt{seatX, seatY + 18},
                                   GradientExtend{true, true});

            // 头顶耳根处柔和的烘焙色过渡，深色耳朵自然地融进奶白头里
            const float yawRad = yaw * 0.50f;
            const float pitchRad = pitch * 0.36f;
            ctx.saveGState();
            ctx.translateBy(headCenter.x, headCenter.y);
            ctx.rotate(hTilt);

            // 2.5D 转动的重点色「挖煤」面罩（柔和的摩卡光晕叠丝绒深棕口鼻）
            const Pt maskCenter = projectHead3D(0, 3.0f, 27.0f, yawRad, pitchRad).pt;
            const float maskScaleX = std::max(0.76f, std::cos(yawRad * 0.7f));
            const float maskScaleY = std::max(0.82f, std::cos(pitchRad * 0.7f));

            // 第 1 层：宽的眼周和两颊摩卡光晕（startRadius 为 0，中心永远不会有洞）
            ctx.saveGState();
            ctx.translateBy(maskCenter.x, maskCenter.y);
            ctx.scaleBy(maskScaleX * 1.24f, maskScaleY * 0.88f);
            const std::vector<GradientStop> maskColors = {
                {0.0f, siamesePoint()},
                {0.42f, siamesePoint().withAlpha(0.92f)},
                {0.74f, siameseMocha().withAlpha(0.62f)},
                {1.0f, siameseMocha().withAlpha(0.0f)}};
            ctx.drawRadialGradient(maskColors, Pt{0, 0}, 0, Pt{0, 0}, 31.5f, GradientExtend{true, false});
            ctx.restoreGState();

            // 第 2 层：眼睛下方柔和的暖可可口鼻
            const Pt muzzleCenter = projectHead3D(0, 7.5f, 28.0f, yawRad, pitchRad).pt;
            ctx.saveGState();
            ctx.translateBy(muzzleCenter.x, muzzleCenter.y);
            ctx.scaleBy(maskScaleX * 1.04f, maskScaleY * 0.76f);
            const std::vector<GradientStop> muzzleColors = {
                {0.0f, siamesePoint()},
                {0.50f, siamesePoint().withAlpha(0.85f)},
                {1.0f, siamesePoint().withAlpha(0.0f)}};
            ctx.drawRadialGradient(muzzleColors, Pt{0, 0}, 0, Pt{0, 0}, 19.5f, GradientExtend{true, false});
            ctx.restoreGState();
            ctx.restoreGState();
        }
        ctx.restoreGState();

        // 可爱化：下巴下面一道柔和的阴影把头和身体分开，再描一圈同色系轮廓
        if (isCute(coat)) {
            ctx.saveGState();
            ctx.addPath(path);
            ctx.clip();
            ctx.setStrokeColor(cuteOutline(coat, 0.42f));
            ctx.setLineWidth(2.2f);
            ctx.setLineCap(LineCap::Round);
            // 楔形头自带下巴轮廓线，不用再画分界阴影
            if (!wedge) {
                ctx.move(H(-27 * headScale, 27));
                ctx.addQuadCurve(H(27 * headScale, 27), H(0, 38));
                ctx.strokePath();
            }
            if (pet && pet->shape.wavyCoat == true) {
                // 卷毛：胸口和两侧一串串小波浪，颜色只比毛色深一点
                ctx.setStrokeColor(cuteOutline(coat, 0.26f));
                ctx.setLineWidth(1.2f);
                const std::pair<float, float> waves[] = {{-20, -66}, {6, -60}, {-30, -44}, {18, -42}, {-8, -36},
                                                         {-34, -20}, {28, -20}, {-14, -14}, {12, -10}};
                for (const auto& [x, y] : waves) {
                    ctx.move(B(x - 6, y));
                    ctx.addQuadCurve(B(x, y), B(x - 3, y - 3.2f));
                    ctx.addQuadCurve(B(x + 6, y), B(x + 3, y + 3.2f));
                }
                ctx.strokePath();
            }
            ctx.restoreGState();
            if (pet && pet->shape.fluffy == true) {
                drawCheekFluff(ctx, H, cheekHalfW, cheekY, coat);
            }
            ctx.saveGState();
            ctx.setStrokeColor(cuteOutline(coat));
            ctx.setLineWidth(1.6f);
            ctx.setLineJoin(LineJoin::Round);
            if (wedgeHead) {
                const Path& head = *wedgeHead;
                // 身体只描头外面的部分（脸上不能有身体的线），头整圈描（带出下巴）
                ctx.saveGState();
                ctx.addRect(Rect{-1000, -1000, 3000, 3000});
                ctx.addPath(head);
                ctx.clip(FillRule::EvenOdd);
                ctx.addPath(bodyOnly);
                ctx.strokePath();
                ctx.restoreGState();
                ctx.addPath(head);
            } else {
                ctx.addPath(path);
            }
            ctx.strokePath();
            ctx.restoreGState();
        }

        // 暹罗奶白身体上极柔和的绒毛边（绝不用生硬的深色描边）
        if (coat == CatCoatTheme::siamese) {
            ctx.saveGState();
            ctx.setStrokeColor(siameseOutline());
            ctx.setLineWidth(1.0f);
            ctx.addPath(path);
            ctx.strokePath();
            ctx.restoreGState();
        }

        // 底边轻轻露出来的收起的后爪
        ctx.saveGState();
        ctx.translateBy(seatX, seatY);
        ctx.rotate(bTilt);
        ctx.scaleBy(sx, sy);
        ctx.setFillColor(pawColor(coat));

        const float leftHindX = isSiamese ? -31.0f : -35.0f;
        const float hindW = isSiamese ? 15.5f : 17.0f;
        const float rightHindX = isSiamese ? 15.5f : 18.0f;
        const float leftHindY = isSiamese ? 3.5f : 3.0f;
        const float leftHindH = isSiamese ? 12.0f : 11.0f;
        const float rightHindY = (coat == CatCoatTheme::classicBlack || isSiamese) ? 4.5f : 3.0f;
        const float rightHindH = (coat == CatCoatTheme::classicBlack || isSiamese) ? 12.5f : 11.0f;

        ctx.fillEllipse(Rect{leftHindX, leftHindY, hindW, leftHindH});
        if (physics.hindFootActive.value < 0.35f) {
            ctx.fillEllipse(Rect{rightHindX, rightHindY, hindW, rightHindH});
        }

        // 收起的后腿底边一道淡淡的亮边
        const Color rimColor = (coat == CatCoatTheme::siamese) ? siameseCream().withAlpha(0.55f)
                                                               : creaseColor(coat).withAlpha(0.58f);
        ctx.setStrokeColor(rimColor);
        ctx.setLineWidth(1.3f);
        ctx.setLineCap(LineCap::Round);
        ctx.addArc(Pt{leftHindX + hindW * 0.5f, leftHindY + leftHindH * 0.5f}, 7.5f, 0.25f, kPi - 0.25f, false);
        ctx.strokePath();
        if (physics.hindFootActive.value < 0.35f) {
            ctx.addArc(Pt{rightHindX + hindW * 0.5f, rightHindY + rightHindH * 0.5f}, 7.5f, 0.25f, kPi - 0.25f, false);
            ctx.strokePath();
        }
        ctx.restoreGState();
        return NeckSilhouette{std::array<Pt, 4>{lCheek, leftCtrl2, leftCtrl1, lHip},
                              std::array<Pt, 4>{rCheek, rightCtrl1, rightCtrl2, rHip}, wedge};
    }

    /// 长毛猫（金渐层）两颊的蓬毛：脸颊外侧几撮尖尖的毛，盖住描边，只描外缘
    static void drawCheekFluff(Canvas& ctx, const std::function<Pt(float, float)>& H, float cheekHalfW, float cheekY,
                               CatCoatTheme coat) {
        for (const float sign : {-1.0f, 1.0f}) {
            const std::vector<Pt> edge = {
                H(sign * (cheekHalfW - 3), cheekY - 9), H(sign * (cheekHalfW + 6), cheekY - 3),
                H(sign * (cheekHalfW + 1), cheekY + 1), H(sign * (cheekHalfW + 8), cheekY + 6),
                H(sign * (cheekHalfW + 1), cheekY + 9), H(sign * (cheekHalfW + 5), cheekY + 15),
                H(sign * (cheekHalfW - 5), cheekY + 16)};
            Path fill;
            std::vector<Pt> outline = edge;
            outline.push_back(H(sign * (cheekHalfW - 9), cheekY + 4));
            fill.addLines(outline);
            fill.closeSubpath();
            ctx.saveGState();
            ctx.setFillColor(bodyColor(coat));
            ctx.addPath(fill);
            ctx.fillPath();
            ctx.setStrokeColor(cuteOutline(coat));
            ctx.setLineWidth(1.4f);
            ctx.setLineJoin(LineJoin::Round);
            ctx.addLines(edge);
            ctx.strokePath();
            ctx.restoreGState();
        }
    }

    static Pt coatMarkPoint(Pt p, bool headSurface, bool skull, CatCoatTheme coat, float seatX, float seatY, Pt head,
                            const CatPhysics& physics) {
        if (headSurface) {
            const float depth = coat == CatCoatTheme::orangeWhite
                                    ? 29.6f * std::sqrt(std::max(0.0f, 1 - std::pow(p.x / 46, 2.0f) - std::pow(p.y / 40, 2.0f)))
                                    : 27.5f;
            const Pt projected = skull ? Pt{p.x * headSize(), p.y * headSize()}
                                       : projectHead3D(p.x, p.y, depth, physics.headYaw.value * 0.50f,
                                                       physics.headPitch.value * 0.36f)
                                             .pt;
            const float c = std::cos(physics.headTilt.value), s = std::sin(physics.headTilt.value);
            return Pt{head.x + projected.x * c - projected.y * s, head.y + projected.x * s + projected.y * c};
        }
        const float sy = physics.bodySquash.value, sx = (1 + (1 - sy) * 0.55f) * bodyScale();
        const float c = std::cos(physics.bodyTilt.value), s = std::sin(physics.bodyTilt.value);
        return Pt{seatX + p.x * sx * c - p.y * sy * s, seatY + p.x * sx * s + p.y * sy * c};
    }
    static void drawCoatMarks(Canvas& ctx, float seatX, float seatY, Pt head, const CatPhysics& physics,
                              CatCoatTheme coat) {
        // CoatPatterns.marks(for:)：美短、橘白有花纹，其余没有
        std::vector<CoatMark> marks;
        if (coat == CatCoatTheme::shorthair) {
            marks = shorthairMarks();
        } else if (coat == CatCoatTheme::orangeWhite) {
            marks = orangeWhiteMarks();
        }
        if (pet && pet->tricolor == true && coat == CatCoatTheme::orangeWhite) {
            marks = tricolorMarks(marks);
        }
        if (isCute(coat)) {
            auto found = std::find_if(marks.begin(), marks.end(),
                                      [](const CoatMark& mark) { return mark.head && mark.rgb == 0xF2EEE4; });
            if (found != marks.end()) {
                const CoatMark m = *found;
                *found = CoatMark{true, false, 0, m.rgb, m.alpha,
                                  catrenderer_detail::toCoatPoints(pet && pet->whiteFace == true ? whiteFaceMask
                                                                                                 : cuteMuzzle)};
            }
        }
        auto markPath = [&](const CoatMark& mark) -> Path {
            Path path;
            for (size_t i = 0; i < mark.points.size(); ++i) {
                const Pt p = coatMarkPoint(Pt{mark.points[i].x, mark.points[i].y}, mark.head, mark.skull, coat, seatX,
                                           seatY, head, physics);
                if (i == 0) {
                    path.move(p);
                } else {
                    path.addLine(p);
                }
            }
            if (mark.width == 0) path.closeSubpath();
            return path;
        };
        for (const CoatMark& mark : marks) {
            ctx.saveGState();
            Path path = markPath(mark);
            const Color color = coatRGB(static_cast<int>(mark.rgb), mark.alpha);
            if (mark.width == 0) {
                path.closeSubpath();
                ctx.setFillColor(color);
                ctx.addPath(path);
                ctx.fillPath();
            } else {
                ctx.setStrokeColor(color);
                ctx.setLineWidth(mark.width);
                ctx.setLineCap(LineCap::Round);
                ctx.setLineJoin(LineJoin::Round);
                ctx.addPath(path);
                ctx.strokePath();
            }
            ctx.restoreGState();
        }
    }

    /// 三花：在橘白的色块基础上，把左半边脸（阴阳脸）和左侧身上那块色块换成黑色。
    /// 黑色脸块插在头顶色块之后、白色口鼻之前，口鼻的白色照样盖在上面
    static std::vector<CoatMark> tricolorMarks(const std::vector<CoatMark>& marks) {
        std::vector<CoatMark> result = marks;
        const CoatMark leftFace{true, true, 0, static_cast<unsigned int>(tricolorPatchRGB), 1,
                                {CoatPoint{-100, -100}, CoatPoint{-2, -100}, CoatPoint{-2, -44}, CoatPoint{-8, -26},
                                 CoatPoint{-18, -8}, CoatPoint{-30, 8}, CoatPoint{-38, 24}, CoatPoint{-100, 30}}};
        auto skull = std::find_if(result.begin(), result.end(), [](const CoatMark& mark) { return mark.skull; });
        if (skull != result.end()) {
            result.insert(skull + 1, leftFace);
        }
        // 左侧身体那块色块（起点 -31, -39.5）
        auto side = std::find_if(result.begin(), result.end(), [](const CoatMark& mark) {
            return !mark.head && !mark.points.empty() && mark.points.front().x == -31 && mark.points.front().y == -39.5f;
        });
        if (side != result.end()) {
            const CoatMark m = *side;
            *side = CoatMark{m.head, m.skull, m.width, static_cast<unsigned int>(tricolorPatchRGB), m.alpha, m.points};
        }
        return result;
    }

    // MARK: - 3rd Key Hind Foot Easter Egg

    static void drawHindFoot(Canvas& ctx, float seatX, float seatY, const CatPhysics& physics, CatCoatTheme coat) {
        const Pt hip{seatX + 26, seatY + 2};
        const Pt target = physics.hindFoot.point();
        const Pt mid{(hip.x + target.x) * 0.5f + 10, (hip.y + target.y) * 0.5f - 8};

        drawLimb(ctx, hip, mid, target, 15.0f, 12.0f, true, 0.85f * physics.hindFootActive.value, coat);
    }

public:
    // MARK: - 2.5D Spherical Head Projection Helper

    /// projectHead3D 的返回值 (pt, z)
    struct HeadProjection {
        Pt pt;
        float z;
    };

    /// 把猫头椭球上的一个 3D 点按 (yawRad, pitchRad) 转过之后投影到头部局部 2D 坐标：Live2D 式的 2.5D 转头
    static HeadProjection projectHead3D(float x, float y, float z, float yawRad, float pitchRad) {
        // 1. 绕 Y 轴 yaw（正值 = 往观众右边转）
        const float cy = std::cos(yawRad);
        const float sy = std::sin(yawRad);
        const float x1 = x * cy + z * sy;
        const float z1 = -x * sy + z * cy;

        // 2. 绕 X 轴 pitch（正值 = 低头）
        const float cp = std::cos(pitchRad);
        const float sp = std::sin(pitchRad);
        const float y2 = y * cp + z1 * sp;
        const float z2 = -y * sp + z1 * cp;

        // 头部大小：头上画的所有东西（五官、耳朵、花纹、装扮）都按它等比缩放；z 不缩，遮挡判断不变
        const float k = headSize();
        return HeadProjection{Pt{x1 * k, y2 * k}, z2};
    }

    /// 头部大小系数（德文这种小脑袋 < 1）；经典猫恒为 1
    static float headSize() { return static_cast<float>(pet ? pet->shape.headSize : 1); }

    // MARK: - 2.5D Ears Layer (drawn behind unified silhouette so Siamese seal-point ears emerge organically!)

    static void drawEarsLayer(Canvas& ctx, Pt center, const CatPhysics& physics, CatCoatTheme coat) {
        ctx.saveGState();
        ctx.translateBy(center.x, center.y);
        ctx.rotate(physics.headTilt.value);

        const float yawRad = physics.headYaw.value * 0.50f;
        const float pitchRad = physics.headPitch.value * 0.36f;
        const float fold = physics.earFold.value;
        const float twitch = physics.earTwitch.value * 0.045f;

        drawEar3D(ctx, true, yawRad, pitchRad, fold, twitch, coat);
        drawEar3D(ctx, false, yawRad, pitchRad, fold, -twitch, coat);

        ctx.restoreGState();
    }

private:
    // MARK: - 2.5D Head Features (Luminous Eyes & Whiskers)

    static void drawHeadFeatures(Canvas& ctx, Pt center, const CatPhysics& physics, EyeColorTheme eyeTheme,
                                 CatCoatTheme coat) {
        ctx.saveGState();
        ctx.translateBy(center.x, center.y);
        ctx.rotate(physics.headTilt.value);

        const float yaw = physics.headYaw.value;      // -1（左）.. +1（右）
        const float pitch = physics.headPitch.value;  // -1（抬头）.. +1（低头）
        const float yawRad = yaw * 0.50f;             // 约 ±28.5° 的转头
        const float pitchRad = pitch * 0.36f;         // 约 ±20.5° 的点头

        // 1. 3D 投影的眼睛：真实的球面透视缩短和视差
        drawEye3D(ctx, true, yawRad, pitchRad, physics, eyeTheme, coat);
        drawEye3D(ctx, false, yawRad, pitchRad, physics, eyeTheme, coat);

        // 1b. 暹罗：小小的猫鼻子 + 精致的 `:3` 嘴（小豆泥的萌点）
        if (coat == CatCoatTheme::siamese) {
            const Pt nose = projectHead3D(0, 8.2f, 29.0f, yawRad, pitchRad).pt;
            const Pt mouthL = projectHead3D(-4.2f, 12.2f, 28.4f, yawRad, pitchRad).pt;
            const Pt mouthM = projectHead3D(0, 11.2f, 28.8f, yawRad, pitchRad).pt;
            const Pt mouthR = projectHead3D(4.2f, 12.2f, 28.4f, yawRad, pitchRad).pt;
            ctx.saveGState();
            // 小小的暖深玫瑰咖啡色三角鼻
            Path nPath;
            nPath.move(Pt{nose.x - 2.3f, nose.y - 1.1f});
            nPath.addQuadCurve(Pt{nose.x + 2.3f, nose.y - 1.1f}, Pt{nose.x, nose.y - 1.6f});
            nPath.addQuadCurve(Pt{nose.x, nose.y + 1.5f}, Pt{nose.x + 1.8f, nose.y + 0.6f});
            nPath.addQuadCurve(Pt{nose.x - 2.3f, nose.y - 1.1f}, Pt{nose.x - 1.8f, nose.y + 0.6f});
            nPath.closeSubpath();
            ctx.setFillColor(Color{0.14f, 0.09f, 0.08f, 0.95f});
            ctx.addPath(nPath);
            ctx.fillPath();
            // 浅摩卡色的 `ω` 小猫嘴
            ctx.setStrokeColor(Color{0.78f, 0.66f, 0.56f, 0.55f});
            ctx.setLineWidth(1.05f);
            ctx.setLineCap(LineCap::Round);
            ctx.move(mouthL);
            ctx.addQuadCurve(mouthM, Pt{(mouthL.x + mouthM.x) * 0.5f, mouthL.y + 1.6f});
            ctx.addQuadCurve(mouthR, Pt{(mouthM.x + mouthR.x) * 0.5f, mouthR.y + 1.6f});
            ctx.strokePath();
            ctx.restoreGState();
        }

        // 1b'. 可爱化：腮红 + 粉色小鼻子 + ω 嘴
        const float open = std::max(0.0f, std::min(1.0f, physics.mouthOpen.value));
        if (isCute(coat)) {
            drawCuteFace(ctx, yawRad, pitchRad, coat, open);
        }

        // 1c. 张嘴：唱歌 / 打哈欠 / 舔爪子
        if (open > 0.04f) {
            const Pt mouth = projectHead3D(0, 13.5f, 28.2f, yawRad, pitchRad).pt;
            const float w = 4.5f + open * 5.5f;
            const float h = 2 + open * 9;
            const Rect rect{mouth.x - w / 2, mouth.y - 1.5f, w, h};
            ctx.saveGState();
            ctx.setFillColor(rgb(0x3A1C1F));
            ctx.fillEllipse(rect);
            // 舌头：下半部分的粉色
            ctx.addEllipse(rect);
            ctx.clip();
            ctx.setFillColor(rgb(0xF08A9B));
            ctx.fillEllipse(Rect{rect.minX() + w * 0.12f, rect.minY() + h * 0.52f, w * 0.76f, h * 0.7f});
            ctx.restoreGState();
            // 黑猫的嘴和脸同色，描一圈浅色边才看得见
            if (coat == CatCoatTheme::classicBlack) {
                ctx.saveGState();
                ctx.setStrokeColor(contourMint.withAlpha(0.55f));
                ctx.setLineWidth(0.9f);
                ctx.strokeEllipse(rect);
                ctx.restoreGState();
            }
        }

        // 2. 3D 投影的胡须（转头时外侧胡须伸出轮廓）
        drawWhiskers3D(ctx, yawRad, pitchRad, physics, coat);

        ctx.restoreGState();
    }

    static void drawEar3D(Canvas& ctx, bool isLeft, float yawRad, float pitchRad, float fold, float twitch,
                          CatCoatTheme coat) {
        const float sign = isLeft ? -1.0f : 1.0f;
        const bool isSiamese = (coat == CatCoatTheme::siamese);
        const PetSpec::EarStyle earStyle = pet ? pet->shape.earStyle : PetSpec::EarStyle::pointed;
        if (earStyle == PetSpec::EarStyle::floppy) {
            drawFloppyEar(ctx, sign, yawRad, pitchRad, fold, twitch, coat);
            return;
        }
        // 自定义耳朵：大小系数；折耳更短并向外压下去；圆耳又短又圆
        const float earScale = static_cast<float>(pet ? pet->shape.earSize : 1) *
                               (earStyle == PetSpec::EarStyle::folded ? 0.52f
                                                                      : (earStyle == PetSpec::EarStyle::round ? 0.5f : 1.0f));
        const float styleFold = earStyle == PetSpec::EarStyle::folded ? 0.62f : 0.0f;
        // 暹罗（小豆泥风）：小巧、圆润的三角猫耳
        const float flare = static_cast<float>(pet ? pet->shape.earFlare : 0);
        const float foldAngle = sign * ((isSiamese ? 0.14f : 0.06f) + fold * 0.34f + styleFold + flare) + twitch;
        const float earLen = (isSiamese ? 29.5f : 32.0f) * earScale;

        const float tipDx = std::sin(foldAngle) * earLen;
        const float tipDy = -std::cos(foldAngle) * earLen;

        // 耳根稳稳扎在头顶轮廓里面，任何 yaw/pitch 下都和头无缝相接
        // 大耳朵（德文）耳根更宽：内侧往头顶中间靠、外侧往脸颊压低
        const bool wideBase = earScale > 1.2f;
        const Pt innerBase3D = projectHead3D(sign * (isSiamese ? 10.0f : (wideBase ? 5.5f : 9.0f)),
                                             isSiamese ? -16.5f : (wideBase ? -19.0f : -16.0f), 0.0f, yawRad, pitchRad)
                                   .pt;
        const Pt outerBase3D = projectHead3D(sign * (isSiamese ? 35.5f : (wideBase ? 37.5f : 35.0f)),
                                             isSiamese ? -4.5f : (wideBase ? 0.5f : -5.0f), -2.0f, yawRad, pitchRad)
                                   .pt;
        const Pt tip3D = projectHead3D(sign * (isSiamese ? 25.0f : 24.5f) + tipDx, (isSiamese ? -18.5f : -20.0f) + tipDy,
                                       -3.0f, yawRad, pitchRad)
                             .pt;

        // 柔软毛绒的圆耳尖
        // 大耳朵（德文）耳尖也跟着圆润，不然像两把尖刀
        const float bigEarRound = earScale > 1.2f ? 2.3f : 1.0f;
        const float tipSpread = (isSiamese ? 4.2f : 3.8f) *
                                (earStyle == PetSpec::EarStyle::round ? 2.4f
                                                                      : (earStyle == PetSpec::EarStyle::folded ? 1.5f : 1.0f)) *
                                bigEarRound;
        const Pt tipLeft{tip3D.x - sign * tipSpread, tip3D.y + 2.8f};
        const Pt tipRight{tip3D.x + sign * tipSpread, tip3D.y + 3.2f};

        Path ear;
        ear.move(innerBase3D);
        ear.addQuadCurve(tipLeft, Pt{(innerBase3D.x + tipLeft.x) * 0.5f - sign * 1.5f,
                                     (innerBase3D.y + tipLeft.y) * 0.5f - 2.0f});
        ear.addQuadCurve(tipRight, Pt{tip3D.x, tip3D.y - 2.2f});
        ear.addQuadCurve(outerBase3D, Pt{(outerBase3D.x + tipRight.x) * 0.5f + sign * 2.5f,
                                         (outerBase3D.y + tipRight.y) * 0.5f - 2.0f});
        ear.closeSubpath();

        ctx.saveGState();
        ctx.setFillColor(earTailColor(coat));
        ctx.addPath(ear);
        ctx.fillPath();

        // 暹罗的大耳朵画暖灰可可色的耳内，软软的、一眼是猫耳
        // （可爱化的猫画粉色耳内）
        if (isSiamese || (isCute(coat) && earStyle != PetSpec::EarStyle::folded)) {
            // 大耳朵（德文）的粉色耳内几乎占满整只耳朵
            const bool big = earScale > 1.2f;
            const Pt inI{innerBase3D.x + (tip3D.x - innerBase3D.x) * (big ? 0.12f : 0.24f) + sign * (big ? 2.0f : 3.0f),
                         innerBase3D.y + (tip3D.y - innerBase3D.y) * (big ? 0.08f : 0.16f)};
            const Pt outI{outerBase3D.x + (tip3D.x - outerBase3D.x) * (big ? 0.12f : 0.20f) - sign * (big ? 2.4f : 3.8f),
                          outerBase3D.y + (tip3D.y - outerBase3D.y) * (big ? 0.10f : 0.18f)};
            const float tipW = big ? 0.8f : 0.68f;
            const Pt tipI{(innerBase3D.x + outerBase3D.x) * (1 - tipW) / 2 + tip3D.x * tipW,
                          (innerBase3D.y + outerBase3D.y) * (big ? 0.09f : 0.14f) + tip3D.y * (big ? 0.82f : 0.72f) + 2.5f};
            Path inner;
            inner.move(inI);
            inner.addQuadCurve(tipI, Pt{(inI.x + tipI.x) * 0.5f - sign * 0.8f, (inI.y + tipI.y) * 0.5f});
            inner.addQuadCurve(outI, Pt{(outI.x + tipI.x) * 0.5f + sign * 1.2f, (outI.y + tipI.y) * 0.5f});
            inner.closeSubpath();
            ctx.setFillColor(isSiamese ? siameseInnerEar() : HexColor::mix(rgb(0xF4ABAE), earTailColor(coat), 0.22f));
            ctx.addPath(inner);
            ctx.fillPath();
        }
        ctx.restoreGState();
    }

    /// 垂耳（狗、垂耳兔）：从头顶两侧垂下来的软耳片，画在头后面，只露出脸颊外侧的部分；
    /// 摸头时（fold）往后贴，跟着 twitch 轻轻甩
    static void drawFloppyEar(Canvas& ctx, float sign, float yawRad, float pitchRad, float fold, float twitch,
                              CatCoatTheme coat) {
        const float size = static_cast<float>(pet ? pet->shape.earSize : 1);
        const float swing = twitch * 6 - fold * 4;
        const Pt root1 = projectHead3D(sign * 14, -27, 4, yawRad, pitchRad).pt;
        const Pt root2 = projectHead3D(sign * 34, -18, -4, yawRad, pitchRad).pt;
        const Pt tip = projectHead3D(sign * (48 + 6 * size) + swing * sign, 8 + 22 * size, -6, yawRad, pitchRad).pt;
        Path ear;
        ear.move(root1);
        ear.addCurve(tip, Pt{root1.x + sign * 26 * size, root1.y - 10}, Pt{tip.x + sign * 10 * size, tip.y - 14 * size});
        ear.addCurve(root2, Pt{tip.x - sign * 12 * size, tip.y + 8 * size}, Pt{root2.x + sign * 2, root2.y + 14});
        ear.closeSubpath();
        ctx.saveGState();
        ctx.setFillColor(earTailColor(coat));
        ctx.addPath(ear);
        ctx.fillPath();
        // 耳片内侧一道柔和的暗部，做出厚度
        ctx.addPath(ear);
        ctx.clip();
        ctx.setStrokeColor(HexColor::mix(earTailColor(coat), catrenderer_detail::kBlack, 0.25f, 0.5f));
        ctx.setLineWidth(3);
        ctx.move(Pt{(root1.x + root2.x) / 2, (root1.y + root2.y) / 2 + 4});
        ctx.addQuadCurve(Pt{tip.x - sign * 4, tip.y - 6}, Pt{tip.x + sign * 2, (root2.y + tip.y) / 2});
        ctx.strokePath();
        ctx.restoreGState();
    }

    static void drawEye3D(Canvas& ctx, bool isLeft, float yawRad, float pitchRad, const CatPhysics& physics,
                          EyeColorTheme eyeTheme, CatCoatTheme coat) {
        const float sign = isLeft ? -1.0f : 1.0f;
        std::optional<Color> secondEye;
        if (isLeft && pet) secondEye = pet->secondEyeColor();
        const Color eyeColor = secondEye ? *secondEye : (pet ? pet->eyeColor() : primaryColor(eyeTheme));
        const bool cute = isCute(coat);
        // 自定义瞳色不走暹罗蓝的专用渐变
        eyeTheme = (pet && eyeTheme == EyeColorTheme::siameseBlue) ? EyeColorTheme::iceCyan : eyeTheme;

        // 眼睛贴在 3D 头球的正面 (±17.5, -2.0, +28.0)
        const HeadProjection proj = projectHead3D(sign * 17.2f, -2.0f, 27.5f, yawRad, pitchRad);

        // 真实的球面透视缩短：转向边缘的那只眼睛横向变窄
        const float eyeNormalAngle = yawRad + sign * 0.34f;
        const float foreshortenX = std::max(0.64f, std::min(1.06f, std::cos(eyeNormalAngle) / std::cos(0.34f)));
        const float foreshortenY = std::max(0.78f, std::min(1.03f, std::cos(pitchRad * 0.85f)));

        ctx.saveGState();
        ctx.translateBy(proj.pt.x, proj.pt.y);
        ctx.scaleBy(foreshortenX, foreshortenY);

        // 模式 1：开心闭眼的发光弧线（摸头）
        if (physics.isHappyClosedEyes()) {
            ctx.setStrokeColor(eyeColor);
            ctx.setLineWidth(2.6f);
            ctx.setLineCap(LineCap::Round);
            ctx.move(Pt{-11.5f, 1.0f});
            ctx.addQuadCurve(Pt{11.5f, 1.0f}, Pt{sign * 1.5f, 3.4f});
            ctx.strokePath();
            ctx.restoreGState();
            return;
        }

        // 模式 2：舒服得眯成一条发光的缝（摸背/摸身体）
        if (physics.isBlissfulSquint()) {
            ctx.setFillColor(eyeColor);
            Path slit;
            slit.move(Pt{-11.5f, -0.5f});
            slit.addQuadCurve(Pt{11.5f, -0.5f}, Pt{0, 0.6f});
            slit.addQuadCurve(Pt{-11.5f, -0.5f}, Pt{0, 4.8f});
            slit.closeSubpath();
            ctx.addPath(slit);
            ctx.fillPath();
            ctx.restoreGState();
            return;
        }

        const float hunt = std::max(0.0f, std::min(1.0f, physics.huntIntensity.value));

        // 猫眼微微上挑（瞪圆捕猎时稍微放平）
        ctx.rotate(sign * (0.06f * (1.0f - hunt * 0.6f)));

        // 全神贯注捕猎时眼睛更圆、稍大
        const bool isSiameseEye = (coat == CatCoatTheme::siamese && eyeTheme == EyeColorTheme::siameseBlue);
        // 可爱化：眼睛更圆一点
        const float eyeScale = static_cast<float>(pet ? pet->shape.eyeScale : 1);
        const float rx = ((isSiameseEye ? 11.4f + hunt * 1.3f : 12.0f + hunt * 1.1f) + (cute ? 0.6f : 0.0f)) * eyeScale;
        const float ry = ((isSiameseEye ? 9.8f + hunt * 2.0f : 10.8f + hunt * 1.8f) + (cute ? 1.4f : 0.0f)) * eyeScale;
        const Rect eyeRect{-rx, -ry, rx * 2, ry * 2};

        // 先裁到眼睛开口再画虹膜/瞳孔：在抗锯齿的椭圆上再盖眼皮会留一圈彩边
        ctx.saveGState();
        ctx.addEllipse(eyeRect);
        ctx.clip();

        const float closure = std::max(0.0f, std::min(1.0f, physics.effectiveEyeClosure()));
        if (closure >= 1) {
            ctx.restoreGState();
            ctx.restoreGState();
            return;
        }
        if (closure > 0) {
            ctx.clipTo(Rect{-rx - 2, -ry + 2 * ry * closure, 2 * rx + 4, 2 * ry * (1 - closure)});
        }

        // 发光的虹膜（暹罗：从上到下半透明的浅冰蓝晕染）
        ctx.setFillColor(eyeColor);
        ctx.fill(eyeRect);
        if (eyeTheme == EyeColorTheme::siameseBlue) {
            const std::vector<GradientStop> irisCols = {
                {0.0f, Color{0.56f, 0.77f, 0.90f, 1.0f}},    // #8FC4E6 柔和的冷色上半虹膜
                {0.55f, Color{0.71f, 0.87f, 0.96f, 1.0f}},   // #B5DEF5 通透的淡天蓝
                {1.0f, Color{0.86f, 0.945f, 0.99f, 1.0f}}};  // #DBF1FC 清亮的下半虹膜
            ctx.drawLinearGradient(irisCols, Pt{0, -ry}, Pt{0, ry}, GradientExtend{true, true});
        }

        // 瞳孔从竖直杏仁缝平滑变成捕猎时的超大圆黑波霸瞳孔
        const Pt gaze = physics.eyeGaze.point();
        const float px = gaze.x * (4.2f - hunt * 1.2f);
        const float py = gaze.y * (3.6f - hunt * 1.0f);
        const float pScale = physics.pupilScale.value;
        // 可爱化：平时就是圆圆的大瞳孔（不是细竖瞳）
        const float normalW = (cute ? 10.5f : 5.0f) * pScale * eyeScale;
        const float normalH = (cute ? 13.0f : 13.5f) * std::min(1.12f, pScale) * eyeScale;
        const float huntDiameter = 18.8f;  // 超大圆瞳孔，外面留一圈电光黄绿
        const float pupilW = normalW + (huntDiameter - normalW) * hunt;
        const float pupilH = normalH + (huntDiameter - normalH) * hunt;
        const Rect pupilRect{px - pupilW * 0.5f, py - pupilH * 0.5f, pupilW, pupilH};
        // 照片取色的榛色：外圈 #DAB257，瞳孔边一圈窄窄的 #8D9180。
        // 画在眼皮裁剪里面，跟着瞳孔的位置和大小动
        if (eyeTheme == EyeColorTheme::referenceHazel) {
            for (int i = 0; i <= 24; ++i) {
                const float t = static_cast<float>(i) / 24;
                const float mix = t * t * (3 - 2 * t);
                ctx.setFillColor(Color{(218 - 77 * mix) / 255, (178 - 33 * mix) / 255, (87 + 41 * mix) / 255, 1});
                const float rim = (1 - t) * 2.2f;
                ctx.fillEllipse(pupilRect.insetBy(-rim, -rim));
            }
        }
        ctx.setFillColor(catBlack);
        ctx.fillEllipse(pupilRect);

        // 小小的白色高光点（暹罗半透明蓝眼的眼神光 + 捕猎时的波霸瞳孔高光）
        if (hunt > 0.25f) {
            const float glintAlpha = std::min(1.0f, (hunt - 0.25f) / 0.55f) * 0.92f;
            ctx.setFillColor(Color::white(1.0f, glintAlpha));
            const float glintR = 2.1f + hunt * 0.9f;
            ctx.fillEllipse(Rect{px - pupilW * 0.22f - glintR * 0.5f, py - pupilH * 0.22f - glintR * 0.5f, glintR * 2,
                                 glintR * 2});
        } else if (cute) {
            // 一大一小两颗高光，眼睛立刻有神
            ctx.setFillColor(Color::white(1.0f, 0.95f));
            ctx.fillEllipse(Rect{px - 5.6f * eyeScale, py - 6.4f * eyeScale, 5.2f * eyeScale, 5.2f * eyeScale});
            ctx.setFillColor(Color::white(1.0f, 0.8f));
            ctx.fillEllipse(Rect{px + 1.6f * eyeScale, py + 2.2f * eyeScale, 2.4f * eyeScale, 2.4f * eyeScale});
        } else if (eyeTheme == EyeColorTheme::siameseBlue) {
            ctx.setFillColor(Color::white(1.0f, 0.86f));
            const float glintR = 1.65f;
            ctx.fillEllipse(Rect{px - 2.9f - glintR, py - 3.6f - glintR, glintR * 2, glintR * 2});
        }

        ctx.restoreGState();
        ctx.restoreGState();
    }

    static void drawCuteFace(Canvas& ctx, float yawRad, float pitchRad, CatCoatTheme coat, float mouthOpen) {
        ctx.saveGState();
        // 腮红：转头时远侧的那颗被挡住
        for (const float sign : {-1.0f, 1.0f}) {
            const HeadProjection blush = projectHead3D(sign * 22, 9.5f, 24, yawRad, pitchRad);
            if (!(blush.z > 8)) continue;
            const float w = 10 * std::max(0.4f, std::cos(yawRad + sign * 0.6f));
            ctx.setFillColor(rgb(0xF58C9E, 0.32f));
            ctx.fillEllipse(Rect{blush.pt.x - w / 2, blush.pt.y - 2.8f, w, 5.6f});
        }
        // 粉色小鼻子（圆角倒三角 + 一点高光）
        const Pt nose = projectHead3D(0, 7.6f, 29.2f, yawRad, pitchRad).pt;
        Path n;
        n.move(Pt{nose.x - 3.1f, nose.y - 1.6f});
        n.addQuadCurve(Pt{nose.x + 3.1f, nose.y - 1.6f}, Pt{nose.x, nose.y - 2.6f});
        n.addQuadCurve(Pt{nose.x, nose.y + 2.0f}, Pt{nose.x + 2.6f, nose.y + 0.6f});
        n.addQuadCurve(Pt{nose.x - 3.1f, nose.y - 1.6f}, Pt{nose.x - 2.6f, nose.y + 0.6f});
        n.closeSubpath();
        ctx.setFillColor(rgb(0xE9808F));
        ctx.addPath(n);
        ctx.fillPath();
        ctx.setFillColor(Color::white(1, 0.55f));
        ctx.fillEllipse(Rect{nose.x - 1.6f, nose.y - 1.7f, 1.6f, 1.0f});
        // ω 嘴（张嘴时由下面的张嘴画法接管）
        if (mouthOpen < 0.04f) {
            const Pt l = projectHead3D(-5, 12.6f, 28.2f, yawRad, pitchRad).pt;
            const Pt m = projectHead3D(0, 10.4f, 28.9f, yawRad, pitchRad).pt;
            const Pt r = projectHead3D(5, 12.6f, 28.2f, yawRad, pitchRad).pt;
            const Color face = muzzleColor(coat);
            const Color lineColor = HexColor::luminance(face) < 0.3f
                                        ? HexColor::mix(face, catrenderer_detail::kWhite, 0.5f, 0.8f)
                                        : HexColor::mix(face, catrenderer_detail::kBlack, 0.55f, 0.75f);
            ctx.setStrokeColor(lineColor);
            ctx.setLineWidth(1.2f);
            ctx.setLineCap(LineCap::Round);
            ctx.move(Pt{nose.x, nose.y + 1.8f});
            ctx.addLine(m);
            ctx.move(l);
            ctx.addQuadCurve(m, Pt{(l.x + m.x) / 2, l.y + 2.2f});
            ctx.addQuadCurve(r, Pt{(m.x + r.x) / 2, r.y + 2.2f});
            ctx.strokePath();
        }
        ctx.restoreGState();
    }

    static void drawWhiskers3D(Canvas& ctx, float yawRad, float pitchRad, const CatPhysics& physics, CatCoatTheme coat) {
        const float wiggle =
            std::sin(physics.time * 4.5f) * (std::max(physics.petHeadIntensity, physics.petBodyIntensity) * 1.2f);
        ctx.saveGState();
        Color wColor = (coat == CatCoatTheme::siamese) ? siameseWhisker()
                                                       : (patterned(coat) ? rgb(0x8D8170) : whiskerColor).withAlpha(0.68f);
        if (pet && coat != CatCoatTheme::siamese) {
            // 自定义毛色：胡须跟脸的深浅反着来，保证看得见
            const Color face = bodyColor(coat);
            wColor = HexColor::luminance(face) < 0.35f ? whiskerColor.withAlpha(0.68f)
                                                       : HexColor::mix(face, catrenderer_detail::kBlack, 0.5f, 0.68f);
        }
        ctx.setStrokeColor(wColor);
        ctx.setLineWidth(1.0f);
        ctx.setLineCap(LineCap::Round);

        // 3D 腮边胡须：往左转头时左边的胡须自然伸出轮廓，右边的扫进脸颊里（小红书同款效果）
        for (const float sign : {-1.0f, 1.0f}) {
            struct WhiskerRow {
                float y0, xEnd, yEnd;
            };
            const WhiskerRow rows[] = {
                {10.5f, 36.5f, 8.8f + wiggle},
                {14.2f, 37.8f, 14.2f + wiggle * 0.5f},
                {18.0f, 35.5f, 19.6f - wiggle * 0.4f}};
            for (const WhiskerRow& row : rows) {
                const float y0 = row.y0, xEnd = row.xEnd, yEnd = row.yEnd;
                const Pt p0 = projectHead3D(sign * 24.0f, y0, 23.0f, yawRad, pitchRad).pt;
                if (pet && pet->shape.curlyWhiskers == true) {
                    // 卷胡须：只留上下两根，短一点，轻轻弯成一个 S
                    if (y0 == 14.2f) continue;
                    const Pt p2 = projectHead3D(sign * (xEnd - 3), yEnd + 1, 15.0f, yawRad, pitchRad).pt;
                    const Pt mid{(p0.x + p2.x) * 0.5f, (p0.y + p2.y) * 0.5f};
                    ctx.move(p0);
                    ctx.addQuadCurve(mid, Pt{(p0.x + mid.x) * 0.5f, (p0.y + mid.y) * 0.5f - 1.7f});
                    ctx.addQuadCurve(p2, Pt{(mid.x + p2.x) * 0.5f, (mid.y + p2.y) * 0.5f + 1.7f});
                    continue;
                }
                const Pt p2 = projectHead3D(sign * xEnd, yEnd, 14.0f, yawRad, pitchRad).pt;
                const Pt ctrl{(p0.x + p2.x) * 0.5f, (p0.y + p2.y) * 0.5f - 0.8f};
                ctx.move(p0);
                ctx.addQuadCurve(p2, ctrl);
            }
        }
        ctx.strokePath();
        ctx.restoreGState();
    }

    // MARK: - Front Paws (Idle Sitting & Dynamic Reaching with Signature Outlines / Siamese Socks)

    static void drawFrontPaws(Canvas& ctx, float seatX, float seatY, float breath, const CatPhysics& physics,
                              CatCoatTheme coat) {
        const Pt lPos = physics.leftPaw.point();
        const Pt rPos = physics.rightPaw.point();

        const float lDist = std::hypot(lPos.x - CatPhysics::leftPawRest.x, lPos.y - CatPhysics::leftPawRest.y);
        const float rDist = std::hypot(rPos.x - CatPhysics::rightPawRest.x, rPos.y - CatPhysics::rightPawRest.y);

        // 接在变换后的胸口上：在转动的脸下面，而不是白色胸斑上
        const bool isSiamese = (coat == CatCoatTheme::siamese);
        const float siameseLift = isSiamese ? -3.0f : 0.0f;
        const float idleTopY = isSiamese ? seatY - 31 : seatY - 30;
        const float idleTopX = isSiamese ? 16.5f : 18.0f;
        const float idleBotX = isSiamese ? 15.0f : 16.0f;
        // 细身板（德文）的肩膀跟着身宽往里收
        const float shX = (isSiamese ? 18.5f : 20.0f) * bodyScale();
        auto shoulder = [&](float x) -> Pt {
            const float sy = physics.bodySquash.value, sx = 1 + (1 - sy) * 0.55f;
            const float c = std::cos(physics.bodyTilt.value), s = std::sin(physics.bodyTilt.value);
            // 小脑袋的猫头抬高了、脸也小了，肩膀跟着脸的下沿走
            const float faceBottom = 126 + siameseLift + physics.headOffsetY.value + physics.headPitch.value * 4.8f +
                                     breath * 1.1f - (1 - headSize()) * 40 + 52 * headSize();
            return Pt{seatX + x * sx * c + 43 * sy * s, std::max(seatY + x * sx * s - 43 * sy * c, faceBottom)};
        };
        const Pt leftShoulder = shoulder(-shX);
        const Pt rightShoulder = shoulder(shX);

        // 左前腿
        if (lDist < 6.0f && !physics.leftPawOnMouse && !physics.leftPawTyping) {
            drawIdleFrontLeg(ctx, Pt{seatX - idleTopX, idleTopY}, Pt{seatX - idleBotX, seatY + 12}, true, coat);
        } else {
            const Pt mid{(leftShoulder.x + lPos.x) * 0.5f - (physics.leftPawOnMouse ? 8.0f : 4.0f),
                         (leftShoulder.y + lPos.y) * 0.5f - 6};
            drawLimb(ctx, leftShoulder, mid, lPos, isSiamese ? 17.0f : 19.0f, isSiamese ? 12.5f : 13.5f, false, 0.78f,
                     coat);
        }

        // 右前腿
        if (rDist < 6.0f && !physics.rightPawTyping) {
            drawIdleFrontLeg(ctx, Pt{seatX + idleTopX, idleTopY}, Pt{seatX + idleBotX, seatY + 12}, false, coat);
        } else {
            const Pt mid{(rightShoulder.x + rPos.x) * 0.5f + 4, (rightShoulder.y + rPos.y) * 0.5f - 6};
            drawLimb(ctx, rightShoulder, mid, rPos, isSiamese ? 17.0f : 19.0f, isSiamese ? 12.5f : 13.5f, true, 0.78f,
                     coat);
        }
    }

    /// 标志性的收起坐姿前腿（黑腿配薄荷色描线，或暹罗奶白渐变到巧克力袜子）
    static void drawIdleFrontLeg(Canvas& ctx, Pt top, Pt bottom, bool isLeft, CatCoatTheme coat) {
        const float sign = isLeft ? -1.0f : 1.0f;
        ctx.saveGState();

        if (coat == CatCoatTheme::siamese) {
            // 奶白的上半截腿平滑地过渡到搭在键盘上的重点色巧克力袜子
            const Rect legRect{bottom.x - 7.5f, top.y, 15.0f, bottom.y - top.y + 5.0f};
            const Path legPath = Path::roundedRectIn(legRect, 6.5f, 6.5f);
            ctx.saveGState();
            ctx.addPath(legPath);
            ctx.clip();
            const std::vector<GradientStop> colors = {
                {0.05f, siameseCream().withAlpha(0.0f)},
                {0.50f, siameseMocha().withAlpha(0.75f)},
                {0.82f, siamesePoint()}};
            ctx.drawLinearGradient(colors, Pt{top.x, top.y}, Pt{bottom.x, bottom.y + 5.0f}, GradientExtend{});
            ctx.restoreGState();
        }

        if (patterned(coat) || coat == CatCoatTheme::classicBlack) {
            ctx.setFillColor(pawColor(coat));
            const Rect cuff{bottom.x - 7.5f, bottom.y - 13, 15, 18};
            ctx.addPath(Path::roundedRectIn(cuff, 6.5f, 6.5f));
            ctx.fillPath();
        }
        const Color lineColor = (coat == CatCoatTheme::siamese) ? siameseCrease() : creaseColor(coat);
        ctx.setStrokeColor(lineColor);
        ctx.setLineWidth(1.45f);
        ctx.setLineCap(LineCap::Round);

        // 可爱化：只画腿下半截的分界线 + 两道趾缝，不再是四根贯穿全身的长竖线
        if (isCute(coat)) {
            const float midY = top.y + (bottom.y - top.y) * 0.5f;
            ctx.setStrokeColor(cuteOutline(coat, 0.55f));
            ctx.move(Pt{bottom.x + sign * 8.2f, midY});
            ctx.addQuadCurve(Pt{bottom.x + sign * 7.5f, bottom.y - 1}, Pt{bottom.x + sign * 8.8f, (midY + bottom.y) * 0.5f});
            ctx.move(Pt{bottom.x - sign * 6.6f, midY + 4});
            ctx.addQuadCurve(Pt{bottom.x - sign * 6.0f, bottom.y - 1}, Pt{bottom.x - sign * 7.0f, (midY + bottom.y) * 0.5f});
            for (const float dx : {-2.4f, 2.4f}) {
                ctx.move(Pt{bottom.x + dx, bottom.y - 4.5f});
                ctx.addLine(Pt{bottom.x + dx, bottom.y - 0.5f});
            }
            ctx.strokePath();
            ctx.restoreGState();
            return;
        }

        // 外侧分界线
        ctx.move(Pt{top.x + sign * 8.5f, top.y});
        ctx.addQuadCurve(Pt{bottom.x + sign * 7.5f, bottom.y - 1}, Pt{top.x + sign * 9.5f, (top.y + bottom.y) * 0.5f});
        // 内侧分界线
        ctx.move(Pt{top.x - sign * 7.0f, top.y + 4});
        ctx.addQuadCurve(Pt{bottom.x - sign * 6.0f, bottom.y - 1}, Pt{top.x - sign * 6.5f, (top.y + bottom.y) * 0.5f});
        ctx.strokePath();
        ctx.restoreGState();
    }

    /// 平滑收细的腿 + 圆鼓鼓的爪子（哑光黑，或暹罗奶白到深咖啡的巧克力袜子）
    static void drawLimb(Canvas& ctx, Pt start, Pt control, Pt end, float startWidth, float endWidth,
                         bool outlineOnLeftSide, float outlineAlpha, CatCoatTheme coat) {
        // 自定义腿粗细（细身板的猫腿也要细）
        const float limbScale = static_cast<float>(pet ? pet->shape.limbWidth : 1);
        startWidth = startWidth * limbScale;
        endWidth = endWidth * limbScale;
        const int steps = 14;
        std::vector<Pt> leftEdge;
        std::vector<Pt> rightEdge;

        for (int i = 0; i <= steps; ++i) {
            const float t = static_cast<float>(i) / static_cast<float>(steps);
            const Pt p = quadPoint(start, control, end, t);
            const Pt tan = quadTangent(start, control, end, t);
            const float len = std::max(0.001f, std::hypot(tan.x, tan.y));
            const float nx = -tan.y / len;
            const float ny = tan.x / len;
            const float halfW = (startWidth + (endWidth - startWidth) * t) * 0.5f;
            leftEdge.push_back(Pt{p.x + nx * halfW, p.y + ny * halfW});
            rightEdge.push_back(Pt{p.x - nx * halfW, p.y - ny * halfW});
        }

        Path limbPath;
        limbPath.move(leftEdge[0]);
        for (size_t i = 1; i < leftEdge.size(); ++i) limbPath.addLine(leftEdge[i]);
        for (auto it = rightEdge.rbegin(); it != rightEdge.rend(); ++it) limbPath.addLine(*it);
        const Pt tangent = quadTangent(start, control, end, 0);
        const float length = std::max(0.001f, std::hypot(tangent.x, tangent.y));
        limbPath.addQuadCurve(leftEdge[0], Pt{start.x - tangent.x / length * startWidth * 0.5f,
                                              start.y - tangent.y / length * startWidth * 0.5f});
        limbPath.closeSubpath();

        const float pawR = endWidth * 0.58f;
        const Rect pawRect{end.x - pawR, end.y - pawR * 0.85f, pawR * 2, pawR * 1.7f};

        ctx.saveGState();
        if (pet && pet->whiteLegs == true) {
            // 白腿：整条腿和爪子都是浅色，描一圈同色系轮廓（不画黑→白渐变，避免脏脏的灰）
            const Color leg = pet ? pet->secondaryColor() : pawColor(coat);
            ctx.setFillColor(leg);
            ctx.addPath(limbPath);
            ctx.fillPath();
            ctx.fillEllipse(pawRect);
            ctx.setStrokeColor(cuteOutline(coat, 0.6f));
            ctx.setLineWidth(1.3f);
            ctx.setLineCap(LineCap::Round);
            ctx.setLineJoin(LineJoin::Round);
            ctx.addLines(std::vector<Pt>(leftEdge.begin() + 2, leftEdge.end()));
            ctx.addLines(std::vector<Pt>(rightEdge.begin() + 2, rightEdge.end()));
            ctx.strokePath();
            ctx.addEllipse(pawRect);
            ctx.strokePath();
            // 两道趾缝
            for (const float dx : {-pawR * 0.32f, pawR * 0.32f}) {
                ctx.move(Pt{end.x + dx, end.y + pawR * 0.25f});
                ctx.addLine(Pt{end.x + dx, end.y + pawR * 0.8f});
            }
            ctx.strokePath();
            ctx.restoreGState();
            return;
        }
        if (coat != CatCoatTheme::siamese) {
            ctx.setFillColor(limbColor(coat));
            ctx.addPath(limbPath);
            if (patterned(coat)) {
                ctx.saveGState();
                ctx.clip();
                const std::vector<GradientStop> colors = {{0, pawColor(coat)}, {0.30f, limbColor(coat)}};
                ctx.drawLinearGradient(colors, start, end, GradientExtend{true, true});
                ctx.restoreGState();
            } else {
                ctx.fillPath();
            }
            if (!patterned(coat)) ctx.fillEllipse(pawRect);
            if (patterned(coat)) {
                Path cuff;
                const int first = static_cast<int>(static_cast<float>(steps) * 0.72f);
                cuff.move(leftEdge[static_cast<size_t>(first)]);
                for (size_t i = static_cast<size_t>(first) + 1; i < leftEdge.size(); ++i) cuff.addLine(leftEdge[i]);
                for (size_t i = rightEdge.size(); i > static_cast<size_t>(first); --i) cuff.addLine(rightEdge[i - 1]);
                cuff.closeSubpath();
                ctx.setFillColor(pawColor(coat));
                ctx.addPath(cuff);
                ctx.fillPath();
                ctx.fillEllipse(pawRect);
            }
        } else {
            // 暹罗：沿着腿的巧克力袜子渐变！
            // 肩膀处（0.0）完全透明，100% 无缝融进奶白的胸口
            ctx.saveGState();
            ctx.addPath(limbPath);
            ctx.clip();
            const std::vector<GradientStop> colors = {
                {0.0f, siameseCream().withAlpha(0.0f)},
                {0.16f, siameseCream()},
                {0.48f, siameseMocha()},
                {0.78f, siamesePoint()}};
            ctx.drawLinearGradient(colors, start, end, GradientExtend{false, true});
            ctx.restoreGState();

            // 实心的浓郁深咖啡巧克力圆爪尖（没有填充规则重叠的瑕疵）
            ctx.setFillColor(siamesePoint());
            ctx.fillEllipse(pawRect);

            // 暹罗前腿外侧一道干净的描边（肩膀下面才淡入），浅色背景上也清楚
            ctx.setStrokeColor(siameseOutline().withAlpha(0.72f));
            ctx.setLineWidth(1.25f);
            ctx.setLineCap(LineCap::Round);
            ctx.setLineJoin(LineJoin::Round);
            const std::vector<Pt>& outerEdge = outlineOnLeftSide ? rightEdge : leftEdge;
            if (outerEdge.size() > 4) {
                ctx.move(outerEdge[3]);
                for (size_t idx = 4; idx < outerEdge.size() - 1; ++idx) ctx.addLine(outerEdge[idx]);
                ctx.strokePath();
            }
        }

        // 腿从躯干前面跨过的上半段，一道清楚的分界描边
        const std::vector<Pt>& highlightEdge = outlineOnLeftSide ? leftEdge : rightEdge;
        if (highlightEdge.size() > 6) {
            const Color strokeColor = (coat == CatCoatTheme::siamese)
                                          ? siameseOutline().withAlpha(outlineAlpha * 0.78f)
                                          : creaseColor(coat).withAlpha(outlineAlpha * 0.9f);
            ctx.setStrokeColor(strokeColor);
            ctx.setLineWidth(1.35f);
            ctx.setLineCap(LineCap::Round);
            ctx.setLineJoin(LineJoin::Round);
            const int startIdx = 2;
            const int endIdx = static_cast<int>(static_cast<float>(highlightEdge.size() - 1) * 0.68f);
            ctx.move(highlightEdge[startIdx]);
            for (int idx = startIdx + 1; idx <= endIdx; ++idx) {
                ctx.addLine(highlightEdge[static_cast<size_t>(idx)]);
            }
            ctx.strokePath();
        }
        ctx.restoreGState();
    }

    // MARK: - Floating Mechanical Keycap Popups

    static void drawFloatingKeycaps(Canvas& ctx, const CatPhysics& physics) {
        namespace weight = catrenderer_detail::weight;
        for (const FloatingKeycap& badge : physics.floatingKeycaps) {
            const float progress = badge.age / badge.lifetime;
            // 弹簧式弹出缩放（一出来就清楚可读）
            float scale;
            if (badge.age < 0.09f) {
                const float t = badge.age / 0.09f;
                scale = 0.72f + 0.38f * std::sin(t * kPi * 0.65f);
            } else if (badge.age < 0.18f) {
                const float t = (badge.age - 0.09f) / 0.09f;
                scale = 1.10f - 0.10f * t;
            } else {
                scale = 1.0f;
            }

            const float alpha = progress < 0.62f ? 1.0f : std::max(0.0f, 1.0f - (progress - 0.62f) / 0.38f);

            const size_t charCount = utf8Count(badge.label);
            const float fontSize = charCount <= 1 ? 11.5f : 10.0f;
            const Font font{fontSize, weight::bold};
            const Color textColor{0.12f, 0.12f, 0.14f, 1.0f};
            const Size strSize = ctx.measureText(badge.label, font);
            const float w = std::max(23.0f, std::ceil(strSize.width) + 12);
            const float h = 22;

            ctx.saveGState();
            ctx.setAlpha(alpha);
            ctx.translateBy(badge.position.x, badge.position.y);
            ctx.rotate(badge.rotation);
            ctx.scaleBy(scale, scale);

            // 键帽底部的 3D 边 / 影子
            const Rect baseRect{-w * 0.5f, -h * 0.5f + 2.5f, w, h};
            const Path basePath = Path::roundedRectIn(baseRect, 5.5f, 5.5f);
            ctx.setFillColor(Color{0.15f, 0.15f, 0.17f, 0.95f});
            ctx.addPath(basePath);
            ctx.fillPath();

            // 白色机械键帽顶面
            const Rect faceRect{-w * 0.5f, -h * 0.5f, w, h};
            const Path facePath = Path::roundedRectIn(faceRect, 5.2f, 5.2f);
            ctx.setFillColor(Color{0.975f, 0.972f, 0.952f, 1.0f});
            ctx.addPath(facePath);
            ctx.fillPath();

            ctx.setStrokeColor(Color{0.16f, 0.16f, 0.18f, 1.0f});
            ctx.setLineWidth(1.45f);
            ctx.addPath(facePath);
            ctx.strokePath();

            // 居中的粗体键名
            const Pt drawPt{-strSize.width * 0.5f, -strSize.height * 0.5f - 0.5f};
            ctx.drawText(badge.label, font, textColor, drawPt);

            ctx.restoreGState();
        }
    }

    // MARK: - Subtle Petting Sparkles & Sleep Z

    static void drawSparkles(Canvas& ctx, const CatPhysics& physics, EyeColorTheme eyeTheme) {
        namespace weight = catrenderer_detail::weight;
        for (const PurrSparkle& sp : physics.sparkles) {
            const float p = sp.age / sp.lifetime;
            const float alpha = std::sin(std::min(1.0f, p) * kPi);
            ctx.saveGState();
            ctx.setAlpha(alpha * (!sp.noteGlyph ? 0.85f : 1.0f));
            if (sp.noteGlyph && sp.gravity > 0) {
                const std::string& glyph = *sp.noteGlyph;
                // 彩带：小号、旋转、高饱和
                ctx.translateBy(sp.position.x, sp.position.y);
                ctx.rotate(sp.spin * sp.age);
                ctx.drawText(glyph, Font{7.5f, weight::black},
                             catrenderer_detail::calibratedHSB(sp.noteHue, 0.75f, 0.98f, 1), Pt{-3, -5});
            } else if (sp.noteGlyph) {
                const std::string& glyph = *sp.noteGlyph;
                const Color color = catrenderer_detail::calibratedHSB(sp.noteHue, 0.62f, 0.98f, 1);
                const Font font{15 + p * 4, weight::heavy};
                // NSShadow（黑 0.35、模糊 1.5、往下 0.5）画布没有：先在下方 0.5 处画一份不模糊的影子字近似
                ctx.drawText(glyph, font, Color::white(0, 0.35f), Pt{sp.position.x, sp.position.y + 0.5f});
                ctx.drawText(glyph, font, color, sp.position);
            } else if (sp.isSleepZ) {
                ctx.drawText("z", Font{11 + p * 3, weight::bold}, primaryColor(eyeTheme), sp.position);
            } else {
                // 发光的小四角星
                const float r = 3.5f + p * 1.5f;
                ctx.translateBy(sp.position.x, sp.position.y);
                ctx.setFillColor(primaryColor(eyeTheme));
                Path star;
                star.move(Pt{0, -r});
                star.addQuadCurve(Pt{r, 0}, Pt{0.8f, -0.8f});
                star.addQuadCurve(Pt{0, r}, Pt{0.8f, 0.8f});
                star.addQuadCurve(Pt{-r, 0}, Pt{-0.8f, 0.8f});
                star.addQuadCurve(Pt{0, -r}, Pt{-0.8f, -0.8f});
                star.closeSubpath();
                ctx.addPath(star);
                ctx.fillPath();
            }
            ctx.restoreGState();
        }
    }

public:
    // MARK: - Music Headphones 🎧

    enum class HeadphoneLayer { back, front };

private:
    struct HeadphonePalette {
        Color shell;
        Color shellShade;
        Color cushion;
        Color accent;
    };

    /// 按皮肤挑撞色：黑猫配奶白、暹罗配樱花粉、美短配薄荷、橘白配藏青
    static HeadphonePalette headphonePalette(CatCoatTheme coat, EyeColorTheme eyeTheme) {
        switch (coat) {
            case CatCoatTheme::classicBlack: break;
            case CatCoatTheme::siamese:
                return HeadphonePalette{rgb(0xF6B8C4), rgb(0xD98A9C), rgb(0x4A3630), rgb(0xFFF4E8)};
            case CatCoatTheme::shorthair:
                return HeadphonePalette{rgb(0x9ED9C6), rgb(0x6FB39E), rgb(0x3B4743), rgb(0xFFF8E6)};
            case CatCoatTheme::orangeWhite:
                return HeadphonePalette{rgb(0x34466B), rgb(0x223050), rgb(0x1C2234), rgb(0xF6B04A)};
        }
        // classicBlack
        return HeadphonePalette{rgb(0xF4F1EA), rgb(0xCFCAC0), rgb(0x3A3A40), pet ? pet->eyeColor() : primaryColor(eyeTheme)};
    }

    /// 头戴式耳机：头梁贴合头部外轮廓画在背景层，耳罩贴在两颊外侧。
    /// headphonesOn < 1 时从头顶往下"戴上"（弹簧过冲 → 啪嗒一下）。
    static void drawHeadphones(Canvas& ctx, Pt center, const CatPhysics& physics, CatCoatTheme coat,
                               EyeColorTheme eyeTheme, HeadphoneLayer layer) {
        const float on = physics.headphonesOn.value;
        const float alpha = std::max(0.0f, std::min(1.0f, on * 1.6f));
        const float drop = (1 - on) * -46;  // 未戴好时悬在头顶上方

        ctx.saveGState();
        ctx.translateBy(center.x, center.y + drop);
        ctx.rotate(physics.headTilt.value);
        ctx.setAlpha(alpha);

        const float yaw = physics.headYaw.value;
        const float pitch = physics.headPitch.value;
        const float yawRad = yaw * 0.50f;
        const float pitchRad = pitch * 0.36f;
        const HeadphonePalette pal = headphonePalette(coat, eyeTheme);
        const float k = headSize();
        const bool wedge = pet && pet->shape.headShape == PetSpec::HeadShape::wedge;
        const float headScale = wedge ? 1.0f : static_cast<float>(pet ? pet->shape.headWidth : 1);
        const float cheekShift = yaw * 3.0f;
        const float crownDrop = pitch * 2.0f;
        const float sideX = (wedge ? 44.5f : 43.0f) * headScale;
        const float crownY = (wedge ? -33.2f : (coat == CatCoatTheme::siamese ? -31.8f : -32.2f)) + crownDrop;

        auto H = [&](float x, float y) -> Pt { return Pt{x * k, y * k}; };

        struct CupState {
            Pt anchor;
            Pt center;
            float faceOpen;
            bool isFar;
        };
        auto cupState = [&](float sign) -> CupState {
            const HeadProjection p3d = projectHead3D(sign * 42.5f * headScale, -1.5f, 0, yawRad, pitchRad);
            // 耳罩朝外的法线 (sign,0,0) 经 yaw 后的 z 分量 > 0 表示朝向观众
            const float normalZ = -sign * std::sin(yawRad);
            const bool isFar = p3d.z < -6 || normalZ < -0.28f;
            const float faceOpen = std::max(0.0f, normalZ);  // 0 = 侧面看，1 = 正对外壳
            const float farHide = std::max(0.0f, -normalZ);  // 转过去时远侧略微内收，露出半边耳罩
            const Pt anchor = H(sign * sideX + cheekShift * 0.4f, -2.0f + pitch * 3.5f);
            // 耳罩紧贴头两侧外缘：近侧微微朝脸前转出外壳，远侧略收进头后
            const Pt cupCenter{anchor.x + sign * (2.2f - faceOpen * 2.2f - farHide * 2.5f) * k, anchor.y + 1.5f * k};
            return CupState{anchor, cupCenter, faceOpen, isFar};
        };

        const CupState leftState = cupState(-1);
        const CupState rightState = cupState(1);

        // 头梁：整条贴合头部外轮廓的连续双贝塞尔弧，画在背景层（耳朵前、头轮廓后），
        // 避免前后层拼接产生断口，也确保任意 headWidth / yaw / pitch 下都平滑连到两侧耳罩。
        if (layer == HeadphoneLayer::back) {
            const float crownCtrlW = (wedge ? 27.5f : 26.5f) * headScale;
            const float sideCtrlY = wedge ? -22.5f : -17.5f;
            const float bandEndY = -3.0f + pitch * 3.5f;
            const Pt lEnd = H(-sideX + cheekShift * 0.4f, bandEndY);
            const Pt rEnd = H(sideX + cheekShift * 0.4f, bandEndY);
            const Pt crown = H(cheekShift * 0.2f, crownY);

            Path band;
            band.move(lEnd);
            band.addCurve(crown, H(-sideX - 0.8f + cheekShift * 0.4f, sideCtrlY + crownDrop * 0.4f),
                          H(-crownCtrlW + cheekShift * 0.3f, crownY));
            band.addCurve(rEnd, H(crownCtrlW + cheekShift * 0.3f, crownY),
                          H(sideX + 0.8f + cheekShift * 0.4f, sideCtrlY + crownDrop * 0.4f));

            ctx.setLineCap(LineCap::Round);
            ctx.setLineJoin(LineJoin::Round);
            ctx.setStrokeColor(pal.shellShade);
            ctx.setLineWidth(6.2f * k);
            ctx.addPath(band);
            ctx.strokePath();
            ctx.setStrokeColor(pal.shell);
            ctx.setLineWidth(4.4f * k);
            ctx.addPath(band);
            ctx.strokePath();
            // 头梁高光
            ctx.setStrokeColor(Color::white(1, 0.45f));
            ctx.setLineWidth(1.1f * k);
            ctx.saveGState();
            ctx.translateBy(0, -1.2f * k);
            ctx.addPath(band);
            ctx.strokePath();
            ctx.restoreGState();
        }

        const std::pair<float, CupState> cups[] = {{-1.0f, leftState}, {1.0f, rightState}};
        for (const auto& [sign, state] : cups) {
            if (!((layer == HeadphoneLayer::back) == state.isFar)) continue;
            const float faceOpen = state.faceOpen;
            const float w = (12.5f + faceOpen * 8.5f) * k;
            const float h = 25 * k;
            const float cx = state.center.x;
            const float cy = state.center.y;

            // 连接头梁的小滑块
            const Pt slider{state.anchor.x, state.anchor.y - 7.5f * k};
            ctx.setStrokeColor(pal.shellShade);
            ctx.setLineWidth(3.2f * k);
            ctx.setLineCap(LineCap::Round);
            ctx.move(slider);
            ctx.addLine(Pt{cx, cy - h * 0.42f});
            ctx.strokePath();

            // 内侧海绵垫（靠头的一侧）
            const Rect cushionRect{cx - w * 0.5f - sign * 2.2f * k, cy - h * 0.5f + 1 * k, w, h - 2 * k};
            ctx.setFillColor(pal.cushion);
            ctx.fillEllipse(cushionRect);

            // 外壳
            const Rect shellRect{cx - w * 0.5f + sign * 1.2f * k, cy - h * 0.5f, w, h};
            const Path shellPath = Path::roundedRectIn(shellRect, w * 0.48f, h * 0.42f);
            ctx.setFillColor(pal.shell);
            ctx.addPath(shellPath);
            ctx.fillPath();
            ctx.setStrokeColor(pal.shellShade);
            ctx.setLineWidth(1.1f * k);
            ctx.addPath(shellPath);
            ctx.strokePath();

            // 外壳上的彩色圆标（跟着节拍微微闪烁）
            const float pulse = physics.beatPulse() * (physics.isListeningToMusicApp ? 1.0f : 0.0f);
            const float dotR = (3.2f + faceOpen * 2.2f + pulse * 0.8f) * k;
            const Rect dot{shellRect.midX() - dotR, shellRect.midY() - dotR, dotR * 2, dotR * 2};
            ctx.setFillColor(pal.accent.withAlpha(0.85f + pulse * 0.15f));
            ctx.fillEllipse(dot);

            // 外壳高光
            ctx.setStrokeColor(Color::white(1, 0.5f));
            ctx.setLineWidth(1.2f * k);
            ctx.addArc(Pt{shellRect.midX(), shellRect.midY()}, std::min(w, h) * 0.34f, kPi * 1.1f, kPi * 1.45f, false);
            ctx.strokePath();

            // 开麦指示灯：耳罩顶上一颗呼吸的红灯
            const float boom = std::max(0.0f, std::min(1.0f, physics.boomMic.value));
            if (boom > 0.05f && sign < 0) {
                const float blink = 0.55f + 0.45f * std::fabs(std::sin(physics.time * 3));
                ctx.setFillColor(Color{1, 0.27f, 0.27f, boom * blink});
                ctx.fillEllipse(Rect{shellRect.midX() - 1.8f * k, shellRect.minY() + 2 * k, 3.6f * k, 3.6f * k});
            }
        }

        // 麦克风杆：固定从左耳罩伸出，弹簧从下垂位置转到嘴边
        const float boom = std::max(0.0f, physics.boomMic.value);
        if (layer == HeadphoneLayer::front && boom > 0.02f) {
            const Pt root{leftState.center.x, leftState.center.y + 3.0f * k};
            const Pt restTip = H(-sideX - 3 + cheekShift * 0.4f, 30 + pitch * 3.5f);
            const Pt liveTip = projectHead3D(-10, 14.5f, 30, yawRad, pitchRad).pt;
            const Pt tip{restTip.x + (liveTip.x - restTip.x) * boom, restTip.y + (liveTip.y - restTip.y) * boom};
            const Pt ctrl{(root.x + tip.x) * 0.5f - 4 * k, std::max(root.y, tip.y) + 8 * boom * k};
            ctx.setLineCap(LineCap::Round);
            ctx.setStrokeColor(pal.shellShade);
            ctx.setLineWidth(2.6f * k);
            ctx.move(root);
            ctx.addQuadCurve(tip, ctrl);
            ctx.strokePath();
            ctx.setStrokeColor(pal.shell);
            ctx.setLineWidth(1.2f * k);
            ctx.move(root);
            ctx.addQuadCurve(tip, ctrl);
            ctx.strokePath();
            // 防喷海绵
            ctx.setFillColor(pal.cushion);
            ctx.fillEllipse(Rect{tip.x - 4.2f * k, tip.y - 3.4f * k, 8.4f * k, 6.8f * k});
            ctx.setFillColor(Color::white(1, 0.22f));
            ctx.fillEllipse(Rect{tip.x - 2.6f * k, tip.y - 2.6f * k, 3 * k, 2.2f * k});
        }

        ctx.restoreGState();
    }

    static void drawToastBubble(Canvas& ctx, const std::string& text, float age, Pt headCenter, const Color& accent,
                                bool raised) {
        namespace weight = catrenderer_detail::weight;
        // 0.25s 淡入上浮，最后 0.6s 淡出
        const float fadeIn = std::min(1.0f, age / 0.25f);
        const float fadeOut = std::max(0.0f, std::min(1.0f, (Toast::duration - age) / 0.6f));
        const float alpha = fadeIn * fadeOut;
        if (!(alpha > 0.01f)) return;

        std::string display = text;
        if (utf8Count(display) > 26) display = utf8Prefix(display, 25) + "…";
        const Font font{10.5f, weight::semibold};
        const Color textColor = Color::white(0.97f, 1);
        const Size size = ctx.measureText(display, font);
        const float w = size.width + 18;
        const float h = 20;
        // Claude 气泡占右上角时，提示气泡挪到左上角
        const float x = raised ? 4.0f : std::max(4.0f, std::min(CatPhysics::canvasSize.width - w - 4, headCenter.x - w * 0.5f));
        const float y = raised ? 4.0f : std::max(4.0f, headCenter.y - 98 + (1 - fadeIn) * 6);
        const Rect rect{x, y, w, h};

        ctx.saveGState();
        ctx.setAlpha(alpha);
        const Path path = Path::roundedRectIn(rect, 10, 10);
        ctx.setFillColor(Color{0.11f, 0.11f, 0.13f, 0.88f});
        ctx.addPath(path);
        ctx.fillPath();
        ctx.setStrokeColor(accent.withAlpha(0.9f));
        ctx.setLineWidth(1.1f);
        ctx.addPath(path);
        ctx.strokePath();
        ctx.drawText(display, font, textColor, Pt{rect.minX() + 9, rect.midY() - size.height * 0.5f - 0.5f});
        ctx.restoreGState();
    }

    // MARK: - Spectrum Wall

    /// 猫身后的竖直 LED 均衡器墙：柱子从桌面往上长，每根由一格格方块组成；
    /// 低音在中间（打鼓时会从猫头后面冒出来），往两边频率越来越高，左右镜像。
    /// 没点亮的方块也淡淡地画出来，安静段落也看得出是一面墙。
    static void drawSpectrumWall(Canvas& ctx, const CatPhysics& physics) {
        const float vis = std::max(0.0f, std::min(1.0f, physics.spectrumVisibility.value));
        const auto& bands = physics.spectrum;
        const auto& peaks = physics.spectrumPeaks;
        if (!(bands.size() == peaks.size() && !bands.empty())) return;
        const float t = physics.time;
        const float kick = physics.beatKick;

        const int columns = 32;
        const float left = 12, right = 348;
        const float pitch = (right - left) / static_cast<float>(columns);
        const float barWidth = pitch * 0.72f;
        const float baseline = 228;
        const float segmentHeight = 4.2f;
        const float segmentPitch = 6;
        const int maxSegments = 28;
        const float center = static_cast<float>(columns - 1) / 2;

        ctx.saveGState();
        ctx.setAlpha(vis);

        // 墙根的柔光，随鼓点亮一下
        const float glowHue = std::fmod(t * 0.04f, 1.0f);
        drawRadialGlow(ctx, Pt{(left + right) / 2, baseline - 40}, 190,
                       catrenderer_detail::calibratedHSB(glowHue, 0.5f, 1, 0.10f + kick * 0.12f));

        std::vector<Rect> unlit;
        unlit.reserve(static_cast<size_t>(columns * maxSegments));
        for (int c = 0; c < columns; ++c) {
            const float distance = std::fabs(static_cast<float>(c) - center) / (center + 0.5f);  // 0 中间 … 1 两边
            const int band = std::min(static_cast<int>(bands.size()) - 1,
                                      static_cast<int>(distance * static_cast<float>(bands.size())));
            const float value = bands[static_cast<size_t>(band)];
            const float peak = peaks[static_cast<size_t>(band)];
            const float x = left + static_cast<float>(c) * pitch + (pitch - barWidth) / 2;
            const int lit = static_cast<int>(std::round(value * static_cast<float>(maxSegments)));
            const int peakSegment = std::min(maxSegments - 1, static_cast<int>(std::round(peak * static_cast<float>(maxSegments))));
            // 每列一个色相，整面墙缓慢流动
            const float hue = std::fmod((1 - distance) * 0.78f + t * 0.05f, 1.0f);

            std::vector<Rect> litRects;
            for (int k = 0; k < maxSegments; ++k) {
                const Rect rect{x, baseline - static_cast<float>(k + 1) * segmentPitch, barWidth, segmentHeight};
                if (k < lit) {
                    litRects.push_back(rect);
                } else {
                    unlit.push_back(rect);
                }
            }
            if (!litRects.empty()) {
                // 越往上越亮：底部稍暗，顶端接近白
                for (size_t k = 0; k < litRects.size(); ++k) {
                    const float h = static_cast<float>(k) / static_cast<float>(maxSegments);
                    const Color color = catrenderer_detail::calibratedHSB(hue, 0.85f - h * 0.35f, 0.75f + h * 0.25f,
                                                                          0.78f + kick * 0.2f);
                    ctx.setFillColor(color);
                    ctx.fill(litRects[k]);
                }
            }
            // 峰值帽
            if (peak > 0.04f) {
                const float capY = baseline - static_cast<float>(peakSegment + 1) * segmentPitch;
                ctx.setFillColor(catrenderer_detail::calibratedHSB(hue, 0.25f, 1, 0.95f));
                ctx.fill(Rect{x, capY, barWidth, segmentHeight * 0.75f});
            }
        }
        // 未点亮的格子一次性画完（ctx.fill([CGRect]) 画布没有：拼成一条路径一起填，格子互不重叠，结果一样）
        ctx.setFillColor(Color::white(1, 0.07f));
        for (const Rect& rect : unlit) ctx.addRect(rect);
        ctx.fillPath();
        ctx.restoreGState();
    }

    // MARK: - Key Habit Accessories

    /// 皇冠和汗滴都画在头部局部坐标里，跟随 2.5D 转头/歪头
    static void drawHeadAccessories(Canvas& ctx, Pt center, const CatPhysics& physics) {
        ctx.saveGState();
        ctx.translateBy(center.x, center.y);
        ctx.rotate(physics.headTilt.value);
        const float yawRad = physics.headYaw.value * 0.50f;
        const float pitchRad = physics.headPitch.value * 0.36f;

        // 皇冠：戴上时从上方弹下来，略微歪戴
        const float pop = physics.crownPop.value;
        if (pop > 0.02f) {
            const Pt base = projectHead3D(0, -31, 4, yawRad, pitchRad).pt;
            ctx.saveGState();
            ctx.translateBy(base.x + 3, base.y - (1 - std::min(1.0f, pop)) * 22);
            ctx.rotate(0.14f);
            const float s = std::max(0.0f, pop) * 1.25f;
            ctx.scaleBy(s, s);
            ctx.setAlpha(std::min(1.0f, pop * 1.5f));

            Path crown;
            crown.move(Pt{-13, 0});
            crown.addLine(Pt{-14, -13});
            crown.addLine(Pt{-7, -6});
            crown.addLine(Pt{0, -16});
            crown.addLine(Pt{7, -6});
            crown.addLine(Pt{14, -13});
            crown.addLine(Pt{13, 0});
            crown.closeSubpath();
            ctx.saveGState();
            ctx.addPath(crown);
            ctx.clip();
            const std::vector<GradientStop> gold = {{0, rgb(0xFFE27A)}, {1, rgb(0xF2A900)}};
            ctx.drawLinearGradient(gold, Pt{0, -16}, Pt{0, 0}, GradientExtend{});
            ctx.restoreGState();
            ctx.setStrokeColor(rgb(0xB57800));
            ctx.setLineWidth(1);
            ctx.setLineJoin(LineJoin::Round);
            ctx.addPath(crown);
            ctx.strokePath();
            // 宝石
            ctx.setFillColor(rgb(0xE5484D));
            ctx.fillEllipse(Rect{-2.2f, -5.5f, 4.4f, 4.4f});
            ctx.setFillColor(rgb(0x4C8DF6));
            ctx.fillEllipse(Rect{-9.5f, -4.5f, 3.2f, 3.2f});
            ctx.fillEllipse(Rect{6.3f, -4.5f, 3.2f, 3.2f});
            // 闪光
            const float glint = std::max(0.0f, static_cast<float>(std::sin(physics.time * 3.1f)));
            if (glint > 0.6f) {
                ctx.setFillColor(Color::white(1, (glint - 0.6f) * 2.5f));
                Path star;
                const Pt c{9, -11};
                const float r = 3.5f;
                star.move(Pt{c.x, c.y - r});
                star.addQuadCurve(Pt{c.x + r, c.y}, c);
                star.addQuadCurve(Pt{c.x, c.y + r}, c);
                star.addQuadCurve(Pt{c.x - r, c.y}, c);
                star.addQuadCurve(Pt{c.x, c.y - r}, c);
                ctx.addPath(star);
                ctx.fillPath();
            }
            ctx.restoreGState();
        }

        // 汗滴：两侧太阳穴各一滴，往下滑，循环两次
        if (physics.sweatTimer > 0) {
            const float progress = 1 - physics.sweatTimer / CatPhysics::sweatDuration;
            const float fade = std::min(1.0f, physics.sweatTimer / 0.4f) * std::min(1.0f, progress * 6);
            const float sides[] = {1.0f, -1.0f};
            for (int i = 0; i < 2; ++i) {
                const float side = sides[i];
                const float phase = std::fmod(progress * 2 + static_cast<float>(i) * 0.45f, 1.0f);
                // 太阳穴、头轮廓边上（漫画式汗滴），远离眼睛免得像眼泪
                const HeadProjection p = projectHead3D(side * 37, -22 + phase * 9, 0, yawRad, pitchRad);
                if (!(p.z > -8)) continue;
                const float size = i == 0 ? 1.55f : 1.05f;
                ctx.saveGState();
                ctx.translateBy(p.pt.x, p.pt.y);
                ctx.scaleBy(size, size);
                ctx.setAlpha(fade * (1 - phase * 0.4f));
                Path drop;
                drop.move(Pt{0, -6});
                drop.addQuadCurve(Pt{3.6f, 1.5f}, Pt{3.2f, -2.5f});
                drop.addArc(Pt{0, 1.5f}, 3.6f, 0, kPi, false);
                drop.addQuadCurve(Pt{0, -6}, Pt{-3.2f, -2.5f});
                ctx.setFillColor(rgb(0x8FD3FF));
                ctx.addPath(drop);
                ctx.fillPath();
                ctx.setStrokeColor(rgb(0x3E9BD6));
                ctx.setLineWidth(0.8f);
                ctx.addPath(drop);
                ctx.strokePath();
                ctx.setFillColor(Color::white(1, 0.8f));
                ctx.fillEllipse(Rect{-1.8f, -0.5f, 1.6f, 2.2f});
                ctx.restoreGState();
            }
        }
        ctx.restoreGState();
    }

    /// ⌘S："已保存"印章从上方砸下来，停留后淡出
    static void drawSaveStamp(Canvas& ctx, float age) {
        namespace weight = catrenderer_detail::weight;
        const float slam = std::min(1.0f, age / 0.12f);
        const float scale = 1.8f - 0.8f * slam;
        const float fadeOut = std::max(0.0f, std::min(1.0f, (CatPhysics::saveStampDuration - age) / 0.35f));
        const float alpha = slam * fadeOut;
        if (!(alpha > 0.01f)) return;
        const Color red{0.86f, 0.18f, 0.20f, 1};

        ctx.saveGState();
        ctx.translateBy(92, 198);
        ctx.rotate(-0.2f);
        ctx.scaleBy(scale, scale);
        ctx.setAlpha(alpha);
        const Rect rect{-25, -12, 50, 24};
        const Path path = Path::roundedRectIn(rect, 4, 4);
        ctx.setFillColor(Color{1, 0.97f, 0.93f, 0.88f});
        ctx.addPath(path);
        ctx.fillPath();
        ctx.setStrokeColor(red);
        ctx.setLineWidth(2);
        ctx.addPath(path);
        ctx.strokePath();
        ctx.setLineWidth(0.8f);
        ctx.addPath(Path::roundedRectIn(rect.insetBy(2.5f, 2.5f), 2.5f, 2.5f));
        ctx.strokePath();
        const std::string str = "已保存";
        const Font font{11, weight::black};
        const Size size = ctx.measureText(str, font);
        ctx.drawText(str, font, red, Pt{-size.width / 2, -size.height / 2});
        ctx.restoreGState();
    }

    /// 截图：举起的爪子上方比个 ✌
    static void drawPeaceSign(Canvas& ctx, const CatPhysics& physics) {
        namespace weight = catrenderer_detail::weight;
        const Pt paw = physics.rightPaw.point();
        const float t = physics.peaceTimer;
        const float alpha = std::min(1.0f, (CatPhysics::peaceDuration - t) / 0.2f) * std::min(1.0f, t / 0.3f);
        ctx.saveGState();
        ctx.setAlpha(std::max(0.0f, alpha));
        // 没设前景色：NSAttributedString 默认黑色（emoji 本身是彩色字形）
        ctx.drawText("✌️", Font{17, weight::regular}, catrenderer_detail::kBlack,
                     Pt{paw.x - 4, paw.y - 30 + static_cast<float>(std::sin(physics.time * 8)) * 1.5f});
        ctx.restoreGState();
    }

    // MARK: - Claude Code Status Bubble

    static inline const Color claudeOrange{0.851f, 0.467f, 0.341f, 1};  // #D97757
    /// Codex 会话的转圈：半圆轮转 + 冷色，和 Claude 的橙色星芒一眼区分
    static inline const Color codexBlue{0.47f, 0.66f, 1.0f, 1};
    static inline const std::vector<std::string> codexFrames = {"◐", "◓", "◑", "◒"};
    /// Antigravity 会话的转圈：四芒星 + 紫调
    static inline const Color agyPurple{0.60f, 0.45f, 1.0f, 1};
    static inline const std::vector<std::string> agyFrames = {"✦", "✧", "⋆", "✧"};
    static inline const Color waitingAmber{0.98f, 0.69f, 0.20f, 1};
    static inline const Color doneGreen{0.40f, 0.80f, 0.50f, 1};

    /// 头右上方的状态气泡：干活 = 思考云 + 转圈星号；等你 = 抖动的对话框；完成 = 绿色对话框。
    static void drawClaudeBubble(Canvas& ctx, const CatPhysics& physics, Pt headCenter) {
        const ClaudeStatus status = physics.claudeBubbleStatus;
        if (status.kind == ClaudeStatus::Kind::idle) return;
        const float t = physics.time;
        // 和终端里的 spinner 同款字形，来回循环；多行时错开相位
        const std::vector<std::string> frames = {"·", "✢", "✳", "✶", "✻", "✽", "✻", "✶", "✳", "✢"};

        Color accent;
        bool isThought = false;
        switch (status.kind) {
            case ClaudeStatus::Kind::working:
                accent = claudeOrange;
                isThought = true;
                break;
            case ClaudeStatus::Kind::waiting: accent = waitingAmber; break;
            case ClaudeStatus::Kind::done: accent = doneGreen; break;
            case ClaudeStatus::Kind::idle: return;
        }

        // 每个会话一行：「✻ Faceplant · 写代码 · 2m」。没有明细时（预览/旧数据）退回单行聚合文案
        std::vector<ClaudeSessionLine> lines = physics.claudeLines;
        if (lines.empty()) {
            switch (status.kind) {
                case ClaudeStatus::Kind::working:
                    lines = {ClaudeSessionLine{"", catrenderer_detail::claudeToolLabel(status.tool),
                                               ClaudeSessionLine::Kind::working, std::nullopt}};
                    break;
                case ClaudeStatus::Kind::waiting:
                    lines = {ClaudeSessionLine{"", status.wait == ClaudeWaitKind::permission ? "等你批准" : "等你回复",
                                               ClaudeSessionLine::Kind::waiting, std::nullopt}};
                    break;
                case ClaudeStatus::Kind::done:
                case ClaudeStatus::Kind::idle:
                    lines = {ClaudeSessionLine{"", "搞定！", ClaudeSessionLine::Kind::done, std::nullopt}};
                    break;
            }
        }
        // 最多 3 行；超出时前 2 行照常显示（等你的会话已排在最前），第 3 行列出其余项目名
        const size_t maxRows = 3;
        std::vector<ClaudeSessionLine> hidden;
        if (lines.size() > maxRows) {
            hidden.assign(lines.begin() + static_cast<std::ptrdiff_t>(maxRows - 1), lines.end());
            lines.erase(lines.begin() + static_cast<std::ptrdiff_t>(maxRows - 1), lines.end());
        }

        // 行内容只随 spinner 帧（9fps）、等待闪烁档位和明细变化，按 key 缓存，避免 60fps 下每帧重建富文本
        const int frameIndex = static_cast<int>(t * 9) % static_cast<int>(frames.size());
        const int waitStep = static_cast<int>(std::fabs(std::sin(t * 4)) * 6);
        ClaudeBubbleCacheKey cacheKey{lines, hidden, frameIndex, waitStep};
        std::vector<catrenderer_detail::AttributedRow> rendered;
        float textW;
        if (claudeBubbleCache && claudeBubbleCache->key == cacheKey) {
            rendered = claudeBubbleCache->rows;
            textW = claudeBubbleCache->width;
        } else {
            std::vector<catrenderer_detail::AttributedRow> rows = buildClaudeRows(lines, hidden, frameIndex, waitStep, frames);
            rendered = rows;
            std::optional<float> widest;
            for (const auto& row : rows) {
                const float rowW = catrenderer_detail::rowSize(ctx, row).width;
                if (!widest || rowW > *widest) widest = rowW;
            }
            textW = widest.value_or(40.0f);
            claudeBubbleCache = ClaudeBubbleCache{std::move(cacheKey), std::move(rows), textW};
        }

        const float rowH = 14;
        const float padX = 9;
        const float padY = 4;
        const float w = std::max(66.0f, std::ceil(textW) + padX * 2);
        const float h = static_cast<float>(rendered.size()) * rowH + padY * 2;
        drawClaudeBubbleShell(ctx, physics, headCenter, status, accent, isThought, rendered, w, h, rowH, padX, padY);
    }

    struct ClaudeBubbleCacheKey {
        std::vector<ClaudeSessionLine> lines;
        std::vector<ClaudeSessionLine> hidden;
        int frameIndex;
        int waitStep;

        /// Swift 里合成的 Equatable（ClaudeSessionLine 逐字段比较）
        bool operator==(const ClaudeBubbleCacheKey& other) const {
            auto sameLines = [](const std::vector<ClaudeSessionLine>& a, const std::vector<ClaudeSessionLine>& b) {
                if (a.size() != b.size()) return false;
                for (size_t i = 0; i < a.size(); ++i) {
                    if (a[i].project != b[i].project || a[i].detail != b[i].detail || a[i].kind != b[i].kind ||
                        a[i].elapsed != b[i].elapsed || a[i].agent != b[i].agent) {
                        return false;
                    }
                }
                return true;
            };
            return sameLines(lines, other.lines) && sameLines(hidden, other.hidden) && frameIndex == other.frameIndex &&
                   waitStep == other.waitStep;
        }
    };

    /// Swift 的 (key:, rows:, width:) 元组
    struct ClaudeBubbleCache {
        ClaudeBubbleCacheKey key;
        std::vector<catrenderer_detail::AttributedRow> rows;
        float width;
    };

    static inline std::optional<ClaudeBubbleCache> claudeBubbleCache;

    static std::vector<catrenderer_detail::AttributedRow> buildClaudeRows(const std::vector<ClaudeSessionLine>& lines,
                                                                          const std::vector<ClaudeSessionLine>& hidden,
                                                                          int frameIndex, int waitStep,
                                                                          const std::vector<std::string>& frames) {
        namespace weight = catrenderer_detail::weight;
        using catrenderer_detail::AttributedRow;
        using catrenderer_detail::TextRun;
        const Font boldFont{10, weight::bold};
        const Font regularFont{10, weight::medium};
        const Color dim = Color::white(0.78f, 1);
        const Color white = Color::white(0.97f, 1);
        std::vector<AttributedRow> rendered;
        for (size_t i = 0; i < lines.size(); ++i) {
            const ClaudeSessionLine& line = lines[i];
            AttributedRow row;
            std::string glyph;
            Color glyphColor;
            switch (line.kind) {
                case ClaudeSessionLine::Kind::working:
                    if (line.agent == CodingAgent::codex) {
                        glyph = codexFrames[(static_cast<size_t>(frameIndex / 2) + i) % codexFrames.size()];
                        glyphColor = codexBlue;
                    } else if (line.agent == CodingAgent::agy) {
                        glyph = agyFrames[(static_cast<size_t>(frameIndex / 2) + i) % agyFrames.size()];
                        glyphColor = agyPurple;
                    } else {
                        glyph = frames[(static_cast<size_t>(frameIndex) + i * 3) % frames.size()];
                        glyphColor = claudeOrange;
                    }
                    break;
                case ClaudeSessionLine::Kind::waiting:
                    // 等待行的叹号闪烁
                    glyph = "‼";
                    glyphColor = waitingAmber.withAlpha(0.5f + 0.5f * static_cast<float>(waitStep) / 6);
                    break;
                case ClaudeSessionLine::Kind::done:
                    glyph = "✓";
                    glyphColor = doneGreen;
                    break;
            }
            row.push_back(TextRun{glyph + " ", boldFont, glyphColor});
            if (!line.project.empty()) {
                std::string name = line.project;
                if (utf8Count(name) > 14) name = utf8Prefix(name, 13) + "…";
                row.push_back(TextRun{name, boldFont, white});
                row.push_back(TextRun{" · ", regularFont, dim});
            }
            const Color detailColor = line.kind == ClaudeSessionLine::Kind::working
                                          ? dim
                                          : (line.kind == ClaudeSessionLine::Kind::waiting ? waitingAmber : doneGreen);
            row.push_back(TextRun{line.detail, line.project.empty() ? boldFont : regularFont,
                                  line.project.empty() ? white : detailColor});
            if (line.elapsed) {
                row.push_back(TextRun{" · " + catrenderer_detail::formatElapsed(*line.elapsed), regularFont, dim});
            }
            rendered.push_back(row);
        }
        if (!hidden.empty()) {
            std::string names;
            for (size_t i = 0; i < hidden.size(); ++i) {
                if (i > 0) names += "、";
                names += hidden[i].project;
            }
            if (utf8Count(names) > 22) names = utf8Prefix(names, 21) + "…";
            AttributedRow row;
            row.push_back(TextRun{"+" + std::to_string(hidden.size()) + " ", boldFont, claudeOrange});
            row.push_back(TextRun{names, regularFont, dim});
            rendered.push_back(row);
        }
        return rendered;
    }

    static void drawClaudeBubbleShell(Canvas& ctx, const CatPhysics& physics, Pt headCenter, const ClaudeStatus& status,
                                      const Color& accent, bool isThought,
                                      const std::vector<catrenderer_detail::AttributedRow>& rendered, float w, float h,
                                      float rowH, float padX, float padY) {
        const float t = physics.time;
        const float pop = std::max(0.0f, physics.claudeBubble.value);
        // 气泡尾巴指向头顶右侧；多行时向上长，靠右但不出画布
        const Pt anchor{headCenter.x + 30, headCenter.y - 48};
        const Rect rect{std::max(4.0f, std::min(CatPhysics::canvasSize.width - w - 4, anchor.x - 16)),
                        std::max(2.0f, anchor.y - 19 - h), w, h};

        ctx.saveGState();
        ctx.setAlpha(std::min(1.0f, pop * 1.4f));
        // 以尾巴为锚点做弹出缩放；等你时周期性抖动
        ctx.translateBy(anchor.x, anchor.y);
        ctx.scaleBy(pop, pop);
        if (status.kind == ClaudeStatus::Kind::waiting) {
            const float shake = std::sin(t * 26) * 0.05f * std::max(0.0f, std::sin(t * 2.4f));
            ctx.rotate(shake);
        }
        ctx.translateBy(-anchor.x, -anchor.y);

        const Color fill{0.11f, 0.11f, 0.13f, 0.9f};
        ctx.setFillColor(fill);
        if (isThought) {
            // 思考云下方的两个小圆点
            ctx.fillEllipse(Rect{anchor.x - 2.5f, anchor.y - 3, 5, 5});
            ctx.fillEllipse(Rect{anchor.x + 1, anchor.y - 13, 8, 8});
        } else {
            Path tail;
            tail.move(Pt{anchor.x - 4, rect.maxY() - 1});
            tail.addLine(Pt{anchor.x, anchor.y - 4});
            tail.addLine(Pt{anchor.x + 8, rect.maxY() - 1});
            tail.closeSubpath();
            ctx.addPath(tail);
            ctx.fillPath();
        }

        const Path path = Path::roundedRectIn(rect, std::min(10.5f, h / 2), std::min(10.5f, h / 2));
        ctx.setFillColor(fill);
        ctx.addPath(path);
        ctx.fillPath();
        Color stroke = accent;
        if (status.kind == ClaudeStatus::Kind::waiting) {
            // 边框呼吸闪烁，提醒感更强
            stroke = accent.withAlpha(0.55f + 0.45f * std::fabs(std::sin(t * 4)));
        }
        ctx.setStrokeColor(stroke);
        ctx.setLineWidth(1.4f);
        ctx.addPath(path);
        ctx.strokePath();

        for (size_t i = 0; i < rendered.size(); ++i) {
            const auto& row = rendered[i];
            const Size size = catrenderer_detail::rowSize(ctx, row);
            catrenderer_detail::drawRow(
                ctx, row,
                Pt{rect.minX() + padX, rect.minY() + padY + static_cast<float>(i) * rowH + (rowH - size.height) * 0.5f});
        }
        ctx.restoreGState();
    }

    // MARK: - Non-Intrusive Permission Pill

    static void drawPermissionPill(Canvas& ctx, const std::string& text) {
        namespace weight = catrenderer_detail::weight;
        const Rect r = permissionPillRect;
        const Path path = Path::roundedRectIn(r, 11, 11);

        ctx.saveGState();
        ctx.setFillColor(Color{0.11f, 0.11f, 0.13f, 0.90f});
        ctx.addPath(path);
        ctx.fillPath();

        ctx.setStrokeColor(Color{0.79f, 0.95f, 0.25f, 0.90f});
        ctx.setLineWidth(1.2f);
        ctx.addPath(path);
        ctx.strokePath();

        const Font font{10.5f, weight::semibold};
        const Color textColor{0.95f, 0.97f, 0.90f, 1.0f};
        const Size sz = ctx.measureText(text, font);
        ctx.drawText(text, font, textColor, Pt{r.midX() - sz.width * 0.5f, r.midY() - sz.height * 0.5f - 0.5f});

        ctx.restoreGState();
    }

    // MARK: - Geometry & Color Helpers

    static std::string keycapLegend(PhysicalKey key) {
        switch (key) {
            case PhysicalKey::escape: return "ESC";
            case PhysicalKey::tab: return "⇥";
            case PhysicalKey::capsLock: return "⇪";
            case PhysicalKey::leftShift:
            case PhysicalKey::rightShift: return "⇧";
            case PhysicalKey::leftControl:
            case PhysicalKey::rightControl: return "⌃";
            case PhysicalKey::leftOption:
            case PhysicalKey::rightOption: return "⌥";
            case PhysicalKey::leftCommand:
            case PhysicalKey::rightCommand: return "⌘";
            case PhysicalKey::backspace: return "⌫";
            case PhysicalKey::enter: return "↵";
            case PhysicalKey::space: return "";
            default: return badgeLabel(key);
        }
    }

    static Pt offsetY(Pt pt, float dy) { return Pt{pt.x, pt.y + dy}; }

    static Pt quadPoint(Pt p0, Pt p1, Pt p2, float t) {
        const float mt = 1 - t;
        return Pt{mt * mt * p0.x + 2 * mt * t * p1.x + t * t * p2.x, mt * mt * p0.y + 2 * mt * t * p1.y + t * t * p2.y};
    }

    static Pt quadTangent(Pt p0, Pt p1, Pt p2, float t) {
        const float mt = 1 - t;
        return Pt{2 * mt * (p1.x - p0.x) + 2 * t * (p2.x - p1.x), 2 * mt * (p1.y - p0.y) + 2 * t * (p2.y - p1.y)};
    }

    static Path roundedQuadPath(Pt tl, Pt tr, Pt br, Pt bl, float radius) {
        Path p;
        const Pt midTop{(tl.x + tr.x) * 0.5f, (tl.y + tr.y) * 0.5f};
        p.move(midTop);
        p.addArc(tr, br, radius);
        p.addArc(br, bl, radius);
        p.addArc(bl, tl, radius);
        p.addArc(tl, tr, radius);
        p.closeSubpath();
        return p;
    }

    static Color blendColor(const Color& a, const Color& b, float t) {
        const float clamped = std::max(0.0f, std::min(1.0f, t));
        return Color{a.r + (b.r - a.r) * clamped, a.g + (b.g - a.g) * clamped, a.b + (b.b - a.b) * clamped,
                     a.a + (b.a - a.a) * clamped};
    }

    static void drawRadialGlow(Canvas& ctx, Pt center, float radius, const Color& color) {
        const std::vector<GradientStop> colors = {{0.0f, color}, {1.0f, color.withAlpha(0.0f)}};
        ctx.saveGState();
        ctx.drawRadialGradient(colors, center, 0, center, radius, GradientExtend{});
        ctx.restoreGState();
    }
};

}  // namespace coolcat

#include "CatAccessories.hpp"
#include "CatProps.hpp"
#include "HolidayArt.hpp"
#include "CatWalker.hpp"
#include "CatWalkerKick.hpp"
#include "CatWalkerInjuries.hpp"
#include "TrinketArt.hpp"
#include "VisitorEffectArt.hpp"
