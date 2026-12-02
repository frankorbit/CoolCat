#pragma once
// RoamWindow.swift 里的 RoamScanReport + RoamSurfaceScanner：扫描屏幕上能站的窗口上沿、能爬的窗框。
// 「拿到窗口列表」是平台的事（macOS 用 CGWindowList，Windows 用 EnumWindows + DWM），这里只管拿到列表之后怎么算，
// 和 Swift 版一行对一行。坐标全用 macOS 的约定：主屏左下角为原点、y 向上。
#include <string>
#include <unordered_map>
#include <vector>
#include "CatRoam.hpp"

namespace coolcat {

/// 一扇窗口：屏幕坐标，列表里越靠前越在上层（和 CGWindowListCopyWindowInfo 的顺序一样）
struct RoamWindowInfo {
    int id = 0;
    Rect rect;
};

/// 一块屏幕：整块和去掉菜单栏 / 任务栏后的可用区域
struct RoamScreen {
    Rect frame;
    Rect visibleFrame;

    friend bool operator==(const RoamScreen& a, const RoamScreen& b) {
        return a.frame.x == b.frame.x && a.frame.y == b.frame.y && a.frame.width == b.frame.width &&
               a.frame.height == b.frame.height;
    }
    friend bool operator!=(const RoamScreen& a, const RoamScreen& b) { return !(a == b); }
};

/// 一次扫描的结果：能站的窗口上沿，以及其余窗口为什么站不了（设置里显示、预览按钮提示用）
struct RoamScanReport {
    std::vector<RoamSurface> surfaces;
    /// 能爬上去的窗框侧边（窗口顶太高跳不上去时用）
    std::vector<RoamWall> walls;
    /// 窗口顶上方空间不够站一只猫
    int noRoom = 0;
    /// 窗口上沿被前面的窗口挡住了
    int occluded = 0;
    /// 窗口太窄
    int tooNarrow = 0;
    /// 窗口顶上方至少要留出多少点
    float neededRoom = 0;
    /// 这次看到的所有窗口的位置（窗口号 → 屏幕坐标）：积雪用来判断窗口挪没挪、关没关
    std::unordered_map<int, Rect> frames;

    std::string summary() const {
        if (!surfaces.empty()) {
            std::string text = "现在有 " + std::to_string(surfaces.size()) + " 处能跳";
            if (!walls.empty()) {
                text += "，" + std::to_string(walls.size()) + " 条窗框能爬（太高跳不上去时爬上去）";
            }
            return text;
        }
        std::vector<std::string> reasons;
        if (noRoom > 0) {
            reasons.push_back(std::to_string(noRoom) + " 个窗口顶上空间不够（要留出约 " +
                              std::to_string(static_cast<int>(neededRoom)) + " 点）");
        }
        if (occluded > 0) reasons.push_back(std::to_string(occluded) + " 个被前面的窗口挡住");
        if (tooNarrow > 0) reasons.push_back(std::to_string(tooNarrow) + " 个太窄");
        if (reasons.empty()) return "这块屏幕上没有窗口";
        std::string text = "现在没有能跳的窗口：";
        for (size_t i = 0; i < reasons.size(); ++i) text += (i ? "，" : "") + reasons[i];
        return text;
    }
};

/// 扫描屏幕上能站的窗口上沿。只读窗口位置，不读内容。
struct RoamSurfaceScanner {
    /// 侧边被前面的窗口挡住了三成以上：不爬（看起来像爬在别的窗口上）
    static bool sideCovered(float x, float bottom, float top, const std::vector<Rect>& fronts) {
        float covered = 0;
        for (const Rect& r : fronts) {
            if (!(r.minX() - 2 <= x && r.maxX() + 2 >= x)) continue;
            covered += std::max(0.0f, std::min(top, r.maxY()) - std::max(bottom, r.minY()));
        }
        return covered > (top - bottom) * 0.3f;
    }

