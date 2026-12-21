#pragma once
// 从 Sources/VisitNetwork.swift 翻译：局域网里登记自己、发现同事的小猫、收发串门消息（Windows 实现）。
//
// macOS → Windows 对照：
//   NWListener(.tcp) + service      → Winsock 监听套接字（临时端口）+ DnsServiceRegister（windns.h，Win10 1809+）
//   NWBrowser(.bonjourWithTXTRecord) → DnsServiceBrowse 找实例名 → DnsServiceResolve 拿主机、端口、TXT、地址
//   NWConnection(.tcp)              → 非阻塞 Winsock TCP，后台一条 I/O 线程用 select 收发
//   DispatchQueue.main.async        → 线程安全的收件箱，UI 线程每帧调 VisitNetwork::pump() 把回调取出来执行
//
// 线程模型（一定要看）：
//   · VisitNetwork、VisitLink 的公开方法和所有回调（onPeersChanged / onIncoming / onStatusChanged / onMessage /
//     onClose）都只在 UI 线程上用；回调只会从 pump() 里发出来。App 每帧（或者 30～60 ms 一次的定时器里）调一次 pump()。
//   · DNS-SD 的回调在系统线程池里来：只把数据拷出来、释放系统给的结构、丢进收件箱，不碰任何 UI 侧状态。
//     给系统的 context 不是指针而是一个令牌（CallbackRegistry），对象没了以后迟到的回调查不到令牌，直接丢掉。
//   · 套接字只在 I/O 线程里读写；UI 线程发命令（连谁、发什么、关谁）给它，它把收到的字节、断开、发完等事件丢进收件箱。
//     解析 JSON（VisitMessage::drain）和 Swift 一样在 UI 线程上做。
//   · 别在 VisitNetwork 自己的回调里销毁 VisitNetwork；VisitLink 可以在自己的回调里放掉（派发时会先持有一份）。
//
// 头文件顺序：<winsock2.h> 必须在 <windows.h> 之前（否则 MSVC 下 winsock.h 和 winsock2.h 冲突，MinGW 会警告），
// 或者在 include <windows.h> 前定义 WIN32_LEAN_AND_MEAN。
//
// 链接库：ws2_32、dnsapi、iphlpapi。MSVC 靠下面的 #pragma comment 自动链接；MinGW 要在命令行加
//   -lws2_32 -ldnsapi -liphlpapi
//
// Windows 防火墙：第一次在非回环地址上 listen() 时，Windows 可能弹「允许 CoolCat 通过防火墙」。用户点了取消，
// 别的电脑连不进来（Mac 看得见这台 Windows，但去串门会一直敲不开门）。这里不偷偷加防火墙规则。
// 另外网络类型是「公用」时 mDNS 可能被挡，最好设成「专用」。
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <windns.h>
#include <iphlpapi.h>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <functional>
#include <iterator>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <random>
#include <string>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>
#include "../core/VisitProtocol.hpp"
#include "CloudVisitWin.hpp"

#if defined(_MSC_VER)
#pragma comment(lib, "ws2_32.lib")
#pragma comment(lib, "dnsapi.lib")
#pragma comment(lib, "iphlpapi.lib")
#endif

namespace coolcat {

namespace visitnet {

// MARK: - 小工具

inline double clockNow() { return mediaTime(); }

inline std::wstring widen(const std::string& text) {
    if (text.empty()) return {};
    const int count = MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
    if (count <= 0) return {};
    std::wstring out(static_cast<size_t>(count), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), out.data(), count);
    return out;
}

inline std::string narrow(const wchar_t* text, size_t length) {
    if (!text || length == 0) return {};
    const int count = WideCharToMultiByte(CP_UTF8, 0, text, static_cast<int>(length), nullptr, 0, nullptr, nullptr);
    if (count <= 0) return {};
    std::string out(static_cast<size_t>(count), '\0');
    WideCharToMultiByte(CP_UTF8, 0, text, static_cast<int>(length), out.data(), count, nullptr, nullptr);
    return out;
}

/// DnsService* 受理了、结果稍后在回调里来（有的返回 DWORD，有的返回 DNS_STATUS，统一比较）
inline bool isPending(long status) { return status == DNS_REQUEST_PENDING; }

inline std::string narrow(const wchar_t* text) { return text ? narrow(text, wcslen(text)) : std::string(); }
inline std::string narrow(const std::wstring& text) { return narrow(text.data(), text.size()); }

/// DNS 名字比较用：去掉末尾的点，ASCII 转小写（mDNS 名字大小写不敏感）
inline std::wstring dnsKey(const wchar_t* name) {
    std::wstring key = name ? name : L"";
    while (!key.empty() && key.back() == L'.') key.pop_back();
    for (auto& c : key) {
        if (c >= L'A' && c <= L'Z') c = static_cast<wchar_t>(c - L'A' + L'a');
    }
    return key;
}

/// 系统错误码 → 一句人话（跟着系统语言），后面带上错误码方便查
inline std::string errorText(DWORD code) {
    wchar_t* buffer = nullptr;
    const DWORD length = FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
                                            FORMAT_MESSAGE_IGNORE_INSERTS,
                                        nullptr, code, 0, reinterpret_cast<LPWSTR>(&buffer), 0, nullptr);
    std::string text;
    if (length > 0 && buffer) text = narrow(buffer, length);
    if (buffer) LocalFree(buffer);
    while (!text.empty() && (text.back() == '\n' || text.back() == '\r' || text.back() == ' ' || text.back() == '.')) {
        text.pop_back();
    }
    // 中文系统的句号
    if (text.size() >= 3 && text.compare(text.size() - 3, 3, "。") == 0) text.resize(text.size() - 3);
    const std::string codeText = "（错误 " + std::to_string(code) + "）";
    return text.empty() ? codeText : text + codeText;
}

// MARK: - 收件箱（后台线程 → UI 线程）

struct BrowseHit {
    /// 完整实例名，比如 CoolCat-1A2B3C4D._coolcat._tcp.local
    std::wstring instance;
    DWORD ttl = 0;
    /// PTR：发现（ttl > 0）或告别（ttl 0）；否则是这个实例的 TXT（对方改了名字 / 门的时候主动广播的）
    bool pointer = false;
    std::vector<std::pair<std::string, std::string>> txt;
};

struct ResolvedService {
    std::string host;
    uint16_t port = 0;
    /// 数字地址，IPv4 在前；IPv6 链路本地地址带 %网卡序号
    std::vector<std::string> addresses;
    std::vector<std::pair<std::string, std::string>> txt;
};

struct NetEvent {
    enum class Type {
        linkIncoming,    // 有人连进来了（text = 对方地址）
        linkReceived,    // 收到字节（text）
        linkClosed,      // 断了（对方关了、出错了、cancelConnection）
        linkConnected,   // 连出去的连上了（Swift 的 NWConnection .ready）
        linkSent,        // send(thenClose: true) 那条发完了
        letterSent,      // 直连正文已写完，id 是发送账号，交给主线程在本机检查
        listenerFailed,  // 监听坏了（status）
        browseResults,
        browseFailed,
        resolved,        // status 0 = 成功（service）
        registered,
        deregistered,
        networkChanged,
    };
    Type type = Type::networkChanged;
    uint64_t id = 0;
    DWORD status = 0;
    std::string text;
    std::vector<BrowseHit> hits;
    ResolvedService service;
};

class Mailbox {
public:
    void post(NetEvent event) {
        std::lock_guard<std::mutex> lock(mutex_);
        events_.push_back(std::move(event));
    }

    std::vector<NetEvent> take() {
        std::lock_guard<std::mutex> lock(mutex_);
        std::vector<NetEvent> out;
        out.swap(events_);
        return out;
    }

private:
    std::mutex mutex_;
    std::vector<NetEvent> events_;
};

/// 等一个系统回调（注销登记时用：退出前等「再见」包发出去）
struct Completion {
    void signal() {
        {
            std::lock_guard<std::mutex> lock(mutex);
            done = true;
        }
        condition.notify_all();
    }
    bool isDone() {
        std::lock_guard<std::mutex> lock(mutex);
        return done;
    }
    bool waitUntil(std::chrono::steady_clock::time_point deadline) {
        std::unique_lock<std::mutex> lock(mutex);
        return condition.wait_until(lock, deadline, [this] { return done; });
    }

    std::mutex mutex;
    std::condition_variable condition;
    bool done = false;
};

// MARK: - 系统回调的令牌表

/// 给 DNS-SD / 网卡变化回调的 context 是令牌，不是对象指针：取消以后系统还可能迟到地回调一次，
/// 令牌查不到就什么都不做，不会碰到已经释放的对象。
struct CallbackRoute {
    std::weak_ptr<Mailbox> mailbox;
    NetEvent::Type type = NetEvent::Type::networkChanged;
    uint64_t opId = 0;
    std::shared_ptr<Completion> completion;
};

class CallbackRegistry {
public:
    /// 故意不释放：进程退出时系统线程池可能还在回调，静态对象析构了就会踩到
    static CallbackRegistry& shared() {
        static CallbackRegistry* registry = new CallbackRegistry();
        return *registry;
    }

    void* add(CallbackRoute route) {
        std::lock_guard<std::mutex> lock(mutex_);
        const uintptr_t token = next_++;
        routes_.emplace(token, std::move(route));
        return reinterpret_cast<void*>(token);
    }

    void remove(void* token) {
        if (!token) return;
        std::lock_guard<std::mutex> lock(mutex_);
        routes_.erase(reinterpret_cast<uintptr_t>(token));
    }

    std::optional<CallbackRoute> find(void* token) {
        std::lock_guard<std::mutex> lock(mutex_);
        const auto it = routes_.find(reinterpret_cast<uintptr_t>(token));
        if (it == routes_.end()) return std::nullopt;
        return it->second;
    }

    /// 我们自己 DnsServiceConstructInstance 出来的实例：登记回调万一把它原样递回来，不能在回调里释放
    void addOwnInstance(const void* instance) {
        std::lock_guard<std::mutex> lock(mutex_);
        ownInstances_.insert(instance);
    }
    void removeOwnInstance(const void* instance) {
        std::lock_guard<std::mutex> lock(mutex_);
        ownInstances_.erase(instance);
    }
    bool isOwnInstance(const void* instance) {
        std::lock_guard<std::mutex> lock(mutex_);
        return ownInstances_.count(instance) > 0;
    }

private:
    std::mutex mutex_;
    uintptr_t next_ = 1;
    std::unordered_map<uintptr_t, CallbackRoute> routes_;
    std::unordered_set<const void*> ownInstances_;
};

inline void deliver(const CallbackRoute& route, NetEvent&& event) {
    if (auto mailbox = route.mailbox.lock()) mailbox->post(std::move(event));
    if (route.completion) route.completion->signal();
}

inline std::vector<std::pair<std::string, std::string>> parseTxtStrings(const DNS_TXT_DATAW& data) {
    std::vector<std::pair<std::string, std::string>> out;
    for (DWORD i = 0; i < data.dwStringCount; ++i) {
        const std::string entry = narrow(data.pStringArray[i]);
        if (entry.empty()) continue;
        const size_t equals = entry.find('=');
        if (equals == std::string::npos) {
            out.emplace_back(entry, "");
        } else if (equals > 0) {
            out.emplace_back(entry.substr(0, equals), entry.substr(equals + 1));
        }
    }
    return out;
}

