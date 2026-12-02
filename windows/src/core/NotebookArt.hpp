#pragma once
// 小猫的小本本：Sources/NotebookArt.swift 逐函数翻译（NotebookDoodles.swift / NotebookPolaroid.swift 是它的 extension，
// 定义分别在 NotebookDoodles.hpp / NotebookPolaroid.hpp，在本文件 struct NotebookArt 之后 include；成员声明都在 struct 里）。
// 和 Swift 的差别（Canvas 没有的东西）：
//   · 手写体：Windows 上没有手札体 / 翩翩体，hand() 直接用 Canvas 的系统字体（Swift 的兜底字体：粗体 / 中等字重）
//   · 折行：NSAttributedString 的自动折行换成 NotebookPen 里按 Canvas.measureText 量的逐字折行（中文按字断、英文按词断，
//     行首不放「，。）」」这类标点），行距 = 单行高 + 2（paragraphStyle.lineSpacing = 2）
//   · height(for:) 要量字：Swift 开一张 1×1 的位图去画；这里传一块能量字的画布进来（量字交给它，画的东西都丢掉）
//   · 阴影（setShadow）和虚线（setLineDash）：Canvas 没有，NotebookDoodles.hpp 里用多层半透明圆角矩形 / 切段描边模拟
// 顺序上 NotebookPen 挪到了 struct NotebookArt 前面（C++ 要先有完整类型）。
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <functional>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include "Canvas.hpp"
#include "CatRenderer.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"
#include "Platform.hpp"
#include "VisitFight.hpp"
#include "VisitInteraction.hpp"
#include "VisitNotebook.hpp"
#include "VisitProtocol.hpp"
#include "VisitTripLog.hpp"

namespace coolcat {

// MARK: - Page Data

/// 小本本这一次要画的东西（开着时每秒从 VisitCompanion 拍一张：记仇的倒计时、伤多久好会变）
struct NotebookPage {
    std::string catName;
    Date date = 0;
    std::vector<FightInjury> injuries;
    std::optional<int> healMinutes;
    std::vector<VisitMemory::Friend> friends;
    std::vector<VisitGuestEntry> guests;
    int fightsWon = 0;
    int fightsLost = 0;
    std::vector<VisitTripRecord> diary;
    /// 同事的猫长什么样（来过我家的才知道；没来过的画个问号）
    std::unordered_map<std::string, CatProfile> looks;
    /// 自己的猫画成什么样（nil = 照设置里的；效果图里用固定的一只）
    std::optional<CatProfile> myLook;
};

// MARK: - Pen

/// 在 y 朝下的画布上写字
struct NotebookPen {
    Canvas& ctx;

    /// 段落行距（NSMutableParagraphStyle.lineSpacing）
    static constexpr float lineSpacing = 2;

    /// 折行的字每行多高（不含行距）：排版引擎的事，交给平台。没装就用这一行单独量出来的高度（measureText）。
    /// Mac 上的像素对比装 TextKit 的规则（round(ascent) + round(descent)，比单行的 size() 少算一点下沉的取整）
    static inline std::function<float(Canvas&, const std::string&, const Font&)> wrappedLineHeight;

    Size measure(const std::string& text, const Font& font) const { return ctx.measureText(text, font); }

    /// 写一段字（给了宽度就折行）；返回占了多大
    Size write(const std::string& text, Pt origin, const Font& font, const Color& color,
               std::optional<float> width = std::nullopt) const {
        if (!width) {
            ctx.drawText(text, font, color, origin);
            return measure(text, font);
        }
        float y = origin.y;
        float widest = 0;
        float height = 0;
        const std::vector<std::string> lines = wrap(text, font, *width);
        for (size_t index = 0; index < lines.size(); ++index) {
            const std::string& line = lines[index].empty() ? std::string(" ") : lines[index];
            const Size size = measure(line, font);
            const float lineHeight = wrappedLineHeight ? wrappedLineHeight(ctx, line, font) : size.height;
            if (!lines[index].empty()) ctx.drawText(lines[index], font, color, Pt{origin.x, y});
            widest = std::max(widest, lines[index].empty() ? 0.0f : size.width);
            height += lineHeight + (index + 1 < lines.size() ? lineSpacing : 0);
            y += lineHeight + lineSpacing;
        }
        return Size{std::ceil(widest), std::ceil(height)};
    }

