#pragma once
// 从 Sources/AudioSpectrumAnalyzer.swift 翻译其中的 AudioSpectrumSnapshot（主线程每帧读的频谱快照）。
// 分析器本身（CoreAudio tap / ScreenCaptureKit + vDSP）是平台代码，第五期用 WASAPI loopback 实现，
// 所以这里破例单独成一个头文件。
#include <optional>
#include <string>
#include <vector>

namespace coolcat {

// MARK: - Snapshot

/// 主线程每帧读取的一份频谱快照。
struct AudioSpectrumSnapshot {
    static constexpr int bandCount = 24;

    /// 0..1，按对数频率从低到高（约 40Hz ~ 16kHz）
    std::vector<float> bands = std::vector<float>(bandCount, 0.0f);
    /// 0..1 整体响度
    float level = 0;
    /// 0..1 低频（鼓点）能量
    float bass = 0;
    /// 每检测到一个鼓点 +1；主线程用它判断"刚刚有拍子"
    int beatSerial = 0;
    /// 估计的 BPM（至少攒够几拍后才有）
    std::optional<float> bpm;
    /// true = 来自真实音频；false = 没有数据
    bool isLive = false;
    /// 从拿到声音到用户真正听到的延迟（秒）：蓝牙/AirPlay 下可达数百毫秒到 2 秒
    double outputLatency = 0;
    /// 当前输出设备（用来取这台设备的节拍校准偏移）
    std::optional<std::string> outputDeviceUID;
    std::optional<std::string> outputDeviceName;
    /// 诊断：速度估计的候选（BPM:得分）、选中的速度、相位置信度、节奏特征，写进 --beat-log
    std::optional<std::string> tempoDebug;
    /// 检测延迟：鼓点要进入分析窗口才认得出来，报告时实际已过去约半个窗口 + 半个 hop
    double analysisDelay = 0;
    /// 梳状相位估计：此刻距离"最近一个拍点"过去了多少秒（已扣除分析延迟），nil = 还没有可靠估计
    std::optional<double> secondsSinceBeat;
    /// 0..1 拍点相位的置信度（强拍对齐得越干净越高）
    float beatConfidence = 0;
    /// 0..1 歌曲的"能量感"：慢、稀疏、节奏模糊 → 0（舒缓）；快、密集、节奏清晰 → 1（激烈）。
    /// 和响度无关（响度是自适应归一化的，安静的歌也会被拉满），约 4 秒平滑
    float arousal = 0.6f;
    /// 0..1 节奏强度：鼓点网格有多清晰（梳状对比度 + 周期强度）。强 → 多点头、不出舒缓摇晃
    float rhythmStrength = 0.5f;
};

}  // namespace coolcat
