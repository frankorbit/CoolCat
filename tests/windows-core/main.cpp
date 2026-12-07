// tests/windows-core：Windows 版公共层（windows/src/core）在 Mac 上的测试。
// 画布部分：同一张图一边直接调 CoreGraphics，一边经过 C++ 画布（CGCanvas 后端）画，逐像素比，确认画布语义和 CG 一致。
// 用法：tests/windows-core/check <输出目录> [scenarios.txt Swift参考图目录 [walker-scenarios.txt [visit-scenarios.txt [visit-art-scenarios.txt]]]]（不一致时把两张图存下来对比）
#include <algorithm>
#include <cstdio>
#include <functional>
#include <string>
#include <vector>
#include <fstream>
#include <map>
#include <sstream>
#include <ImageIO/ImageIO.h>
#include "CGCanvas.hpp"
#include "../../windows/src/core/Core.hpp"

using namespace coolcat;

namespace {

constexpr int kSize = 200;
constexpr int kScale = 2;
int failures = 0;
std::string outDir = ".";

CGContextRef makeBitmap() {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, kSize * kScale, kSize * kScale, 8, 0, space,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    // 和 app 里一样的翻转坐标：y 向下，2 倍像素
    CGContextTranslateCTM(ctx, 0, kSize * kScale);
    CGContextScaleCTM(ctx, kScale, -kScale);
    return ctx;
}

void savePNG(CGContextRef ctx, const std::string& name) {
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    const std::string path = outDir + "/" + name;
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(nullptr, reinterpret_cast<const UInt8*>(path.c_str()),
                                                           static_cast<CFIndex>(path.size()), false);
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, nullptr);
    CGImageDestinationAddImage(dest, image, nullptr);
    CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CFRelease(url);
    CGImageRelease(image);
}

void savePNGCell(CGContextRef ctx, const std::string& name) { savePNG(ctx, name); }

/// 逐像素比：差超过 tolerance 的像素数
int diffPixels(CGContextRef a, CGContextRef b, int tolerance, int* maxDiff) {
    const auto* pa = static_cast<const uint8_t*>(CGBitmapContextGetData(a));
    const auto* pb = static_cast<const uint8_t*>(CGBitmapContextGetData(b));
    const size_t rowA = CGBitmapContextGetBytesPerRow(a);
    const size_t rowB = CGBitmapContextGetBytesPerRow(b);
    int count = 0;
    *maxDiff = 0;
    for (int y = 0; y < kSize * kScale; ++y) {
        for (int x = 0; x < kSize * kScale; ++x) {
            int worst = 0;
            for (int c = 0; c < 4; ++c) {
                const int d = std::abs(int(pa[y * rowA + x * 4 + c]) - int(pb[y * rowB + x * 4 + c]));
                worst = std::max(worst, d);
            }
            *maxDiff = std::max(*maxDiff, worst);
            if (worst > tolerance) ++count;
        }
    }
    return count;
}

CGColorRef genericColor(float r, float g, float b, float a) {
    static CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceGenericRGB);
    const CGFloat comps[4] = {r, g, b, a};
    return CGColorCreate(space, comps);
}

void setFill(CGContextRef ctx, float r, float g, float b, float a = 1) {
    CGColorRef c = genericColor(r, g, b, a);
    CGContextSetFillColorWithColor(ctx, c);
    CGColorRelease(c);
}

void setStroke(CGContextRef ctx, float r, float g, float b, float a = 1) {
    CGColorRef c = genericColor(r, g, b, a);
    CGContextSetStrokeColorWithColor(ctx, c);
    CGColorRelease(c);
}

CGGradientRef gradient(const std::vector<GradientStop>& stops) {
    static CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceGenericRGB);
    std::vector<CGFloat> comps;
    std::vector<CGFloat> locs;
    for (const auto& s : stops) {
        comps.insert(comps.end(), {s.color.r, s.color.g, s.color.b, s.color.a});
        locs.push_back(s.location);
    }
    return CGGradientCreateWithColorComponents(space, comps.data(), locs.data(), stops.size());
}