    /// 折行：先按 \n 分段，每段从左往右塞，塞不下就换行（量的是整行，字距和真画出来一致）
    std::vector<std::string> wrap(const std::string& text, const Font& font, float width) const {
        std::vector<std::string> lines;
        size_t begin = 0;
        while (true) {
            const size_t end = text.find('\n', begin);
            const std::string paragraph = text.substr(begin, end == std::string::npos ? std::string::npos : end - begin);
            std::string current;
            for (const std::string& unit : breakUnits(paragraph)) {
                const std::string candidate = current + unit;
                if (!current.empty() && measure(trimmedRight(candidate), font).width > width) {
                    lines.push_back(trimmedRight(current));
                    current = trimmedLeft(unit);
                } else {
                    current = candidate;
                }
            }
            lines.push_back(trimmedRight(current));
            if (end == std::string::npos) break;
            begin = end + 1;
        }
        return lines;
    }

private:
    static std::string trimmedRight(const std::string& s) {
        size_t end = s.size();
        while (end > 0 && s[end - 1] == ' ') --end;
        return s.substr(0, end);
    }

    static std::string trimmedLeft(const std::string& s) {
        size_t start = 0;
        while (start < s.size() && s[start] == ' ') ++start;
        return s.substr(start);
    }

    static uint32_t codePoint(const std::string& scalar) {
        const auto* b = reinterpret_cast<const unsigned char*>(scalar.data());
        if (scalar.empty()) return 0;
        if (b[0] < 0x80) return b[0];
        if ((b[0] & 0xE0) == 0xC0 && scalar.size() >= 2) return ((b[0] & 0x1Fu) << 6) | (b[1] & 0x3Fu);
        if ((b[0] & 0xF0) == 0xE0 && scalar.size() >= 3) {
            return ((b[0] & 0x0Fu) << 12) | ((b[1] & 0x3Fu) << 6) | (b[2] & 0x3Fu);
        }
        if (scalar.size() >= 4) {
            return ((b[0] & 0x07u) << 18) | ((b[1] & 0x3Fu) << 12) | ((b[2] & 0x3Fu) << 6) | (b[3] & 0x3Fu);
        }
        return 0;
    }

    /// 行首不能放的标点（跟在前一个字后面）
    static bool closesLine(uint32_t c) {
        static const std::u32string closing = U"，。、！？：；）」』》〉】…%,.!?:;)]}·";
        return closing.find(static_cast<char32_t>(c)) != std::u32string::npos;
    }

    /// 行尾不能放的标点（跟着后一个字走）
    static bool opensLine(uint32_t c) {
        static const std::u32string opening = U"「『（《〈【([{";
        return opening.find(static_cast<char32_t>(c)) != std::u32string::npos;
    }

    /// 拆成不能再断开的小块：英文单词（连着后面的空格）、一个汉字、一个 emoji（连着变体选择符 / ZWJ 拼起来的部分）
    static std::vector<std::string> breakUnits(const std::string& text) {
        std::vector<std::string> units;
        bool glueNext = false;
        bool afterJoiner = false;
        for (const std::string& scalar : utf8Scalars(text)) {
            const uint32_t c = codePoint(scalar);
            const bool word = c < 0x80 && c != ' ' && !closesLine(c) && !opensLine(c);
            const bool combining = c == 0xFE0F || c == 0x200D || (c >= 0x1F3FB && c <= 0x1F3FF) || afterJoiner;
            afterJoiner = c == 0x200D;
            if (units.empty() || glueNext) {
                if (units.empty() || !glueNext) {
                    units.push_back(scalar);
                } else {
                    units.back() += scalar;
                }
                glueNext = opensLine(c);
                continue;
            }
            const std::string& last = units.back();
            const uint32_t lastChar = codePoint(utf8Scalars(last).back());
            const bool lastIsWord = lastChar < 0x80 && lastChar != ' ' && !closesLine(lastChar) && !opensLine(lastChar);
            if (c == ' ' || closesLine(c) || combining || (word && lastIsWord)) {
                units.back() += scalar;
            } else {
                units.push_back(scalar);
            }
            glueNext = opensLine(c);
        }
        return units;
    }
};

// MARK: - Layout

/// 小猫的小本本：摊开的一本手账，中间一排线圈。左页是猫自己（头像、伤、记仇本记恩本、打架战绩），
/// 右页是来我家玩过的客人（拍立得）和串门日记。全部用 Canvas 现画，y 朝下（和配图、侧身小猫一样）
struct NotebookArt {
    static constexpr float pageWidth = 372;
    /// 纸外面留的阴影空白
    static constexpr float margin = 20;
    static float width() { return pageWidth * 2 + margin * 2; }
    static constexpr float minHeight = 470;
    /// 每页最多写几条（再多本子就太长了）
    static constexpr int friendLimit = 4;
    static constexpr int guestLimit = 3;
    static constexpr int diaryLimit = 4;

