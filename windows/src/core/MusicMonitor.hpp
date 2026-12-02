#pragma once
// 从 Sources/MusicMonitor.swift 翻译：AudioActivity、NowPlayingTrack、MusicMonitor 的判定逻辑（谁算音乐播放器、
// 出声/安静的防抖、通知过期、切歌去重）。AudioProcessProbe（Core Audio 查询）是平台代码，抽象成 AudioOutputProbe。
//
// 和 Swift 的差别：
// - 定时器、DistributedNotification、NSWorkspace 退出通知都在平台层：Windows 由 win/MusicWin.hpp 每秒调 poll()，
//   把 SMTC（GlobalSystemMediaTransportControlsSessionManager）的会话交给 updatePlayerSessions()，
//   它把会话的变化翻成 handlePlayerNotification / handleAppTerminated，后面的判定和 Swift 一行对一行。
// - 播放器"通知"的键：macOS 是 bundle ID 前缀（"com.spotify.client"），用 hasPrefix 和出声进程比；
//   Windows 上 SMTC 的 AppUserModelId（"SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify"）和出声进程的 exe 名（"spotify.exe"）
//   对不上前缀，所以键改成命中的 musicAppTokens 的 token（"spotify"），比较改成"包含"。见 notificationKey()。
// - musicAppTokens 在 macOS 列表之后追加了 Windows 上的 exe / 包名（cloudmusic、kwmusic、applemusic、itunes、zunemusic……），
//   名字（AudioActivity.app）沿用 macOS 的中文名。浏览器（YouTube、B 站）和 macOS 一样算 otherAudio。
// - 时间从参数传入（默认 mediaTime()），方便测试拨钟。
#include <algorithm>
#include <cctype>
#include <functional>
#include <map>
#include <optional>
#include <string>
#include <vector>
#include "Platform.hpp"

namespace coolcat {

/// 当前"谁在出声"的判定结果。
struct AudioActivity {
    enum class Kind {
        silent,
        /// 已知音乐播放器在出声（Music / Spotify / 网易云 / QQ 音乐 ...）
        music,
        /// 其他 App 在出声（浏览器视频、游戏、会议等），或系统太老无法区分来源
        otherAudio,
    };
    Kind kind = Kind::silent;
    /// music 的播放器名字
    std::string app;

    static AudioActivity silent() { return AudioActivity{Kind::silent, {}}; }
    static AudioActivity music(std::string app) { return AudioActivity{Kind::music, std::move(app)}; }
    static AudioActivity otherAudio() { return AudioActivity{Kind::otherAudio, {}}; }

    bool isMusic() const { return kind == Kind::music; }
    bool operator==(const AudioActivity& other) const { return kind == other.kind && app == other.app; }
    bool operator!=(const AudioActivity& other) const { return !(*this == other); }

    std::string description() const {
        switch (kind) {
            case Kind::silent: return "silent";
            case Kind::music: return "music(" + app + ")";
            case Kind::otherAudio: return "otherAudio";
        }
        return "?";
    }
};

struct NowPlayingTrack {
    std::string title;
    std::optional<std::string> artist;

    bool operator==(const NowPlayingTrack& other) const { return title == other.title && artist == other.artist; }
    bool operator!=(const NowPlayingTrack& other) const { return !(*this == other); }
};

/// 平台的"谁在出声"查询（对应 AudioProcessProbe.bundleIDs(runningOutput:) / defaultDeviceIsRunning）。
/// Windows：WASAPI 音频会话（IAudioSessionManager2）里状态为 Active 且峰值 > 0 的进程。
class AudioOutputProbe {
public:
    virtual ~AudioOutputProbe() = default;
    /// 正在出声的进程标识（bundle ID / exe 名 / 包名，大小写随意），不含本进程。
    /// nullopt = 系统不支持按进程区分（macOS 14.2 以下），退回 defaultDeviceIsRunning()
    virtual std::optional<std::vector<std::string>> bundleIDsRunningOutput() = 0;
    /// 默认输出设备是否被任意进程占用（无法区分来源时的兜底）
    virtual bool defaultDeviceIsRunning() = 0;
};

/// 平台报上来的一个播放器会话（Windows：一个 SMTC 会话）。对应 macOS 播放器发的 DistributedNotification
struct PlayerSession {
    /// 来源 App 标识（AppUserModelId）
    std::string appID;
    bool playing = false;
    std::string title;
    std::optional<std::string> artist;

