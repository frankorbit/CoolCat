#pragma once
// 小本本、客人猫的互动特效、打架烟尘：C++ 的 NotebookArt / VisitorEffectArt / FightArt 画 visit-art-scenarios.txt 里的
// 场景，和 Swift 画出来的 PNG（swift-golden/visit-art.swift）逐像素比。
// main.cpp 在 main() 之前 include（用它的 failures / outDir / makeCell / loadPNG / diffCells / savePNGCell）。
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <functional>
#include <sstream>
#include <string>
#include <utility>
#include <vector>
#include "CGCanvas.hpp"
#include "../../windows/src/core/NotebookArt.hpp"
#include "../../windows/src/core/VisitorEffectArt.hpp"

namespace coolcat::visit_art_scenes {

using Pairs = std::vector<std::pair<std::string, std::string>>;

inline std::string value(const Pairs& pairs, const std::string& key, const std::string& fallback = "") {
    std::string found = fallback;
    for (const auto& [k, v] : pairs) {
        if (k == key) found = v;
    }
    return found;
}

inline float number(const Pairs& pairs, const std::string& key, float fallback) {
    const std::string raw = value(pairs, key);
    return raw.empty() ? fallback : static_cast<float>(std::atof(raw.c_str()));
}

/// 测试里的「现在」：和 visit-art.swift 的 visitArtNow 一样
constexpr Date kNow = 1796100000;

/// 和 Swift 那边一样的两只打架猫
inline std::pair<FightArt::Fighter, FightArt::Fighter> fighters() {
    return {FightArt::Fighter{Color{0.96f, 0.66f, 0.32f, 1}, Color{0.62f, 0.36f, 0.16f, 1}, Color{0.95f, 0.72f, 0.2f, 1}},
            FightArt::Fighter{Color{0.42f, 0.44f, 0.48f, 1}, Color{0.2f, 0.21f, 0.24f, 1}, Color{0.45f, 0.85f, 0.4f, 1}}};
}

inline std::vector<std::string> split(const std::string& text, char separator) {
    std::vector<std::string> parts;
    std::string part;
    std::istringstream stream(text);
    while (std::getline(stream, part, separator)) {
        if (!part.empty()) parts.push_back(part);
    }
    return parts;
}

/// 画一个场景，和 Swift 的 PNG 比
inline void compare(const std::string& name, const Pairs& pairs, const std::string& swiftDir, int width, int height,
                    const std::function<void(Canvas&)>& draw) {
    CGContextRef mine = makeCell(width, height);
    {
        CGCanvas canvas(mine);
        // 字的度量按 AppKit 的取整（NSAttributedString.size() / draw(at:) 的基线）：小本本按字高排版，差 1 点整页就错开了
        canvas.setAppKitTextMetrics(true);
        draw(canvas);
    }
    CGContextRef swift = loadPNG(swiftDir + "/visit-art/" + name + ".png", width, height);
    if (!swift) {
        std::printf("FAIL visit-art/%s（没有 Swift 参考图）\n", name.c_str());
        ++failures;
        CGContextRelease(mine);
        return;
    }
    int maxDiff = 0;
    const int bad = diffCells(mine, swift, 24, &maxDiff, width, height);
    int allowed = width * height * kScale * kScale / 2000;  // 0.05%
    const std::string allow = value(pairs, "allow");
    if (!allow.empty()) allowed = std::atoi(allow.c_str());
    const bool ok = bad <= allowed;
    std::printf("%s visit-art/%s (%d px off, max diff %d)\n", ok ? "PASS" : "FAIL", name.c_str(), bad, maxDiff);
    if (!ok) {
        ++failures;
        savePNGCell(mine, "visit-art-" + name + "-cpp.png");
        savePNGCell(swift, "visit-art-" + name + "-swift.png");
    }
    CGContextRelease(mine);
    CGContextRelease(swift);
}

/// TextKit 折行时的行高（NSAttributedString.boundingRect / draw(with:) 的每一行）：请求的系统字体
/// round(ascent) + round(descent)（实测：单行 size() 的下沉是向上取整，折行的每一行是四舍五入）
inline float textKitLineHeight(Canvas&, const std::string&, const Font& font) {
    CTFontRef base = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, font.size, nullptr);
    const double ascent = CTFontGetAscent(base);
    const double descent = CTFontGetDescent(base);
    CFRelease(base);
    return static_cast<float>(std::round(ascent) + std::round(descent));
}