    /// 右上角关掉的小圆钮
    static Rect closeRect(Size size) { return Rect{size.width - margin - 34, margin + 12, 22, 22}; }

    /// 要多高才写得下。metrics：拿来量字的画布（Swift 里临时开一张 1×1 的位图；这边画的东西全丢掉，只借它量字）
    static float height(const NotebookPage& page, Canvas& metrics);

    /// 画整本（size 用 height(for:) 量出来的）
    static void draw(Canvas& ctx, const NotebookPage& page, Size size, bool closeHovered);

    static Rect leftFrame(float height) {
        return Rect{margin + 30, margin + 22, pageWidth - 62, height - margin * 2 - 40};
    }

    static Rect rightFrame(float height) {
        return Rect{margin + pageWidth + 34, margin + 22, pageWidth - 64, height - margin * 2 - 40};
    }

    // MARK: Left Page

    /// 左页：标题、自己的头像和伤、心里记着谁、打架战绩。返回写到哪儿了
    static float drawLeftPage(const NotebookPage& page, Rect frame, const NotebookPen& pen);
    /// 标题、日期、自己的伤，右边坐着自己的猫（带着伤）
    static float drawHeader(const NotebookPage& page, Rect frame, const NotebookPen& pen);
    static std::string dateLine(Date date);
    /// 一位同事：头像（来过我家才有，不然画个问号），记着仇的画导火索，吃过鱼的画小鱼和想去的爪印
    static float drawFriend(const VisitMemory::Friend& item, const std::optional<CatProfile>& look, Pt origin,
                            float width, const NotebookPen& pen);
    /// 战绩：赢几场、输几场，写成「正」字
    static float drawRecord(int won, int lost, Pt origin, const NotebookPen& pen);

    // MARK: Right Page

    /// 右页：来我家玩过的客人（拍立得）、串门日记。返回写到哪儿了
    static float drawRightPage(const NotebookPage& page, Rect frame, const NotebookPen& pen);
    /// 一趟串门：几点去了谁家、遇到了什么，右边盖个章（吃亏红章、开心绿章）
    static float drawDiary(const VisitTripRecord& entry, Pt origin, float width, const NotebookPen& pen);

    // MARK: Shared

    /// 小标题：荧光笔划一道，再写字
    static float heading(const std::string& text, Pt origin, const NotebookPen& pen);
    /// 手写体：手札体 → 翩翩体 → 系统圆体。Canvas 只有系统字体：直接用兜底的那档字重（粗体 / 中等）
    static Font hand(float size, bool bold = false) { return Font{size, bold ? 0.4f : 0.23f}; }
    /// 画一只侧身小猫（nil = 自己的猫）
    static void drawCat(Canvas& ctx, const CatRenderer::WalkerPose& pose, const std::optional<CatProfile>& profile,
                        Pt feet, float scale);

    // MARK: - NotebookDoodles.swift（定义在 NotebookDoodles.hpp）

    /// 两页纸：奶白色、横格线、左边一道红色页边线，带一点阴影
    static void drawPaper(Canvas& ctx, Size size);
    /// 中缝的一排线圈
    static void drawRings(Canvas& ctx, Size size);
    /// 一截半透明的和纸胶带
    static void drawTape(Canvas& ctx, Pt center, float angle, float length = 84);
    static void drawClose(Canvas& ctx, Rect rect, bool hovered);
    /// 荧光笔 / 马克笔划的一道：两头圆、边上不太齐
    static void drawMarker(Canvas& ctx, Rect rect, const Color& color);
    /// 一条蓝色小鱼（朝右）
    static void drawFish(Canvas& ctx, Pt center, float size);
    /// 一个粉色爪印
    static void drawPaw(Canvas& ctx, Pt center, float size, float alpha);
    static void drawHeart(Canvas& ctx, Pt center, float size);
    /// 漫画里的生气青筋「💢」：四段红色弯角
    static void drawAngerMark(Canvas& ctx, Pt center);
    /// 记仇的导火索：还没烧的一截是麻绳，烧过的是灰，烧到的地方冒火星（满长度 = 一小时）
    static void drawFuse(Canvas& ctx, float fraction, Pt start, float length);
    static void drawSpark(Canvas& ctx, Pt center);
    /// 写「正」字计数：每 5 次一个整字，剩下的按笔顺写几笔（横、竖、短横、左竖、底横）
    static void drawTally(Canvas& ctx, int count, Pt origin, const Color& color);

