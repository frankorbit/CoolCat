#pragma once
// Windows 的"谁在放歌"探测：后台线程每秒采一次，交给 UI 线程的 MusicMonitor（core/MusicMonitor.hpp）。
// 两路信号，对应 macOS 的 MusicMonitor：
// 1. SMTC（Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager）：每个会话的来源 App、播放状态、歌名、歌手
//    —— 相当于 Music.app / Spotify 发的 DistributedNotification，但所有接了系统媒体控件的播放器都有。
// 2. WASAPI 音频会话（IAudioSessionManager2，所有活动输出设备）：状态 Active 且峰值 > 0 的进程 exe 名 / 包名
//    —— 相当于 AudioProcessProbe.bundleIDs(runningOutput:)。比 macOS 多看一眼峰值：Windows 上很多游戏、聊天软件一直开着静音的流。
//
// 不依赖 C++/WinRT，也不需要 windows.media.control.h（mingw 没有）：直接用 WinRT 的 ABI。
// 用到的接口只声明到需要的那个 vtable 槽位；只有 Statics 的 IID 会拿去 QueryInterface，其余对象都是方法直接返回的指针。
// combase.dll 的 Ro* / WindowsString* 函数用 GetProcAddress 取，不用链接 runtimeobject.lib。
// 拿不到 SMTC（老系统、服务没起）时只剩第 2 路，判定照样工作（只是没有歌名、暂停要等音频流停）。
#include <windows.h>
#include <mmdeviceapi.h>
#include <audiopolicy.h>
#include <inspectable.h>
#include <roapi.h>
#include <winstring.h>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cwchar>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>
#include "../core/MusicMonitor.hpp"
#include "AudioComWin.hpp"
#include "AudioLoopbackWin.hpp"

namespace coolcat {

namespace smtc_abi {

/// Windows.Foundation.IAsyncInfo
struct IAsyncInfoRaw : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Id(UINT32* id) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Status(INT32* status) = 0;  // 0 Started, 1 Completed, 2 Canceled, 3 Error
    virtual HRESULT STDMETHODCALLTYPE get_ErrorCode(HRESULT* errorCode) = 0;
    virtual HRESULT STDMETHODCALLTYPE Cancel() = 0;
    virtual HRESULT STDMETHODCALLTYPE Close() = 0;
};
inline const IID& iidAsyncInfo() {
    static const IID value = {0x00000036, 0x0000, 0x0000, {0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}};
    return value;
}

/// IAsyncOperation<T*>（参数化接口，ABI 一样；不 QueryInterface 它，所以不需要算参数化 IID）
struct IAsyncOperationRaw : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE put_Completed(IUnknown* handler) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Completed(IUnknown** handler) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetResults(void** results) = 0;
};

/// IVectorView<T*>
struct IVectorViewRaw : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE GetAt(UINT32 index, void** item) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Size(UINT32* size) = 0;
};

struct IPlaybackInfo : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Controls(IUnknown** value) = 0;
    /// GlobalSystemMediaTransportControlsSessionPlaybackStatus：0 Closed, 1 Opened, 2 Changing, 3 Stopped, 4 Playing, 5 Paused
    virtual HRESULT STDMETHODCALLTYPE get_PlaybackStatus(INT32* value) = 0;
};
constexpr INT32 playbackStatusPlaying = 4;

struct IMediaProperties : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_Title(HSTRING* value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Subtitle(HSTRING* value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AlbumArtist(HSTRING* value) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Artist(HSTRING* value) = 0;
};

struct ISession : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE get_SourceAppUserModelId(HSTRING* value) = 0;
    virtual HRESULT STDMETHODCALLTYPE TryGetMediaPropertiesAsync(IAsyncOperationRaw** operation) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetTimelineProperties(IUnknown** result) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetPlaybackInfo(IPlaybackInfo** result) = 0;
};

struct ISessionManager : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE GetCurrentSession(ISession** result) = 0;
    virtual HRESULT STDMETHODCALLTYPE GetSessions(IVectorViewRaw** result) = 0;
};

