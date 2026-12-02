#pragma once
// Windows 的系统声音采集：WASAPI 共享模式 loopback 抓默认渲染设备（eRender / eConsole）的混音，
// 实现 core 的 AudioCaptureSource，喂给 AudioSpectrumAnalyzer（对应 Swift 的 SystemAudioTap + AudioProcessProbe 的设备查询）。
//
// 线程：
// - start / stop / 延迟 / 设备查询：分析器的 controlQueue 线程（本文件把它初始化成 MTA）
// - 采集：自己的线程（MTA），事件驱动（AUDCLNT_STREAMFLAGS_EVENTCALLBACK）；驱动不支持 loopback + 事件时退回 10ms 轮询
// - 默认设备切换：IMMNotificationClient 的回调在系统线程上，只转发给分析器（它再投递到 controlQueue 重建）
//
// 和 macOS 的差别：
// - 抓整个输出设备的混音，不是只 tap 音乐 App 的进程（Win10 1809 没有进程级 loopback；分析器只在音乐 App 出声时才开）
// - loopback 在没有任何 App 渲染时不给数据包，而 CoreAudio tap 会持续送静音：超过 100ms 没数据就按流逝的时间补零，
//   分析器的音频时钟、柱子回落和静音判断照常走
// - 输出延迟 = GetStreamLatency + 设备默认周期；WASAPI 不报蓝牙传输延迟，蓝牙设备（枚举器名 BTH*）额外 +150ms，
//   剩下的误差靠 BeatCalibration 的按设备校准
// - 多声道设备只取前两个声道（FL / FR），相当于 Swift 那边 tap 的立体声混音；交给分析器时仍是交错 float
#include <windows.h>
#include <mmreg.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <propidl.h>
#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <cwctype>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>
#include "../core/AudioSpectrumAnalyzer.hpp"
#include "AudioComWin.hpp"

namespace coolcat {

namespace audiowin {

// 自己定义常量，不依赖 ksmedia.h / functiondiscoverykeys 的 INITGUID 和 uuid.lib
inline const CLSID& clsidMMDeviceEnumerator() {
    static const CLSID value = {0xBCDE0395, 0xE52F, 0x467C, {0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E}};
    return value;
}
inline const GUID& subtypeIEEEFloat() {
    static const GUID value = {0x00000003, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}};
    return value;
}
inline const GUID& subtypePCM() {
    static const GUID value = {0x00000001, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}};
    return value;
}
/// PKEY_Device_FriendlyName
inline const PROPERTYKEY& keyFriendlyName() {
    static const PROPERTYKEY value = {{0xa45c254e, 0xdf1c, 0x4efd, {0x80, 0x20, 0x67, 0xd1, 0x46, 0xa8, 0x50, 0xe0}}, 14};
    return value;
}
/// PKEY_Device_EnumeratorName（"BTHENUM" = 蓝牙）
inline const PROPERTYKEY& keyEnumeratorName() {
    static const PROPERTYKEY value = {{0xa45c254e, 0xdf1c, 0x4efd, {0x80, 0x20, 0x67, 0xd1, 0x46, 0xa8, 0x50, 0xe0}}, 24};
    return value;
}

inline ComRef<IMMDeviceEnumerator> makeDeviceEnumerator() {
    ComRef<IMMDeviceEnumerator> enumerator;
    CoCreateInstance(clsidMMDeviceEnumerator(), nullptr, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator), enumerator.putVoid());
    return enumerator;
}

inline std::optional<std::wstring> deviceStringProperty(IMMDevice* device, const PROPERTYKEY& key) {
    ComRef<IPropertyStore> store;
    if (FAILED(device->OpenPropertyStore(STGM_READ, store.put())) || !store) return std::nullopt;
    PROPVARIANT value;
    PropVariantInit(&value);
    std::optional<std::wstring> out;
    if (SUCCEEDED(store->GetValue(key, &value)) && value.vt == VT_LPWSTR && value.pwszVal) out = std::wstring(value.pwszVal);
    PropVariantClear(&value);
    return out;
}