    bool operator==(const PlayerSession& other) const {
        return appID == other.appID && playing == other.playing && title == other.title && artist == other.artist;
    }
    bool operator!=(const PlayerSession& other) const { return !(*this == other); }
};

/// 零权限的"正在听歌"检测器。
///
/// 两路信号合并：
/// 1. 出声进程（macOS 14.2+ Core Audio 进程对象 / Windows 音频会话）：能知道是哪个 App 在往输出设备写音频，不需要权限。
///    取不到时退化为"默认设备是否在跑"（只知道"有声音"）。
/// 2. 播放器自报的播放状态与歌名（macOS：Music.app / Spotify 的 DistributedNotification；Windows：SMTC）。
///    播放器暂停后音频流常会保持一段时间，所以它们以通知状态为准。
///
/// 所有回调都在主线程触发；轮询间隔 1s，对 CPU 影响可忽略。
class MusicMonitor {
public:
    explicit MusicMonitor(AudioOutputProbe& probe) : probe_(probe) {}

    std::function<void(const AudioActivity&)> onActivityChange;
    std::function<void(const NowPlayingTrack&)> onTrackChange;

    const AudioActivity& activity() const { return activity_; }
    /// 未经防抖的即时判断：暂停的一瞬间就是 true（activity 要等 3 秒才变）
    bool isMomentarilySilent() const { return candidate == AudioActivity::silent(); }

    struct MusicAppToken {
        const char* token;
        const char* name;
    };

    // 小写子串匹配：bundle ID / exe 名 / 包名命中任一即视为音乐播放器（含其 helper 进程）
    static const std::vector<MusicAppToken>& musicAppTokens() {
        static const std::vector<MusicAppToken> tokens = {
            {"com.apple.music", "Apple Music"},
            {"com.apple.podcasts", "播客"},
            {"spotify", "Spotify"},
            {"163music", "网易云音乐"},
            {"neteasemusic", "网易云音乐"},
            {"qqmusic", "QQ 音乐"},
            {"kugou", "酷狗音乐"},
            {"kuwo", "酷我音乐"},
            {"ximalaya", "喜马拉雅"},
            {"tidal", "TIDAL"},
            {"deezer", "Deezer"},
            {"amazon.music", "Amazon Music"},
            {"coppertino.vox", "VOX"},
            {"swinsian", "Swinsian"},
            {"plexamp", "Plexamp"},
            {"cider", "Cider"},
            {"lx-music", "洛雪音乐"},
            {"foobar", "foobar2000"},
            // Windows：exe 名 / Store 包名 / AppUserModelId
            {"cloudmusic", "网易云音乐"},       // cloudmusic.exe
            {"kwmusic", "酷我音乐"},            // KwMusic.exe
            {"applemusic", "Apple Music"},      // AppleInc.AppleMusicWin_… / AppleMusic.exe
            {"itunes", "Apple Music"},          // iTunes.exe
            {"amazonmusic", "Amazon Music"},    // AmazonMusic / Amazon Music.exe
            {"amazon music", "Amazon Music"},
            {"zunemusic", "媒体播放器"},         // Microsoft.ZuneMusic（Windows 媒体播放器 / Groove）
            {"wmplayer", "媒体播放器"},          // 旧版 Windows Media Player
            {"podcasts", "播客"},
            {"aimp", "AIMP"},
            {"musicbee", "MusicBee"},
            {"winamp", "Winamp"},
            {"youtube music", "YouTube Music"},  // th-ch 桌面版 "YouTube Music.exe"
            {"cinhimbnkkaeohfgghhklpknlkffjgod", "YouTube Music"},  // Chrome / Edge 安装的 YouTube Music PWA
        };
        return tokens;
    }

