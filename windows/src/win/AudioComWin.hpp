#pragma once
// 音乐功能（AudioLoopbackWin / MediaSessionWin）共用的 COM 小工具：智能指针、UTF-16 → UTF-8、按线程初始化 MTA。
// 调用方要先 include <winsock2.h>（如有）和 <windows.h>。需要链接 ole32（MSVC 由下面的 pragma 自动带上；mingw 加 -lole32）。
#include <windows.h>
#include <objbase.h>
#include <functional>
#include <string>
#include <thread>
#include <utility>

#ifdef _MSC_VER
#pragma comment(lib, "ole32.lib")
#endif

namespace coolcat {
namespace audiowin {

/// 最小的 COM 智能指针（不依赖 WRL / ATL，mingw 和 MSVC 都能编）
template <typename T>
class ComRef {
public:
    ComRef() = default;
    ComRef(const ComRef& other) : ptr_(other.ptr_) {
        if (ptr_) ptr_->AddRef();
    }
    ComRef(ComRef&& other) noexcept : ptr_(other.ptr_) { other.ptr_ = nullptr; }
    ComRef& operator=(ComRef other) noexcept {
        std::swap(ptr_, other.ptr_);
        return *this;
    }
    ~ComRef() { reset(); }

    /// 接管一个已经 AddRef 过的指针
    static ComRef attach(T* raw) {
        ComRef ref;
        ref.ptr_ = raw;
        return ref;
    }

    void reset() {
        if (ptr_) ptr_->Release();
        ptr_ = nullptr;
    }
    T* get() const { return ptr_; }
    T* operator->() const { return ptr_; }
    explicit operator bool() const { return ptr_ != nullptr; }
    /// 给 out 参数用：先释放旧值
    T** put() {
        reset();
        return &ptr_;
    }
    void** putVoid() { return reinterpret_cast<void**>(put()); }

    template <typename U>
    ComRef<U> query(REFIID iid) const {
        ComRef<U> out;
        if (ptr_) ptr_->QueryInterface(iid, out.putVoid());
        return out;
    }

private:
    T* ptr_ = nullptr;
};

inline std::string toUTF8(const wchar_t* text, int length = -1) {
    if (text == nullptr || length == 0) return {};
    const int size = WideCharToMultiByte(CP_UTF8, 0, text, length, nullptr, 0, nullptr, nullptr);
    if (size <= 0) return {};
    std::string out(static_cast<size_t>(size), '\0');
    WideCharToMultiByte(CP_UTF8, 0, text, length, &out[0], size, nullptr, nullptr);
    if (length < 0 && !out.empty() && out.back() == '\0') out.pop_back();
    return out;
}

inline std::wstring toUTF16(const std::string& text) {
    if (text.empty()) return {};
    const int size = MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
    std::wstring out(static_cast<size_t>(size), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), &out[0], size);
    return out;
}

/// 本线程进 MTA（每个线程一次，线程退出时配对 CoUninitialize）。只在我们自己的工作线程上调：
/// UI 线程的套间由 App 决定（Shell / 拖放要 STA），这里不去碰
inline void ensureMTA() {
    struct Apartment {
        HRESULT hr;
        Apartment() : hr(CoInitializeEx(nullptr, COINIT_MULTITHREADED)) {}
        ~Apartment() {
            if (SUCCEEDED(hr)) CoUninitialize();
        }
    };
    thread_local Apartment apartment;
    (void)apartment;
}

/// 在一个临时 MTA 线程上同步执行（给 UI 线程用：MMDevice 对象是自由线程的，但不能替 UI 线程决定套间）
inline void runInMTA(const std::function<void()>& work) {
    std::thread worker([&work] {
        ensureMTA();
        work();
    });
    worker.join();
}

}  // namespace audiowin
}  // namespace coolcat