/// 一个场景：raw 直接调 CG，viaCanvas 用 C++ 画布画同样的东西
void scene(const std::string& name, const std::function<void(CGContextRef)>& raw,
           const std::function<void(Canvas&)>& viaCanvas, int tolerance = 2, int allowed = 0) {
    CGContextRef a = makeBitmap();
    CGContextRef b = makeBitmap();
    raw(a);
    {
        CGCanvas canvas(b);
        viaCanvas(canvas);
    }
    int maxDiff = 0;
    const int bad = diffPixels(a, b, tolerance, &maxDiff);
    const bool ok = bad <= allowed;
    std::printf("%s canvas/%s (%d px off, max diff %d)\n", ok ? "PASS" : "FAIL", name.c_str(), bad, maxDiff);
    if (!ok) {
        ++failures;
        savePNG(a, name + "-cg.png");
        savePNG(b, name + "-canvas.png");
    }
    CGContextRelease(a);
    CGContextRelease(b);
}

const Color kInk = Color::rgb255(46, 38, 32);
const Color kCoral = Color::rgb255(224, 82, 90);
const Color kMint = Color::rgb255(209, 235, 227, 0.8f);

void runCanvasScenes() {
    scene("transform-ellipse-stroke",
          [](CGContextRef c) {
              CGContextSaveGState(c);
              CGContextTranslateCTM(c, 100, 90);
              CGContextRotateCTM(c, 0.4);
              CGContextScaleCTM(c, 1.6, 0.7);
              setFill(c, kCoral.r, kCoral.g, kCoral.b);
              CGContextFillEllipseInRect(c, CGRectMake(-40, -30, 80, 60));
              // 非等比缩放下描边：线宽也被拉扁
              setStroke(c, kInk.r, kInk.g, kInk.b);
              CGContextSetLineWidth(c, 4);
              CGContextSetLineCap(c, kCGLineCapRound);
              CGContextMoveToPoint(c, -50, 40);
              CGContextAddQuadCurveToPoint(c, 0, -60, 50, 40);
              CGContextStrokePath(c);
              CGContextRestoreGState(c);
          },
          [](Canvas& c) {
              c.saveGState();
              c.translateBy(100, 90);
              c.rotate(0.4f);
              c.scaleBy(1.6f, 0.7f);
              c.setFillColor(kCoral);
              c.fillEllipse({-40, -30, 80, 60});
              c.setStrokeColor(kInk);
              c.setLineWidth(4);
              c.setLineCap(LineCap::Round);
              c.move({-50, 40});
              c.addQuadCurve({50, 40}, {0, -60});
              c.strokePath();
              c.restoreGState();
          });

    scene("path-built-then-transform-changes",
          [](CGContextRef c) {
              // CG：点在加入时就按当时的 CTM 换算；之后再改 CTM 不影响已加的部分
              CGContextSaveGState(c);
              CGContextTranslateCTM(c, 40, 40);
              CGContextMoveToPoint(c, 0, 0);
              CGContextAddLineToPoint(c, 60, 0);
              CGContextTranslateCTM(c, 50, 50);
              CGContextAddCurveToPoint(c, 20, 0, 40, 60, 0, 60);
              CGContextClosePath(c);
              setFill(c, kMint.r, kMint.g, kMint.b, kMint.a);
              CGContextFillPath(c);
              CGContextRestoreGState(c);
          },
          [](Canvas& c) {
              c.saveGState();
              c.translateBy(40, 40);
              c.move({0, 0});
              c.addLine({60, 0});
              c.translateBy(50, 50);
              c.addCurve({0, 60}, {20, 0}, {40, 60});
              c.closePath();
              c.setFillColor(kMint);
              c.fillPath();
              c.restoreGState();
          });

    scene("arcs",
          [](CGContextRef c) {
              setStroke(c, kInk.r, kInk.g, kInk.b);
              CGContextSetLineWidth(c, 3);
              CGContextMoveToPoint(c, 20, 60);
              CGContextAddArc(c, 70, 60, 30, 0.25, kPi - 0.25, 0);
              CGContextStrokePath(c);
              CGContextAddArc(c, 140, 60, 30, 0.3, 2.0, 1);
              CGContextStrokePath(c);
              CGMutablePathRef p = CGPathCreateMutable();
              CGPathMoveToPoint(p, nullptr, 30, 120);
              CGPathAddArcToPoint(p, nullptr, 170, 120, 170, 180, 18);
              CGPathAddArcToPoint(p, nullptr, 170, 180, 30, 180, 18);
              CGContextAddPath(c, p);
              CGContextStrokePath(c);
              CGPathRelease(p);
          },
          [](Canvas& c) {
              c.setStrokeColor(kInk);
              c.setLineWidth(3);
              c.move({20, 60});
              c.addArc({70, 60}, 30, 0.25f, kPi - 0.25f, false);
              c.strokePath();
              c.addArc({140, 60}, 30, 0.3f, 2.0f, true);
              c.strokePath();
              Path p;
              p.move({30, 120});
              p.arcTo({170, 120}, {170, 180}, 18);
              p.arcTo({170, 180}, {30, 180}, 18);
              c.addPath(p);
              c.strokePath();
          },
          // CG 内部切圆弧的贝塞尔段数和这边不同，只在线条边缘的抗锯齿上差一点（形状一致）
          24, 0);

    scene("clip-save-restore-alpha",
          [](CGContextRef c) {
              CGContextSaveGState(c);
              CGContextAddEllipseInRect(c, CGRectMake(30, 30, 140, 100));
              CGContextClip(c);
              setFill(c, kCoral.r, kCoral.g, kCoral.b);
              CGContextFillRect(c, CGRectMake(0, 0, 200, 80));
              CGContextSetAlpha(c, 0.5);
              setFill(c, 0.2f, 0.4f, 0.9f);
              CGContextFillRect(c, CGRectMake(0, 60, 200, 140));
              CGContextRestoreGState(c);
              setFill(c, kInk.r, kInk.g, kInk.b, 0.6f);
              CGContextFillRect(c, CGRectMake(10, 150, 180, 30));
          },
          [](Canvas& c) {
              c.saveGState();
              c.addEllipse({30, 30, 140, 100});
              c.clip();
              c.setFillColor(kCoral);
              c.fill({0, 0, 200, 80});
              c.setAlpha(0.5f);
              c.setFillColor({0.2f, 0.4f, 0.9f, 1});
              c.fill({0, 60, 200, 140});
              c.restoreGState();
              c.setFillColor(kInk.withAlpha(0.6f));
              c.fill({10, 150, 180, 30});
          });

    const std::vector<GradientStop> stops = {{0, Color::rgb255(255, 214, 102)}, {0.5f, kCoral},
                                             {1, Color::rgb255(80, 40, 120, 0.7f)}};
    scene("gradients",
          [&](CGContextRef c) {
              CGGradientRef g = gradient(stops);
              CGContextSaveGState(c);
              CGContextAddRect(c, CGRectMake(10, 10, 180, 80));
              CGContextClip(c);
              CGContextDrawLinearGradient(c, g, CGPointMake(40, 20), CGPointMake(160, 70),
                                          kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
              CGContextRestoreGState(c);
              CGContextSaveGState(c);
              CGContextTranslateCTM(c, 100, 145);
              CGContextScaleCTM(c, 1.5, 1);
              CGContextDrawRadialGradient(c, g, CGPointMake(-8, -6), 0, CGPointMake(0, 0), 45, 0);
              CGContextRestoreGState(c);
              CGGradientRelease(g);
          },
          [&](Canvas& c) {
              c.saveGState();
              c.addRect({10, 10, 180, 80});
              c.clip();
              c.drawLinearGradient(stops, {40, 20}, {160, 70}, {true, true});
              c.restoreGState();
              c.saveGState();
              c.translateBy(100, 145);
              c.scaleBy(1.5f, 1);
              c.drawRadialGradient(stops, {-8, -6}, 0, {0, 0}, 45);
              c.restoreGState();
          });

    scene("rounded-rect-evenodd-stroked-outline",
          [](CGContextRef c) {
              CGPathRef rr = CGPathCreateWithRoundedRect(CGRectMake(20, 20, 160, 70), 14, 10, nullptr);
              CGContextAddPath(c, rr);
              CGContextAddEllipseInRect(c, CGRectMake(70, 35, 60, 40));
              setFill(c, kCoral.r, kCoral.g, kCoral.b);
              CGContextEOFillPath(c);
              CGPathRelease(rr);
              CGMutablePathRef tail = CGPathCreateMutable();
              CGPathMoveToPoint(tail, nullptr, 30, 170);
              CGPathAddCurveToPoint(tail, nullptr, 70, 110, 120, 190, 170, 130);
              CGPathRef outline = CGPathCreateCopyByStrokingPath(tail, nullptr, 11, kCGLineCapRound, kCGLineJoinRound, 10);
              CGContextAddPath(c, outline);
              setFill(c, kInk.r, kInk.g, kInk.b);
              CGContextFillPath(c);
              CGPathRelease(outline);
              CGPathRelease(tail);
          },
          [](Canvas& c) {
              Path rr;
              rr.roundedRect({20, 20, 160, 70}, 14, 10);
              c.addPath(rr);
              c.addEllipse({70, 35, 60, 40});
              c.setFillColor(kCoral);
              c.fillPath(FillRule::EvenOdd);
              Path tail;
              tail.move({30, 170});
              tail.curve({70, 110}, {120, 190}, {170, 130});
              c.addPath(tail.strokedOutline({11, LineCap::Round, LineJoin::Round, 10}));
              c.setFillColor(kInk);
              c.fillPath();
          },
          // 圆角矩形的四个角：CG 内部的近似和标准四分之一圆贝塞尔有零点几像素出入，只在边缘抗锯齿上
          2, 60);

    {
        CGContextRef ctx = makeBitmap();
        CGCanvas canvas(ctx);
        const coolcat::Size size = canvas.measureText("回话 Reply", {10.5f, 0.3f});
        const bool ok = size.width > 30 && size.height > 8;
        std::printf("%s canvas/measure-text (%.1f x %.1f)\n", ok ? "PASS" : "FAIL", size.width, size.height);
        if (!ok) ++failures;
        CGContextRelease(ctx);
    }
}

// MARK: - 渲染器：和 Swift 版逐像素比

constexpr int kCellW = 360;
constexpr int kCellH = 320;

CGContextRef makeCell(int cellW = kCellW, int cellH = kCellH) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, cellW * kScale, cellH * kScale, 8, 0, space,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(ctx, 0, cellH * kScale);
    CGContextScaleCTM(ctx, kScale, -kScale);
    return ctx;
}

