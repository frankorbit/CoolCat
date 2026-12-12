#pragma once
// 串门带话的三种窗口：C++ 的 VisitBubbleArt / VisitNoteArt / VisitUrgentArt 画 visit-scenarios.txt 里的场景，
// 和 Swift 真视图离屏画出来的 PNG（swift-golden/visit.swift）逐像素比；外加摆放算术、点按判定的几条小检查。
// main.cpp 在 main() 之前 include（用它的 failures / outDir / diffCells / savePNGCell）。
#include <ImageIO/ImageIO.h>
#include <cstdio>
#include <fstream>
#include <sstream>
#include <string>
#include <utility>
#include <vector>
#include "CGCanvas.hpp"
#include "../../windows/src/core/VisitBubbleArt.hpp"
#include "../../windows/src/core/VisitNoteArt.hpp"
#include "../../windows/src/core/VisitUrgentArt.hpp"

namespace coolcat::visit_scenes {

using Pairs = std::vector<std::pair<std::string, std::string>>;

inline const std::string* find(const Pairs& pairs, const std::string& key) {
    const std::string* found = nullptr;
    for (const auto& [k, v] : pairs) {
        if (k == key) found = &v;
    }
    return found;
}

inline std::string value(const Pairs& pairs, const std::string& key, const std::string& fallback = "") {
    const std::string* v = find(pairs, key);
    return v ? *v : fallback;
}

/// 场景文件里 _ 当空格、| 当换行
inline std::string decodeText(std::string s) {
    for (char& c : s) {
        if (c == '_') c = ' ';
        if (c == '|') c = '\n';
    }
    return s;
}

inline bool parsePoint(const std::string& s, Pt& out) {
    const size_t comma = s.find(',');
    if (comma == std::string::npos) return false;
    out = Pt{std::stof(s.substr(0, comma)), std::stof(s.substr(comma + 1))};
    return true;
}

inline CGImageRef loadImage(const std::string& path) {
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(nullptr, reinterpret_cast<const UInt8*>(path.c_str()),
                                                           static_cast<CFIndex>(path.size()), false);
    CGImageSourceRef source = CGImageSourceCreateWithURL(url, nullptr);
    CFRelease(url);
    if (!source) return nullptr;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, nullptr);
    CFRelease(source);
    return image;
}

/// 像素大小 pw × ph 的位图，y 向下、2 倍（和 Swift 那边 cacheDisplay 的 2 倍 rep 一样）
inline CGContextRef makeBitmap(int pw, int ph) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, static_cast<size_t>(pw), static_cast<size_t>(ph), 8, 0, space,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(ctx, 0, ph);
    CGContextScaleCTM(ctx, 2, -2);
    return ctx;
}

/// 把 Swift 的 PNG 画进同样格式的位图里
inline CGContextRef bitmapOf(CGImageRef image) {
    const int pw = static_cast<int>(CGImageGetWidth(image));
    const int ph = static_cast<int>(CGImageGetHeight(image));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, static_cast<size_t>(pw), static_cast<size_t>(ph), 8, 0, space,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextDrawImage(ctx, CGRectMake(0, 0, pw, ph), image);
    return ctx;
}

/// 平台画位图的回调（测试里用 CoreGraphics）：画布的 CTM 接在 CG 的基础变换后面，再上下翻一下（图的第一行在 rect 顶上）
inline DrawCanvasImage cgDrawImage(CGContextRef cg) {
    return [cg](Canvas& canvas, const CanvasImage& image, Rect rect) {
        CGImageRef cgImage = static_cast<CGImageRef>(const_cast<void*>(image.handle.get()));
        if (!cgImage) return;
        const Affine& t = canvas.ctm();
        CGContextSaveGState(cg);
        CGContextConcatCTM(cg, CGAffineTransformMake(t.a, t.b, t.c, t.d, t.tx, t.ty));
        CGContextTranslateCTM(cg, 0, rect.minY() + rect.maxY());
        CGContextScaleCTM(cg, 1, -1);
        CGContextSetInterpolationQuality(cg, kCGInterpolationHigh);
        CGContextDrawImage(cg, CGRectMake(rect.x, rect.y, rect.width, rect.height), cgImage);
        CGContextRestoreGState(cg);
    };
}