/// 服务类型的完整查询名
inline const std::wstring& serviceQueryName() {
    static const std::wstring name = widen(VisitService::type) + L".local";
    return name;
}

// 以下回调都在系统线程池里跑：不能让异常飞出去，系统给的结构一律在这里释放

inline VOID WINAPI browseCallback(DWORD status, PVOID context, PDNS_RECORD records) {
    try {
        const auto route = CallbackRegistry::shared().find(context);
        if (route && status != ERROR_CANCELLED) {
            NetEvent event;
            event.type = status == ERROR_SUCCESS ? NetEvent::Type::browseResults : NetEvent::Type::browseFailed;
            event.id = route->opId;
            event.status = status;
            const std::wstring serviceKey = dnsKey(serviceQueryName().c_str());
            // DnsServiceBrowse 只有宽字符版：不管 App 有没有定义 UNICODE，记录都按 DNS_RECORDW 读
            for (auto record = reinterpret_cast<PDNS_RECORDW>(records); record; record = record->pNext) {
                if (record->wType == DNS_TYPE_PTR && record->Data.PTR.pNameHost &&
                    dnsKey(record->pName) == serviceKey) {
                    BrowseHit hit;
                    hit.instance = record->Data.PTR.pNameHost;
                    hit.ttl = record->dwTtl;
                    hit.pointer = true;
                    event.hits.push_back(std::move(hit));
                } else if (record->wType == DNS_TYPE_TEXT && record->pName) {
                    BrowseHit hit;
                    hit.instance = record->pName;
                    hit.ttl = record->dwTtl;
                    hit.txt = parseTxtStrings(record->Data.TXT);
                    event.hits.push_back(std::move(hit));
                }
            }
            deliver(*route, std::move(event));
        }
    } catch (...) {
    }
    if (records) DnsFree(records, DnsFreeRecordList);
}

inline void copyService(const DNS_SERVICE_INSTANCE& instance, ResolvedService& out) {
    out.host = narrow(instance.pszHostName);
    out.port = instance.wPort;
    char text[INET6_ADDRSTRLEN] = {};
    if (instance.ip4Address && *instance.ip4Address != 0) {
        in_addr address{};
        // IP4_ADDRESS 是网络字节序
        address.s_addr = *instance.ip4Address;
        if (inet_ntop(AF_INET, &address, text, sizeof(text))) out.addresses.emplace_back(text);
    }
    if (instance.ip6Address) {
        in6_addr address{};
        std::memcpy(&address, instance.ip6Address->IP6Byte, sizeof(address));
        static const in6_addr zero{};
        if (std::memcmp(&address, &zero, sizeof(address)) != 0 &&
            inet_ntop(AF_INET6, &address, text, sizeof(text))) {
            std::string value = text;
            // fe80::/10 链路本地地址要带网卡序号才连得上
            const bool linkLocal = address.s6_addr[0] == 0xfe && (address.s6_addr[1] & 0xc0) == 0x80;
            if (linkLocal && instance.dwInterfaceIndex != 0) value += "%" + std::to_string(instance.dwInterfaceIndex);
            out.addresses.push_back(std::move(value));
        }
    }
    for (DWORD i = 0; i < instance.dwPropertyCount; ++i) {
        if (!instance.keys || !instance.keys[i]) continue;
        const std::string key = narrow(instance.keys[i]);
        if (key.empty()) continue;
        out.txt.emplace_back(key, instance.values ? narrow(instance.values[i]) : std::string());
    }
}

inline VOID WINAPI resolveCallback(DWORD status, PVOID context, PDNS_SERVICE_INSTANCE instance) {
    try {
        const auto route = CallbackRegistry::shared().find(context);
        if (route) {
            NetEvent event;
            event.type = NetEvent::Type::resolved;
            event.id = route->opId;
            event.status = status;
            if (status == ERROR_SUCCESS && instance) {
                copyService(*instance, event.service);
            } else if (status == ERROR_SUCCESS) {
                event.status = ERROR_NOT_FOUND;
            }
            deliver(*route, std::move(event));
        }
    } catch (...) {
    }
    if (instance) DnsServiceFreeInstance(instance);
}

/// 登记和注销共用一个完成回调：令牌（route.type）分得清是哪一种
inline VOID WINAPI registerCallback(DWORD status, PVOID context, PDNS_SERVICE_INSTANCE instance) {
    try {
        const auto route = CallbackRegistry::shared().find(context);
        if (route) {
            NetEvent event;
            event.type = route->type;
            event.id = route->opId;
            event.status = status;
            deliver(*route, std::move(event));
        }
    } catch (...) {
    }
    // 回调给的实例要由调用方释放；万一系统递回来的是我们自己构造的那份，留给 RegisterOp 去释放
    if (instance && !CallbackRegistry::shared().isOwnInstance(instance)) DnsServiceFreeInstance(instance);
}

inline VOID NETIOAPI_API_ addressCallback(PVOID context, PMIB_UNICASTIPADDRESS_ROW, MIB_NOTIFICATION_TYPE type) {
    // 只关心地址增删（换 Wi-Fi、插拔网线、拿到新 DHCP 地址）；参数变化（DAD 状态、租期）太频繁，不管
    if (type != MibAddInstance && type != MibDeleteInstance) return;
    try {
        const auto route = CallbackRegistry::shared().find(context);
        if (route) {
            NetEvent event;
            event.type = NetEvent::Type::networkChanged;
            deliver(*route, std::move(event));
        }
    } catch (...) {
    }
}

// MARK: - DNS-SD 操作（只在 UI 线程上建、取消、释放）

struct DnsOp {
    virtual ~DnsOp() = default;
};

struct BrowseOp final : DnsOp {
    uint64_t id = 0;
    void* token = nullptr;
    std::wstring query;
    DNS_SERVICE_BROWSE_REQUEST request{};
    DNS_SERVICE_CANCEL cancel{};
    ~BrowseOp() override { CallbackRegistry::shared().remove(token); }
};

struct ResolveOp final : DnsOp {
    uint64_t id = 0;
    void* token = nullptr;
    /// discovered_ 里的键
    std::wstring key;
    std::vector<wchar_t> name;
    DNS_SERVICE_RESOLVE_REQUEST request{};
    DNS_SERVICE_CANCEL cancel{};
    double startedAt = 0;
    ~ResolveOp() override { CallbackRegistry::shared().remove(token); }
};

struct RegisterOp final : DnsOp {
    enum class State { registering, registered, deregistering };
    uint64_t id = 0;
    State state = State::registering;
    void* registerToken = nullptr;
    void* deregisterToken = nullptr;
    /// 登记的内容：和 advertisedName_ / advertisedDoor_ 不一样了就重新登记
    std::string name;
    VisitDoorMode door = VisitDoorMode::open;
    std::wstring instanceName;
    std::wstring hostName;
    std::vector<std::wstring> keys;
    std::vector<std::wstring> values;
    PDNS_SERVICE_INSTANCE instance = nullptr;
    DNS_SERVICE_REGISTER_REQUEST request{};
    DNS_SERVICE_CANCEL cancel{};
    std::shared_ptr<Completion> deregistered = std::make_shared<Completion>();
    double deregisterStartedAt = 0;

    ~RegisterOp() override {
        CallbackRegistry::shared().remove(registerToken);
        CallbackRegistry::shared().remove(deregisterToken);
        if (instance) {
            CallbackRegistry::shared().removeOwnInstance(instance);
            DnsServiceFreeInstance(instance);
        }
    }
};

// MARK: - 传输层（I/O 线程）

struct SocketAddress {
    sockaddr_storage storage{};
    int length = 0;
    int family = AF_UNSPEC;
};

/// "192.168.1.5" / "fe80::1%12" → sockaddr（纯数字，不查 DNS，不阻塞）
inline std::optional<SocketAddress> parseNumericAddress(const std::string& text, uint16_t port) {
    SocketAddress out;
    std::string host = text;
    unsigned long scope = 0;
    const size_t percent = host.find('%');
    if (percent != std::string::npos) {
        scope = std::strtoul(host.c_str() + percent + 1, nullptr, 10);
        host.resize(percent);
    }
    auto* v4 = reinterpret_cast<sockaddr_in*>(&out.storage);
    if (inet_pton(AF_INET, host.c_str(), &v4->sin_addr) == 1) {
        v4->sin_family = AF_INET;
        v4->sin_port = htons(port);
        out.length = sizeof(sockaddr_in);
        out.family = AF_INET;
        return out;
    }
    out.storage = sockaddr_storage{};
    auto* v6 = reinterpret_cast<sockaddr_in6*>(&out.storage);
    if (inet_pton(AF_INET6, host.c_str(), &v6->sin6_addr) == 1) {
        v6->sin6_family = AF_INET6;
        v6->sin6_port = htons(port);
        v6->sin6_scope_id = scope;
        out.length = sizeof(sockaddr_in6);
        out.family = AF_INET6;
        return out;
    }
    return std::nullopt;
}

inline std::string describeAddress(const sockaddr_storage& storage) {
    char text[INET6_ADDRSTRLEN] = {};
    if (storage.ss_family == AF_INET) {
        const auto* v4 = reinterpret_cast<const sockaddr_in*>(&storage);
        if (inet_ntop(AF_INET, &v4->sin_addr, text, sizeof(text))) {
            return std::string(text) + ":" + std::to_string(ntohs(v4->sin_port));
        }
    } else if (storage.ss_family == AF_INET6) {
        const auto* v6 = reinterpret_cast<const sockaddr_in6*>(&storage);
        if (inet_ntop(AF_INET6, &v6->sin6_addr, text, sizeof(text))) {
            return "[" + std::string(text) + "]:" + std::to_string(ntohs(v6->sin6_port));
        }
    }
    return "?";
}

inline void setNonBlocking(SOCKET socket) {
    u_long on = 1;
    ioctlsocket(socket, FIONBIO, &on);
}

/// 去哪儿：DnsServiceResolve 给的数字地址优先，没有就在后台查主机名（xxx.local）
struct ConnectTarget {
    std::vector<std::string> addresses;
    std::string host;
    uint16_t port = 0;
};

class VisitTransport : public std::enable_shared_from_this<VisitTransport> {
public:
    /// 每个地址最多等几秒连上
    static constexpr double connectAttemptSeconds = 4;
    /// 所有地址都连不上：歇几秒重试（NWConnection 连不上时进 .waiting 自己重试，不算断；放弃由上层的超时决定）
    static constexpr double retrySeconds = 3;
    /// select 一次最多盯 FD_SETSIZE（Windows 默认 64）个套接字：连进来的太多就直接拒掉
    static constexpr size_t maxLinks = FD_SETSIZE > 16 ? FD_SETSIZE - 8 : 8;

    explicit VisitTransport(std::weak_ptr<Mailbox> mailbox) : mailbox_(std::move(mailbox)) {
        WSADATA data{};
        wsaReady_ = WSAStartup(MAKEWORD(2, 2), &data) == 0;
    }