inline std::string hresultText(const char* step, HRESULT hr) {
    char buffer[96];
    std::snprintf(buffer, sizeof(buffer), "%s 失败（HRESULT 0x%08lX）", step, static_cast<unsigned long>(hr));
    return buffer;
}

/// 默认设备切换的通知（COM 对象，引用计数自管）
class DeviceNotificationClient final : public IMMNotificationClient {
public:
    explicit DeviceNotificationClient(std::function<void()> onChange) : onChange_(std::move(onChange)) {}

    /// 注销后调用：之后的回调什么都不做（系统可能还在投递最后一条）
    void detach() {
        std::lock_guard<std::mutex> guard(mutex_);
        onChange_ = nullptr;
    }

    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs_; }
    ULONG STDMETHODCALLTYPE Release() override {
        const ULONG count = --refs_;
        if (count == 0) delete this;
        return count;
    }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** out) override {
        if (out == nullptr) return E_POINTER;
        if (iid == __uuidof(IUnknown) || iid == __uuidof(IMMNotificationClient)) {
            *out = static_cast<IMMNotificationClient*>(this);
            AddRef();
            return S_OK;
        }
        *out = nullptr;
        return E_NOINTERFACE;
    }
    HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole role, LPCWSTR) override {
        // 每个角色各来一条：只认 eConsole（采集用的就是它）
        if (flow != eRender || role != eConsole) return S_OK;
        // 持锁调用：detach() 返回后保证不会再有回调进到分析器里（回调本身只是投递一个任务，不阻塞）
        std::lock_guard<std::mutex> guard(mutex_);
        if (onChange_) onChange_();
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR, DWORD) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override { return S_OK; }

private:
    ~DeviceNotificationClient() = default;
    std::atomic<ULONG> refs_{1};
    std::mutex mutex_;
    std::function<void()> onChange_;
};

}  // namespace audiowin

class AudioLoopbackWin final : public AudioCaptureSource {
public:
    AudioLoopbackWin() = default;
    ~AudioLoopbackWin() override {
        stop();
        removeOutputListener();
    }
    AudioLoopbackWin(const AudioLoopbackWin&) = delete;
    AudioLoopbackWin& operator=(const AudioLoopbackWin&) = delete;