/// 读 Swift 画好的 PNG 到同样格式的位图里
CGContextRef loadPNG(const std::string& path, int cellW = kCellW, int cellH = kCellH) {
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(nullptr, reinterpret_cast<const UInt8*>(path.c_str()),
                                                           static_cast<CFIndex>(path.size()), false);
    CGImageSourceRef source = CGImageSourceCreateWithURL(url, nullptr);
    CFRelease(url);
    if (!source) return nullptr;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, nullptr);
    CFRelease(source);
    if (!image) return nullptr;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(nullptr, cellW * kScale, cellH * kScale, 8, 0, space,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextDrawImage(ctx, CGRectMake(0, 0, cellW * kScale, cellH * kScale), image);
    CGImageRelease(image);
    return ctx;
}

int diffCells(CGContextRef a, CGContextRef b, int tolerance, int* maxDiff, int cellW = kCellW, int cellH = kCellH) {
    const auto* pa = static_cast<const uint8_t*>(CGBitmapContextGetData(a));
    const auto* pb = static_cast<const uint8_t*>(CGBitmapContextGetData(b));
    const size_t rowA = CGBitmapContextGetBytesPerRow(a);
    const size_t rowB = CGBitmapContextGetBytesPerRow(b);
    int count = 0;
    *maxDiff = 0;
    for (int y = 0; y < cellH * kScale; ++y) {
        for (int x = 0; x < cellW * kScale; ++x) {
            int worst = 0;
            for (int c = 0; c < 4; ++c) {
                worst = std::max(worst, std::abs(int(pa[y * rowA + x * 4 + c]) - int(pb[y * rowB + x * 4 + c])));
            }
            *maxDiff = std::max(*maxDiff, worst);
            if (worst > tolerance) ++count;
        }
    }
    return count;
}