    ~VisitTransport() {
        shutdown();
        const SOCKET wake = wake_.exchange(INVALID_SOCKET);
        if (wake != INVALID_SOCKET) closesocket(wake);
        if (wsaReady_) WSACleanup();
    }

    VisitTransport(const VisitTransport&) = delete;
    VisitTransport& operator=(const VisitTransport&) = delete;

    bool wsaReady() const { return wsaReady_; }

    /// 第一次要用时才起 I/O 线程（只在 UI 线程上调）
    bool ensureRunning() {
        if (thread_.joinable()) return true;
        if (!wsaReady_ || stopped_) return false;
        wake_ = makeWakeSocket();
        thread_ = std::thread([this] { run(); });
        return true;
    }

    /// 停线程、关掉所有套接字（析构时自动调；只在 UI 线程上调）
    void shutdown() {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            quit_ = true;
        }
        stopped_ = true;
        wake();
        if (thread_.joinable()) thread_.join();
        // 线程没起来或者已经退了：剩下的命令里可能攥着套接字（setListener），在这里执行掉再统一关
        std::vector<std::function<void()>> leftovers;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            leftovers.swap(commands_);
        }
        for (auto& command : leftovers) command();
        closeEverything();
    }

    uint64_t newLinkId() { return nextLinkId_.fetch_add(1); }

    void setListener(SOCKET socket) {
        post([this, socket] {
            closeListenerNow();
            listener_ = socket;
        });
    }

    void closeListener() {
        post([this] { closeListenerNow(); });
    }

    void connect(uint64_t id, ConnectTarget target) {
        post([this, id, target = std::move(target)]() mutable { beginConnect(id, std::move(target)); });
    }

    void startLink(uint64_t id) {
        post([this, id] {
            const auto it = links_.find(id);
            if (it != links_.end()) it->second.started = true;
        });
    }

    void send(uint64_t id, std::string bytes, bool notifyWhenSent, int64_t sender, std::string letter) {
        post([this, id, bytes = std::move(bytes), notifyWhenSent, sender, letter = std::move(letter)]() mutable {
            const auto it = links_.find(id);
            if (it == links_.end()) return;
            it->second.writes.push_back(Outgoing{std::move(bytes), 0, notifyWhenSent, sender, std::move(letter)});
        });
    }

    /// report：关完以后要不要回一个 linkClosed（cancelConnection 要；close() 已经自己收尾了，不要）
    void closeLink(uint64_t id, bool report) {
        post([this, id, report] { dropLink(id, report, true); });
    }

private:
    struct Outgoing {
        std::string data;
        size_t offset = 0;
        bool notify = false;
        int64_t sender = -1;
        std::string letter;
    };

    enum class Phase { idle, resolving, connecting, open, waiting };

    struct IoLink {
        SOCKET socket = INVALID_SOCKET;
        Phase phase = Phase::idle;
        /// start() 之前不读不写（Swift：NWConnection.start 之前不收）
        bool started = false;
        std::vector<SocketAddress> addresses;
        size_t nextAddress = 0;
        std::string host;
        uint16_t port = 0;
        /// connecting：这次尝试的截止时间；waiting：下次重试的时间
        double deadline = 0;
        std::deque<Outgoing> writes;
        uint64_t id = 0;
        /// 连出去的（去串门）：连上了要报 linkConnected，全连不上要放弃
        bool outgoing = false;
        /// 一轮地址全试过都没连上的次数
        int failedRounds = 0;
        /// 连不上了，等 start 过就报 linkClosed（Swift 的 .waiting → close()）
        bool givenUp = false;
    };

    void post(std::function<void()> command) {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            if (quit_) return;
            commands_.push_back(std::move(command));
        }
        wake();
    }

    void postEvent(NetEvent::Type type, uint64_t id, std::string text = {}, DWORD status = 0) {
        auto mailbox = mailbox_.lock();
        if (!mailbox) return;
        NetEvent event;
        event.type = type;
        event.id = id;
        event.text = std::move(text);
        event.status = status;
        mailbox->post(std::move(event));
    }

    /// 回环 UDP 自己连自己：别的线程往里写一个字节，把卡在 select 里的 I/O 线程叫醒
    static SOCKET makeWakeSocket() {
        SOCKET socket = ::socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        if (socket == INVALID_SOCKET) return INVALID_SOCKET;
        sockaddr_in address{};
        address.sin_family = AF_INET;
        address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        address.sin_port = 0;
        int length = sizeof(address);
        if (bind(socket, reinterpret_cast<sockaddr*>(&address), sizeof(address)) != 0 ||
            getsockname(socket, reinterpret_cast<sockaddr*>(&address), &length) != 0 ||
            ::connect(socket, reinterpret_cast<sockaddr*>(&address), sizeof(address)) != 0) {
            closesocket(socket);
            return INVALID_SOCKET;
        }
        setNonBlocking(socket);
        return socket;
    }

    void wake() {
        const SOCKET socket = wake_.load();
        if (socket == INVALID_SOCKET) return;
        const char byte = 1;
        ::send(socket, &byte, 1, 0);
    }

    void run() {
        std::vector<char> buffer(64 * 1024);
        while (true) {
            std::vector<std::function<void()>> commands;
            {
                std::lock_guard<std::mutex> lock(mutex_);
                if (quit_) break;
                commands.swap(commands_);
            }
            for (auto& command : commands) command();

            const double now = clockNow();
            double nextDeadline = now + 0.5;
            serviceTimers(now, nextDeadline);

            fd_set readSet;
            fd_set writeSet;
            fd_set errorSet;
            FD_ZERO(&readSet);
            FD_ZERO(&writeSet);
            FD_ZERO(&errorSet);
            const SOCKET wakeSocket = wake_.load();
            size_t watched = 0;
            if (wakeSocket != INVALID_SOCKET) {
                FD_SET(wakeSocket, &readSet);
                ++watched;
            }
            if (listener_ != INVALID_SOCKET) {
                FD_SET(listener_, &readSet);
                ++watched;
            }
            for (auto& entry : links_) {
                IoLink& link = entry.second;
                if (link.socket == INVALID_SOCKET) continue;
                if (link.phase == Phase::connecting) {
                    FD_SET(link.socket, &writeSet);
                    FD_SET(link.socket, &errorSet);
                    ++watched;
                } else if (link.phase == Phase::open && link.started) {
                    FD_SET(link.socket, &readSet);
                    if (!link.writes.empty()) FD_SET(link.socket, &writeSet);
                    ++watched;
                }
            }
            // 没有叫醒用的套接字时只能勤快点轮询命令队列
            const double cap = wakeSocket == INVALID_SOCKET ? 0.05 : 0.5;
            const double wait = std::clamp(nextDeadline - now, 0.001, cap);
            if (watched == 0) {
                // Windows 的 select 三个集合全空会直接报错
                Sleep(static_cast<DWORD>(wait * 1000));
                continue;
            }
            timeval timeout{};
            timeout.tv_sec = static_cast<long>(wait);
            timeout.tv_usec = static_cast<long>((wait - static_cast<double>(timeout.tv_sec)) * 1'000'000);
            const int ready = select(0, &readSet, &writeSet, &errorSet, &timeout);
            if (ready == SOCKET_ERROR) {
                Sleep(10);
                continue;
            }
            if (ready == 0) continue;

            if (wakeSocket != INVALID_SOCKET && FD_ISSET(wakeSocket, &readSet)) {
                char drain[64];
                while (recv(wakeSocket, drain, sizeof(drain), 0) > 0) {
                }
            }
            // 先记下这一轮要看的连接：新接进来的下一轮再看（它们还没 start）
            std::vector<uint64_t> ids;
            ids.reserve(links_.size());
            for (const auto& entry : links_) ids.push_back(entry.first);
            if (listener_ != INVALID_SOCKET && FD_ISSET(listener_, &readSet)) acceptAll();

            for (const uint64_t id : ids) {
                auto it = links_.find(id);
                if (it == links_.end() || it->second.socket == INVALID_SOCKET) continue;
                IoLink& link = it->second;
                const SOCKET socket = link.socket;
                if (link.phase == Phase::connecting) {
                    if (FD_ISSET(socket, &errorSet)) {
                        attemptFailed(link);
                    } else if (FD_ISSET(socket, &writeSet)) {
                        int error = 0;
                        int length = sizeof(error);
                        getsockopt(socket, SOL_SOCKET, SO_ERROR, reinterpret_cast<char*>(&error), &length);
                        if (error == 0) {
                            connected(link);
                        } else {
                            attemptFailed(link);
                        }
                    }
                    continue;
                }
                if (link.phase != Phase::open || !link.started) continue;
                if (FD_ISSET(socket, &readSet) && !readFrom(id, link, buffer)) continue;
                if (FD_ISSET(socket, &writeSet)) flush(id, link);
            }
        }
        closeEverything();
    }

    void closeEverything() {
        closeListenerNow();
        for (auto& entry : links_) {
            if (entry.second.socket != INVALID_SOCKET) closesocket(entry.second.socket);
        }
        links_.clear();
    }

    void closeListenerNow() {
        if (listener_ == INVALID_SOCKET) return;
        closesocket(listener_);
        listener_ = INVALID_SOCKET;
    }

    void acceptAll() {
        while (listener_ != INVALID_SOCKET) {
            sockaddr_storage address{};
            int length = sizeof(address);
            const SOCKET socket = accept(listener_, reinterpret_cast<sockaddr*>(&address), &length);
            if (socket == INVALID_SOCKET) {
                const int error = WSAGetLastError();
                // 这几种只是这一次接不了（对方连上又马上断、句柄暂时不够），监听本身没坏
                if (error == WSAEWOULDBLOCK || error == WSAECONNRESET || error == WSAEINTR || error == WSAEMFILE ||
                    error == WSAENOBUFS) {
                    return;
                }
                postEvent(NetEvent::Type::listenerFailed, 0, {}, static_cast<DWORD>(error));
                closeListenerNow();
                return;
            }
            if (links_.size() >= maxLinks) {
                closesocket(socket);
                continue;
            }
            setNonBlocking(socket);
            const uint64_t id = newLinkId();
            IoLink link;
            link.socket = socket;
            link.phase = Phase::open;
            links_.emplace(id, std::move(link));
            postEvent(NetEvent::Type::linkIncoming, id, describeAddress(address));
        }
    }

    /// 返回 false：连接没了（已经从 links_ 里删掉）
    bool readFrom(uint64_t id, IoLink& link, std::vector<char>& buffer) {
        const int count = recv(link.socket, buffer.data(), static_cast<int>(buffer.size()), 0);
        if (count > 0) {
            postEvent(NetEvent::Type::linkReceived, id, std::string(buffer.data(), static_cast<size_t>(count)));
            return true;
        }
        if (count == SOCKET_ERROR && WSAGetLastError() == WSAEWOULDBLOCK) return true;
        // 0 = 对方关了（isComplete）；其他 = 出错了：都是断了
        dropLink(id, true, false);
        return false;
    }

    void flush(uint64_t id, IoLink& link) {
        while (!link.writes.empty()) {
            Outgoing& head = link.writes.front();
            const size_t remaining = head.data.size() - head.offset;
            const int chunk = static_cast<int>(std::min<size_t>(remaining, 1 << 20));
            const int sent = ::send(link.socket, head.data.data() + head.offset, chunk, 0);
            if (sent == SOCKET_ERROR) {
                if (WSAGetLastError() == WSAEWOULDBLOCK) return;
                dropLink(id, true, false);
                return;
            }
            head.offset += static_cast<size_t>(sent);
            if (head.offset < head.data.size()) return;
            if (head.sender>0 && !head.letter.empty())
                postEvent(NetEvent::Type::letterSent, static_cast<uint64_t>(head.sender), std::move(head.letter));
            const bool notify = head.notify;
            link.writes.pop_front();
            if (notify) postEvent(NetEvent::Type::linkSent, id);
        }
    }

    /// graceful：先 shutdown(SD_SEND)，已经交给内核的数据照样发完（bye、recall 发完再关时用得着）
    void dropLink(uint64_t id, bool report, bool graceful) {
        const auto it = links_.find(id);
        if (it == links_.end()) return;
        const bool started = it->second.started;
        if (it->second.socket != INVALID_SOCKET) {
            if (graceful) ::shutdown(it->second.socket, SD_SEND);
            closesocket(it->second.socket);
        }
        links_.erase(it);
        if (report && started) postEvent(NetEvent::Type::linkClosed, id);
    }

    void beginConnect(uint64_t id, ConnectTarget target) {
        IoLink link;
        link.id = id;
        link.outgoing = true;
        link.host = std::move(target.host);
        link.port = target.port;
        for (const auto& text : target.addresses) {
            if (auto address = parseNumericAddress(text, target.port)) link.addresses.push_back(*address);
        }
        auto& stored = links_[id] = std::move(link);
        if (stored.addresses.empty() && !stored.host.empty()) {
            resolveHost(id, stored);
        } else {
            tryNextAddress(stored);
        }
    }

    void tryNextAddress(IoLink& link) {
        while (link.nextAddress < link.addresses.size()) {
            const SocketAddress& address = link.addresses[link.nextAddress++];
            const SOCKET socket = ::socket(address.family, SOCK_STREAM, IPPROTO_TCP);
            if (socket == INVALID_SOCKET) continue;
            setNonBlocking(socket);
            if (::connect(socket, reinterpret_cast<const sockaddr*>(&address.storage), address.length) == 0) {
                link.socket = socket;
                connected(link);
                return;
            }
            if (WSAGetLastError() == WSAEWOULDBLOCK) {
                link.socket = socket;
                link.phase = Phase::connecting;
                link.deadline = clockNow() + connectAttemptSeconds;
                return;
            }
            closesocket(socket);
        }
        // 全试过了：等一会儿再来（有主机名的话重试前重新查一次地址，对方可能换了 IP）
        link.phase = Phase::waiting;
        link.nextAddress = 0;
        link.deadline = clockNow() + retrySeconds;
        // 去串门的：Swift 的 NWConnection 进了 waiting 就放弃，别让小猫在门口干等到超时。
        // 有主机名的多给一轮（重新查过地址再试一遍），没有就这一轮
        link.failedRounds += 1;
        if (link.outgoing && link.failedRounds >= (link.host.empty() ? 1 : 2)) {
            link.givenUp = true;
            link.deadline = clockNow();
        }
    }

    void connected(IoLink& link) {
        link.phase = Phase::open;
        if (link.outgoing) postEvent(NetEvent::Type::linkConnected, link.id);
        BOOL noDelay = TRUE;
        setsockopt(link.socket, IPPROTO_TCP, TCP_NODELAY, reinterpret_cast<const char*>(&noDelay), sizeof(noDelay));
    }

    void attemptFailed(IoLink& link) {
        closesocket(link.socket);
        link.socket = INVALID_SOCKET;
        tryNextAddress(link);
    }

    void serviceTimers(double now, double& nextDeadline) {
        // 放弃了的：start 过才报（和 Swift 一样，stateUpdateHandler 是 start 里装的）；没 start 的下一轮再看
        std::vector<uint64_t> abandoned;
        for (const auto& entry : links_) {
            if (entry.second.givenUp && entry.second.started) abandoned.push_back(entry.first);
        }
        for (const uint64_t id : abandoned) dropLink(id, true, false);
        for (auto& entry : links_) {
            IoLink& link = entry.second;
            if (link.givenUp) {
                nextDeadline = std::min(nextDeadline, now + 0.05);
                continue;
            }
            if (link.phase == Phase::connecting && now >= link.deadline) {
                attemptFailed(link);
            } else if (link.phase == Phase::waiting && now >= link.deadline) {
                if (!link.host.empty()) {
                    resolveHost(entry.first, link);
                } else {
                    tryNextAddress(link);
                }
            }
            if (link.phase == Phase::connecting || link.phase == Phase::waiting) {
                nextDeadline = std::min(nextDeadline, link.deadline);
            }
        }
    }

    /// 查主机名（xxx.local 走系统的 mDNS）可能要好几秒：放到一条一次性的后台线程里，不卡 I/O 循环。
    /// 这条线程只拿弱引用，查完发现传输层没了就直接退出；进程退出时它被系统收掉也没关系（不碰共享状态）。
    void resolveHost(uint64_t id, IoLink& link) {
        link.phase = Phase::resolving;
        std::weak_ptr<VisitTransport> weak = weak_from_this();
        std::wstring host = widen(link.host);
        const uint16_t port = link.port;
        try {
            std::thread([weak, id, host = std::move(host), port] {
                WSADATA data{};
                const bool ready = WSAStartup(MAKEWORD(2, 2), &data) == 0;
                std::vector<SocketAddress> found = ready ? lookupHost(host, port) : std::vector<SocketAddress>{};
                if (ready) WSACleanup();
                if (auto self = weak.lock()) {
                    VisitTransport* transport = self.get();
                    transport->post([transport, id, found = std::move(found)]() mutable {
                        transport->hostResolved(id, std::move(found));
                    });
                }
            }).detach();
        } catch (...) {
            // 线程都起不来：按「这一轮全连不上」处理，等会儿再试
            link.phase = Phase::waiting;
            link.deadline = clockNow() + retrySeconds;
        }
    }

    static std::vector<SocketAddress> lookupHost(const std::wstring& host, uint16_t port) {
        std::vector<SocketAddress> v4;
        std::vector<SocketAddress> v6;
        ADDRINFOW hints{};
        hints.ai_family = AF_UNSPEC;
        hints.ai_socktype = SOCK_STREAM;
        hints.ai_protocol = IPPROTO_TCP;
        ADDRINFOW* result = nullptr;
        const std::wstring service = std::to_wstring(port);
        if (GetAddrInfoW(host.c_str(), service.c_str(), &hints, &result) != 0) return {};
        for (ADDRINFOW* info = result; info; info = info->ai_next) {
            if (!info->ai_addr || info->ai_addrlen > sizeof(sockaddr_storage)) continue;
            SocketAddress address;
            std::memcpy(&address.storage, info->ai_addr, info->ai_addrlen);
            address.length = static_cast<int>(info->ai_addrlen);
            address.family = info->ai_family;
            (info->ai_family == AF_INET ? v4 : v6).push_back(address);
        }
        FreeAddrInfoW(result);
        v4.insert(v4.end(), v6.begin(), v6.end());
        return v4;
    }

    void hostResolved(uint64_t id, std::vector<SocketAddress> found) {
        const auto it = links_.find(id);
        if (it == links_.end() || it->second.phase != Phase::resolving) return;
        IoLink& link = it->second;
        // 查不到就还用 DNS-SD 给的旧地址
        if (!found.empty()) link.addresses = std::move(found);
        link.nextAddress = 0;
        tryNextAddress(link);
    }

    std::weak_ptr<Mailbox> mailbox_;
    bool wsaReady_ = false;
    bool stopped_ = false;
    std::thread thread_;
    std::atomic<SOCKET> wake_{INVALID_SOCKET};
    std::atomic<uint64_t> nextLinkId_{1};

    std::mutex mutex_;
    bool quit_ = false;
    std::vector<std::function<void()>> commands_;

    // 以下只在 I/O 线程上碰（线程起来之前 / join 之后例外）
    SOCKET listener_ = INVALID_SOCKET;
    std::unordered_map<uint64_t, IoLink> links_;
};

}  // namespace visitnet

