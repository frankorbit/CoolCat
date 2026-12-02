// 频谱 / 鼓点 / 速度分析的对照测试（C++ 一侧）+ MusicMonitor / AudioSpectrumAnalyzer 门面的逻辑测试。
//   audio-cpp gen <目录>        生成测试信号（float32）+ manifest.txt + fft-input.f32
//   audio-cpp dsp <目录>        和 main.swift 一样逐块喂信号、逐块打印快照（compare.py 逐行比）
//   audio-cpp monitor           MusicMonitor 的防抖、升级、通知过期、切歌去重、SMTC 会话合并
//   audio-cpp analyzer          AudioSpectrumAnalyzer 门面：状态机、失败退避、静音判定、设备切换重建（假采集源）
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <sstream>
#include "AudioSpectrumAnalyzer.hpp"
#include "MusicMonitor.hpp"
#include "signals.hpp"

using namespace coolcat;

namespace {

int failures = 0;

void expect(bool ok, const std::string& what) {
    if (!ok) {
        ++failures;
        std::fprintf(stderr, "FAIL: %s\n", what.c_str());
    }
}

std::string g(double v) {
    char buffer[40];
    std::snprintf(buffer, sizeof(buffer), "%.9g", v);
    return buffer;
}

void writeFloats(const std::string& path, const std::vector<float>& values) {
    std::ofstream out(path, std::ios::binary);
    out.write(reinterpret_cast<const char*>(values.data()), static_cast<std::streamsize>(values.size() * sizeof(float)));
}

std::vector<float> readFloats(const std::string& path) {
    std::ifstream in(path, std::ios::binary | std::ios::ate);
    const std::streamsize size = in.tellg();
    in.seekg(0);
    std::vector<float> values(static_cast<size_t>(size) / sizeof(float));
    in.read(reinterpret_cast<char*>(values.data()), size);
    return values;
}

int generate(const std::string& dir) {
    std::ofstream manifest(dir + "/manifest.txt");
    for (const audiotest::Signal& s : audiotest::makeSignals()) {
        writeFloats(dir + "/" + s.name + ".f32", s.samples);
        manifest << s.name << " " << g(s.sampleRate) << "\n";
    }
    // FFT 标度对照用的输入：两个正弦 + 噪声 + 直流
    audiotest::Rng rng(42);
    std::vector<float> fftInput(4096);
    for (size_t i = 0; i < fftInput.size(); ++i) {
        const double t = static_cast<double>(i);
        fftInput[i] = static_cast<float>(0.5 * std::sin(t * 0.07) + 0.2 * std::cos(t * 1.3) + 0.05 * rng.symmetric() + 0.1);
    }
    writeFloats(dir + "/fft-input.f32", fftInput);
    return 0;
}

int runDSP(const std::string& dir) {
    std::string out;
    out.reserve(1 << 24);
    // 1. 窗和 FFT 标度
    const std::vector<float> fftInput = readFloats(dir + "/fft-input.f32");
    for (int log2n : {10, 11, 12}) {
        const int n = 1 << log2n;
        const std::vector<float> window = RealFFT::hannWindowNorm(n);
        out += "window " + std::to_string(log2n);
        for (float w : window) out += " " + g(w);
        out += "\n";
        RealFFT fft(log2n);
        std::vector<float> power(static_cast<size_t>(n / 2));
        fft.powerSpectrum(fftInput.data(), power.data());
        out += "power " + std::to_string(log2n);
        for (float p : power) out += " " + g(p);
        out += "\n";
    }
    // 2. 逐块喂信号
    std::ifstream manifest(dir + "/manifest.txt");
    std::string name;
    double sampleRate = 0;
    const std::vector<size_t>& pattern = audiotest::chunkPattern();
    while (manifest >> name >> sampleRate) {
        const std::vector<float> samples = readFloats(dir + "/" + name + ".f32");
        SpectrumDSP dsp(sampleRate);
        size_t offset = 0, chunk = 0;
        while (offset < samples.size()) {
            const size_t take = std::min(pattern[chunk % pattern.size()], samples.size() - offset);
            const bool beat = dsp.feed(samples.data() + offset, take);
            offset += take;
            const AudioSpectrumSnapshot s = dsp.snapshot();
            out += name + " " + std::to_string(chunk) + " " + std::to_string(offset) + " " + (beat ? "1" : "0") + " " +
                   std::to_string(s.beatSerial) + " " + (s.bpm ? g(*s.bpm) : "nil") + " " + g(s.level) + " " + g(s.bass) + " " +
                   g(s.beatConfidence) + " " + (s.secondsSinceBeat ? g(*s.secondsSinceBeat) : "nil") + " " + g(s.arousal) + " " +
                   g(s.rhythmStrength) + " " + g(s.analysisDelay);
            for (float b : s.bands) out += " " + g(b);
            out += " | " + (s.tempoDebug ? *s.tempoDebug : std::string("nil")) + "\n";
            ++chunk;
        }
    }
    std::fwrite(out.data(), 1, out.size(), stdout);
    return 0;
}

// MARK: - MusicMonitor

struct FakeProbe : AudioOutputProbe {
    std::optional<std::vector<std::string>> ids = std::vector<std::string>{};
    bool deviceRunning = false;
    std::optional<std::vector<std::string>> bundleIDsRunningOutput() override { return ids; }
    bool defaultDeviceIsRunning() override { return deviceRunning; }
};

int runMonitor() {
    FakeProbe probe;
    MusicMonitor monitor(probe);
    std::vector<std::string> changes;
    std::vector<std::string> tracks;
    monitor.onActivityChange = [&](const AudioActivity& a) { changes.push_back(a.description()); };
    monitor.onTrackChange = [&](const NowPlayingTrack& t) { tracks.push_back(t.title + "/" + t.artist.value_or("-")); };

    // 名单
    expect(MusicMonitor::isMusicBundle("Spotify.exe"), "spotify.exe");
    expect(MusicMonitor::isMusicBundle("SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify"), "spotify store aumid");
    expect(MusicMonitor::isMusicBundle("cloudmusic.exe"), "cloudmusic");
    expect(MusicMonitor::isMusicBundle("QQMusic.exe"), "qqmusic");
    expect(MusicMonitor::isMusicBundle("KuGou.exe"), "kugou");
    expect(MusicMonitor::isMusicBundle("AppleInc.AppleMusicWin_nzyj5cx40ttqa!App"), "apple music win");
    expect(MusicMonitor::isMusicBundle("iTunes.exe"), "itunes");
    expect(MusicMonitor::isMusicBundle("com.spotify.client.helper"), "mac spotify helper");
    expect(!MusicMonitor::isMusicBundle("chrome.exe"), "chrome is not music");
    expect(!MusicMonitor::isMusicBundle("msedge.exe"), "edge is not music");
    expect(MusicMonitor::notificationKey("QQMusic.exe") == std::optional<std::string>("qqmusic"), "notification key");

    double t = 100;
    monitor.start(t);
    expect(monitor.activity() == AudioActivity::silent(), "starts silent");
    // 平台每秒一次：先报 SMTC 会话，再 poll（和 macOS 的 1 秒定时器一样）
    auto step = [&](const std::vector<PlayerSession>& sessions) {
        t += 1;
        monitor.updatePlayerSessions(sessions, t);
        monitor.poll(t);
    };

    // 系统提示音：出声不到 1.5 秒不算
    probe.ids = std::vector<std::string>{"chrome.exe"};
    step({});
    expect(changes.empty(), "1 poll of chrome audio is not yet otherAudio");
    probe.ids = std::vector<std::string>{};
    step({});
    expect(changes.empty(), "short blip filtered");

    // 浏览器持续出声 → otherAudio（第一次看到后 2 秒的那次 poll 才满 1.5 秒）
    probe.ids = std::vector<std::string>{"chrome.exe"};
    step({});
    step({});
    expect(monitor.activity() == AudioActivity::silent(), "1s later still silent");
    step({});
    expect(monitor.activity() == AudioActivity::otherAudio(), "chrome audio → otherAudio after 1.5s");

    // 音乐 App 出声：从 otherAudio 升级立即生效
    probe.ids = std::vector<std::string>{"chrome.exe", "cloudmusic.exe"};
    step({});
    expect(monitor.activity() == AudioActivity::music("网易云音乐"), "upgrade to music is immediate");
    expect(!monitor.isMomentarilySilent(), "not momentarily silent");

    // 停播：静音要持续 3 秒
    probe.ids = std::vector<std::string>{};
    step({});
    expect(monitor.isMomentarilySilent(), "momentarily silent at once");
    step({});
    step({});
    expect(monitor.activity().isMusic(), "still music before 3s");
    step({});
    expect(monitor.activity() == AudioActivity::silent(), "silent after 3s");

    // SMTC：Spotify 在放（带歌名）→ 1.5 秒后是 music；同一首歌不重复弹
    changes.clear();
    probe.ids = std::vector<std::string>{"spotify.exe"};
    PlayerSession spotify{"SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify", true, "Song A", std::string("Artist")};
    step({spotify});
    step({spotify});
    step({spotify});
    expect(monitor.activity() == AudioActivity::music("Spotify"), "spotify via smtc");
    expect(tracks.size() == 1 && tracks[0] == "Song A/Artist", "track change once");
    spotify.title = "Song B";
    step({spotify});
    expect(tracks.size() == 2 && tracks[1] == "Song B/Artist", "second track");

    // 暂停了但音频流没关：以通知为准，3 秒后静音
    spotify.playing = false;
    step({spotify});
    expect(monitor.isMomentarilySilent(), "paused → candidate silent although stream still open");
    for (int i = 0; i < 3; ++i) step({spotify});
    expect(monitor.activity() == AudioActivity::silent(), "paused spotify → silent");
    // 暂停的 Spotify + 浏览器出声 → otherAudio
    probe.ids = std::vector<std::string>{"spotify.exe", "msedge.exe"};
    for (int i = 0; i < 3; ++i) step({spotify});
    expect(monitor.activity() == AudioActivity::otherAudio(), "paused spotify + edge → otherAudio");

    // 通知过期：说在放但 10 秒以上没出声 → 不再算
    probe.ids = std::vector<std::string>{};
    spotify.playing = true;
    step({spotify});
    expect(monitor.activity().isMusic(), "notified playing → music immediately (upgrade from otherAudio)");
    for (int i = 0; i < 10; ++i) step({spotify});
    expect(!monitor.isMomentarilySilent(), "still trusted 10s after first silent poll");
    step({spotify});
    expect(monitor.isMomentarilySilent(), "stale notification dropped after >10s");
    for (int i = 0; i < 3; ++i) step({spotify});
    expect(monitor.activity() == AudioActivity::silent(), "stale → silent");

    // App 退出（会话消失）：忘掉通知状态，退回出声进程判断
    probe.ids = std::vector<std::string>{"QQMusic.exe"};
    step({});
    step({});
    step({});
    expect(monitor.activity() == AudioActivity::music("QQ 音乐"), "qqmusic by audio session");

    // 不能按进程区分：退回"设备在跑"
    FakeProbe legacy;
    legacy.ids = std::nullopt;
    legacy.deviceRunning = true;
    MusicMonitor fallback(legacy);
    fallback.start(0);
    fallback.poll(2);
    expect(fallback.activity() == AudioActivity::otherAudio(), "fallback device running → otherAudio");

    std::printf("monitor: %s\n", failures == 0 ? "ok" : "FAILED");
    return failures == 0 ? 0 : 1;
}

// MARK: - AudioSpectrumAnalyzer 门面

struct FakeSource : AudioCaptureSource {
    std::atomic<int> starts{0};
    std::atomic<int> stops{0};
    std::atomic<bool> failNext{false};
    Handler handler;
    std::function<void()> onFormatChange;
    std::function<void()> onDeviceChange;
    std::mutex mutex;

