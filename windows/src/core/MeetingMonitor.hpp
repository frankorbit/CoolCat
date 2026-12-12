#pragma once
// Sources/MeetingMonitor.swift 的判定逻辑：哪个 App 在用麦克风算开会、开 / 关各自防抖多久。
// 「麦克风 / 摄像头现在被谁占着」是平台的事（macOS：Core Audio 进程对象 + CoreMediaIO；
// Windows：隐私设置的 CapabilityAccessManager\ConsentStore，见 win/MeetingProbeWin.hpp），经 micProbe / cameraProbe 口子交进来。
#include <algorithm>
#include <cctype>
#include <functional>
#include <optional>
#include <string>
#include <utility>
#include <vector>
#include "Platform.hpp"

namespace coolcat {

struct MeetingState {
    /// 麦克风被某个 App 占用（开会、录音、语音输入）
    bool micActive = false;
    /// 占用麦克风的 App 友好名；系统太老无法区分来源时为 nil
    std::optional<std::string> micApp;
    /// 任意摄像头正在被使用
    bool cameraActive = false;

    static MeetingState idle() { return {}; }

    friend bool operator==(const MeetingState& a, const MeetingState& b) {
        return a.micActive == b.micActive && a.micApp == b.micApp && a.cameraActive == b.cameraActive;
    }
    friend bool operator!=(const MeetingState& a, const MeetingState& b) { return !(a == b); }
};

/// 一次轮询读到的麦克风：detectMic() 的返回值
struct MicReading {
    bool active = false;
    std::optional<std::string> app;
};

/// 零权限的"正在开会"检测器：只读取"设备是否被占用"这一状态位，不采集任何音视频。
/// 轮询 1.5s（平台定时调 poll()），开/关分别防抖。
class MeetingMonitor {
public:
    static MeetingMonitor& shared() {
        static MeetingMonitor instance;
        return instance;
    }

    /// 测试里每个剧本要一个干净的（Swift 的 init 是 private，测试那边用 sed 放开）
    MeetingMonitor() = default;

    std::function<void(const MeetingState&)> onChange;
    /// 平台口子：这一刻麦克风被谁占着（Windows：MeetingProbeWin::detectMic）
    std::function<MicReading()> micProbe;
    /// 平台口子：这一刻有没有摄像头在用
    std::function<bool()> cameraProbe;

    /// 轮询间隔（Swift：Timer 1.5s）
    static constexpr double pollInterval = 1.5;

    const MeetingState& state() const { return state_; }

    // 系统语音服务（听写、Siri）也会短暂占用麦克风，不算开会
    static const std::vector<std::string>& ignoredMicTokens() {
        static const std::vector<std::string> tokens = {"siri",      "speech",     "dictation",
                                                        "assistant", "corespeech", "com.apple.controlcenter"};
        return tokens;
    }

    static const std::vector<std::pair<std::string, std::string>>& meetingAppTokens() {
        static const std::vector<std::pair<std::string, std::string>> tokens = {
            {"zoom", "Zoom"},
            {"com.tencent.meeting", "腾讯会议"},
            {"wemeet", "腾讯会议"},
            {"teams", "Teams"},
            {"feishu", "飞书"},
            {"lark", "飞书"},
            {"dingtalk", "钉钉"},
            {"facetime", "FaceTime"},
            {"slack", "Slack"},
            {"discord", "Discord"},
            {"webex", "Webex"},
            {"xinwechat", "微信"},
            {"skype", "Skype"},
            {"chrome", "浏览器"},
            {"safari", "浏览器"},
            {"edge", "浏览器"},
            {"firefox", "浏览器"},
            {"company.thebrowser", "浏览器"},
        };
        return tokens;
    }

    /// 平台定时调：读一次口子、按防抖规则更新状态
    void poll() {
        const MicReading mic = micProbe ? micProbe() : MicReading{};
        const bool camera = cameraProbe ? cameraProbe() : false;
        poll(mediaTime(), mic, camera);
    }

    /// poll() 的判定部分（时间、读数由调用方传入，便于测试）
    void poll(double now, const MicReading& mic, bool camera) {
        if (mic.active != micCandidate_.active) micCandidate_ = {mic.active, now};
        if (camera != cameraCandidate_.active) cameraCandidate_ = {camera, now};

        MeetingState next = state_;
        // 麦克风：开 2s 才算（过滤听写），关 4s 才算（过滤会议软件切换设备时的短暂释放）
        if (micCandidate_.active != state_.micActive && now - micCandidate_.since >= (micCandidate_.active ? 2 : 4)) {
            next.micActive = micCandidate_.active;
        }
        next.micApp = next.micActive ? (mic.app ? mic.app : state_.micApp) : std::nullopt;
        if (cameraCandidate_.active != state_.cameraActive &&
            now - cameraCandidate_.since >= (cameraCandidate_.active ? 1 : 3)) {
            next.cameraActive = cameraCandidate_.active;
        }
        if (next != state_) {
            state_ = next;
            if (onChange) onChange(next);
        }
    }

    /// detectMic() 里 macOS 14.2+ 那一支：占着麦克风的进程标识（bundle ID / Windows 的 exe 路径、包名）→ 读数。
    /// 先去掉系统语音服务，剩下的有一个认得的会议 App 就报它的名字。
    /// extraIgnored / extraApps：平台额外认的（Windows 的语音服务、exe 名），排在 macOS 的表后面，不影响 macOS 的判定
    static MicReading classifyMic(const std::vector<std::string>& processIDs,
                                  const std::vector<std::string>& extraIgnored = {},
                                  const std::vector<std::pair<std::string, std::string>>& extraApps = {}) {
        std::vector<std::string> ignored = ignoredMicTokens();
        ignored.insert(ignored.end(), extraIgnored.begin(), extraIgnored.end());
        std::vector<std::pair<std::string, std::string>> apps = meetingAppTokens();
        apps.insert(apps.end(), extraApps.begin(), extraApps.end());

        std::vector<std::string> ids;
        for (const std::string& raw : processIDs) {
            const std::string id = lowercased(raw);
            const bool skip = std::any_of(ignored.begin(), ignored.end(),
                                          [&](const std::string& token) { return id.find(token) != std::string::npos; });
            if (!skip) ids.push_back(id);
        }
        if (ids.empty()) return {false, std::nullopt};
        for (const std::string& id : ids) {
            for (const auto& [token, name] : apps) {
                if (id.find(token) != std::string::npos) return {true, name};
            }
        }
        return {true, std::nullopt};
    }

private:
    struct Candidate {
        bool active = false;
        double since = 0;
    };

    MeetingState state_ = MeetingState::idle();
    Candidate micCandidate_;
    Candidate cameraCandidate_;

    /// String.lowercased()（只折叠 ASCII：bundle ID、exe 名都是英文）
    static std::string lowercased(std::string s) {
        for (char& c : s) {
            if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
        }
        return s;
    }
};

}  // namespace coolcat