template <typename E>
std::optional<E> caseNamed(const std::string& name, const std::vector<std::pair<const char*, E>>& table) {
    for (const auto& entry : table) {
        if (name == entry.first) return entry.second;
    }
    return std::nullopt;
}

/// 按 scenarios.txt 的一行设置好设置和物理状态
bool applyScenario(const std::vector<std::pair<std::string, std::string>>& pairs, CatPhysics& physics) {
    CatSettings& settings = CatSettings::shared();
    settings.coatTheme = CatCoatTheme::classicBlack;
    settings.eyeTheme = EyeColorTheme::neonChartreuse;
    settings.keyboardTheme = KeyboardTheme::classicMilk;
    settings.accessory = CatAccessory::none;
    settings.showKeyLegends = false;
    PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
    const std::map<std::string, Spring1D CatPhysics::*> springs = {
        {"headYaw", &CatPhysics::headYaw}, {"headPitch", &CatPhysics::headPitch},
        {"headTilt", &CatPhysics::headTilt}, {"bodyTilt", &CatPhysics::bodyTilt},
        {"bodySquash", &CatPhysics::bodySquash}, {"headOffsetY", &CatPhysics::headOffsetY},
        {"bodyShiftX", &CatPhysics::bodyShiftX}, {"earFold", &CatPhysics::earFold},
        {"earTwitch", &CatPhysics::earTwitch}, {"hindFootActive", &CatPhysics::hindFootActive},
        {"headphonesOn", &CatPhysics::headphonesOn}, {"huntIntensity", &CatPhysics::huntIntensity},
        {"pupilScale", &CatPhysics::pupilScale}, {"mouthOpen", &CatPhysics::mouthOpen},
        {"nightCap", &CatPhysics::nightCap}, {"crownPop", &CatPhysics::crownPop}, {"boomMic", &CatPhysics::boomMic},
        {"mousePressLeft", &CatPhysics::mousePressLeft}, {"mousePressRight", &CatPhysics::mousePressRight},
        {"spectrumVisibility", &CatPhysics::spectrumVisibility}};
    const std::map<std::string, std::pair<Spring2D CatPhysics::*, bool>> springs2D = {
        {"eyeGazeX", {&CatPhysics::eyeGaze, true}}, {"eyeGazeY", {&CatPhysics::eyeGaze, false}},
        {"leftPawX", {&CatPhysics::leftPaw, true}}, {"leftPawY", {&CatPhysics::leftPaw, false}},
        {"rightPawX", {&CatPhysics::rightPaw, true}}, {"rightPawY", {&CatPhysics::rightPaw, false}},
        {"hindFootX", {&CatPhysics::hindFoot, true}}, {"hindFootY", {&CatPhysics::hindFoot, false}},
        {"mouseOffsetX", {&CatPhysics::mouseOffset, true}}, {"mouseOffsetY", {&CatPhysics::mouseOffset, false}}};
    const std::map<std::string, bool CatPhysics::*> flags = {{"leftPawOnMouse", &CatPhysics::leftPawOnMouse},
                                                            {"leftPawTyping", &CatPhysics::leftPawTyping},
                                                            {"rightPawTyping", &CatPhysics::rightPawTyping}};
    for (const auto& [key, value] : pairs) {
        const float number = static_cast<float>(std::atof(value.c_str()));
        if (key == "coat") {
            settings.coatTheme = caseNamed<CatCoatTheme>(value, {{"classicBlack", CatCoatTheme::classicBlack},
                                                                 {"siamese", CatCoatTheme::siamese},
                                                                 {"shorthair", CatCoatTheme::shorthair},
                                                                 {"orangeWhite", CatCoatTheme::orangeWhite}})
                                     .value_or(CatCoatTheme::classicBlack);
        } else if (key == "eye") {
            settings.eyeTheme = caseNamed<EyeColorTheme>(value, {{"neonChartreuse", EyeColorTheme::neonChartreuse},
                                                                 {"siameseBlue", EyeColorTheme::siameseBlue},
                                                                 {"warmAmber", EyeColorTheme::warmAmber},
                                                                 {"iceCyan", EyeColorTheme::iceCyan},
                                                                 {"softAmber", EyeColorTheme::softAmber},
                                                                 {"referenceHazel", EyeColorTheme::referenceHazel}})
                                    .value_or(EyeColorTheme::neonChartreuse);
        } else if (key == "keyboard") {
            settings.keyboardTheme = caseNamed<KeyboardTheme>(value, {{"classicMilk", KeyboardTheme::classicMilk},
                                                                      {"midnightHacker", KeyboardTheme::midnightHacker},
                                                                      {"retroCream", KeyboardTheme::retroCream}})
                                         .value_or(KeyboardTheme::classicMilk);
        } else if (key == "accessory") {
            settings.accessory = caseNamed<CatAccessory>(value, {{"none", CatAccessory::none},
                                                                 {"bell", CatAccessory::bell},
                                                                 {"scarf", CatAccessory::scarf},
                                                                 {"bow", CatAccessory::bow},
                                                                 {"shades", CatAccessory::shades}})
                                     .value_or(CatAccessory::none);
        } else if (key == "allow") {
            // 只影响比较的宽松程度，在 runRendererScenes 里读
        } else if (key == "power" || key == "stamina") {
            // 键盘下面的战斗力小条：写了哪个就画，另一个用默认值
            CombatBadge badge = physics.combatBadge.value_or(CombatBadge{});
            (key == "power" ? badge.power : badge.stamina) = static_cast<int>(number);
            physics.combatBadge = badge;
        } else if (key == "legends") {
            settings.showKeyLegends = value == "1";
        } else if (key == "pet") {
            std::optional<PetSpec> pet = PetLibrary::shared().pet(value);
            if (!pet) return false;
            PetLibrary::shared().select(pet);
        } else if (auto it = springs.find(key); it != springs.end()) {
            (physics.*(it->second)).value = number;
        } else if (auto it2 = springs2D.find(key); it2 != springs2D.end()) {
            Spring2D& spring = physics.*(it2->second.first);
            (it2->second.second ? spring.x : spring.y).value = number;
        } else if (auto it3 = flags.find(key); it3 != flags.end()) {
            physics.*(it3->second) = value == "1";
        } else if (key == "time") {
            physics.time = number;
        } else if (key == "tailPhase") {
            physics.tailPhase = number;
        } else if (key == "petHeadIntensity") {
            physics.petHeadIntensity = number;
        } else if (key == "petBodyIntensity") {
            physics.petBodyIntensity = number;
        } else if (key == "sleepiness") {
            physics.sleepiness = number;
        } else {
            std::printf("未知的 key：%s\n", key.c_str());
            return false;
        }
    }
    return true;
}