    bool start(Handler handler, std::function<void()> onFormatChange, std::string& error) override {
        using namespace audiowin;
        stop();
        ensureMTA();

        ComRef<IMMDeviceEnumerator> enumerator = makeDeviceEnumerator();
        if (!enumerator) {
            error = "创建 MMDeviceEnumerator 失败";
            return false;
        }
        ComRef<IMMDevice> device;
        HRESULT hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, device.put());
        if (FAILED(hr) || !device) {
            error = hresultText("取默认输出设备", hr);
            return false;
        }
        ComRef<IAudioClient> client;
        hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, client.putVoid());
        if (FAILED(hr) || !client) {
            error = hresultText("激活 IAudioClient", hr);
            return false;
        }
        WAVEFORMATEX* mix = nullptr;
        hr = client->GetMixFormat(&mix);
        if (FAILED(hr) || mix == nullptr) {
            error = hresultText("读取混音格式", hr);
            return false;
        }
        const std::optional<SampleFormat> format = SampleFormat::from(*mix);
        if (!format) {
            CoTaskMemFree(mix);
            error = "不支持的混音格式";
            return false;
        }

        // 200ms 缓冲：采集线程偶尔被调度晚一点也不丢数据
        const REFERENCE_TIME bufferDuration = 2000000;
        bool eventMode = true;
        hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_EVENTCALLBACK, bufferDuration, 0,
                                mix, nullptr);
        if (FAILED(hr)) {
            // 有的驱动不支持 loopback + 事件回调：IAudioClient 只能 Initialize 一次，重新激活一个走轮询
            eventMode = false;
            client.reset();
            hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, client.putVoid());
            if (SUCCEEDED(hr) && client) {
                hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK, bufferDuration, 0, mix, nullptr);
            }
        }
        CoTaskMemFree(mix);
        if (FAILED(hr) || !client) {
            error = hresultText("IAudioClient::Initialize(loopback)", hr);
            return false;
        }

        HANDLE audioEvent = nullptr;
        if (eventMode) {
            audioEvent = CreateEventW(nullptr, FALSE, FALSE, nullptr);
            if (audioEvent == nullptr || FAILED(client->SetEventHandle(audioEvent))) {
                error = "设置采集事件失败";
                if (audioEvent) CloseHandle(audioEvent);
                return false;
            }
        }
        ComRef<IAudioCaptureClient> capture;
        hr = client->GetService(__uuidof(IAudioCaptureClient), capture.putVoid());
        if (FAILED(hr) || !capture) {
            if (audioEvent) CloseHandle(audioEvent);
            error = hresultText("取 IAudioCaptureClient", hr);
            return false;
        }

        // 延迟：引擎流延迟 + 一个设备周期；蓝牙再加传输延迟的经验值
        REFERENCE_TIME streamLatency = 0, defaultPeriod = 0, minimumPeriod = 0;
        client->GetStreamLatency(&streamLatency);
        client->GetDevicePeriod(&defaultPeriod, &minimumPeriod);
        double latency = static_cast<double>(streamLatency + defaultPeriod) / 1e7;
        const std::optional<std::wstring> enumeratorName = deviceStringProperty(device.get(), keyEnumeratorName());
        if (enumeratorName && enumeratorName->size() >= 3 && std::towupper((*enumeratorName)[0]) == L'B' &&
            std::towupper((*enumeratorName)[1]) == L'T' && std::towupper((*enumeratorName)[2]) == L'H') {
            latency += bluetoothExtraLatency;
        }
        latency = std::min(3.0, std::max(0.0, latency));

        std::optional<OutputDevice> info;
        LPWSTR id = nullptr;
        if (SUCCEEDED(device->GetId(&id)) && id) {
            const std::string uid = toUTF8(id);
            CoTaskMemFree(id);
            const std::optional<std::wstring> name = deviceStringProperty(device.get(), keyFriendlyName());
            info = OutputDevice{uid, name ? toUTF8(name->c_str()) : uid};
        }
        {
            std::lock_guard<std::mutex> guard(mutex_);
            latency_ = latency;
            device_ = info;
        }

        hr = client->Start();
        if (FAILED(hr)) {
            if (audioEvent) CloseHandle(audioEvent);
            error = hresultText("IAudioClient::Start", hr);
            return false;
        }
        stopEvent_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
        stopFlag_ = false;
        Session session{client, capture, audioEvent, *format, std::move(handler), std::move(onFormatChange)};
        thread_ = std::thread([this, session]() mutable { captureLoop(session); });
        return true;
    }

    void stop() override {
        if (!thread_.joinable()) return;
        stopFlag_ = true;
        if (stopEvent_) SetEvent(stopEvent_);
        if (thread_.get_id() != std::this_thread::get_id()) {
            thread_.join();
        } else {
            thread_.detach();
        }
        if (stopEvent_) CloseHandle(stopEvent_);
        stopEvent_ = nullptr;
    }

    double defaultOutputLatency() override {
        std::lock_guard<std::mutex> guard(mutex_);
        return latency_;
    }

    std::optional<OutputDevice> defaultOutputDevice() override {
        std::lock_guard<std::mutex> guard(mutex_);
        return device_;
    }

    void observeOutputDeviceChanges(std::function<void()> onChange) override {
        using namespace audiowin;
        removeOutputListener();
        auto* client = new DeviceNotificationClient(std::move(onChange));
        ComRef<IMMDeviceEnumerator> enumerator;
        bool registered = false;
        // UI 线程上调：注册放到临时 MTA 线程里做，不改 UI 线程的套间
        runInMTA([&] {
            enumerator = makeDeviceEnumerator();
            registered = enumerator && SUCCEEDED(enumerator->RegisterEndpointNotificationCallback(client));
        });
        if (!registered) {
            client->detach();
            client->Release();
            return;
        }
        notificationEnumerator_ = enumerator;
        notificationClient_ = client;
    }

    void removeOutputListener() override {
        if (!notificationClient_) return;
        audiowin::DeviceNotificationClient* client = notificationClient_;
        audiowin::ComRef<IMMDeviceEnumerator> enumerator = notificationEnumerator_;
        client->detach();
        audiowin::runInMTA([&] { enumerator->UnregisterEndpointNotificationCallback(client); });
        client->Release();
        notificationClient_ = nullptr;
        notificationEnumerator_.reset();
    }

    /// WASAPI 不包含蓝牙传输延迟（A2DP 常见 150~250ms）
    static constexpr double bluetoothExtraLatency = 0.15;

