#pragma once
// Embedded PNGs use the same Unicode-scalar filenames as the macOS bundle.
// Keep streams alive as long as GDI+ needs them and release everything before shutdown.
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <shlwapi.h>
#include <algorithm>
#include <cmath>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

namespace coolcat::paper {
struct Asset {
    IStream* stream = nullptr;
    std::unique_ptr<Gdiplus::Bitmap> image;
    ~Asset() {
        image.reset();
        if (stream) stream->Release();
    }
};
inline std::unordered_map<unsigned, Asset>& cache() {
    static std::unordered_map<unsigned, Asset> data;
    return data;
}
inline Gdiplus::Bitmap* find(unsigned code) {
    if (!((code >= 0x110000 && code <= 0x110005) || (code >= 0x2300 && code <= 0x2bff) || (code >= 0x1f000 && code <= 0x1faff))) return nullptr;
    auto inserted = cache().try_emplace(code);
    auto& asset = inserted.first->second;
    if (inserted.second) {
        wchar_t name[24]{};
        swprintf(name, 24, L"PAPER%X", code);
        HRSRC res = FindResourceW(nullptr, name, MAKEINTRESOURCEW(10));
        if (!res) return nullptr;
        const auto* data = static_cast<const BYTE*>(LockResource(LoadResource(nullptr, res)));
        if (!data) return nullptr;
        asset.stream = SHCreateMemStream(data, SizeofResource(nullptr, res));
        if (!asset.stream) return nullptr;
        asset.image.reset(Gdiplus::Bitmap::FromStream(asset.stream));
        if (asset.image && asset.image->GetLastStatus() != Gdiplus::Ok) asset.image.reset();
    }
    return asset.image.get();
}

struct Mark {
    size_t start;
    size_t count;
    Gdiplus::Bitmap* image;
};
inline Mark next(const std::wstring& text, size_t from = 0) {
    for (size_t i = from; i < text.size(); ++i) {
        const size_t start = i;
        unsigned code = text[i];
        if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.size() &&
            text[i+1] >= 0xdc00 && text[i+1] <= 0xdfff) {
            code = 0x10000 + (code - 0xd800) * 1024 + (text[++i] - 0xdc00);
        }
        if (code == 0x2764) code = 0x2665;
        if (code == 0x22c6) code = 0x2726;
        if (code == 0x273d) code = 0x273b;
        if (code == 0x1f62e && text.compare(i+1, 3, L"\u200d\U0001f4a8") == 0) {
            code = 0x1faff; // compound sigh icon
            i += 3;
        }
        if (auto* image = find(code)) {
            if (i+1 < text.size() && text[i+1] == 0xfe0f) ++i;
            return {start, i+1-start, image};
        }
    }
    return {text.size(), 0, nullptr};
}

inline void paint(Gdiplus::Graphics& g, Gdiplus::Bitmap* image, float x, float y, float size, float alpha = 1) {
    const float w = static_cast<float>(image->GetWidth()), h = static_cast<float>(image->GetHeight());
    const float k = size / std::max(w, h);
    const Gdiplus::RectF dst(x + (size-w*k)/2, y + (size-h*k)/2, w*k, h*k);
    Gdiplus::ColorMatrix matrix{};
    for (int i = 0; i < 5; ++i) matrix.m[i][i] = i == 3 ? alpha : 1.0f;
    Gdiplus::ImageAttributes attributes;
    attributes.SetColorMatrix(&matrix);
    g.DrawImage(image, dst, 0.f, 0.f, w, h, Gdiplus::UnitPixel, &attributes);
}

// Draw a control's label at its existing location. The full-width blank reserves space for each icon.
inline void drawLabel(HDC dc, const std::wstring& source, RECT r, UINT format) {
    std::wstring text = source;
    std::vector<Mark> icons;
    for (auto mark = next(text); mark.image; mark = next(text, mark.start+1)) {
        text.replace(mark.start, mark.count, 1, L'\u3000');
        icons.push_back(mark);
    }
    DrawTextW(dc, text.c_str(), static_cast<int>(text.size()), &r, format | DT_NOPREFIX);
    if (icons.empty()) return;
    SIZE bounds{};
    GetTextExtentPoint32W(dc, text.c_str(), static_cast<int>(text.size()), &bounds);
    LONG x = r.left, y = r.top;
    if (format & DT_CENTER) x += (r.right-r.left-bounds.cx)/2;
    if (format & DT_RIGHT) x = r.right-bounds.cx;
    if (format & DT_VCENTER) y += (r.bottom-r.top-bounds.cy)/2;
    SIZE cell{};
    GetTextExtentPoint32W(dc, L"\u3000", 1, &cell);
    for (const auto& mark : icons) {
        SIZE prefix{};
        const auto nl = text.rfind(L'\n', mark.start);
        const size_t start = nl == std::wstring::npos ? 0 : nl+1;
        if (mark.start > start) GetTextExtentPoint32W(dc, text.data()+start, static_cast<int>(mark.start-start), &prefix);
        LONG top = y + static_cast<LONG>(std::count(text.begin(), text.begin()+start, L'\n')) * cell.cy;
        if (x+prefix.cx+cell.cx > r.right || top >= r.bottom) continue;
        Gdiplus::Graphics g(dc);
        paint(g, mark.image, static_cast<float>(x+prefix.cx), top+(cell.cy-cell.cx)*0.5f, static_cast<float>(cell.cx));
    }
}

struct MenuImages {
    std::vector<HBITMAP> bitmaps;
    ~MenuImages() { for (auto h : bitmaps) DeleteObject(h); }
    void attach(HMENU menu) {
        const int side = std::max(16, GetSystemMetrics(SM_CYMENUCHECK));
        const int count = GetMenuItemCount(menu);
        for (int i = 0; i < count; ++i) {
            if (HMENU sub = GetSubMenu(menu, i)) attach(sub);
            const int len = GetMenuStringW(menu, i, nullptr, 0, MF_BYPOSITION);
            if (len < 1) continue;
            std::wstring text(len+1, 0);
            const int read = GetMenuStringW(menu, i, text.data(), len+1, MF_BYPOSITION);
            if (read != len) continue;
            text.resize(len);
            const auto mark = next(text);
            if (!mark.image || text.find_first_not_of(L" \u3000") != mark.start) continue;
            Gdiplus::Bitmap small(side, side, PixelFormat32bppPARGB);
            {
                Gdiplus::Graphics g(&small);
                g.Clear(Gdiplus::Color(0, 0, 0, 0));
                paint(g, mark.image, 0, 0, static_cast<float>(side));
            }
            HBITMAP h = nullptr;
            if (small.GetHBITMAP(Gdiplus::Color(0, 0, 0, 0), &h) != Gdiplus::Ok || !h) continue;
            bitmaps.push_back(h);
            text.erase(0, mark.start+mark.count);
            text.erase(0, text.find_first_not_of(L" "));
            MENUITEMINFOW mi{};
            mi.cbSize = sizeof(mi);
            mi.fMask = MIIM_STRING | MIIM_BITMAP;
            mi.dwTypeData = text.data();
            mi.hbmpItem = h;
            SetMenuItemInfoW(menu, i, TRUE, &mi);
        }
    }
};
}  // namespace coolcat::paper