class VisitNetwork;

// MARK: - Visit Link

/// 和一位同事之间的一条连接：一行一条 JSON 消息。回调都在 UI 线程（VisitNetwork::pump 里）
///
/// Swift 的 `link.connection.cancel()`（不 start、不回调 onClose 地拒掉一条连进来的连接）→ `link->cancelConnection()`
class VisitLink : public std::enable_shared_from_this<VisitLink> {
    struct Passkey {
        explicit Passkey() = default;
    };

public:
    VisitLink(Passkey, uint64_t id, std::weak_ptr<visitnet::VisitTransport> transport, std::string remote)
        : id_(id), transport_(std::move(transport)), remote_(std::move(remote)) {}

    explicit VisitLink(std::function<void(const std::string&,bool)> relay)
        : relay_(std::move(relay)),id_(0),remote_("小聚公网好友") {}
    void receiveRelay(const std::string& bytes,bool closing) {
        if(closed_)return;
        if(closing)relay_=nullptr;
        received(bytes);
        if(closing)finish();
    }
    void endRelay(){relay_=nullptr;finish();}

    ~VisitLink() {
        // 调用方放掉了连接：套接字跟着关（重复关没关系），不回调
        if (auto transport = transport_.lock()) transport->closeLink(id_, false);
    }

    VisitLink(const VisitLink&) = delete;
    VisitLink& operator=(const VisitLink&) = delete;

    std::function<void(const VisitMessage&)> onMessage;
    /// 断了（对方关了 App、网络断了、我们自己关的）：只回调一次
    std::function<void()> onClose;
    /// 连上过：去串门时没连上就断了，说明对方的电脑连不进去（防火墙、网络挡住了）
    bool usesRelay() const { return bool(relay_); }
    bool didConnect() const { return didConnect_; }

    void start() {
        if (started_) return;
        started_ = true;
        if(relay_){didConnect_=true;return;}
        if (auto transport = transport_.lock()) transport->startLink(id_);
    }

    /// 发完最后一条再关（thenClose：比如 bye、recall）
    void send(const VisitMessage& message, bool thenClose = false) {
        if (closed_) return;
        auto data = message.encodedLine();
        if (!data) return;
        if(relay_) {
            auto relay=relay_;relay(*data,thenClose);
            if(thenClose)finish();return;
        }
        if (auto transport = transport_.lock()) {
            std::string letter;
            if (message.kind==VisitMessage::Kind::knock) letter=message.letter.value_or("");
            if (message.kind==VisitMessage::Kind::bye) letter=message.reply.value_or("");
            transport->send(id_, std::move(*data), thenClose, AccountCombat::shared().uid(), std::move(letter));
        }
    }

    void close() {
        if (closed_) return;
        if(relay_){auto relay=relay_;relay("",true);}
        if (auto transport = transport_.lock()) transport->closeLink(id_, false);
        finish();
    }