    static std::string lowercased(const std::string& text) {
        std::string lower = text;
        std::transform(lower.begin(), lower.end(), lower.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        return lower;
    }

    static bool contains(const std::string& haystack, const std::string& needle) { return haystack.find(needle) != std::string::npos; }

    /// bundle ID（含 helper 进程）是否属于已知音乐播放器
    static bool isMusicBundle(const std::string& bundleID) {
        const std::string lower = lowercased(bundleID);
        for (const MusicAppToken& t : musicAppTokens()) {
            if (contains(lower, t.token)) return true;
        }
        return false;
    }

    /// 播放器通知的键：命中的 token（见文件头"和 Swift 的差别"）；不是音乐播放器返回 nullopt
    static std::optional<std::string> notificationKey(const std::string& appID) {
        const std::string lower = lowercased(appID);
        for (const MusicAppToken& t : musicAppTokens()) {
            if (contains(lower, t.token)) return std::string(t.token);
        }
        return std::nullopt;
    }

    void start(double now = mediaTime()) {
        if (running_) return;
        running_ = true;
        poll(now);
    }

    void stop() { running_ = false; }

    bool isRunning() const { return running_; }

    /// App 退出（Windows：它的 SMTC 会话消失）：忘掉它的通知状态
    void handleAppTerminated(const std::string& appID, double now = mediaTime()) {
        const std::string id = lowercased(appID);
        for (auto it = notifiedPlaying.begin(); it != notifiedPlaying.end();) {
            if (contains(id, it->first)) {
                notifiedButSilentSince.erase(it->first);
                it = notifiedPlaying.erase(it);
            } else {
                ++it;
            }
        }
        poll(now);
    }

    // MARK: - Player Notifications

    /// 播放器通知（key = notificationKey；state 为 "Playing" / "Paused" / "Stopped"）
    void handlePlayerNotification(const std::string& key, const std::optional<std::string>& state, const std::string& title,
                                  const std::optional<std::string>& artist, double now = mediaTime()) {
        notifiedPlaying[key] = (state && *state == "Playing");
        // 新通知重新计时，避免上一次的"沉默起点"把这次真实播放立刻判成过期
        notifiedButSilentSince.erase(key);

        if (state && *state == "Playing" && !title.empty()) {
            const NowPlayingTrack track{title, artist};
            if (!lastTrack || track != *lastTrack) {
                lastTrack = track;
                if (onTrackChange) onTrackChange(track);
            }
        }
        poll(now);
    }

    /// Windows：每次拿到 SMTC 的会话列表就调一次。只看音乐播放器的会话（浏览器等走出声进程那一路，算 otherAudio），
    /// 同一播放器的多个会话合并；和上一次相比有变化的发一条"通知"，消失的当作 App 退出
    void updatePlayerSessions(const std::vector<PlayerSession>& sessions, double now = mediaTime()) {
        std::map<std::string, PlayerSession> merged;
        for (const PlayerSession& session : sessions) {
            const std::optional<std::string> key = notificationKey(session.appID);
            if (!key) continue;
            auto found = merged.find(*key);
            if (found == merged.end()) {
                PlayerSession entry = session;
                entry.appID = *key;
                merged.emplace(*key, entry);
            } else if (session.playing && !found->second.playing) {
                // 在放的那个会话说了算（歌名也用它的）
                PlayerSession entry = session;
                entry.appID = *key;
                found->second = entry;
            }
        }
        const std::map<std::string, PlayerSession> previous = lastSessions;
        lastSessions = merged;
        for (const auto& [key, session] : merged) {
            auto old = previous.find(key);
            if (old != previous.end() && old->second == session) continue;
            handlePlayerNotification(key, std::string(session.playing ? "Playing" : "Paused"), session.title, session.artist, now);
        }
        for (const auto& [key, session] : previous) {
            (void)session;
            if (merged.find(key) == merged.end()) handleAppTerminated(key, now);
        }
    }

    // MARK: - Polling

    void poll(double now = mediaTime()) {
        const AudioActivity detected = detectActivity(now);
        if (detected != candidate) {
            candidate = detected;
            candidateSince = now;
        }
        // 防抖：开始出声需持续 1.5s（过滤系统提示音），静音需持续 3s（过滤切歌间隙）
        const double required = (candidate == AudioActivity::silent()) ? 3.0 : 1.5;
        // 音乐 App 优先级更高：从 otherAudio 升级到 music 立即生效
        const bool isUpgrade = candidate.isMusic() && activity_ == AudioActivity::otherAudio();
        if (candidate != activity_ && (isUpgrade || now - candidateSince >= required)) {
            activity_ = candidate;
            if (onActivityChange) onActivityChange(activity_);
        }
    }

private:
    AudioOutputProbe& probe_;
    bool running_ = false;
    AudioActivity activity_ = AudioActivity::silent();
    AudioActivity candidate = AudioActivity::silent();
    double candidateSince = 0;
    std::optional<NowPlayingTrack> lastTrack;
    std::map<std::string, PlayerSession> lastSessions;

    /// 通知上报的播放状态（key = notificationKey）。没有记录表示从未收到过，退回到出声进程判断。
    std::map<std::string, bool> notifiedPlaying;
    /// 通知说"在放"但看不到它出声的起始时间；持续太久就判定通知过期（崩溃/强退没发 Stopped）
    std::map<std::string, double> notifiedButSilentSince;

    AudioActivity detectActivity(double now) {
        std::vector<std::string> outputting;
        const std::optional<std::vector<std::string>> probed = probe_.bundleIDsRunningOutput();
        if (probed) {
            for (const std::string& id : *probed) outputting.push_back(lowercased(id));
            // 交叉校验：通知说在放，但 10 秒都没看到它出声 → 通知过期
            for (auto& entry : notifiedPlaying) {
                const std::string& prefix = entry.first;
                bool& playing = entry.second;
                if (!playing) continue;
                const bool heard = std::any_of(outputting.begin(), outputting.end(), [&](const std::string& id) { return contains(id, prefix); });
                if (heard) {
                    notifiedButSilentSince.erase(prefix);
                } else if (auto since = notifiedButSilentSince.find(prefix); since != notifiedButSilentSince.end()) {
                    if (now - since->second > 10) {
                        playing = false;
                        notifiedButSilentSince.erase(since);
                    }
                } else {
                    notifiedButSilentSince[prefix] = now;
                }
            }
        }

        // 通知明确说"在放"的优先
        for (const auto& [prefix, playing] : notifiedPlaying) {
            if (!playing) continue;
            for (const MusicAppToken& t : musicAppTokens()) {
                if (contains(prefix, t.token)) return AudioActivity::music(t.name);
            }
        }

        if (probed) {
            bool sawOther = false;
            for (const std::string& lower : outputting) {
                // 有通知源的 App 以通知为准，避免暂停后音频流未关导致"一直在听"
                auto notified = std::find_if(notifiedPlaying.begin(), notifiedPlaying.end(),
                                             [&](const auto& entry) { return contains(lower, entry.first); });
                if (notified != notifiedPlaying.end() && !notified->second) continue;
                for (const MusicAppToken& t : musicAppTokens()) {
                    if (contains(lower, t.token)) return AudioActivity::music(t.name);
                }
                sawOther = true;
            }
            return sawOther ? AudioActivity::otherAudio() : AudioActivity::silent();
        }
        return probe_.defaultDeviceIsRunning() ? AudioActivity::otherAudio() : AudioActivity::silent();
    }
};

}  // namespace coolcat
