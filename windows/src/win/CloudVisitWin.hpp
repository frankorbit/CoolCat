#pragma once
#include <windows.h>
#include <winhttp.h>
#include <wincred.h>
#include "../core/CloudVisitClient.hpp"
#include "../core/CombatPower.hpp"
#if defined(_MSC_VER)
#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "advapi32.lib")
#endif
namespace coolcat {
namespace cloudwin {
struct InternetHandle {
    HINTERNET value = nullptr;
    explicit InternetHandle(HINTERNET h) : value(h) {}
    ~InternetHandle() {
        if (value) WinHttpCloseHandle(value);
    }
    InternetHandle(const InternetHandle&) = delete;
};
inline CloudVisitClient::Response request(const std::string& path, const std::string& body, const std::string& token) {
    CloudVisitClient::Response out;
    auto failed = [&] {
        out.error = "无法连接小聚，请检查网络（" + std::to_string(GetLastError()) + "）";
        return out;
    };
    InternetHandle session(WinHttpOpen(L"CoolCat/1 Xiaoju", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME,
                                       WINHTTP_NO_PROXY_BYPASS, 0));
    if (!session.value) return failed();
    WinHttpSetTimeouts(session.value, 3000, 4000, 5000, 6000);
    InternetHandle connection(WinHttpConnect(session.value, L"mingbai.ggff.net", INTERNET_DEFAULT_HTTPS_PORT, 0));
    if (!connection.value) return failed();
    const std::wstring route = L"/api/cat/" + std::wstring(path.begin(), path.end());
    InternetHandle req(WinHttpOpenRequest(connection.value, L"POST", route.c_str(), nullptr, WINHTTP_NO_REFERER,
                                          WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE));
    if (!req.value) return failed();
    DWORD redirects = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
    if (!WinHttpSetOption(req.value, WINHTTP_OPTION_REDIRECT_POLICY, &redirects, sizeof(redirects))) return failed();
    DWORD disable = WINHTTP_DISABLE_COOKIES;
    WinHttpSetOption(req.value, WINHTTP_OPTION_DISABLE_FEATURE, &disable, sizeof(disable));
    std::wstring headers = L"Content-Type: application/json\r\nX-Chat-Request: 1\r\n";
    if (!token.empty()) headers += L"Authorization: Bearer " + std::wstring(token.begin(), token.end()) + L"\r\n";
    if (!WinHttpSendRequest(req.value, headers.c_str(), static_cast<DWORD>(headers.size()),
                            const_cast<char*>(body.data()), static_cast<DWORD>(body.size()),
                            static_cast<DWORD>(body.size()), 0))
        return failed();
    if (!WinHttpReceiveResponse(req.value, nullptr)) return failed();
    DWORD code = 0, size = sizeof(code);
    if (!WinHttpQueryHeaders(req.value, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                             WINHTTP_HEADER_NAME_BY_INDEX, &code, &size, WINHTTP_NO_HEADER_INDEX))
        return failed();
    if (code==429) {
        wchar_t header[128]{};
        size=sizeof(header);
        if (WinHttpQueryHeaders(req.value,WINHTTP_QUERY_CUSTOM,L"Retry-After",header,&size,WINHTTP_NO_HEADER_INDEX)) {
            wchar_t* end=nullptr;
            auto seconds=wcstoul(header,&end,10);
            SYSTEMTIME date{};
            FILETIME time{};
            if (end!=header && !*end) out.retryAfter=seconds;
            else if (WinHttpTimeToSystemTime(header,&date) && SystemTimeToFileTime(&date,&time)) {
                ULARGE_INTEGER ticks{};
                ticks.LowPart=time.dwLowDateTime;
                ticks.HighPart=time.dwHighDateTime;
                out.retryAfter=std::max(1.0,ticks.QuadPart/1e7-11644473600.0-std::time(nullptr));
            }
        }
    }
    char buffer[16384];
    DWORD count = 0;
    const auto start = cloudjson::clock();
    for (;;) {
        if (!WinHttpReadData(req.value, buffer, sizeof(buffer), &count)) return failed();
        if (!count) break;
        if (out.body.size() + count > 4 * 1024 * 1024 || cloudjson::clock() - start > 15) {
            out.body.clear();
            out.error = "服务器响应过大或超时";
            return out;
        }
        out.body.append(buffer, count);
    }
    out.code = static_cast<int>(code);
    return out;
}
inline const wchar_t* credentialTarget() { return L"CoolCat/Xiaoju/mingbai.ggff.net"; }
inline std::string readToken() {
    PCREDENTIALW credential = nullptr;
    if (!CredReadW(credentialTarget(), CRED_TYPE_GENERIC, 0, &credential)) return {};
    std::string token;
    if (credential->CredentialBlobSize <= 2048 && credential->CredentialBlob)
        token.assign(reinterpret_cast<const char*>(credential->CredentialBlob), credential->CredentialBlobSize);
    CredFree(credential);
    return token;
}
inline bool saveToken(const std::string& token) {
    if (token.empty())
        return CredDeleteW(credentialTarget(), CRED_TYPE_GENERIC, 0) || GetLastError() == ERROR_NOT_FOUND;
    CREDENTIALW credential{};
    credential.Type = CRED_TYPE_GENERIC;
    credential.TargetName = const_cast<wchar_t*>(credentialTarget());
    credential.CredentialBlobSize = static_cast<DWORD>(token.size());
    credential.CredentialBlob = reinterpret_cast<LPBYTE>(const_cast<char*>(token.data()));
    credential.Persist = CRED_PERSIST_LOCAL_MACHINE;
    credential.UserName = const_cast<wchar_t*>(L"小聚登录凭证");
    return CredWriteW(&credential, 0) != FALSE;
}
}  // namespace cloudwin
inline CloudVisitClient& cloudVisitClient() {
    struct Instance {
        CloudVisitClient client{cloudwin::request};
        Instance() {
            client.combat = &AccountCombat::shared();
            client.saveToken = cloudwin::saveToken;
            client.arenaPower = [] { return MyCombatPower::shared().value(); };
            client.reportsClaw = true;
            client.restore(cloudwin::readToken());
        }
    };
    static Instance instance;
    return instance.client;
}
}  // namespace coolcat