    /// = Swift 的 connection.cancel()：关掉套接字；start 过的话稍后（下一次 pump）回调 onClose，没 start 过就悄悄关掉
    void cancelConnection() {
        if(relay_){close();return;}
        if (auto transport = transport_.lock()) transport->closeLink(id_, true);
    }

    bool isClosed() const { return closed_; }
    /// 对方地址（连进来的）或者要去的同事（连出去的），只用来打日志
    const std::string& remoteDescription() const { return remote_; }

private:
    friend class VisitNetwork;

    void finish() {
        if (closed_) return;
        closed_ = true;
        relay_=nullptr;
        onMessage = nullptr;
        auto handler = std::move(onClose);
        onClose = nullptr;
        if (handler) handler();
    }

    void received(const std::string& bytes) {
        if (closed_) return;
        buffer_ += bytes;
        for (const auto& message : VisitMessage::drain(buffer_)) {
            // 先拷一份再调：回调里可能把 onMessage 换掉或者关掉连接（关了以后 onMessage 是空的，剩下的消息丢掉）
            auto handler = onMessage;
            if (handler) handler(message);
        }
    }

    /// I/O 线程报告断了：Swift 里 stateUpdateHandler 是 start() 里才装上的，没 start 过就不回调
    void transportClosed() {
        if (started_) finish();
    }

    std::function<void(const std::string&,bool)> relay_;
    uint64_t id_;
    std::weak_ptr<visitnet::VisitTransport> transport_;
    std::string remote_;
    std::string buffer_;
    bool closed_ = false;
    bool started_ = false;
    bool didConnect_ = false;
};

// MARK: - Visit Network

/// Peer.endpoint 在 Windows 上的样子：DnsServiceResolve 查到的主机、端口、数字地址
struct VisitEndpoint {
    /// 完整实例名，比如 CoolCat-1A2B3C4D._coolcat._tcp.local
    std::string service;
    std::string host;
    uint16_t port = 0;
    std::vector<std::string> addresses;

    std::string description() const {
        std::string text = host + ":" + std::to_string(port);
        for (const auto& address : addresses) text += " " + address;
        return text;
    }
};

inline bool operator==(const VisitEndpoint& a, const VisitEndpoint& b) {
    return a.service == b.service && a.host == b.host && a.port == b.port && a.addresses == b.addresses;
}
inline bool operator!=(const VisitEndpoint& a, const VisitEndpoint& b) { return !(a == b); }

/// 在局域网里登记自己（DNS-SD `_coolcat._tcp`）、发现同事的小猫、收发串门消息。
/// 只在设置里打开「串门」时才运行；第一次监听时 Windows 防火墙可能会弹窗（见文件开头）
class VisitNetwork {
public:
    /// 局域网里找到的一位同事
    struct Peer {
        /// 对方这次启动的编号
        std::string id;
        /// 对方小猫顶在头上的名字
        std::string name;
        VisitEndpoint endpoint;
        int64_t cloudUserID=0;
        /// 对方的串门协议版本（第 1 版的登记里没写，当 1）
        int version = 1;
        /// 对方的门：开着直接去；关门要先敲门（对方够新才等得了敲门）；不合群不能去
        VisitDoorMode door = VisitDoorMode::open;
        /// 登记里写着 claw=1：认得机械飞爪，抓的是本尊；没写的（旧版本）只能抓个分身
        bool clawAware = false;
        /// 登记里写着 arena=1：认得约架（八角笼）
        bool arenaAware = false;
        bool ringAware = false;
        /// 登记里写着的战斗力（局域网 pw=、公网同步的 power；旧版本没写）
        std::optional<int> power;
        std::optional<int> stamina = std::nullopt;

        bool canKnock() const { return door == VisitDoorMode::closed && version >= VisitService::knockSince; }
        bool canVisit() const { return door == VisitDoorMode::open || canKnock(); }

        /// 收得了信
        bool acceptsLetters() const { return version >= VisitService::lettersSince; }
        /// 带话能附图
        bool acceptsLetterImages() const { return version >= VisitService::letterImagesSince; }
        /// 接得了战书：局域网认登记里的 arena=1，公网好友认小聚同步里的 arena（服务器放行战书、对方也认得才有）。
        /// 协议版本号可能和别的分支撞上，所以不看版本号
        bool acceptsChallenges() const { return arenaAware; }

        friend bool operator==(const Peer& a, const Peer& b) {
            return a.id == b.id && a.name == b.name && a.endpoint == b.endpoint && a.version == b.version &&
                   a.door == b.door && a.cloudUserID == b.cloudUserID && a.clawAware == b.clawAware &&
                   a.arenaAware == b.arenaAware && a.ringAware == b.ringAware && a.power == b.power && a.stamina == b.stamina;
        }
        friend bool operator!=(const Peer& a, const Peer& b) { return !(a == b); }
    };

    /// 同事列表变了（UI 线程）
    std::function<void(const std::vector<Peer>&)> onPeersChanged;
    /// 有同事连进来了（UI 线程）：调用方接手这条连接（设好回调再 start()）
    std::function<void(std::shared_ptr<VisitLink>)> onIncoming;
    /// 出问题了（端口开不了、DNS-SD 用不了……）：设置里显示的原因（UI 线程）
    std::function<void(const std::optional<std::string>&)> onStatusChanged;

    const std::vector<Peer>& peers() const { return peers_; }
    /// 现在的问题（nullopt = 一切正常，在找同事）
    const std::optional<std::string>& problem() const { return problem_; }
    /// 这次启动的编号：认出自己，不去串自己的门
    const std::string myID = makeID();

    VisitNetwork()
        : mailbox_(std::make_shared<visitnet::Mailbox>()),
          transport_(std::make_shared<visitnet::VisitTransport>(mailbox_)),
          myInstanceKey_(visitnet::dnsKey(instanceName().c_str())) {
        auto& cloud=cloudVisitClient();
        cloud.onChanged=[this]{publishPeers();};
        cloud.onIncoming=[this](const std::string& id,int64_t) {
            auto link=cloudLink(id);
            if(cloudEnabled_ && onIncoming)onIncoming(link);else link->close();
        };
        cloud.onMessage=[this](const std::string& id,const std::string& data,bool closing) {
            auto it=cloudLinks_.find(id);if(it==cloudLinks_.end())return;
            auto link=it->second;link->receiveRelay(data,closing);
        };
        cloud.onClosed=[this](const std::string& id) {
            auto it=cloudLinks_.find(id);if(it==cloudLinks_.end())return;
            auto link=it->second;cloudLinks_.erase(it);link->endRelay();
        };
    }

    /// 退出：注销登记（最多等一会儿让「再见」包发出去）、关套接字、停 I/O 线程。不回调
    ~VisitNetwork() {
        auto& cloud=cloudVisitClient();
        cloud.onChanged=nullptr;cloud.onIncoming=nullptr;cloud.onMessage=nullptr;cloud.onClosed=nullptr;
        cloud.configure(false,myID,advertisedName_,rawValue(advertisedDoor_),VisitService::protocolVersion);
        for(auto& item:cloudLinks_){item.second->onClose=nullptr;item.second->endRelay();}
        cloudLinks_.clear();
        shutdownDiscovery(1.5);
        // 系统没回音的注销：它可能还拿着请求结构，宁可漏这一点内存也不释放
        for (auto& op : retiringRegs_) op.release();
        retiringRegs_.clear();
        transport_->shutdown();
        graveyard_.clear();
    }

    VisitNetwork(const VisitNetwork&) = delete;
    VisitNetwork& operator=(const VisitNetwork&) = delete;

    bool isRunning() const { return cloudEnabled_; }
    /// 监听的端口（诊断用；没在跑时是 0）
    uint16_t listeningPort() const { return listening_ ? port_ : 0; }

    void start(const std::string& name, VisitDoorMode door) {
        cloudEnabled_=true;
        cloudVisitClient().configure(true,myID,name,rawValue(door),VisitService::protocolVersion);
        if (listening_) {
            updateAdvertisement(name, door);
            return;
        }
        advertisedName_ = name;
        advertisedDoor_ = door;
        // 上次的监听坏了、搜索还留着：先关掉，不然两个搜索同时往同事列表里写
        cancelBrowse();
        if (!transport_->wsaReady() || !transport_->ensureRunning()) {
            setProblem(std::string("开不了监听：Winsock 初始化失败"));
            return;
        }
        int error = 0;
        const SOCKET listener = makeListener(port_, error);
        if (listener == INVALID_SOCKET) {
            setProblem("开不了监听：" + visitnet::errorText(static_cast<DWORD>(error)));
            return;
        }
        transport_->setListener(listener);
        listening_ = true;
        reregisterRequested_ = false;
        startAddressWatch();
        const double now = visitnet::clockNow();
        maintainRegistration(now);
        if (listening_) startBrowse(now);
    }

    void stop() {
        cloudEnabled_=false;localPeers_.clear();
        cloudVisitClient().configure(false,myID,advertisedName_,rawValue(advertisedDoor_),VisitService::protocolVersion);
        reannounceAt_.clear();
        shutdownDiscovery(1.0);
        discovered_.clear();
        peers_.clear();
        setProblem(std::nullopt);
        if (auto handler = onPeersChanged) handler(peers_);
    }

    /// 改了名字或门的模式：重新登记一下，同事那边的菜单里马上生效。
    /// Windows 的 DNS-SD 没法原地改 TXT：先注销、等系统确认，再用新内容登记（同事那边会短暂看不到你一下）
    void updateAdvertisement(const std::string& name, VisitDoorMode door) {
        cloudVisitClient().configure(cloudEnabled_,myID,name,rawValue(door),VisitService::protocolVersion);
        if (!listening_ || (name == advertisedName_ && door == advertisedDoor_)) return;
        const bool doorChanged = door != advertisedDoor_;
        advertisedName_ = name;
        advertisedDoor_ = door;
        const double now = visitnet::clockNow();
        // 门变了：过几秒再各登记一遍（只是 rev 变了），每次都会重新组播通告，错过第一次的同事也能改过来
        if (doorChanged) {
            reannounceAt_.clear();
            for (const double delay : VisitService::reannounceDelays) reannounceAt_.push_back(now + delay);
        }
        maintainRegistration(now);
    }

    /// 战斗力变了：重新登记一下（同事菜单里显示的战斗力、胜率跟着变）
    void refreshAdvertisement() {
        if (!listening_) return;
        reregisterRequested_ = true;
        maintainRegistration(visitnet::clockNow());
    }

    /// 连到一位同事（去串门）
    std::shared_ptr<VisitLink> connect(const Peer& peer) {
        if(peer.cloudUserID) {
            auto link=cloudLink(cloudVisitClient().connect(peer.cloudUserID));link->start();return link;
        }
        const uint64_t id = transport_->newLinkId();
        auto link = std::make_shared<VisitLink>(VisitLink::Passkey{}, id, transport_,
                                                peer.name + " @ " + peer.endpoint.description());
        links_[id] = link;
        if (transport_->ensureRunning()) {
            visitnet::ConnectTarget target;
            target.addresses = peer.endpoint.addresses;
            target.host = peer.endpoint.host;
            target.port = peer.endpoint.port;
            transport_->connect(id, std::move(target));
        } else {
            // 传输层起不来：像 NWConnection 失败一样，稍后（下一次 pump）回调 onClose
            visitnet::NetEvent event;
            event.type = visitnet::NetEvent::Type::linkClosed;
            event.id = id;
            mailbox_->post(std::move(event));
        }
        link->start();
        return link;
    }