struct ISessionManagerStatics : public IInspectable {
    virtual HRESULT STDMETHODCALLTYPE RequestAsync(IAsyncOperationRaw** operation) = 0;
};
/// IGlobalSystemMediaTransportControlsSessionManagerStatics
inline const IID& iidSessionManagerStatics() {
    static const IID value = {0x2050C4EE, 0x11A0, 0x57DE, {0xAE, 0xD7, 0xC9, 0x7C, 0x70, 0x33, 0x82, 0x45}};
    return value;
}

/// IAudioMeterInformation（mingw 的 endpointvolume.h 只有前向声明，自己按 SDK 的 vtable 顺序声明前几个槽位；
/// 换个名字，免得和 MSVC 的 SDK 头冲突）
struct IAudioMeterInformationRaw : public IUnknown {
    virtual HRESULT STDMETHODCALLTYPE GetPeakValue(float* peak) = 0;
};
inline const IID& iidAudioMeterInformation() {
    static const IID value = {0xC02216F6, 0x8C67, 0x4B5B, {0x9D, 0x00, 0xD0, 0x08, 0xE7, 0x3E, 0x00, 0x64}};
    return value;
}

/// combase.dll 里的 WinRT 函数（动态取，免得改链接参数）
struct WinRtApi {
    using RoInitializeFn = HRESULT(WINAPI*)(RO_INIT_TYPE);
    using RoUninitializeFn = void(WINAPI*)();
    using RoGetActivationFactoryFn = HRESULT(WINAPI*)(HSTRING, REFIID, void**);
    using WindowsCreateStringFn = HRESULT(WINAPI*)(LPCWSTR, UINT32, HSTRING*);
    using WindowsDeleteStringFn = HRESULT(WINAPI*)(HSTRING);
    using WindowsGetStringRawBufferFn = PCWSTR(WINAPI*)(HSTRING, UINT32*);

    RoInitializeFn roInitialize = nullptr;
    RoUninitializeFn roUninitialize = nullptr;
    RoGetActivationFactoryFn roGetActivationFactory = nullptr;
    WindowsCreateStringFn createString = nullptr;
    WindowsDeleteStringFn deleteString = nullptr;
    WindowsGetStringRawBufferFn rawBuffer = nullptr;

    bool loaded() const {
        return roInitialize && roUninitialize && roGetActivationFactory && createString && deleteString && rawBuffer;
    }

    static const WinRtApi& shared() {
        static const WinRtApi api = [] {
            WinRtApi a;
            HMODULE module = LoadLibraryW(L"combase.dll");
            if (module == nullptr) return a;
            a.roInitialize = reinterpret_cast<RoInitializeFn>(reinterpret_cast<void*>(GetProcAddress(module, "RoInitialize")));
            a.roUninitialize = reinterpret_cast<RoUninitializeFn>(reinterpret_cast<void*>(GetProcAddress(module, "RoUninitialize")));
            a.roGetActivationFactory =
                reinterpret_cast<RoGetActivationFactoryFn>(reinterpret_cast<void*>(GetProcAddress(module, "RoGetActivationFactory")));
            a.createString = reinterpret_cast<WindowsCreateStringFn>(reinterpret_cast<void*>(GetProcAddress(module, "WindowsCreateString")));
            a.deleteString = reinterpret_cast<WindowsDeleteStringFn>(reinterpret_cast<void*>(GetProcAddress(module, "WindowsDeleteString")));
            a.rawBuffer =
                reinterpret_cast<WindowsGetStringRawBufferFn>(reinterpret_cast<void*>(GetProcAddress(module, "WindowsGetStringRawBuffer")));
            return a;
        }();
        return api;
    }

    /// 取走 HSTRING 并释放
    std::string take(HSTRING value) const {
        if (value == nullptr) return {};
        UINT32 length = 0;
        const PCWSTR raw = rawBuffer(value, &length);
        std::string out = audiowin::toUTF8(raw, static_cast<int>(length));
        deleteString(value);
        return out;
    }
};