/// 每个场景：C++ 渲染器画一遍，和 swiftDir 里同名的 PNG 比
void runRendererScenes(const std::string& scenariosPath, const std::string& swiftDir) {
    CatSettings::shared().persistChanges = false;
    bootstrapCore();
    std::ifstream in(scenariosPath);
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream words(line);
        std::string name;
        words >> name;
        std::vector<std::pair<std::string, std::string>> pairs;
        std::string word;
        while (words >> word) {
            const size_t eq = word.find('=');
            if (eq != std::string::npos) pairs.emplace_back(word.substr(0, eq), word.substr(eq + 1));
        }
        CatPhysics physics;
        if (!applyScenario(pairs, physics)) {
            std::printf("FAIL render/%s（场景设不上）\n", name.c_str());
            ++failures;
            continue;
        }
        CGContextRef mine = makeCell();
        {
            CGCanvas canvas(mine);
            CatRenderer::draw(canvas, physics, false);
        }
        CGContextRef swift = loadPNG(swiftDir + "/" + name + ".png");
        if (!swift) {
            std::printf("FAIL render/%s（没有 Swift 参考图）\n", name.c_str());
            ++failures;
            CGContextRelease(mine);
            continue;
        }
        int maxDiff = 0;
        // 容差：抗锯齿和字形栅格化的细小差别（每通道 24/255 以内不算）；超出的像素占比要很小
        const int bad = diffCells(mine, swift, 24, &maxDiff);
        int allowed = kCellW * kCellH * kScale * kScale / 2000;  // 0.05%
        for (const auto& [key, value] : pairs) {
            if (key == "allow") allowed = std::atoi(value.c_str());
        }
        const bool ok = bad <= allowed;
        std::printf("%s render/%s (%d px off, max diff %d)\n", ok ? "PASS" : "FAIL", name.c_str(), bad, maxDiff);
        if (!ok) {
            ++failures;
            savePNGCell(mine, name + "-cpp.png");
        }
        CGContextRelease(mine);
        CGContextRelease(swift);
    }
}