    // Canvas 没有阴影和虚线：在这里模拟（NotebookDoodles.hpp）

    /// ctx.setShadow(offset:blur:color:) + 填一个圆角矩形。阴影的偏移、模糊按视图坐标（画布的设备坐标）算，不跟着 CTM 转；
    /// 这里用一圈圈往外扩、越来越淡的圆角矩形叠出高斯模糊的样子
    static void fillWithShadow(Canvas& ctx, Rect rect, float cornerRadius, const Color& fill, Size offset, float blur,
                               const Color& shadow);
    /// ctx.setLineDash(phase:lengths:) + strokePath：按长度把路径切成一段段再描
    static void strokeDashed(Canvas& ctx, const Path& path, float phase, const std::vector<float>& lengths);
    /// CGPath(roundedRect:cornerWidth:cornerHeight:) 的走向：从右边中点起、先往下（Path::roundedRectIn 从右上角起），
    /// 描虚线时第一段从哪开始数才和 CG 一样
    static Path cgRoundedRect(Rect rect, float corner);

    // MARK: - NotebookPolaroid.swift（定义在 NotebookPolaroid.hpp）

    /// 一个斜着盖的圆章
    static void drawStamp(Canvas& ctx, const std::string& text, Pt center, const Color& color, float angle);
    /// 圆框里的猫头像（只露上半身）；不知道长什么样就画个问号
    static void drawPortrait(Canvas& ctx, const std::optional<CatProfile>& look, Pt center);
    /// 一张歪歪贴着的拍立得：客人的照片、名字、在我家遭遇了什么，可能还盖个章
    static void drawPolaroid(const VisitGuestEntry& guest, Pt origin, float tilt, const NotebookPen& pen);
    /// 一张还空着的相框：虚线、问号、「等你来玩」
    static void drawEmptyPolaroid(Pt origin, float tilt, const NotebookPen& pen);

    // MARK: - NotebookWindow.swift 里的效果图数据（定义在 NotebookWindow.hpp）

    static CatProfile sampleCat(const std::string& name, const std::string& petID, CatAccessory accessory);
    /// 效果图里自家的猫：暹罗「团子」（不用你设置里的猫）
    static CatProfile host();
    static NotebookPage emptyPage(Date now);
    static NotebookPage samplePage(Date now);

private:
    /// height(for:) 用的画布：量字交给 metrics，画的东西都丢掉
    class MeasuringCanvas final : public Canvas {
    public:
        explicit MeasuringCanvas(Canvas& metrics) : metrics_(metrics) {}
        Size measureText(const std::string& utf8, const Font& font) override {
            return metrics_.measureText(utf8, font);
        }

    protected:
        void backendSave() override {}
        void backendRestore() override {}
        void backendSetAntialias(bool) override {}
        void backendFill(const Path&, const Color&, FillRule) override {}
        void backendStroke(const Path&, const Affine&, const StrokeStyle&, const Color&) override {}
        void backendClip(const Path&, FillRule) override {}
        void backendLinearGradient(const std::vector<GradientStop>&, Pt, Pt, GradientExtend, const Affine&) override {}
        void backendRadialGradient(const std::vector<GradientStop>&, Pt, float, Pt, float, GradientExtend,
                                   const Affine&) override {}
        void backendText(const std::string&, const Font&, const Color&, Pt, const Affine&) override {}
        void backendBeginLayer(float) override {}
        void backendEndLayer(float) override {}

    private:
        Canvas& metrics_;
    };
};

}  // namespace coolcat

#include "NotebookDoodles.hpp"
#include "NotebookPolaroid.hpp"