    /// UI 线程每帧调一次：把后台线程攒下的事件（同事上下线、连进来、收到消息、断开……）在这里变成回调。
    /// 很便宜：没事的时候只是锁一下、看一眼空队列；定时的维护（刷新同事、重新登记）每 0.25 秒做一次
    void pump() {
        if (pumping_) return;
        pumping_ = true;
        cloudVisitClient().pump();
        for (auto& event : mailbox_->take()) handle(event);
        const double now = visitnet::clockNow();
        if (now >= nextMaintenance_) {
            nextMaintenance_ = now + 0.25;
            maintain(now);
        }
        pumping_ = false;
    }

private:
    /// 一个同事每隔多久重新解析一次：TXT 有没有变（改名、关门）、人还在不在
    static constexpr double resolveRefreshSeconds = 15;
    static constexpr double resolveRetrySeconds = 3;
    /// 系统迟迟不回解析结果：自己取消，算一次失败
    static constexpr double resolveTimeoutSeconds = 8;
    /// 解析过的同事连续失败几次就当他走了（没收到「再见」包的时候：关机、拔网线、睡眠）
    static constexpr int resolveFailuresToForget = 2;
    static constexpr int maxConcurrentResolves = 6;
    /// 每隔一会儿重开一次搜索：等于重新喊一嗓子「谁在」，不依赖系统一直帮我们查
    static constexpr double browseRestartSeconds = 120;
    static constexpr double browseRetrySeconds = 10;
    /// 网络变化（换 Wi-Fi、插网线）以后等它稳一稳再重新登记、搜索
    static constexpr double networkSettleSeconds = 2;
    /// 注销以后最多等系统确认多久，再用新内容登记
    static constexpr double deregisterWaitSeconds = 3;
    /// 取消掉的 DNS-SD 请求结构多留一会儿再释放（系统那边也许还会回调一次）
    static constexpr double graveSeconds = 30;

    /// 局域网里看到的一个实例（还没解析的也在）
    struct Discovered {
        std::wstring instance;
        bool resolved = false;
        visitnet::ResolvedService service;
        int failures = 0;
        double nextResolveAt = 0;
        uint64_t resolveOp = 0;
    };

    static std::string makeID() {
        // Swift：String(UUID().uuidString.prefix(8))，8 位大写十六进制
        std::random_device device;
        std::mt19937 engine(device() ^ static_cast<uint32_t>(GetTickCount64()) ^ GetCurrentProcessId());
        std::uniform_int_distribution<int> digit(0, 15);
        static const char hex[] = "0123456789ABCDEF";
        std::string id;
        for (int i = 0; i < 8; ++i) id.push_back(hex[digit(engine)]);
        return id;
    }

    std::wstring instanceName() const {
        return L"CoolCat-" + visitnet::widen(myID) + L"." + visitnet::serviceQueryName();
    }

    static std::wstring localHostName() {
        wchar_t buffer[256] = {};
        DWORD size = static_cast<DWORD>(std::size(buffer));
        std::wstring name;
        if (GetComputerNameExW(ComputerNameDnsHostname, buffer, &size) && size > 0) name.assign(buffer, size);
        if (name.empty()) name = L"CoolCat-PC";
        return name + L".local";
    }