// MARK: - 满屏溜达的侧身小猫：CatRenderer::drawWalker 和 Swift 版逐像素比

/// 侧身小猫的画布（CatRenderer.walkerCanvas）
constexpr int kWalkerW = static_cast<int>(CatRenderer::walkerCanvas.width);
constexpr int kWalkerH = static_cast<int>(CatRenderer::walkerCanvas.height);

/// 按 walker-scenarios.txt 的一行设置好设置和 WalkerPose
bool applyWalkerScenario(const std::vector<std::pair<std::string, std::string>>& pairs,
                         CatRenderer::WalkerPose& pose) {
    CatSettings& settings = CatSettings::shared();
    settings.coatTheme = CatCoatTheme::classicBlack;
    settings.eyeTheme = EyeColorTheme::neonChartreuse;
    settings.accessory = CatAccessory::none;
    PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
    const std::map<std::string, RoamPose> poses = {
        {"stand", RoamPose::stand},       {"walk", RoamPose::walk},       {"run", RoamPose::run},
        {"crouch", RoamPose::crouch},     {"air", RoamPose::air},         {"land", RoamPose::land},
        {"sit", RoamPose::sit},           {"peek", RoamPose::peek},       {"stalk", RoamPose::stalk},
        {"wiggle", RoamPose::wiggle},     {"climb", RoamPose::climb},     {"sign", RoamPose::sign},
        {"curl", RoamPose::curl},         {"pawShake", RoamPose::pawShake}, {"bodyShake", RoamPose::bodyShake},
        {"knockTap", RoamPose::knockTap}, {"kick", RoamPose::kick}};
    const std::map<std::string, RoamEdge> edges = {
        {"left", RoamEdge::left}, {"right", RoamEdge::right}, {"bottom", RoamEdge::bottom}};
    const std::map<std::string, Trinket> trinkets = {
        {"pen", Trinket::pen},         {"eraser", Trinket::eraser},   {"bottleCap", Trinket::bottleCap},
        {"paperBall", Trinket::paperBall}, {"hairTie", Trinket::hairTie}, {"letter", Trinket::letter}};
    using Pose = CatRenderer::WalkerPose;
    const std::map<std::string, float Pose::*> numbers = {
        {"phase", &Pose::phase},       {"facing", &Pose::facing},   {"air", &Pose::air},
        {"time", &Pose::time},         {"peekReveal", &Pose::peekReveal}, {"sink", &Pose::sink},
        {"curl", &Pose::curl},         {"shake", &Pose::shake},     {"pawSnow", &Pose::pawSnow},
        {"tap", &Pose::tap},           {"kickTime", &Pose::kickTime}, {"kickAngle", &Pose::kickAngle},
        {"petting", &Pose::petting}};
    const std::map<std::string, std::optional<float> Pose::*> optionals = {
        {"runBlend", &Pose::runBlend},   {"moveBlend", &Pose::moveBlend}, {"crouchProgress", &Pose::crouchProgress},
        {"landProgress", &Pose::landProgress}, {"turnScale", &Pose::turnScale}, {"focusLeft", &Pose::focusLeft},
        {"feedAge", &Pose::feedAge},     {"musicBeat", &Pose::musicBeat}};
    const std::map<std::string, bool Pose::*> flags = {
        {"blink", &Pose::blink},       {"asleep", &Pose::asleep},     {"hunting", &Pose::hunting},
        {"santaHat", &Pose::santaHat}, {"skidding", &Pose::skidding}, {"musicNotes", &Pose::musicNotes},
        {"headphones", &Pose::headphones}};
    auto split = [](const std::string& text, char separator) {
        std::vector<std::string> parts;
        std::string part;
        std::istringstream stream(text);
        while (std::getline(stream, part, separator)) parts.push_back(part);
        return parts;
    };
    for (const auto& [key, value] : pairs) {
        const float number = static_cast<float>(std::atof(value.c_str()));
        if (key == "coat") {
            settings.coatTheme = caseNamed<CatCoatTheme>(value, {{"classicBlack", CatCoatTheme::classicBlack},
                                                                 {"siamese", CatCoatTheme::siamese},
                                                                 {"shorthair", CatCoatTheme::shorthair},
                                                                 {"orangeWhite", CatCoatTheme::orangeWhite}})
                                     .value_or(CatCoatTheme::classicBlack);
        } else if (key == "eye") {
            settings.eyeTheme = caseNamed<EyeColorTheme>(value, {{"neonChartreuse", EyeColorTheme::neonChartreuse},
                                                                 {"siameseBlue", EyeColorTheme::siameseBlue},
                                                                 {"warmAmber", EyeColorTheme::warmAmber},
                                                                 {"iceCyan", EyeColorTheme::iceCyan},
                                                                 {"softAmber", EyeColorTheme::softAmber},
                                                                 {"referenceHazel", EyeColorTheme::referenceHazel}})
                                    .value_or(EyeColorTheme::neonChartreuse);
        } else if (key == "accessory") {
            settings.accessory = caseNamed<CatAccessory>(value, {{"none", CatAccessory::none},
                                                                 {"bell", CatAccessory::bell},
                                                                 {"scarf", CatAccessory::scarf},
                                                                 {"bow", CatAccessory::bow},
                                                                 {"shades", CatAccessory::shades}})
                                     .value_or(CatAccessory::none);
        } else if (key == "allow") {
            // 只影响比较的宽松程度，在 runWalkerScenes 里读
        } else if (key == "pet") {
            std::optional<PetSpec> pet = PetLibrary::shared().pet(value);
            if (!pet) return false;
            PetLibrary::shared().select(pet);
        } else if (key == "pose") {
            auto it = poses.find(value);
            if (it == poses.end()) return false;
            pose.pose = it->second;
        } else if (key == "peekEdge") {
            auto it = edges.find(value);
            if (it == edges.end()) return false;
            pose.peekEdge = it->second;
        } else if (key == "trinket") {
            auto it = trinkets.find(value);
            if (it == trinkets.end()) return false;
            pose.trinket = it->second;
        } else if (key == "injuries") {
            for (const std::string& raw : split(value, ',')) {
                if (std::optional<FightInjury> injury = FightInjuryFromRaw(raw)) pose.injuries.insert(*injury);
            }
        } else if (key == "sign") {
            for (std::string line : split(value, '|')) {
                std::replace(line.begin(), line.end(), '_', ' ');
                pose.signLines.push_back(line);
            }
        } else if (auto it = numbers.find(key); it != numbers.end()) {
            pose.*(it->second) = number;
        } else if (auto it2 = optionals.find(key); it2 != optionals.end()) {
            pose.*(it2->second) = number;
        } else if (auto it3 = flags.find(key); it3 != flags.end()) {
            pose.*(it3->second) = value == "1";
        } else {
            std::printf("未知的 key：%s\n", key.c_str());
            return false;
        }
    }
    return true;
}