    /// - windows: 别的程序的普通窗口（不含小猫自己的），越靠前越在上层
    /// - catHeight: 小猫站着的高度（屏幕点）：上沿离屏幕最上沿至少得有它的八成
    /// - minWidth: 太窄的不站
    static RoamScanReport scan(const std::vector<RoamWindowInfo>& windows, const RoamScreen& screen, float catHeight,
                               float minWidth) {
        RoamScanReport report;
        report.neededRoom = catHeight * 0.8f;
        const Rect& visible = screen.visibleFrame;
        // 脚下那条边被前面的窗口盖住才算站不了；前面窗口只挡住上方空间时，小猫画在最上层，看起来就是站在它前面
        const float footZone = catHeight * 0.08f;
        std::vector<RoamWindowInfo> rects;
        for (const RoamWindowInfo& info : windows) {
            if (info.rect.width < 40 || info.rect.height < 40) continue;
            rects.push_back(info);
            report.frames[info.id] = info.rect;
        }
        for (size_t index = 0; index < rects.size(); ++index) {
            const RoamWindowInfo& item = rects[index];
            const float top = item.rect.maxY();
            // 只统计上沿在这块屏幕里的窗口
            if (!(item.rect.maxX() > visible.minX() && item.rect.minX() < visible.maxX() &&
                  top > visible.minY() + 60 && top <= screen.frame.maxY())) {
                continue;
            }
            if (item.rect.width < minWidth) {
                report.tooNarrow += 1;
                continue;
            }
            if (!(top < visible.maxY() - 8 && top + catHeight * 0.8f < screen.frame.maxY())) {
                report.noRoom += 1;
                continue;
            }
            std::vector<std::pair<float, float>> segments = {
                {std::max(item.rect.minX(), visible.minX()), std::min(item.rect.maxX(), visible.maxX())}};
            // 被前面的窗口盖住的那段去掉
            for (size_t f = 0; f < index; ++f) {
                const Rect& r = rects[f].rect;
                if (!(r.minY() < top + footZone && r.maxY() > top - 2)) continue;
                std::vector<std::pair<float, float>> next;
                for (const auto& seg : segments) {
                    if (r.maxX() <= seg.first || r.minX() >= seg.second) {
                        next.push_back(seg);
                        continue;
                    }
                    if (r.minX() > seg.first) next.push_back({seg.first, r.minX()});
                    if (r.maxX() < seg.second) next.push_back({r.maxX(), seg.second});
                }
                segments = next;
            }
            std::vector<std::pair<size_t, std::pair<float, float>>> usable;
            for (size_t i = 0; i < segments.size(); ++i) {
                if (segments[i].second - segments[i].first >= minWidth) usable.push_back({i, segments[i]});
            }
            if (usable.empty()) report.occluded += 1;
            std::vector<Rect> fronts;
            for (size_t f = 0; f < index; ++f) fronts.push_back(rects[f].rect);
            for (const auto& [i, seg] : usable) {
                RoamSurface surface;
                surface.id = item.id * 8 + static_cast<int>(i) + 1;
                surface.minX = seg.first;
                surface.maxX = seg.second;
                surface.y = top;
                report.surfaces.push_back(surface);
                // 这段上沿正好到窗口的左/右角，而且那条侧边没被前面的窗口挡住：可以顺着侧边爬上来
                const float bottom = std::max(item.rect.minY(), visible.minY());
                const std::pair<float, bool> sides[2] = {{item.rect.minX(), true}, {item.rect.maxX(), false}};
                for (const auto& [x, windowOnRight] : sides) {
                    const bool atCorner =
                        windowOnRight ? std::fabs(seg.first - x) < 2 : std::fabs(seg.second - x) < 2;
                    if (!(atCorner && x > visible.minX() + 30 && x < visible.maxX() - 30 && top - bottom > 60 &&
                          !sideCovered(x, bottom, top, fronts))) {
                        continue;
                    }
                    RoamWall wall;
                    wall.x = x;
                    wall.windowOnRight = windowOnRight;
                    wall.minY = bottom;
                    wall.top = top;
                    wall.surfaceID = surface.id;
                    report.walls.push_back(wall);
                }
            }
        }
        return report;
    }
};

}  // namespace coolcat
