#pragma once
// 音乐功能的 Windows 门面：把 MediaSessionWin（谁在放歌）、MusicMonitor（判定 + 防抖）、AudioLoopbackWin + AudioSpectrumAnalyzer
// （频谱 / 鼓点 / 速度）接到小猫的 CatPhysics 上。接线一行对一行照 Sources/AppDelegate.swift：
//   music.onActivityChange → applyAudioActivity；music.onTrackChange → physics.showTrack；
//   analyzer.onStateChange(.silentNoPermission) → 提示；渲染循环每帧 outputSilentHint + updateAudio；
//   设置里改了音乐开关 → audioSettingsChanged(resetPermission:)。
//
// 用法（全部在 UI 线程）：
//   MusicWin& music = MusicWin::shared();
//   music.bind(physics);              // 一次
//   music.start();                    // Defaults::install(注册表) 之后
//   每帧：music.frame(physics);        // 在 physics.step 之前
//   菜单：music.setRealAudioAnalysis(on) / setMusicHeadphones / setHeadphonesForAnyAudio / setMusicVisualizer / setMusicDance
//   退出：music.stop();
//
// 和 macOS 的差别：Windows 抓系统声音不需要授权，所以没有"系统会问能否读取播放的声音"那条首次说明；
// silentNoPermission 在 Windows 上几乎不会出现（只有输出被独占 / 受保护时才会一直是零），提示语相应改了。
#include <windows.h>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>
#include "../core/AudioSpectrumAnalyzer.hpp"
#include "../core/CatPhysics.hpp"
#include "../core/MusicMonitor.hpp"
#include "AudioComWin.hpp"
#include "AudioLoopbackWin.hpp"
#include "MediaSessionWin.hpp"

namespace coolcat {

class MusicWin {
public:
    static MusicWin& shared() {
        static MusicWin instance;
        return instance;
    }

    MusicWin(const MusicWin&) = delete;
    MusicWin& operator=(const MusicWin&) = delete;

    /// 额外的观察者（托盘菜单显示"正在听 xxx"之类）；bind 的接线不受影响
    std::function<void(const AudioActivity&)> onActivityChange;
    std::function<void(const NowPlayingTrack&)> onTrackChange;
    std::function<void(const AudioSpectrumAnalyzer::State&)> onAnalyzerStateChange;

    /// 接到小猫上（AppDelegate.applicationDidFinishLaunching 里的那几段）
    void bind(CatPhysics& physics) { physics_ = &physics; }

    /// 开始探测。notifyWindow 可选：后台每采到一份就 PostMessage 过来（不传就靠每帧 frame() 来取）
    void start(HWND notifyWindow = nullptr, UINT notifyMessage = 0) {
        if (started_) return;
        started_ = true;
        analyzer_ = std::make_unique<AudioSpectrumAnalyzer>(std::make_unique<AudioLoopbackWin>());
        analyzer_->log = [](const std::string& line) {
            const std::wstring text = audiowin::toUTF16("[CoolCat audio] " + line + "\n");
            OutputDebugStringW(text.c_str());
        };
        // 实时音频只收到静音时提示一次
        analyzer_->onStateChange = [this](const AudioSpectrumAnalyzer::State& state) {
            if (state.kind == AudioSpectrumAnalyzer::State::Kind::silentNoPermission && physics_) {
                physics_->showNotice("🎧 没拿到系统声音，先用模拟节拍跳");
            }
            if (onAnalyzerStateChange) onAnalyzerStateChange(state);
        };
        // 听歌检测 -> 戴耳机 / 歌名气泡
        monitor_.onActivityChange = [this](const AudioActivity& activity) {
            applyAudioActivity(activity);
            if (onActivityChange) onActivityChange(activity);
        };
        monitor_.onTrackChange = [this](const NowPlayingTrack& track) {
            if (physics_) physics_->showTrack(track.title, track.artist);
            if (onTrackChange) onTrackChange(track);
        };
        sessions_.start(notifyWindow, notifyMessage);
        monitor_.start();
    }

    void stop() {
        if (!started_) return;
        started_ = false;
        monitor_.stop();
        sessions_.stop();
        if (analyzer_) analyzer_->setWanted(false);
        analyzer_.reset();
    }