    bool start(Handler h, std::function<void()> formatChange, std::string& error) override {
        ++starts;
        if (failNext.exchange(false)) {
            error = "no device";
            return false;
        }
        std::lock_guard<std::mutex> guard(mutex);
        handler = std::move(h);
        onFormatChange = std::move(formatChange);
        return true;
    }
    void stop() override {
        ++stops;
        std::lock_guard<std::mutex> guard(mutex);
        handler = nullptr;
    }
    double defaultOutputLatency() override { return 0.25; }
    std::optional<OutputDevice> defaultOutputDevice() override { return OutputDevice{"{0.0.0.00000000}.{abc}", "Headphones"}; }
    void observeOutputDeviceChanges(std::function<void()> onChange) override { onDeviceChange = std::move(onChange); }
    void removeOutputListener() override { onDeviceChange = nullptr; }

    void push(const std::vector<float>& interleaved, int channels, double sampleRate) {
        std::lock_guard<std::mutex> guard(mutex);
        if (handler) handler(interleaved.data(), interleaved.size() / static_cast<size_t>(channels), channels, sampleRate);
    }
};

/// 等主线程状态满足条件（每 5ms 抽一次主线程队列）
template <typename Pred>
bool waitFor(AudioSpectrumAnalyzer& analyzer, Pred pred, double seconds) {
    const double deadline = mediaTime() + seconds;
    while (mediaTime() < deadline) {
        analyzer.pumpMainThread();
        if (pred()) return true;
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
    }
    analyzer.pumpMainThread();
    return pred();
}

int runAnalyzer() {
    Defaults::install(std::make_unique<MemoryDefaults>());
    using Kind = AudioSpectrumAnalyzer::State::Kind;
    {
        auto source = std::make_unique<FakeSource>();
        FakeSource& fake = *source;
        AudioSpectrumAnalyzer analyzer(std::move(source));
        std::vector<std::string> states;
        analyzer.onStateChange = [&](const AudioSpectrumAnalyzer::State& s) { states.push_back(s.description()); };

        analyzer.setWanted(true);
        expect(analyzer.state().kind == Kind::starting, "starting");
        expect(waitFor(analyzer, [&] { return analyzer.state().kind == Kind::running; }, 2), "running");

        // 立体声 → 单声道；快照带上设备和延迟
        std::vector<float> stereo(48000 * 2);
        for (size_t i = 0; i < stereo.size() / 2; ++i) {
            const float v = static_cast<float>(0.3 * std::sin(static_cast<double>(i) * 0.05));
            stereo[2 * i] = v;
            stereo[2 * i + 1] = v * 0.5f;
        }
        fake.push(stereo, 2, 48000);
        AudioSpectrumSnapshot snap = analyzer.snapshot();
        expect(snap.isLive, "live after audio");
        expect(snap.outputLatency == 0.25 && snap.outputDeviceName == std::optional<std::string>("Headphones"), "latency + device in snapshot");
        expect(waitFor(analyzer, [] { return Defaults::standard().boolean("CoolCat.AudioCaptureSeenSignal").value_or(false); }, 1),
               "seen-signal remembered");

        // 默认设备切换 → 重建
        const int startsBefore = fake.starts.load();
        fake.onDeviceChange();
        expect(waitFor(analyzer, [&] { return fake.starts.load() > startsBefore; }, 2), "device change rebuilds");

        analyzer.setWanted(false);
        expect(analyzer.state().kind == Kind::off, "off");
        expect(!analyzer.snapshot().isLive, "snapshot cleared");
    }
    {
        // 失败 → failed，2 秒后退避重试成功
        Defaults::install(std::make_unique<MemoryDefaults>());
        auto source = std::make_unique<FakeSource>();
        FakeSource& fake = *source;
        fake.failNext = true;
        AudioSpectrumAnalyzer analyzer(std::move(source));
        analyzer.setWanted(true);
        expect(waitFor(analyzer, [&] { return analyzer.state().kind == Kind::failed; }, 1), "failed");
        expect(analyzer.state().message == "no device", "failure message");
        expect(waitFor(analyzer, [&] { return analyzer.state().kind == Kind::running; }, 3.5), "retry after 2s");

        // 从没听到过声音 + 连续 8 秒全零 → silentNoPermission，之后 setWanted(true) 不再启动，重置后才再试
        std::vector<float> zeros(48000, 0.0f);
        for (int i = 0; i < 9; ++i) fake.push(zeros, 1, 48000);
        expect(waitFor(analyzer, [&] { return analyzer.state().kind == Kind::silentNoPermission; }, 1), "silentNoPermission");
        analyzer.setWanted(false);
        expect(analyzer.state().kind == Kind::silentNoPermission, "stays silentNoPermission when unwanted");
        analyzer.setWanted(true);
        expect(analyzer.state().kind == Kind::silentNoPermission, "denied → not restarted");
        analyzer.resetPermissionMemory();
        expect(analyzer.state().kind == Kind::off, "reset → off");
        analyzer.setWanted(false);
        analyzer.setWanted(true);
        expect(waitFor(analyzer, [&] { return analyzer.state().kind == Kind::running; }, 2), "runs again after reset");
    }
    std::printf("analyzer: %s\n", failures == 0 ? "ok" : "FAILED");
    return failures == 0 ? 0 : 1;
}

}  // namespace

int main(int argc, char** argv) {
    const std::string mode = argc > 1 ? argv[1] : "";
    if (mode == "gen" && argc > 2) return generate(argv[2]);
    if (mode == "dsp" && argc > 2) return runDSP(argv[2]);
    if (mode == "monitor") return runMonitor();
    if (mode == "analyzer") return runAnalyzer();
    std::fprintf(stderr, "usage: %s gen|dsp <dir> | monitor | analyzer\n", argv[0]);
    return 2;
}