/// 等异步操作完成（轮询 IAsyncInfo.Status，最多 timeoutMs）；完成就取结果，超时就取消。
/// 不注册 Completed 回调：回调接口是参数化的，要自己实现 QueryInterface 和参数化 IID，轮询在后台线程上更省事
template <typename T>
audiowin::ComRef<T> awaitResult(IAsyncOperationRaw* operation, DWORD timeoutMs) {
    audiowin::ComRef<T> result;
    if (operation == nullptr) return result;
    audiowin::ComRef<IAsyncInfoRaw> info;
    if (FAILED(operation->QueryInterface(iidAsyncInfo(), info.putVoid())) || !info) return result;
    const ULONGLONG deadline = GetTickCount64() + timeoutMs;
    INT32 status = 0;
    while (SUCCEEDED(info->get_Status(&status)) && status == 0 && GetTickCount64() < deadline) Sleep(5);
    if (status == 1) {
        operation->GetResults(result.putVoid());
    } else if (status == 0) {
        info->Cancel();
    }
    info->Close();
    return result;
}

}  // namespace smtc_abi

/// 后台线程每秒采一次 SMTC 会话 + 出声进程；UI 线程用 take() 取最新一份（或收到 notifyMessage 后取）
class MediaSessionWin {
public:
    struct Result {
        std::vector<PlayerSession> sessions;
        /// nullopt = 枚举音频会话失败（退回 deviceRunning）
        std::optional<std::vector<std::string>> outputting;
        bool deviceRunning = false;
        bool smtcAvailable = false;
    };

    MediaSessionWin() = default;
    ~MediaSessionWin() { stop(); }
    MediaSessionWin(const MediaSessionWin&) = delete;
    MediaSessionWin& operator=(const MediaSessionWin&) = delete;

    /// notifyWindow 非空时，每采到一份就 PostMessage(notifyWindow, notifyMessage)，UI 线程可以不必每帧来取
    void start(HWND notifyWindow = nullptr, UINT notifyMessage = 0, double interval = 1.0) {
        if (thread_.joinable()) return;
        notifyWindow_ = notifyWindow;
        notifyMessage_ = notifyMessage;
        interval_ = interval;
        {
            std::lock_guard<std::mutex> guard(mutex_);
            stopping_ = false;
        }
        thread_ = std::thread([this] { run(); });
    }

    void stop() {
        if (!thread_.joinable()) return;
        {
            std::lock_guard<std::mutex> guard(mutex_);
            stopping_ = true;
        }
        cv_.notify_all();
        thread_.join();
    }

    /// UI 线程：有新结果就拷出来并返回 true
    bool take(Result& out) {
        std::lock_guard<std::mutex> guard(mutex_);
        if (!fresh_) return false;
        out = latest_;
        fresh_ = false;
        return true;
    }

private:
    std::thread thread_;
    std::mutex mutex_;
    std::condition_variable cv_;
    bool stopping_ = false;
    bool fresh_ = false;
    Result latest_;
    HWND notifyWindow_ = nullptr;
    UINT notifyMessage_ = 0;
    double interval_ = 1.0;

    // 采集线程
    audiowin::ComRef<smtc_abi::ISessionManager> manager_;
    int managerRetryIn_ = 0;
    /// pid → (标识, 取到的时刻)：30 秒过期，防 pid 被别的进程复用
    std::unordered_map<DWORD, std::pair<std::string, ULONGLONG>> processNames_;