    /// IPv6 双栈（同时收 IPv4），系统不支持 IPv6 就退回 IPv4；端口 0 = 系统挑一个临时端口
    static SOCKET makeListener(uint16_t& port, int& error) {
        BOOL exclusive = TRUE;
        SOCKET socket = ::socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP);
        if (socket != INVALID_SOCKET) {
            DWORD v6Only = 0;
            setsockopt(socket, IPPROTO_IPV6, IPV6_V6ONLY, reinterpret_cast<const char*>(&v6Only), sizeof(v6Only));
            setsockopt(socket, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, reinterpret_cast<const char*>(&exclusive),
                       sizeof(exclusive));
            sockaddr_in6 address{};
            address.sin6_family = AF_INET6;
            address.sin6_addr = in6addr_any;
            if (bind(socket, reinterpret_cast<sockaddr*>(&address), sizeof(address)) != 0) {
                closesocket(socket);
                socket = INVALID_SOCKET;
            }
        }
        if (socket == INVALID_SOCKET) {
            socket = ::socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
            if (socket == INVALID_SOCKET) {
                error = WSAGetLastError();
                return INVALID_SOCKET;
            }
            setsockopt(socket, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, reinterpret_cast<const char*>(&exclusive),
                       sizeof(exclusive));
            sockaddr_in address{};
            address.sin_family = AF_INET;
            address.sin_addr.s_addr = htonl(INADDR_ANY);
            if (bind(socket, reinterpret_cast<sockaddr*>(&address), sizeof(address)) != 0) {
                error = WSAGetLastError();
                closesocket(socket);
                return INVALID_SOCKET;
            }
        }
        // 第一次在非回环地址上 listen，Windows 防火墙可能弹窗问要不要放行（用户拒了就只能出门、没人进得来）
        if (listen(socket, SOMAXCONN) != 0) {
            error = WSAGetLastError();
            closesocket(socket);
            return INVALID_SOCKET;
        }
        sockaddr_storage bound{};
        int length = sizeof(bound);
        getsockname(socket, reinterpret_cast<sockaddr*>(&bound), &length);
        port = bound.ss_family == AF_INET6 ? ntohs(reinterpret_cast<sockaddr_in6*>(&bound)->sin6_port)
                                           : ntohs(reinterpret_cast<sockaddr_in*>(&bound)->sin_port);
        setNonBlocking(socket);
        return socket;
    }

    static void setNonBlocking(SOCKET socket) { visitnet::setNonBlocking(socket); }

    /// 没有对应 Mac「本地网络」权限的情况；系统太旧（没有 DNS-SD API）单独说
    static std::string describe(DWORD status) {
        if (status == ERROR_CALL_NOT_IMPLEMENTED || status == ERROR_NOT_SUPPORTED || status == ERROR_PROC_NOT_FOUND) {
            return "这台电脑的 Windows 太旧：串门要 Windows 10 1809 或更新的版本";
        }
        return "局域网暂时用不了：" + visitnet::errorText(status);
    }

    void setProblem(std::optional<std::string> problem) {
        if (problem == problem_) return;
        problem_ = std::move(problem);
        if (auto handler = onStatusChanged) handler(problem_);
    }

    // MARK: 事件

    std::shared_ptr<VisitLink> linkFor(uint64_t id) {
        const auto it = links_.find(id);
        if (it == links_.end()) return nullptr;
        auto link = it->second.lock();
        if (!link) links_.erase(it);
        return link;
    }

    void handle(visitnet::NetEvent& event) {
        using Type = visitnet::NetEvent::Type;
        switch (event.type) {
        case Type::linkIncoming: {
            if (!listening_) {
                transport_->closeLink(event.id, false);
                break;
            }
            auto link = std::make_shared<VisitLink>(VisitLink::Passkey{}, event.id, transport_, event.text);
            links_[event.id] = link;
            if (auto handler = onIncoming) {
                handler(link);
            } else {
                link->cancelConnection();
            }
            break;
        }
        case Type::linkReceived:
            if (auto link = linkFor(event.id)) link->received(event.text);
            break;
        case Type::linkClosed:
            if (auto link = linkFor(event.id)) link->transportClosed();
            links_.erase(event.id);
            break;
        case Type::letterSent:
            if (AccountCombat::shared().uid()==static_cast<int64_t>(event.id))
                AccountCombat::shared().recordDirectLetter(event.text);
            break;
        case Type::linkSent:
            if (auto link = linkFor(event.id)) link->close();
            break;
        case Type::linkConnected:
            if (auto link = linkFor(event.id)) link->didConnect_ = true;
            break;
        case Type::listenerFailed:
            if (listening_) listenerFailed(describe(event.status));
            break;
        case Type::browseResults:
            if (browse_ && browse_->id == event.id) browseResults(event.hits);
            break;
        case Type::browseFailed:
            if (browse_ && browse_->id == event.id) {
                setProblem(describe(event.status));
                cancelBrowse();
                nextBrowseAttempt_ = visitnet::clockNow() + browseRetrySeconds;
            }
            break;
        case Type::resolved:
            resolveFinished(event);
            break;
        case Type::registered:
            registerFinished(event);
            break;
        case Type::deregistered:
            retiringRegs_.erase(std::remove_if(retiringRegs_.begin(), retiringRegs_.end(),
                                               [&](const auto& op) { return op->id == event.id; }),
                                retiringRegs_.end());
            break;
        case Type::networkChanged:
            if (listening_) networkChangedAt_ = visitnet::clockNow();
            break;
        }
    }

    /// 监听坏了：监听、登记和搜索一起放手，关掉再打开串门（或者改个名字）就会整套重来
    void listenerFailed(const std::string& message) {
        transport_->closeListener();
        listening_ = false;
        if (reg_) retire(std::move(reg_));
        cancelBrowse();
        cancelAllResolves();
        stopAddressWatch();
        setProblem(message);
    }

    // MARK: 登记

    void maintainRegistration(double now) {
        if (!listening_) return;
        // 到了补登记的时候：当成要重新登记（正在登记 / 注销中的，等它好了再换）
        while (!reannounceAt_.empty() && now >= reannounceAt_.front()) {
            reannounceAt_.erase(reannounceAt_.begin());
            reregisterRequested_ = true;
        }
        if (reg_ && reg_->state == visitnet::RegisterOp::State::registered &&
            (reg_->name != advertisedName_ || reg_->door != advertisedDoor_ || reregisterRequested_)) {
            reregisterRequested_ = false;
            retire(std::move(reg_));
        }
        if (reg_) return;
        // 旧的那份还在注销：同名实例同时挂两份会冲突，等系统确认（或者等够了）再登记新的
        const bool waiting = std::any_of(retiringRegs_.begin(), retiringRegs_.end(), [&](const auto& op) {
            return now - op->deregisterStartedAt < deregisterWaitSeconds;
        });
        if (!waiting) registerService();
    }

    void registerService() {
        auto op = std::make_unique<visitnet::RegisterOp>();
        op->id = nextOpId_++;
        op->name = advertisedName_;
        op->door = advertisedDoor_;
        op->instanceName = instanceName();
        op->hostName = localHostName();
        // TXT 和 macOS 一字不差：Mac 那边按这几个键认人、认门
        const std::pair<const char*, std::string> entries[] = {
            {VisitService::nameKey, advertisedName_},
            {VisitService::idKey, myID},
            {VisitService::versionKey, std::to_string(VisitService::protocolVersion)},
            {VisitService::closedKey, isShut(advertisedDoor_) ? "1" : "0"},
            {VisitService::antisocialKey, advertisedDoor_ == VisitDoorMode::antisocial ? "1" : "0"},
            {VisitService::revisionKey, std::to_string(static_cast<long long>(coolcat::now() * 1000))},
            {VisitService::clawKey, "1"},
            {VisitService::arenaKey, "1"},
            {VisitService::ringKey, "1"},
            {VisitService::powerKey, std::to_string(MyCombatPower::shared().value())},
        };
        for (const auto& entry : entries) {
            op->keys.push_back(visitnet::widen(entry.first));
            op->values.push_back(visitnet::widen(entry.second));
        }
        std::vector<PCWSTR> keys;
        std::vector<PCWSTR> values;
        for (size_t i = 0; i < op->keys.size(); ++i) {
            keys.push_back(op->keys[i].c_str());
            values.push_back(op->values[i].c_str());
        }
        // 地址不填：SRV 指向本机的 <计算机名>.local，A/AAAA 由 Windows 自己的 mDNS 应答（多网卡时各报各的地址）
        op->instance = DnsServiceConstructInstance(op->instanceName.c_str(), op->hostName.c_str(), nullptr, nullptr,
                                                   port_, 0, 0, static_cast<DWORD>(keys.size()), keys.data(),
                                                   values.data());
        if (!op->instance) {
            listenerFailed(describe(GetLastError()));
            return;
        }
        visitnet::CallbackRegistry::shared().addOwnInstance(op->instance);
        visitnet::CallbackRoute route;
        route.mailbox = mailbox_;
        route.type = visitnet::NetEvent::Type::registered;
        route.opId = op->id;
        op->registerToken = visitnet::CallbackRegistry::shared().add(route);
        op->request.Version = DNS_QUERY_REQUEST_VERSION1;
        op->request.InterfaceIndex = 0;
        op->request.pServiceInstance = op->instance;
        op->request.pRegisterCompletionCallback = visitnet::registerCallback;
        op->request.pQueryContext = op->registerToken;
        op->request.hCredentials = nullptr;
        op->request.unicastEnabled = FALSE;
        const DWORD status = DnsServiceRegister(&op->request, &op->cancel);
        if (!visitnet::isPending(static_cast<long>(status))) {
            // 同步就失败了：系统不会再回调，op 可以直接释放
            listenerFailed(describe(status));
            return;
        }
        reg_ = std::move(op);
    }

    void registerFinished(const visitnet::NetEvent& event) {
        // 已经换掉 / 撤掉的那份登记：不管它的结果
        if (!reg_ || reg_->id != event.id) return;
        if (event.status == ERROR_SUCCESS) {
            reg_->state = visitnet::RegisterOp::State::registered;
            // 等同 NWListener .ready：监听、登记、搜索都好了
            if (browse_) setProblem(std::nullopt);
            maintainRegistration(visitnet::clockNow());
        } else {
            listenerFailed(describe(event.status));
        }
    }

    /// 撤掉一份登记（发「再见」包，Mac 那边马上从列表里拿掉）。还没登记完的先取消
    void retire(std::unique_ptr<visitnet::RegisterOp> op) {
        const bool wasRegistering = op->state == visitnet::RegisterOp::State::registering;
        if (wasRegistering) DnsServiceRegisterCancel(&op->cancel);
        visitnet::CallbackRoute route;
        route.mailbox = mailbox_;
        route.type = visitnet::NetEvent::Type::deregistered;
        route.opId = op->id;
        route.completion = op->deregistered;
        op->deregisterToken = visitnet::CallbackRegistry::shared().add(route);
        op->request.pQueryContext = op->deregisterToken;
        const DWORD status = DnsServiceDeRegister(&op->request, nullptr);
        if (visitnet::isPending(static_cast<long>(status))) {
            op->state = visitnet::RegisterOp::State::deregistering;
            op->deregisterStartedAt = visitnet::clockNow();
            retiringRegs_.push_back(std::move(op));
            return;
        }
        if (wasRegistering) {
            // 登记被取消、注销又没受理：系统那边是不是还拿着这份请求说不准，漏掉这一小块比踩内存强
            op.release();
        }
        // 已经登记好的、注销同步失败：系统不会再用它，op 在这里释放
    }

    // MARK: 搜索

    void startBrowse(double now) {
        if (!listening_) return;
        auto op = std::make_unique<visitnet::BrowseOp>();
        op->id = nextOpId_++;
        op->query = visitnet::serviceQueryName();
        visitnet::CallbackRoute route;
        route.mailbox = mailbox_;
        route.type = visitnet::NetEvent::Type::browseResults;
        route.opId = op->id;
        op->token = visitnet::CallbackRegistry::shared().add(route);
        op->request.Version = DNS_QUERY_REQUEST_VERSION1;
        op->request.InterfaceIndex = 0;
        op->request.QueryName = op->query.c_str();
        op->request.pBrowseCallback = visitnet::browseCallback;
        op->request.pQueryContext = op->token;
        const DNS_STATUS status = DnsServiceBrowse(&op->request, &op->cancel);
        if (!visitnet::isPending(status)) {
            setProblem(describe(static_cast<DWORD>(status)));
            nextBrowseAttempt_ = now + browseRetrySeconds;
            return;
        }
        browse_ = std::move(op);
        browseRestartAt_ = now + browseRestartSeconds;
        // 等同 NWBrowser .ready
        setProblem(std::nullopt);
    }

    void cancelBrowse() {
        if (!browse_) return;
        // 先撤令牌：取消过程中、取消以后来的回调都查不到它
        visitnet::CallbackRegistry::shared().remove(browse_->token);
        DnsServiceBrowseCancel(&browse_->cancel);
        bury(std::move(browse_));
    }

    void browseResults(const std::vector<visitnet::BrowseHit>& hits) {
        const double now = visitnet::clockNow();
        bool changed = false;
        for (const auto& hit : hits) {
            const std::wstring key = visitnet::dnsKey(hit.instance.c_str());
            // 自己的登记：不用解析
            if (key == myInstanceKey_) continue;
            const auto it = discovered_.find(key);
            if (hit.pointer) {
                if (hit.ttl == 0) {
                    // 对方发了「再见」包（关了串门、退出 App）
                    if (it != discovered_.end()) {
                        cancelResolve(it->second);
                        discovered_.erase(it);
                        changed = true;
                    }
                } else if (it == discovered_.end()) {
                    Discovered fresh;
                    fresh.instance = hit.instance;
                    fresh.nextResolveAt = now;
                    discovered_.emplace(key, std::move(fresh));
                }
            } else if (it != discovered_.end() && it->second.resolved && hit.ttl > 0 && !hit.txt.empty()) {
                // 对方改了名字 / 门：TXT 跟着搜索结果过来了就直接用，不等下一次解析
                if (it->second.service.txt != hit.txt) {
                    it->second.service.txt = hit.txt;
                    changed = true;
                }
            }
        }
        if (changed) rebuildPeers();
        startDueResolves(now);
    }

    // MARK: 解析

    void startDueResolves(double now) {
        if (!listening_) return;
        for (auto& entry : discovered_) {
            if (static_cast<int>(resolves_.size()) >= maxConcurrentResolves) return;
            Discovered& found = entry.second;
            if (found.resolveOp != 0 || now < found.nextResolveAt) continue;
            startResolve(entry.first, found, now);
        }
    }

    void startResolve(const std::wstring& key, Discovered& found, double now) {
        auto op = std::make_unique<visitnet::ResolveOp>();
        op->id = nextOpId_++;
        op->key = key;
        op->name.assign(found.instance.begin(), found.instance.end());
        op->name.push_back(L'\0');
        op->startedAt = now;
        visitnet::CallbackRoute route;
        route.mailbox = mailbox_;
        route.type = visitnet::NetEvent::Type::resolved;
        route.opId = op->id;
        op->token = visitnet::CallbackRegistry::shared().add(route);
        op->request.Version = DNS_QUERY_REQUEST_VERSION1;
        op->request.InterfaceIndex = 0;
        op->request.QueryName = op->name.data();
        op->request.pResolveCompletionCallback = visitnet::resolveCallback;
        op->request.pQueryContext = op->token;
        const DNS_STATUS status = DnsServiceResolve(&op->request, &op->cancel);
        if (!visitnet::isPending(status)) {
            resolveFailed(key, found, now);
            return;
        }
        found.resolveOp = op->id;
        resolves_.emplace(op->id, std::move(op));
    }

    void cancelResolve(Discovered& found) {
        if (found.resolveOp == 0) return;
        const auto it = resolves_.find(found.resolveOp);
        found.resolveOp = 0;
        if (it == resolves_.end()) return;
        visitnet::CallbackRegistry::shared().remove(it->second->token);
        DnsServiceResolveCancel(&it->second->cancel);
        bury(std::move(it->second));
        resolves_.erase(it);
    }

    void cancelAllResolves() {
        for (auto& entry : discovered_) cancelResolve(entry.second);
        for (auto& entry : resolves_) {
            visitnet::CallbackRegistry::shared().remove(entry.second->token);
            DnsServiceResolveCancel(&entry.second->cancel);
            bury(std::move(entry.second));
        }
        resolves_.clear();
    }

    void resolveFinished(const visitnet::NetEvent& event) {
        const auto opIt = resolves_.find(event.id);
        if (opIt == resolves_.end()) return;
        const std::wstring key = opIt->second->key;
        // 系统已经回调过了，不会再用这份请求：直接释放
        resolves_.erase(opIt);
        const auto it = discovered_.find(key);
        if (it == discovered_.end()) return;
        Discovered& found = it->second;
        found.resolveOp = 0;
        const double now = visitnet::clockNow();
        if (event.status != ERROR_SUCCESS) {
            resolveFailed(key, found, now);
            return;
        }
        const bool changed = !found.resolved || found.service.host != event.service.host ||
                             found.service.port != event.service.port ||
                             found.service.addresses != event.service.addresses || found.service.txt != event.service.txt;
        found.resolved = true;
        found.failures = 0;
        // 解析结果里没带地址（只有主机名）：保留上次的数字地址，连的时候再查主机名
        visitnet::ResolvedService service = event.service;
        if (service.addresses.empty() && service.host == found.service.host) service.addresses = found.service.addresses;
        found.service = std::move(service);
        // 错开一点，几位同事不要同一刻一起刷新
        found.nextResolveAt = now + resolveRefreshSeconds + randomDouble(0, 3);
        if (changed) rebuildPeers();
    }

    void resolveFailed(const std::wstring& key, Discovered& found, double now) {
        found.failures += 1;
        // 解析过的连续失败两次、从没解析成功的失败三次：当他走了（之后搜索又报他，会重新解析）
        const int limit = found.resolved ? resolveFailuresToForget : resolveFailuresToForget + 1;
        if (found.failures >= limit) {
            const bool wasListed = found.resolved;
            discovered_.erase(key);
            if (wasListed) rebuildPeers();
            return;
        }
        found.nextResolveAt = now + resolveRetrySeconds;
    }

    // MARK: 同事列表

    static std::optional<std::string> txtValue(const visitnet::ResolvedService& service, const char* key) {
        for (const auto& entry : service.txt) {
            if (entry.first == key) return entry.second;
        }
        return std::nullopt;
    }

    /// Swift 的 Int(String)：可选的正负号 + 十进制数字，别的都不认
    static std::optional<int> parseInt(const std::string& text) {
        if (text.empty()) return std::nullopt;
        size_t start = (text[0] == '+' || text[0] == '-') ? 1 : 0;
        if (start == text.size() || text.size() - start > 9) return std::nullopt;
        for (size_t i = start; i < text.size(); ++i) {
            if (text[i] < '0' || text[i] > '9') return std::nullopt;
        }
        return std::stoi(text);
    }

    /// rev：十进制毫秒数，认不出就当 0
    static long long parseRevision(const std::string& text) {
        if (text.empty() || text.size() > 18) return 0;
        long long value = 0;
        for (const char ch : text) {
            if (ch < '0' || ch > '9') return 0;
            value = value * 10 + (ch - '0');
        }
        return value;
    }

    void rebuildPeers() {
        std::vector<Peer> found;
        // 同一台电脑同时连着 Wi-Fi 和网线 / 旧登记还没过期：可能报好几份，只留 rev 最大的那份；自己的不算
        std::unordered_map<std::string, std::pair<long long, const Discovered*>> newest;
        for (const auto& entry : discovered_) {
            const Discovered& item = entry.second;
            if (!item.resolved) continue;
            const auto id = txtValue(item.service, VisitService::idKey);
            if (!id || *id == myID) continue;
            const auto revText = txtValue(item.service, VisitService::revisionKey);
            const long long revision = revText ? parseRevision(*revText) : 0;
            const auto kept = newest.find(*id);
            if (kept != newest.end() && kept->second.first >= revision) continue;
            newest[*id] = {revision, &item};
        }
        for (const auto& pick : newest) {
            const Discovered& item = *pick.second.second;
            const auto& service = item.service;
            const auto id = std::optional<std::string>(pick.first);
            // 名字是局域网里别人登记的：清理、截断，空了就叫「同事的猫」
            const std::string name = CatProfile::cleanName(txtValue(service, VisitService::nameKey).value_or(""));
            const auto versionText = txtValue(service, VisitService::versionKey);
            const int version = versionText ? parseInt(*versionText).value_or(1) : 1;
            const VisitDoorMode door = txtValue(service, VisitService::antisocialKey) == std::optional<std::string>("1")
                                           ? VisitDoorMode::antisocial
                                           : (txtValue(service, VisitService::closedKey) == std::optional<std::string>("1")
                                                  ? VisitDoorMode::closed
                                                  : VisitDoorMode::open);
            Peer peer;
            peer.id = *id;
            peer.name = name.empty() ? "同事的猫" : name;
            peer.endpoint.service = visitnet::narrow(item.instance);
            peer.endpoint.host = service.host;
            peer.endpoint.port = service.port;
            peer.endpoint.addresses = service.addresses;
            peer.version = version;
            peer.door = door;
            peer.clawAware = txtValue(service, VisitService::clawKey) == std::optional<std::string>("1");
            peer.ringAware = txtValue(service, VisitService::ringKey) == std::optional<std::string>("1");
            peer.arenaAware = txtValue(service, VisitService::arenaKey) == std::optional<std::string>("1");
            if (auto raw = txtValue(service, VisitService::powerKey)) {
                char* end = nullptr;
                const long parsed = std::strtol(raw->c_str(), &end, 10);
                if (end && *end == '\0' && !raw->empty()) {
                    peer.power = static_cast<int>(std::clamp(parsed, static_cast<long>(CombatPower::minimum),
                                                             static_cast<long>(CombatPower::maximum)));
                }
            }
            found.push_back(std::move(peer));
        }
        std::stable_sort(found.begin(), found.end(), [](const Peer& a, const Peer& b) { return a.name < b.name; });
        localPeers_=std::move(found);
        publishPeers();
    }

    // MARK: 定时维护

    void maintain(double now) {
        // 注销太久没回音的旧登记：不再挡着新登记（结构还留在 retiringRegs_ 里，等回调或析构）
        maintainRegistration(now);
        if (listening_) {
            if (networkChangedAt_ > 0 && now - networkChangedAt_ >= networkSettleSeconds) {
                // 网络变了：重新登记（新网卡上也要报到）、重新搜索、马上核对一遍每位同事
                networkChangedAt_ = 0;
                reregisterRequested_ = true;
                maintainRegistration(now);
                cancelBrowse();
                startBrowse(now);
                for (auto& entry : discovered_) entry.second.nextResolveAt = now;
            }
            if (!browse_ && now >= nextBrowseAttempt_) {
                startBrowse(now);
            } else if (browse_ && now >= browseRestartAt_) {
                cancelBrowse();
                startBrowse(now);
            }
            // 解析卡住了：自己取消，算失败
            std::vector<uint64_t> stuck;
            for (const auto& entry : resolves_) {
                if (now - entry.second->startedAt > resolveTimeoutSeconds) stuck.push_back(entry.first);
            }
            for (const uint64_t id : stuck) {
                const auto opIt = resolves_.find(id);
                if (opIt == resolves_.end()) continue;
                const std::wstring key = opIt->second->key;
                const auto it = discovered_.find(key);
                if (it != discovered_.end()) {
                    cancelResolve(it->second);
                    resolveFailed(key, it->second, now);
                } else {
                    visitnet::CallbackRegistry::shared().remove(opIt->second->token);
                    DnsServiceResolveCancel(&opIt->second->cancel);
                    bury(std::move(opIt->second));
                    resolves_.erase(opIt);
                }
            }
            startDueResolves(now);
        }
        graveyard_.erase(std::remove_if(graveyard_.begin(), graveyard_.end(),
                                        [&](const auto& grave) { return now - grave.first > graveSeconds; }),
                         graveyard_.end());
    }

    void bury(std::unique_ptr<visitnet::DnsOp> op) {
        if (op) graveyard_.emplace_back(visitnet::clockNow(), std::move(op));
    }

    // MARK: 网卡变化

    void startAddressWatch() {
        if (addressWatch_) return;
        visitnet::CallbackRoute route;
        route.mailbox = mailbox_;
        route.type = visitnet::NetEvent::Type::networkChanged;
        void* token = visitnet::CallbackRegistry::shared().add(route);
        HANDLE handle = nullptr;
        if (NotifyUnicastIpAddressChange(AF_UNSPEC, visitnet::addressCallback, token, FALSE, &handle) == NO_ERROR) {
            addressWatch_ = handle;
            addressToken_ = token;
        } else {
            // 监听不了网卡变化也能用：只是换网以后要等定时刷新（最多两分钟）才找回同事
            visitnet::CallbackRegistry::shared().remove(token);
        }
    }

    void stopAddressWatch() {
        if (addressWatch_) {
            // 会等正在跑的回调结束：回调只碰令牌表和收件箱，我们这里没拿着那两把锁，不会死锁
            CancelMibChangeNotify2(addressWatch_);
            addressWatch_ = nullptr;
        }
        visitnet::CallbackRegistry::shared().remove(addressToken_);
        addressToken_ = nullptr;
        networkChangedAt_ = 0;
    }

    /// stop() 和析构共用：关监听、撤登记（最多等 waitSeconds 让「再见」包发出去）、停搜索和解析
    void shutdownDiscovery(double waitSeconds) {
        if (listening_) transport_->closeListener();
        listening_ = false;
        if (reg_) retire(std::move(reg_));
        cancelBrowse();
        cancelAllResolves();
        stopAddressWatch();
        // 系统线程池里回调，这里在 UI 线程上等，不会互相卡住
        const auto deadline = std::chrono::steady_clock::now() +
                              std::chrono::milliseconds(static_cast<int>(waitSeconds * 1000));
        for (const auto& op : retiringRegs_) op->deregistered->waitUntil(deadline);
        retiringRegs_.erase(std::remove_if(retiringRegs_.begin(), retiringRegs_.end(),
                                           [](const auto& op) { return op->deregistered->isDone(); }),
                            retiringRegs_.end());
    }

    std::shared_ptr<visitnet::Mailbox> mailbox_;
    std::shared_ptr<visitnet::VisitTransport> transport_;
    std::wstring myInstanceKey_;

    std::shared_ptr<VisitLink> cloudLink(const std::string& id) {
        auto link=std::make_shared<VisitLink>([this,id](const std::string& data,bool closing){
            cloudVisitClient().send(id,data,closing);
            if(closing)cloudLinks_.erase(id);
        });
        cloudLinks_[id]=link;return link;
    }
    void publishPeers() {
        auto all=cloudEnabled_?localPeers_:std::vector<Peer>{};
        auto& cloud=cloudVisitClient();
        if(cloudEnabled_ && cloud.connected)for(const auto& f:cloud.friends) {
            if (!f.online || f.status != "accepted") continue;
            auto lan = std::find_if(all.begin(), all.end(), [&](const Peer& p) { return p.id == f.peerID; });
            if (lan != all.end()) {
                if (f.stamina) {
                    lan->power = f.power;
                    lan->stamina = f.stamina;
                }
                continue;
            }
            Peer p;p.id=f.peerID;p.name=CatProfile::cleanName(f.name);p.cloudUserID=f.id;p.version=f.version;
            p.door=VisitDoorModeFromRaw(f.door).value_or(VisitDoorMode::closed);
            p.clawAware=f.claw;p.arenaAware=f.arena;if(f.arena)p.power=f.power;
            p.stamina = f.stamina;
            all.push_back(std::move(p));
        }
        std::sort(all.begin(),all.end(),[](const Peer& a,const Peer& b){return a.name==b.name?a.id<b.id:a.name<b.name;});
        if(all==peers_)return;peers_=std::move(all);if(onPeersChanged)onPeersChanged(peers_);
    }
    bool cloudEnabled_=false;
    std::map<std::string,std::shared_ptr<VisitLink>> cloudLinks_;
    std::vector<Peer> localPeers_;
    std::vector<Peer> peers_;
    std::optional<std::string> problem_;

    bool listening_ = false;
    uint16_t port_ = 0;
    std::string advertisedName_;
    VisitDoorMode advertisedDoor_ = VisitDoorMode::open;
    bool reregisterRequested_ = false;
    /// 门变了以后补登记的时刻（clockNow 的秒）
    std::vector<double> reannounceAt_;

    std::unique_ptr<visitnet::RegisterOp> reg_;
    std::vector<std::unique_ptr<visitnet::RegisterOp>> retiringRegs_;
    std::unique_ptr<visitnet::BrowseOp> browse_;
    double browseRestartAt_ = 0;
    double nextBrowseAttempt_ = 0;
    std::map<std::wstring, Discovered> discovered_;
    std::unordered_map<uint64_t, std::unique_ptr<visitnet::ResolveOp>> resolves_;
    std::vector<std::pair<double, std::unique_ptr<visitnet::DnsOp>>> graveyard_;
    uint64_t nextOpId_ = 1;

    HANDLE addressWatch_ = nullptr;
    void* addressToken_ = nullptr;
    double networkChangedAt_ = 0;

    std::unordered_map<uint64_t, std::weak_ptr<VisitLink>> links_;
    double nextMaintenance_ = 0;
    bool pumping_ = false;
};

}  // namespace coolcat
