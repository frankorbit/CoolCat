#pragma once
// MeetingMonitor 的 Windows 探针：谁在用麦克风 / 摄像头。
//
// 读「隐私设置」记的账：HKCU（和 HKLM）下
//   Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore 里的 microphone / webcam：
//     <包名>                     商店 / 打包的 App（MSTeams_8wekyb3d8bbwe……）
//     NonPackaged\<exe 路径>     普通桌面程序，路径里的 \ 写成 #（C:#Program Files#Zoom#bin#Zoom.exe）
// 每个子键有 LastUsedTimeStart / LastUsedTimeStop（FILETIME）：Stop == 0 且 Start != 0 就是「现在正在用」。
// 和 macOS 一样零权限：不打开设备、不采集任何音视频，也不会让任务栏的麦克风图标亮起来（Windows 10 1903+ 才记这本账）。
//
// 判定照搬 macOS：系统语音服务不算；认得的会议 App 报名字（MeetingMonitor::classifyMic），
// 桌面程序只拿 exe 文件名去比（整条路径里有用户名，"clarke" 里也有 "lark"）；Windows 额外认的 exe 名 / 语音服务见下面两张表。
// 摄像头：任意一个 App 在用就算。
#include <winsock2.h>
#include <windows.h>
#include <string>
#include <utility>
#include <vector>
#include "../core/MeetingMonitor.hpp"

namespace coolcat {

struct MeetingProbeWin {
    /// Windows 上额外不算开会的（语音输入 Win+H、语音访问、搜索框的语音）
    static const std::vector<std::string>& windowsIgnoredMicTokens() {
        static const std::vector<std::string> tokens = {"cortana", "voiceaccess", "searchhost", "searchapp",
                                                        "textinputhost"};
        return tokens;
    }

    /// Windows 上额外认得的会议 App（exe 名 / 包名），排在 macOS 的表后面
    static const std::vector<std::pair<std::string, std::string>>& windowsMeetingAppTokens() {
        static const std::vector<std::pair<std::string, std::string>> tokens = {
            {"wemeetapp", "腾讯会议"},       {"weixin", "微信"},         {"wechat", "微信"},
            {"ciscocollabhost", "Webex"},  {"atmgr", "Webex"},
            {"brave", "浏览器"},             {"opera", "浏览器"},         {"vivaldi", "浏览器"},
            {"thebrowsercompany", "浏览器"},
        };
        return tokens;
    }

    /// 装到 MeetingMonitor 上；平台再每 1.5 秒（SetTimer 1500ms）调一次 MeetingMonitor::shared().poll()
    static void install(MeetingMonitor& monitor = MeetingMonitor::shared()) {
        monitor.micProbe = [] { return detectMic(); };
        monitor.cameraProbe = [] { return !inUse(L"webcam").empty(); };
    }

    static MicReading detectMic() {
        return MeetingMonitor::classifyMic(inUse(L"microphone"), windowsIgnoredMicTokens(), windowsMeetingAppTokens());
    }

    /// 这项能力（microphone / webcam）现在被谁占着：包名，或者桌面程序的 exe 文件名
    static std::vector<std::string> inUse(const wchar_t* capability) {
        std::vector<std::string> ids;
        const std::wstring base =
            std::wstring(L"Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\") +
            capability;
        for (HKEY root : {HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE}) {
            HKEY store = nullptr;
            if (RegOpenKeyExW(root, base.c_str(), 0, KEY_READ, &store) != ERROR_SUCCESS) continue;
            for (const std::wstring& name : subkeys(store)) {
                if (name == L"NonPackaged") {
                    HKEY nonPackaged = nullptr;
                    if (RegOpenKeyExW(store, name.c_str(), 0, KEY_READ, &nonPackaged) != ERROR_SUCCESS) continue;
                    for (const std::wstring& exe : subkeys(nonPackaged)) {
                        if (isActive(nonPackaged, exe)) ids.push_back(narrow(exeName(exe)));
                    }
                    RegCloseKey(nonPackaged);
                } else if (isActive(store, name)) {
                    ids.push_back(narrow(name));
                }
            }
            RegCloseKey(store);
        }
        return ids;
    }

private:
    static std::vector<std::wstring> subkeys(HKEY key) {
        std::vector<std::wstring> names;
        for (DWORD index = 0;; ++index) {
            wchar_t name[512];
            DWORD length = 512;
            const LONG status = RegEnumKeyExW(key, index, name, &length, nullptr, nullptr, nullptr, nullptr);
            if (status == ERROR_NO_MORE_ITEMS) break;
            if (status != ERROR_SUCCESS) continue;
            names.emplace_back(name, length);
        }
        return names;
    }

    /// LastUsedTimeStop == 0 且 LastUsedTimeStart != 0：正在用
    static bool isActive(HKEY parent, const std::wstring& name) {
        ULONGLONG start = 0;
        ULONGLONG stop = 0;
        DWORD size = sizeof(start);
        if (RegGetValueW(parent, name.c_str(), L"LastUsedTimeStart", RRF_RT_REG_QWORD, nullptr, &start, &size) !=
            ERROR_SUCCESS) {
            return false;
        }
        size = sizeof(stop);
        if (RegGetValueW(parent, name.c_str(), L"LastUsedTimeStop", RRF_RT_REG_QWORD, nullptr, &stop, &size) !=
            ERROR_SUCCESS) {
            return false;
        }
        return start != 0 && stop == 0;
    }

    /// "C:#Program Files#Zoom#bin#Zoom.exe" → "Zoom.exe"
    static std::wstring exeName(const std::wstring& key) {
        const size_t hash = key.find_last_of(L"#\\/");
        return hash == std::wstring::npos ? key : key.substr(hash + 1);
    }

    static std::string narrow(const std::wstring& s) {
        if (s.empty()) return "";
        const int n = WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0, nullptr, nullptr);
        std::string out(static_cast<size_t>(n > 0 ? n : 0), '\0');
        if (n > 0) WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &out[0], n, nullptr, nullptr);
        return out;
    }
};

}  // namespace coolcat