    void run() {
        const smtc_abi::WinRtApi& api = smtc_abi::WinRtApi::shared();
        bool roInitialized = false;
        if (api.loaded()) {
            const HRESULT hr = api.roInitialize(RO_INIT_MULTITHREADED);
            roInitialized = SUCCEEDED(hr);
        }
        if (!roInitialized) audiowin::ensureMTA();

        std::unique_lock<std::mutex> lock(mutex_);
        while (!stopping_) {
            lock.unlock();
            Result result;
            result.outputting = probeAudioSessions(result.deviceRunning);
            result.smtcAvailable = querySessions(api, result.sessions);
            lock.lock();
            latest_ = std::move(result);
            fresh_ = true;
            if (notifyWindow_) PostMessageW(notifyWindow_, notifyMessage_, 0, 0);
            cv_.wait_for(lock, std::chrono::duration<double>(interval_), [this] { return stopping_; });
        }
        lock.unlock();
        manager_.reset();
        if (roInitialized) api.roUninitialize();
    }

    // MARK: SMTC

    bool ensureManager(const smtc_abi::WinRtApi& api) {
        using namespace smtc_abi;
        if (manager_) return true;
        if (!api.loaded()) return false;
        // 失败后隔一会儿再试（系统媒体服务可能还没起来）
        if (managerRetryIn_ > 0) {
            --managerRetryIn_;
            return false;
        }
        managerRetryIn_ = 10;
        static const wchar_t className[] = L"Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager";
        HSTRING name = nullptr;
        if (FAILED(api.createString(className, static_cast<UINT32>(wcslen(className)), &name))) return false;
        audiowin::ComRef<ISessionManagerStatics> statics;
        const HRESULT hr = api.roGetActivationFactory(name, iidSessionManagerStatics(), statics.putVoid());
        api.deleteString(name);
        if (FAILED(hr) || !statics) return false;
        audiowin::ComRef<IAsyncOperationRaw> operation;
        if (FAILED(statics->RequestAsync(operation.put())) || !operation) return false;
        manager_ = awaitResult<ISessionManager>(operation.get(), 2000);
        if (manager_) managerRetryIn_ = 0;
        return static_cast<bool>(manager_);
    }

    bool querySessions(const smtc_abi::WinRtApi& api, std::vector<PlayerSession>& out) {
        using namespace smtc_abi;
        if (!ensureManager(api)) return false;
        audiowin::ComRef<IVectorViewRaw> list;
        if (FAILED(manager_->GetSessions(list.put())) || !list) {
            manager_.reset();  // 服务重启过：下次重新取
            return false;
        }
        UINT32 count = 0;
        list->get_Size(&count);
        for (UINT32 i = 0; i < count && i < 32; ++i) {
            audiowin::ComRef<ISession> session;
            if (FAILED(list->GetAt(i, session.putVoid())) || !session) continue;
            HSTRING idValue = nullptr;
            if (FAILED(session->get_SourceAppUserModelId(&idValue))) continue;
            PlayerSession entry;
            entry.appID = api.take(idValue);
            // 浏览器等非音乐播放器的会话不参与判定（MusicMonitor 也会过滤），省掉取歌名的异步调用
            if (!MusicMonitor::isMusicBundle(entry.appID)) continue;
            audiowin::ComRef<IPlaybackInfo> playback;
            INT32 status = 0;
            if (SUCCEEDED(session->GetPlaybackInfo(playback.put())) && playback) playback->get_PlaybackStatus(&status);
            entry.playing = status == playbackStatusPlaying;
            audiowin::ComRef<IAsyncOperationRaw> operation;
            if (SUCCEEDED(session->TryGetMediaPropertiesAsync(operation.put())) && operation) {
                audiowin::ComRef<IMediaProperties> props = awaitResult<IMediaProperties>(operation.get(), 300);
                if (props) {
                    HSTRING title = nullptr, artist = nullptr;
                    if (SUCCEEDED(props->get_Title(&title))) entry.title = api.take(title);
                    if (SUCCEEDED(props->get_Artist(&artist))) {
                        const std::string text = api.take(artist);
                        if (!text.empty()) entry.artist = text;
                    }
                }
            }
            out.push_back(std::move(entry));
        }
        return true;
    }

    // MARK: 音频会话