    /// 每帧（UI 线程，physics.step 之前）：执行分析器投递回来的任务，消化后台探测结果，把频谱快照喂给小猫
    void frame(CatPhysics& physics) {
        frame();
        physics.outputSilentHint = monitor_.isMomentarilySilent();
        physics.updateAudio(snapshot());
    }

    /// 不带 physics 的版本：只推进状态（收到 notifyMessage 时也可以单独调）
    void frame() {
        if (!started_) return;
        if (analyzer_) analyzer_->pumpMainThread();
        MediaSessionWin::Result result;
        if (sessions_.take(result)) {
            probe_.result = std::move(result);
            monitor_.updatePlayerSessions(probe_.result.sessions);
            // 1 秒一次的 poll（Swift 的 pollTimer）
            monitor_.poll();
        }
    }

    AudioSpectrumSnapshot snapshot() { return analyzer_ ? analyzer_->snapshot() : AudioSpectrumSnapshot(); }
    const AudioActivity& activity() const { return monitor_.activity(); }
    bool isMomentarilySilent() const { return monitor_.isMomentarilySilent(); }
    AudioSpectrumAnalyzer::State analyzerState() const { return analyzer_ ? analyzer_->state() : AudioSpectrumAnalyzer::State::off(); }
    /// 诊断：SMTC 是否可用（不可用时没有歌名，暂停要等音频流停）
    bool smtcAvailable() const { return probe_.result.smtcAvailable; }

    /// 设置里改了音乐相关开关（AppDelegate.audioSettingsChanged）
    void audioSettingsChanged(bool resetPermission) {
        // 重新打开实时音频 = 用户想再试一次
        if (resetPermission && analyzer_) analyzer_->resetPermissionMemory();
        applyAudioActivity(monitor_.activity());
    }

    // MARK: 菜单开关（存设置 + 重新评估，和 SettingsWindow 里各开关的 binding 一样）

    void setMusicHeadphones(bool on) {
        CatSettings::shared().setMusicHeadphones(on);
        audioSettingsChanged(false);
    }
    void setHeadphonesForAnyAudio(bool on) {
        CatSettings::shared().setHeadphonesForAnyAudio(on);
        audioSettingsChanged(false);
    }
    void setRealAudioAnalysis(bool on) {
        CatSettings::shared().setRealAudioAnalysis(on);
        audioSettingsChanged(on);
    }
    void setMusicVisualizer(bool on) {
        CatSettings::shared().setMusicVisualizer(on);
        audioSettingsChanged(false);
    }
    void setMusicDance(bool on) {
        CatSettings::shared().setMusicDance(on);
        audioSettingsChanged(false);
    }

private:
    MusicWin() : monitor_(probe_) {}
    ~MusicWin() { stop(); }

    /// MusicMonitor 的探针：返回后台线程最近一次采到的出声进程（不在 UI 线程上做 COM 调用）
    struct CachedProbe final : AudioOutputProbe {
        MediaSessionWin::Result result;
        std::optional<std::vector<std::string>> bundleIDsRunningOutput() override { return result.outputting; }
        bool defaultDeviceIsRunning() override { return result.deviceRunning; }
    };

    void applyAudioActivity(const AudioActivity& activity) {
        if (physics_) {
            switch (activity.kind) {
                case AudioActivity::Kind::silent:
                    physics_->setListening(false, false);
                    break;
                case AudioActivity::Kind::music:
                    physics_->setListening(true, true);
                    break;
                case AudioActivity::Kind::otherAudio:
                    physics_->setListening(CatSettings::shared().headphonesForAnyAudio, false);
                    break;
            }
        }
        updateAudioAnalyzer();
    }

    /// 只在音乐播放器出声时才开系统声音采集：停播、关开关都立刻停掉
    void updateAudioAnalyzer() {
        if (!analyzer_) return;
        const CatSettings& settings = CatSettings::shared();
        const bool isMusic = monitor_.activity().isMusic();
        const bool wanted = isMusic && settings.musicHeadphones && settings.realAudioAnalysis && (settings.musicVisualizer || settings.musicDance);
        analyzer_->setWanted(wanted);
    }

    CachedProbe probe_;
    MusicMonitor monitor_;
    MediaSessionWin sessions_;
    std::unique_ptr<AudioSpectrumAnalyzer> analyzer_;
    CatPhysics* physics_ = nullptr;
    bool started_ = false;
};

}  // namespace coolcat