inline void runVisitArtScenes(const std::string& scenariosPath, const std::string& swiftDir) {
    NotebookPen::wrappedLineHeight = textKitLineHeight;
    CatSettings::shared().persistChanges = false;
    bootstrapCore();
    CatSettings& settings = CatSettings::shared();
    settings.coatTheme = CatCoatTheme::classicBlack;
    settings.eyeTheme = EyeColorTheme::neonChartreuse;
    settings.accessory = CatAccessory::none;
    PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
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
        const std::string kind = value(pairs, "kind");
        if (kind == "notebook") {
            const NotebookPage page =
                value(pairs, "page") == "empty" ? NotebookArt::emptyPage(kNow) : NotebookArt::samplePage(kNow);
            // 量高度：和 Swift 的 height(for:) 比
            float height = 0;
            {
                CGContextRef scratch = makeCell(1, 1);
                CGCanvas metrics(scratch);
                metrics.setAppKitTextMetrics(true);
                height = NotebookArt::height(page, metrics);
                CGContextRelease(scratch);
            }
            const int width = static_cast<int>(NotebookArt::width());
            std::ifstream sizeFile(swiftDir + "/visit-art/" + name + ".size");
            int swiftWidth = 0, swiftHeight = 0;
            sizeFile >> swiftWidth >> swiftHeight;
            if (swiftWidth != width || swiftHeight != static_cast<int>(height)) {
                std::printf("FAIL visit-art/%s（整本的大小不一样：Swift %d×%d，C++ %d×%d）\n", name.c_str(), swiftWidth,
                            swiftHeight, width, static_cast<int>(height));
                ++failures;
                continue;
            }
            const bool hovered = value(pairs, "hover") == "1";
            compare(name, pairs, swiftDir, width, static_cast<int>(height), [&](Canvas& ctx) {
                NotebookArt::draw(ctx, page, Size{static_cast<float>(width), height}, hovered);
            });
        } else if (kind == "effect") {
            const std::optional<PetSpec> pet = PetLibrary::shared().pet("orange-tabby");
            CatProfile profile;
            profile.name = "阿橘";
            profile.breed = pet ? pet->name : "大橘";
            profile.coat = rawValue(pet ? baseCoat(pet->style) : CatCoatTheme::orangeWhite);
            profile.eye = rawValue(EyeColorTheme::warmAmber);
            profile.petID = pet ? std::optional<std::string>(pet->id) : std::nullopt;
            profile.accessory = rawValue(CatAccessory::scarf);
            const float time = number(pairs, "time", 0);
            const float facing = number(pairs, "facing", 1);
            CatRenderer::WalkerPose pose;
            pose.pose = RoamPose::stand;
            pose.facing = facing;
            pose.time = time;
            std::vector<VisitorEffect> effects;
            const std::string event = value(pairs, "event");
            const bool leashed = value(pairs, "leashed") == "1";
            if (!event.empty() || leashed) {
                std::optional<VisitorReaction> reaction;
                if (const std::optional<VisitEvent> parsed = VisitEventFromRaw(event)) {
                    reaction = VisitorReaction{*parsed, 0};
                }
                std::optional<VisitorLeash> leash;
                if (leashed) leash = VisitorLeash(Pt{0, 0}, 0, 600, 1);
                if (const std::optional<VisitorLook> look =
                        VisitorLook::make(reaction, leash, facing, number(pairs, "moment", 0), time)) {
                    CatRenderer::apply(pose, *look);
                    effects = look->effects;
                }
            }
            for (const std::string& raw : split(value(pairs, "effects"), ',')) {
                if (raw == "hackles") effects.push_back(VisitorEffect::hackles());
                if (raw == "tear") effects.push_back(VisitorEffect::tear());
                if (raw == "victory") effects.push_back(VisitorEffect::victory());
            }
            for (const std::string& raw : split(value(pairs, "injuries"), ',')) {
                if (const std::optional<FightInjury> injury = FightInjuryFromRaw(raw)) pose.injuries.insert(*injury);
            }
            compare(name, pairs, swiftDir, kWalkerW, kWalkerH, [&](Canvas& ctx) {
                VisitorEffectArt::drawEffects(ctx, pose, effects, false);
                CatRenderer::drawing(profile, [&] { CatRenderer::drawWalker(ctx, pose); });
                VisitorEffectArt::drawEffects(ctx, pose, effects, true);
            });
        } else if (kind == "brawl" || kind == "tension" || kind == "settling") {
            const FightArt::BrawlStage stage{Pt{180, 170}, number(pairs, "radius", 92), fighters()};
            compare(name, pairs, swiftDir, kCellW, kCellH, [&](Canvas& ctx) {
                if (kind == "brawl") {
                    const std::string seed = value(pairs, "seed", "42");
                    const BrawlFX brawl(std::strtoull(seed.c_str(), nullptr, 10), number(pairs, "duration", 3));
                    FightArt::drawBrawl(ctx, brawl, number(pairs, "time", 0), stage);
                } else if (kind == "tension") {
                    FightArt::drawTension(ctx, number(pairs, "time", 0), Pt{110, 150}, Pt{250, 160});
                } else {
                    FightArt::drawSettling(ctx, number(pairs, "progress", 0), stage);
                }
            });
        } else {
            std::printf("FAIL visit-art/%s（未知的 kind：%s）\n", name.c_str(), kind.c_str());
            ++failures;
        }
    }
}

}  // namespace coolcat::visit_art_scenes