    /// 所有活动输出设备上，状态 Active 且峰值 > 0 的进程标识（"包族名|exe" 或 "exe"，小写），不含本进程和系统提示音
    std::optional<std::vector<std::string>> probeAudioSessions(bool& deviceRunning) {
        using audiowin::ComRef;
        deviceRunning = false;
        ComRef<IMMDeviceEnumerator> enumerator = audiowin::makeDeviceEnumerator();
        if (!enumerator) return std::nullopt;
        ComRef<IMMDeviceCollection> devices;
        if (FAILED(enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, devices.put())) || !devices) return std::nullopt;
        UINT deviceCount = 0;
        devices->GetCount(&deviceCount);
        const DWORD self = GetCurrentProcessId();
        std::vector<std::string> ids;
        for (UINT d = 0; d < deviceCount; ++d) {
            ComRef<IMMDevice> device;
            if (FAILED(devices->Item(d, device.put())) || !device) continue;
            ComRef<IAudioSessionManager2> manager;
            if (FAILED(device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr, manager.putVoid())) || !manager) continue;
            ComRef<IAudioSessionEnumerator> sessions;
            if (FAILED(manager->GetSessionEnumerator(sessions.put())) || !sessions) continue;
            int sessionCount = 0;
            sessions->GetCount(&sessionCount);
            for (int i = 0; i < sessionCount; ++i) {
                ComRef<IAudioSessionControl> control;
                if (FAILED(sessions->GetSession(i, control.put())) || !control) continue;
                AudioSessionState state = AudioSessionStateInactive;
                if (FAILED(control->GetState(&state)) || state != AudioSessionStateActive) continue;
                ComRef<smtc_abi::IAudioMeterInformationRaw> meter =
                    control.query<smtc_abi::IAudioMeterInformationRaw>(smtc_abi::iidAudioMeterInformation());
                float peak = 0;
                if (!meter || FAILED(meter->GetPeakValue(&peak)) || !(peak > 0)) continue;
                deviceRunning = true;
                ComRef<IAudioSessionControl2> control2 = control.query<IAudioSessionControl2>(__uuidof(IAudioSessionControl2));
                if (!control2 || control2->IsSystemSoundsSession() == S_OK) continue;
                DWORD pid = 0;
                if (FAILED(control2->GetProcessId(&pid)) || pid == 0 || pid == self) continue;
                ids.push_back(processIdentity(pid));
            }
        }
        if (processNames_.size() > 256) processNames_.clear();
        return ids;
    }

    /// 进程标识：打包应用 "包族名|exe"，普通程序 "exe"（小写）。没有名字的记为 "unknown.process"（同 macOS）
    std::string processIdentity(DWORD pid) {
        const ULONGLONG nowTick = GetTickCount64();
        auto cached = processNames_.find(pid);
        if (cached != processNames_.end() && nowTick - cached->second.second < 30000) return cached->second.first;
        std::string identity = "unknown.process";
        HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
        if (process != nullptr) {
            wchar_t path[MAX_PATH * 2];
            DWORD size = static_cast<DWORD>(sizeof(path) / sizeof(path[0]));
            if (QueryFullProcessImageNameW(process, 0, path, &size)) {
                const wchar_t* base = path;
                for (const wchar_t* p = path; *p; ++p) {
                    if (*p == L'\\' || *p == L'/') base = p + 1;
                }
                identity = audiowin::toUTF8(base);
            }
            using GetPackageFamilyNameFn = LONG(WINAPI*)(HANDLE, UINT32*, PWSTR);
            static const GetPackageFamilyNameFn getFamily = reinterpret_cast<GetPackageFamilyNameFn>(
                reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "GetPackageFamilyName")));
            if (getFamily) {
                wchar_t family[256];
                UINT32 length = static_cast<UINT32>(sizeof(family) / sizeof(family[0]));
                if (getFamily(process, &length, family) == ERROR_SUCCESS) identity = audiowin::toUTF8(family) + "|" + identity;
            }
            CloseHandle(process);
        }
        identity = MusicMonitor::lowercased(identity);
        processNames_[pid] = std::make_pair(identity, nowTick);
        return identity;
    }
};

}  // namespace coolcat