inline void check(bool ok, const char* what) {
    std::printf("%s visit/%s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) ++failures;
}

/// 量字用的画布（排版要量字，不画东西）
struct MeasureCanvas {
    CGContextRef ctx = makeBitmap(2, 2);
    CGCanvas canvas{ctx};
    MeasureCanvas() { canvas.setAppKitTextMetrics(true); }
    ~MeasureCanvas() { CGContextRelease(ctx); }
};

/// 摆放算术和点按判定：不画图的几条小检查
inline void runLogicChecks() {
    const Rect screen{0, 0, 1440, 900};
    const VisitBubblePlacement mid = placeVisitBubble(Pt{720, 500}, screen, 1, Size{150, 100});
    check(mid.visible && mid.origin.x == 645 && mid.origin.y == 492 && mid.tailX == 75, "place-centered");
    const VisitBubblePlacement left = placeVisitBubble(Pt{10, 500}, screen, 1, Size{150, 100});
    check(left.visible && left.origin.x == 8 && left.tailX == 22, "place-left-edge");
    const VisitBubblePlacement top = placeVisitBubble(Pt{1430, 880}, screen, 1, Size{150, 100});
    check(top.origin.x == 1282 && top.origin.y == 792 && top.tailX == 128, "place-top-right");
    check(!placeVisitBubble(Pt{720, 500}, screen, 0.005f, Size{150, 100}).visible, "place-hidden");

    MeasureCanvas m;
    VisitBubbleView bubble;
    int replies = 0, dismisses = 0, cursorChanges = 0;
    bubble.onReply = [&] { ++replies; };
    bubble.onDismiss = [&] { ++dismisses; };
    bubble.onCursorChange = [&](bool) { ++cursorChanges; };
    VisitBubbleContent content;
    content.header = "「阿橘」带话";
    content.text = "中午一起吃饭吗？";
    content.showReplyButton = true;
    content.showDismissButton = true;
    bubble.configure(m.canvas, content);
    const Rect reply = *bubble.replyRect();
    const Rect dismiss = *bubble.dismissRect();
    // 信封还没拆开：点了不算
    bubble.mouseUp(Pt{reply.midX(), reply.midY()});
    check(replies == 0 && bubble.hitTest(Pt{reply.midX(), reply.midY()}) == VisitBubbleView::HoveredButton::none,
          "bubble-closed-ignores-clicks");
    bubble.updateOpenProgress(1);
    bubble.mouseMoved(Pt{reply.midX(), reply.midY()});
    check(bubble.hoveredButton() == VisitBubbleView::HoveredButton::reply && cursorChanges == 1 && bubble.isHovered(),
          "bubble-hover-reply");
    bubble.mouseUp(Pt{reply.maxX() + 2, reply.midY()});
    bubble.mouseUp(Pt{dismiss.midX(), dismiss.midY()});
    check(replies == 1 && dismisses == 1, "bubble-clicks");
    bubble.mouseExited();
    check(!bubble.isHovered() && bubble.hoveredButton() == VisitBubbleView::HoveredButton::none, "bubble-exit");

    CGContextRef scratch = makeBitmap(2880, 1800);
    {
        CGCanvas canvas(scratch);
        canvas.setAppKitTextMetrics(true);
        VisitNoteView note;
        note.bounds = screen;
        note.sender = "阿橘";
        note.text = "在吗？";
        int acks = 0, noteReplies = 0;
        note.onAcknowledge = [&] { ++acks; };
        note.onReply = [&] { ++noteReplies; };
        note.draw(canvas);
        note.mouseDown(Pt{note.replyRect().midX(), note.replyRect().midY()});
        note.mouseDown(Pt{note.okRect().midX(), note.okRect().midY()});
        note.mouseDown(Pt{5, 5});
        check(noteReplies == 1 && acks == 2 && note.accessibilityButtons().size() == 2 &&
                  note.accessibilitySummary() == "「阿橘」给你带话：在吗？",
              "note-clicks");

        VisitUrgentView urgent;
        urgent.bounds = screen;
        urgent.sender = "阿橘";
        urgent.text = "服务器挂了";
        int urgentAcks = 0, urgentReplies = 0;
        urgent.onAcknowledge = [&] { ++urgentAcks; };
        urgent.onReply = [&] { ++urgentReplies; };
        urgent.update(3);
        urgent.draw(canvas);
        urgent.mouseDown(Pt{urgent.replyRect().midX(), urgent.replyRect().midY()});
        urgent.mouseDown(Pt{urgent.ackRect().midX(), urgent.ackRect().midY()});
        urgent.mouseMoved(Pt{urgent.ackRect().midX(), urgent.ackRect().midY()});
        check(urgentReplies == 1 && urgentAcks == 1 && urgent.isControlHovered() &&
                  urgent.hovered().kind == VisitUrgentView::HoveredControl::Kind::acknowledge,
              "urgent-clicks");
    }
    CGContextRelease(scratch);
}

/// 每个场景：C++ 画一遍，和 swiftDir/visit 里同名的 PNG 比（容差同桌面猫：每通道 24/255，超出的不到 0.05%）
inline void runVisitScenes(const std::string& scenariosPath, const std::string& swiftDir) {
    runLogicChecks();
    const std::string dir = swiftDir + "/visit";
    CGImageRef letterCG = loadImage(dir + "/letter.png");
    if (!letterCG) {
        std::printf("FAIL visit（没有 Swift 画的信纸附图 letter.png）\n");
        ++failures;
        return;
    }
    const CanvasImage letter{static_cast<int>(CGImageGetWidth(letterCG)), static_cast<int>(CGImageGetHeight(letterCG)),
                             std::shared_ptr<const void>(letterCG, [](const void* p) {
                                 CGImageRelease(static_cast<CGImageRef>(const_cast<void*>(p)));
                             })};
    std::ifstream in(scenariosPath);
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream words(line);
        std::string name;
        words >> name;
        Pairs pairs;
        std::string word;
        while (words >> word) {
            const size_t eq = word.find('=');
            if (eq != std::string::npos) pairs.emplace_back(word.substr(0, eq), word.substr(eq + 1));
        }
        CGImageRef swiftImage = loadImage(dir + "/" + name + ".png");
        if (!swiftImage) {
            std::printf("FAIL visit/%s（没有 Swift 参考图）\n", name.c_str());
            ++failures;
            continue;
        }
        CGContextRef swift = bitmapOf(swiftImage);
        const int pw = static_cast<int>(CGImageGetWidth(swiftImage));
        const int ph = static_cast<int>(CGImageGetHeight(swiftImage));
        CGImageRelease(swiftImage);
        CGContextRef mine = makeBitmap(pw, ph);
        const std::string kind = value(pairs, "kind");
        const std::string text = decodeText(value(pairs, "text"));
        const std::string sender = value(pairs, "sender", "阿橘");
        Pt hover;
        const bool hasHover = parsePoint(value(pairs, "hover"), hover);
        Size expected{static_cast<float>(pw) / 2, static_cast<float>(ph) / 2};
        {
            CGCanvas canvas(mine);
            canvas.setAppKitTextMetrics(true);
            if (kind == "bubble") {
                VisitBubbleContent content;
                if (const std::string* header = find(pairs, "header")) content.header = decodeText(*header);
                content.text = text;
                content.showReplyButton = value(pairs, "reply") == "1";
                content.showDismissButton = value(pairs, "dismiss") == "1";
                if (value(pairs, "style") == "sealed") content.style = VisitBubbleStyle::sealedSending;
                if (const std::string* title = find(pairs, "replyTitle")) content.replyTitle = *title;
                VisitBubbleView view;
                if (value(pairs, "image") == "1") {
                    content.image = letter;
                    view.onImageClick = [] {};
                }
                view.drawImage = cgDrawImage(mine);
                expected = view.configure(canvas, content);
                view.updateOpenProgress(std::stof(value(pairs, "progress", "1")));
                if (hasHover) view.mouseMoved(hover);
                view.draw(canvas);
            } else if (kind == "note") {
                VisitNoteView view;
                view.bounds = Rect{0, 0, 1440, 900};
                view.sender = sender;
                view.text = text;
                view.canReply = value(pairs, "reply") != "0";
                if (value(pairs, "image") == "1") view.image = letter;
                view.drawImage = cgDrawImage(mine);
                view.draw(canvas);
            } else if (kind == "urgent") {
                VisitUrgentView view;
                view.bounds = Rect{0, 0, 1440, 900};
                view.sender = sender;
                view.text = text;
                view.canReply = value(pairs, "reply") != "0";
                view.update(std::stod(value(pairs, "age", "3")));
                if (hasHover) {
                    // 小叉的位置画的时候才算出来：先在别处画一遍再悬停
                    CGContextRef scratch = makeBitmap(pw, ph);
                    {
                        CGCanvas first(scratch);
                        first.setAppKitTextMetrics(true);
                        view.draw(first);
                    }
                    CGContextRelease(scratch);
                    view.mouseMoved(hover);
                }
                view.draw(canvas);
            } else {
                std::printf("FAIL visit/%s（未知的 kind：%s）\n", name.c_str(), kind.c_str());
                ++failures;
            }
        }
        // 视图大小两边要一样（气泡按内容排出来的大小）。允许 2 像素（1 个点）以内：不同 macOS 版本上 AppKit 和
        // CoreText 量同一段字差零点几个点，气泡宽度就会差一点，排版本身没错（CI 的 macOS 和开发机就不一样）
        const bool sameSize = std::fabs(expected.width * 2 - static_cast<float>(pw)) <= 2.01f &&
                              std::fabs(expected.height * 2 - static_cast<float>(ph)) <= 2.01f;
        int maxDiff = 0;
        const int bad = diffCells(mine, swift, 24, &maxDiff, pw / kScale, ph / kScale);
        int allowed = pw * ph / 2000;  // 0.05%
        if (const std::string* allow = find(pairs, "allow")) allowed = std::atoi(allow->c_str());
        const bool ok = sameSize && bad <= allowed;
        std::printf("%s visit/%s (%d px off, max diff %d, %.1f×%.1f vs Swift %d×%d px)\n", ok ? "PASS" : "FAIL",
                    name.c_str(), bad, maxDiff, expected.width, expected.height, pw, ph);
        if (!ok) {
            ++failures;
            savePNGCell(mine, "visit-" + name + "-cpp.png");
            savePNGCell(swift, "visit-" + name + "-swift.png");
        }
        CGContextRelease(mine);
        CGContextRelease(swift);
    }
}

}  // namespace coolcat::visit_scenes