/// 每个场景：C++ 的 drawWalker 画一遍，和 swiftDir/walker 里同名的 PNG 比（容差同桌面猫）
void runWalkerScenes(const std::string& scenariosPath, const std::string& swiftDir) {
    std::ifstream in(scenariosPath);
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream words(line);
        std::string name;
        words >> name;
        std::vector<std::pair<std::string, std::string>> pairs;
        std::string word;
        while (words >> word) {
            const size_t eq = word.find('=');
            if (eq != std::string::npos) pairs.emplace_back(word.substr(0, eq), word.substr(eq + 1));
        }
        CatRenderer::WalkerPose pose;
        if (!applyWalkerScenario(pairs, pose)) {
            std::printf("FAIL walker/%s（场景设不上）\n", name.c_str());
            ++failures;
            continue;
        }
        CGContextRef mine = makeCell(kWalkerW, kWalkerH);
        {
            CGCanvas canvas(mine);
            CatRenderer::drawWalker(canvas, pose);
        }
        CGContextRef swift = loadPNG(swiftDir + "/walker/" + name + ".png", kWalkerW, kWalkerH);
        if (!swift) {
            std::printf("FAIL walker/%s（没有 Swift 参考图）\n", name.c_str());
            ++failures;
            CGContextRelease(mine);
            continue;
        }
        int maxDiff = 0;
        const int bad = diffCells(mine, swift, 24, &maxDiff, kWalkerW, kWalkerH);
        int allowed = kWalkerW * kWalkerH * kScale * kScale / 2000;  // 0.05%
        for (const auto& [key, value] : pairs) {
            if (key == "allow") allowed = std::atoi(value.c_str());
        }
        const bool ok = bad <= allowed;
        std::printf("%s walker/%s (%d px off, max diff %d)\n", ok ? "PASS" : "FAIL", name.c_str(), bad, maxDiff);
        if (!ok) {
            ++failures;
            savePNGCell(mine, "walker-" + name + "-cpp.png");
            savePNGCell(swift, "walker-" + name + "-swift.png");
        }
        CGContextRelease(mine);
        CGContextRelease(swift);
    }
}

}  // namespace

// 串门带话的三种窗口（第五个参数 visit-scenarios.txt，Swift 参考图在 Swift参考图目录/visit 里）
#include "VisitScenes.hpp"
// 小本本、客人猫的互动特效、打架烟尘（第六个参数 visit-art-scenarios.txt，Swift 参考图在 Swift参考图目录/visit-art 里）
#include "VisitArtScenes.hpp"

int main(int argc, char** argv) {
    if (argc > 1) outDir = argv[1];
    runCanvasScenes();
    if (argc > 3) runRendererScenes(argv[2], argv[3]);
    if (argc > 4) runWalkerScenes(argv[4], argv[3]);
    if (argc > 5) visit_scenes::runVisitScenes(argv[5], argv[3]);
    if (argc > 6) visit_art_scenes::runVisitArtScenes(argv[6], argv[3]);
    std::printf(failures == 0 ? "ALL PASS\n" : "%d FAILED\n", failures);
    return failures == 0 ? 0 : 1;
}