namespace coolcat {

// MARK: - NotebookArt.swift 的函数定义（要用 NotebookDoodles.hpp 里的 Ink / Polaroid，放在它后面）

inline float NotebookArt::height(const NotebookPage& page, Canvas& metrics) {
    MeasuringCanvas ctx(metrics);
    const NotebookPen pen{ctx};
    const float left = drawLeftPage(page, leftFrame(2000), pen);
    const float right = drawRightPage(page, rightFrame(2000), pen);
    return std::max(minHeight, std::max(left, right) + 34 + margin);
}

inline void NotebookArt::draw(Canvas& ctx, const NotebookPage& page, Size size, bool closeHovered) {
    const NotebookPen pen{ctx};
    drawPaper(ctx, size);
    drawLeftPage(page, leftFrame(size.height), pen);
    drawRightPage(page, rightFrame(size.height), pen);
    drawRings(ctx, size);
    drawTape(ctx, Pt{margin + pageWidth * 1.62f, margin - 2}, 0.07f);
    drawClose(ctx, closeRect(size), closeHovered);
}

// MARK: Left Page

inline float NotebookArt::drawLeftPage(const NotebookPage& page, Rect frame, const NotebookPen& pen) {
    float cursor = drawHeader(page, frame, pen);
    cursor = heading("心里记着", Pt{frame.minX(), cursor}, pen);
    const size_t friendCount = std::min(page.friends.size(), static_cast<size_t>(friendLimit));
    if (friendCount == 0) {
        pen.write("还没记谁的仇，也没吃过谁家的鱼～", Pt{frame.minX() + 4, cursor + 4}, hand(15), Ink::soft);
        drawFish(pen.ctx, Pt{frame.minX() + 30, cursor + 44}, 22);
        drawPaw(pen.ctx, Pt{frame.minX() + 66, cursor + 42}, 14, 0.5f);
        drawPaw(pen.ctx, Pt{frame.minX() + 88, cursor + 34}, 14, 0.35f);
        cursor += 62;
    }
    for (size_t index = 0; index < friendCount; ++index) {
        const VisitMemory::Friend& item = page.friends[index];
        auto look = page.looks.find(item.name);
        cursor = drawFriend(item, look != page.looks.end() ? std::optional<CatProfile>(look->second) : std::nullopt,
                            Pt{frame.minX(), cursor}, frame.width, pen);
    }
    pen.write("记仇一小时 · 一条小鱼干就能哄好 · 出门时照这个挑去谁家", Pt{frame.minX(), cursor + 2}, hand(11), Ink::faint,
              frame.width);
    cursor += 30;
    cursor = heading("打架战绩", Pt{frame.minX(), cursor}, pen);
    return drawRecord(page.fightsWon, page.fightsLost, Pt{frame.minX(), cursor}, pen);
}

inline float NotebookArt::drawHeader(const NotebookPage& page, Rect frame, const NotebookPen& pen) {
    const std::string title = page.catName + "的小本本";
    const Font titleFont = hand(25, true);
    const Size titleSize = pen.measure(title, titleFont);
    drawMarker(pen.ctx, Rect{frame.minX() - 4, frame.minY() + titleSize.height - 13, titleSize.width + 10, 11},
               Ink::marker);
    pen.write(title, Pt{frame.minX(), frame.minY()}, titleFont, Ink::main);
    pen.write(dateLine(page.date), Pt{frame.minX() + 2, frame.minY() + 40}, hand(13), Ink::soft);
    std::string status;
    if (page.injuries.empty()) {
        status = "今天毫发无伤 ✨";
    } else {
        const std::string heal = page.healMinutes ? "，还有 " + std::to_string(*page.healMinutes) + " 分钟好" : "";
        status = "🩹 " + FightInjuryDescribe(page.injuries) + heal;
    }
    const Size statusSize = pen.write(status, Pt{frame.minX() + 2, frame.minY() + 66}, hand(15),
                                      page.injuries.empty() ? Ink::green : Ink::red, frame.width - 108);
    CatRenderer::WalkerPose pose;
    pose.pose = RoamPose::sit;
    pose.phase = 0;
    pose.facing = -1;
    pose.air = 0;
    pose.time = 0.4f;
    pose.blink = false;
    pose.injuries = std::unordered_set<FightInjury>(page.injuries.begin(), page.injuries.end());
    drawCat(pen.ctx, pose, page.myLook, Pt{frame.maxX() - 40, frame.minY() + 104}, 0.52f);
    return std::max(frame.minY() + 122, frame.minY() + 72 + statusSize.height + 18);
}

/// DateFormatter（zh_CN，"M月d日 EEEE"）：「12月2日 星期三」
inline std::string NotebookArt::dateLine(Date date) {
    static const char* const weekdays[] = {"星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"};
    const LocalTime parts = localTime(date);
    return std::to_string(parts.month) + "月" + std::to_string(parts.day) + "日 " +
           weekdays[std::max(1, std::min(7, parts.weekday)) - 1];
}

inline float NotebookArt::drawFriend(const VisitMemory::Friend& item, const std::optional<CatProfile>& look,
                                     Pt origin, float width, const NotebookPen& pen) {
    drawPortrait(pen.ctx, look, Pt{origin.x + 24, origin.y + 28});
    const float textX = origin.x + 58;
    pen.write("「" + item.name + "」", Pt{textX - 6, origin.y + 2}, hand(16, true), Ink::main);
    if (item.grudgeMinutes) {
        const int minutes = *item.grudgeMinutes;
        drawAngerMark(pen.ctx, Pt{origin.x + 44, origin.y + 6});
        const std::string fish = item.fish > 0 ? "（" + std::to_string(item.fish) + " 条鱼也不管用）" : "";
        pen.write("哼！还要气 " + std::to_string(minutes) + " 分钟" + fish, Pt{textX, origin.y + 24}, hand(13), Ink::red,
                  width - 60);
        drawFuse(pen.ctx, static_cast<float>(minutes) / 60, Pt{textX, origin.y + 50}, std::min(170.0f, width - 70));
    } else {
        drawHeart(pen.ctx, Pt{origin.x + 44, origin.y + 8}, 9);
        pen.write("喂过我 " + std::to_string(item.fish) + " 条小鱼干", Pt{textX, origin.y + 24}, hand(13), Ink::main);
        for (int index = 0; index < std::min(item.fish, 5); ++index) {
            drawFish(pen.ctx, Pt{textX + 8 + static_cast<float>(index) * 20, origin.y + 50}, 15);
        }
        const int paws = std::min(5, static_cast<int>(std::round(item.urge)) + 1);
        pen.write("想去", Pt{origin.x + width - 92, origin.y + 26}, hand(11), Ink::soft);
        for (int index = 0; index < paws; ++index) {
            drawPaw(pen.ctx, Pt{origin.x + width - 62 + static_cast<float>(index) * 13, origin.y + 33}, 10, 0.85f);
        }
    }
    return origin.y + 66;
}

inline float NotebookArt::drawRecord(int won, int lost, Pt origin, const NotebookPen& pen) {
    if (!(won + lost > 0)) {
        pen.write("还没打过架，是只和平的猫 ☮︎", Pt{origin.x + 4, origin.y + 4}, hand(15), Ink::soft);
        return origin.y + 34;
    }
    pen.write("赢", Pt{origin.x + 4, origin.y + 2}, hand(16, true), Ink::green);
    drawTally(pen.ctx, won, Pt{origin.x + 30, origin.y + 4}, Ink::main);
    const float lostX = origin.x + 160;
    pen.write("输", Pt{lostX, origin.y + 2}, hand(16, true), Ink::red);
    drawTally(pen.ctx, lost, Pt{lostX + 26, origin.y + 4}, Ink::main);
    return origin.y + 34;
}

// MARK: Right Page

inline float NotebookArt::drawRightPage(const NotebookPage& page, Rect frame, const NotebookPen& pen) {
    float cursor = heading("来我家玩过的", Pt{frame.minX(), frame.minY() + 2}, pen);
    const size_t guestCount = std::min(page.guests.size(), static_cast<size_t>(guestLimit));
    const float gap =
        (frame.width - static_cast<float>(guestLimit) * Polaroid::width) / static_cast<float>(guestLimit - 1);
    const float tilts[] = {-0.05f, 0.035f, -0.02f};
    if (guestCount == 0) {
        // 三张空相框等着贴
        for (int index = 0; index < guestLimit; ++index) {
            const Pt origin{frame.minX() + static_cast<float>(index) * (Polaroid::width + gap), cursor + 4};
            drawEmptyPolaroid(origin, tilts[index], pen);
        }
        pen.write("还没有客人来过，门口的鞋垫还是新的", Pt{frame.minX() + 4, cursor + Polaroid::height + 12}, hand(14),
                  Ink::soft, frame.width);
        cursor += Polaroid::height + 48;
    } else {
        for (size_t index = 0; index < guestCount; ++index) {
            const Pt origin{frame.minX() + static_cast<float>(index) * (Polaroid::width + gap), cursor + 4};
            drawPolaroid(page.guests[index], origin, tilts[index % 3], pen);
        }
        if (static_cast<int>(page.guests.size()) > guestLimit) {
            pen.write("还有 " + std::to_string(static_cast<int>(page.guests.size()) - guestLimit) + " 位……",
                      Pt{frame.maxX() - 70, cursor + Polaroid::height + 8}, hand(11), Ink::soft);
        }
        cursor += Polaroid::height + 26;
    }
    cursor = heading("串门日记", Pt{frame.minX(), cursor}, pen);
    const size_t entryCount = std::min(page.diary.size(), static_cast<size_t>(diaryLimit));
    if (entryCount == 0) {
        pen.write("还没出过门，在家当宅猫", Pt{frame.minX() + 4, cursor + 4}, hand(15), Ink::soft);
        // 自家猫蜷成一团睡觉
        CatRenderer::WalkerPose nap;
        nap.pose = RoamPose::curl;
        nap.phase = 0;
        nap.facing = 1;
        nap.air = 0;
        nap.time = 1.2f;
        nap.blink = false;
        nap.curl = 1;
        nap.asleep = true;
        drawCat(pen.ctx, nap, page.myLook, Pt{frame.midX(), cursor + 112}, 0.62f);
        pen.write("Zzz", Pt{frame.midX() + 46, cursor + 38}, hand(18, true), Ink::faint);
        return cursor + 124;
    }
    for (size_t index = 0; index < entryCount; ++index) {
        cursor = drawDiary(page.diary[index], Pt{frame.minX(), cursor}, frame.width, pen);
    }
    return cursor;
}

inline float NotebookArt::drawDiary(const VisitTripRecord& entry, Pt origin, float width, const NotebookPen& pen) {
    // DateFormatter "HH:mm"（本地时间）
    const LocalTime parts = localTime(entry.date);
    char time[16];
    std::snprintf(time, sizeof(time), "%02d:%02d", parts.hour, parts.minute);
    pen.write(time, Pt{origin.x + 2, origin.y + 2}, hand(12), Ink::soft);
    pen.write("去「" + entry.host + "」家", Pt{origin.x + 44, origin.y}, hand(15, true), Ink::main);
    std::string body;
    for (size_t index = 0; index < entry.lines.size(); ++index) {
        if (index > 0) body += "  ";
        body += entry.lines[index];
    }
    const Size size = pen.write(body, Pt{origin.x + 44, origin.y + 22}, hand(13), Ink::main, width - 104);
    drawStamp(pen.ctx, entry.gotHurt ? "吃亏" : "开心", Pt{origin.x + width - 28, origin.y + 22},
              entry.gotHurt ? Ink::red : Ink::green, entry.gotHurt ? -0.2f : 0.15f);
    return origin.y + std::max(52.0f, 30 + size.height + 10);
}

// MARK: Shared

inline float NotebookArt::heading(const std::string& text, Pt origin, const NotebookPen& pen) {
    const Font font = hand(17, true);
    const Size size = pen.measure(text, font);
    drawMarker(pen.ctx, Rect{origin.x - 3, origin.y + size.height * 0.45f, size.width + 8, size.height * 0.5f},
               Ink::highlight);
    pen.write(text, origin, font, Ink::main);
    return origin.y + size.height + 10;
}

/// CatRenderer.drawing(as:) + ShowcaseArt.drawWalker(pose, feet:, k:, alpha: 1)：把侧身小猫的脚底挪到 feet、缩放 scale。
/// ShowcaseArt 不移植，这里把它那几行搬过来（alpha 是 1，透明图层可以省掉）
inline void NotebookArt::drawCat(Canvas& ctx, const CatRenderer::WalkerPose& pose,
                                 const std::optional<CatProfile>& profile, Pt feet, float scale) {
    CatRenderer::drawing(profile, [&] {
        const Pt anchor = CatRenderer::walkerFeet;
        ctx.saveGState();
        ctx.setAlpha(1);
        ctx.translateBy(feet.x - anchor.x * scale, feet.y - anchor.y * scale);
        ctx.scaleBy(scale, scale);
        CatRenderer::drawWalker(ctx, pose);
        ctx.restoreGState();
    });
}

}  // namespace coolcat

#include "NotebookWindow.hpp"