private:
    /// 混音格式：WASAPI 共享模式通常是 32 位 float，也兼容 16/24/32 位整数
    struct SampleFormat {
        enum class Kind { float32, int16, int24, int32 };
        Kind kind = Kind::float32;
        int channels = 2;
        int blockAlign = 8;
        double sampleRate = 48000;

        static std::optional<SampleFormat> from(const WAVEFORMATEX& wf) {
            SampleFormat f;
            f.channels = wf.nChannels;
            f.blockAlign = wf.nBlockAlign;
            f.sampleRate = static_cast<double>(wf.nSamplesPerSec);
            if (f.channels <= 0 || f.blockAlign <= 0 || f.sampleRate <= 0) return std::nullopt;
            bool isFloat = wf.wFormatTag == WAVE_FORMAT_IEEE_FLOAT;
            bool isPCM = wf.wFormatTag == WAVE_FORMAT_PCM;
            if (wf.wFormatTag == WAVE_FORMAT_EXTENSIBLE && wf.cbSize >= 22) {
                const auto& ext = reinterpret_cast<const WAVEFORMATEXTENSIBLE&>(wf);
                isFloat = IsEqualGUID(ext.SubFormat, audiowin::subtypeIEEEFloat());
                isPCM = IsEqualGUID(ext.SubFormat, audiowin::subtypePCM());
            }
            const int containerBits = f.blockAlign * 8 / f.channels;
            if (isFloat && containerBits == 32) {
                f.kind = Kind::float32;
            } else if (isPCM && containerBits == 16) {
                f.kind = Kind::int16;
            } else if (isPCM && containerBits == 24) {
                f.kind = Kind::int24;
            } else if (isPCM && containerBits == 32) {
                f.kind = Kind::int32;  // 也包括 24 位有效位放在 32 位容器里
            } else {
                return std::nullopt;
            }
            return f;
        }

        /// 第 frame 帧第 channel 声道 → [-1, 1]
        float sample(const BYTE* data, size_t frame, int channel) const {
            const BYTE* p = data + frame * static_cast<size_t>(blockAlign) + static_cast<size_t>(channel) * static_cast<size_t>(blockAlign / channels);
            switch (kind) {
                case Kind::float32: {
                    float v;
                    std::memcpy(&v, p, sizeof(v));
                    return v;
                }
                case Kind::int16: {
                    int16_t v;
                    std::memcpy(&v, p, sizeof(v));
                    return static_cast<float>(v) / 32768.0f;
                }
                case Kind::int24: {
                    const int32_t v = static_cast<int32_t>(static_cast<uint32_t>(p[0]) << 8 | static_cast<uint32_t>(p[1]) << 16 |
                                                           static_cast<uint32_t>(p[2]) << 24) >> 8;
                    return static_cast<float>(v) / 8388608.0f;
                }
                case Kind::int32: {
                    int32_t v;
                    std::memcpy(&v, p, sizeof(v));
                    return static_cast<float>(static_cast<double>(v) / 2147483648.0);
                }
            }
            return 0;
        }
    };

    struct Session {
        audiowin::ComRef<IAudioClient> client;
        audiowin::ComRef<IAudioCaptureClient> capture;
        HANDLE audioEvent;
        SampleFormat format;
        Handler handler;
        std::function<void()> onFormatChange;
    };

    void captureLoop(Session& session) {
        audiowin::ensureMTA();
        const SampleFormat& format = session.format;
        const int outChannels = std::min(2, format.channels);
        std::vector<float> converted;
        LARGE_INTEGER frequency, lastData;
        QueryPerformanceFrequency(&frequency);
        QueryPerformanceCounter(&lastData);
        bool invalidated = false;

        while (!stopFlag_) {
            if (session.audioEvent) {
                HANDLE handles[2] = {session.audioEvent, stopEvent_};
                WaitForMultipleObjects(2, handles, FALSE, 50);
            } else {
                WaitForSingleObject(stopEvent_, 10);
            }
            if (stopFlag_) break;

            bool got = false;
            UINT32 packet = 0;
            HRESULT hr = session.capture->GetNextPacketSize(&packet);
            while (SUCCEEDED(hr) && packet > 0) {
                BYTE* data = nullptr;
                UINT32 frames = 0;
                DWORD flags = 0;
                hr = session.capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr);
                if (FAILED(hr)) break;
                if (frames > 0) {
                    converted.assign(static_cast<size_t>(frames) * static_cast<size_t>(outChannels), 0.0f);
                    if (!(flags & AUDCLNT_BUFFERFLAGS_SILENT) && data != nullptr) {
                        for (UINT32 i = 0; i < frames; ++i) {
                            for (int c = 0; c < outChannels; ++c) {
                                converted[static_cast<size_t>(i) * static_cast<size_t>(outChannels) + static_cast<size_t>(c)] = format.sample(data, i, c);
                            }
                        }
                    }
                    session.handler(converted.data(), frames, outChannels, format.sampleRate);
                    got = true;
                }
                session.capture->ReleaseBuffer(frames);
                hr = session.capture->GetNextPacketSize(&packet);
            }
            if (FAILED(hr)) {
                // AUDCLNT_E_DEVICE_INVALIDATED（设备拔了 / 格式改了）等：交给分析器重建
                invalidated = true;
                break;
            }

            LARGE_INTEGER now;
            QueryPerformanceCounter(&now);
            if (got) {
                lastData = now;
                continue;
            }
            // 没有任何 App 在渲染时 loopback 不给数据：补零，和 CoreAudio tap 一样让时钟往前走
            const double idle = static_cast<double>(now.QuadPart - lastData.QuadPart) / static_cast<double>(frequency.QuadPart);
            if (idle < 0.1) continue;
            size_t zeroFrames = static_cast<size_t>(idle * format.sampleRate);
            lastData.QuadPart += static_cast<LONGLONG>(static_cast<double>(zeroFrames) / format.sampleRate * static_cast<double>(frequency.QuadPart));
            while (zeroFrames > 0 && !stopFlag_) {
                const size_t chunk = std::min<size_t>(zeroFrames, 4800);
                converted.assign(chunk * static_cast<size_t>(outChannels), 0.0f);
                session.handler(converted.data(), chunk, outChannels, format.sampleRate);
                zeroFrames -= chunk;
            }
        }
        session.client->Stop();
        if (session.audioEvent) CloseHandle(session.audioEvent);
        session.audioEvent = nullptr;
        if (invalidated && !stopFlag_ && session.onFormatChange) session.onFormatChange();
    }

    std::thread thread_;
    std::atomic<bool> stopFlag_{false};
    HANDLE stopEvent_ = nullptr;

    std::mutex mutex_;
    double latency_ = 0;
    std::optional<OutputDevice> device_;

    // UI 线程
    audiowin::ComRef<IMMDeviceEnumerator> notificationEnumerator_;
    audiowin::DeviceNotificationClient* notificationClient_ = nullptr;
};

}  // namespace coolcat
