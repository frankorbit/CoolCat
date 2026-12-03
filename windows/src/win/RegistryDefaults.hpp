#pragma once
// 偏好设置的 Windows 实现：存在注册表 HKCU\Software\CoolCat\Defaults 下，值名就是 macOS 版 UserDefaults 的键名
// （"CoolCat.CoatTheme" 之类）。字符串存 REG_SZ，数字存成 REG_SZ 的十进制文本（看得懂、不丢精度），开关存 REG_DWORD。
// 启动时 Defaults::install(std::make_unique<RegistryDefaults>()) 装上。
#include <windows.h>
#include <cstdio>
#include <cstdlib>
#include <string>
#include "../core/Platform.hpp"

namespace coolcat {

class RegistryDefaults final : public DefaultsStore {
public:
    RegistryDefaults() {
        RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\CoolCat\\Defaults", 0, nullptr, 0, KEY_READ | KEY_WRITE,
                        nullptr, &key_, nullptr);
    }

    ~RegistryDefaults() override {
        if (key_) RegCloseKey(key_);
    }

    RegistryDefaults(const RegistryDefaults&) = delete;
    RegistryDefaults& operator=(const RegistryDefaults&) = delete;

    std::optional<std::string> string(const std::string& key) const override {
        std::wstring value;
        if (!readString(key, value)) return std::nullopt;
        return narrow(value);
    }

    std::optional<double> number(const std::string& key) const override {
        DWORD dword = 0;
        if (readDword(key, dword)) return static_cast<double>(dword);
        std::wstring value;
        if (!readString(key, value)) return std::nullopt;
        wchar_t* end = nullptr;
        const double parsed = std::wcstod(value.c_str(), &end);
        if (end == value.c_str()) return std::nullopt;
        return parsed;
    }

    std::optional<bool> boolean(const std::string& key) const override {
        const std::optional<double> value = number(key);
        if (!value) return std::nullopt;
        return *value != 0;
    }

    void setString(const std::string& key, const std::string& value) override { writeString(key, widen(value)); }

    void setNumber(const std::string& key, double value) override {
        wchar_t buffer[64];
        // 17 位有效数字：double 来回不丢精度
        std::swprintf(buffer, 64, L"%.17g", value);
        writeString(key, buffer);
    }

    void setBool(const std::string& key, bool value) override {
        if (!key_) return;
        const DWORD data = value ? 1 : 0;
        RegSetValueExW(key_, widen(key).c_str(), 0, REG_DWORD, reinterpret_cast<const BYTE*>(&data), sizeof(data));
    }

    void remove(const std::string& key) override {
        if (key_) RegDeleteValueW(key_, widen(key).c_str());
    }

private:
    static std::wstring widen(const std::string& utf8) {
        if (utf8.empty()) return {};
        const int count = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
        std::wstring out(static_cast<size_t>(count), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), &out[0], count);
        return out;
    }

    static std::string narrow(const std::wstring& wide) {
        if (wide.empty()) return {};
        const int count = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0,
                                              nullptr, nullptr);
        std::string out(static_cast<size_t>(count), '\0');
        WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), &out[0], count, nullptr, nullptr);
        return out;
    }

    bool readString(const std::string& key, std::wstring& out) const {
        if (!key_) return false;
        const std::wstring name = widen(key);
        DWORD type = 0;
        DWORD size = 0;
        if (RegQueryValueExW(key_, name.c_str(), nullptr, &type, nullptr, &size) != ERROR_SUCCESS || type != REG_SZ) {
            return false;
        }
        std::wstring buffer(size / sizeof(wchar_t) + 1, L'\0');
        if (RegQueryValueExW(key_, name.c_str(), nullptr, &type, reinterpret_cast<BYTE*>(&buffer[0]), &size) !=
            ERROR_SUCCESS) {
            return false;
        }
        buffer.resize(size / sizeof(wchar_t));
        // REG_SZ 末尾的 0 不算内容
        while (!buffer.empty() && buffer.back() == L'\0') buffer.pop_back();
        out = buffer;
        return true;
    }

    bool readDword(const std::string& key, DWORD& out) const {
        if (!key_) return false;
        DWORD type = 0;
        DWORD size = sizeof(out);
        return RegQueryValueExW(key_, widen(key).c_str(), nullptr, &type, reinterpret_cast<BYTE*>(&out), &size) ==
                   ERROR_SUCCESS &&
               type == REG_DWORD;
    }

    void writeString(const std::string& key, const std::wstring& value) {
        if (!key_) return;
        RegSetValueExW(key_, widen(key).c_str(), 0, REG_SZ, reinterpret_cast<const BYTE*>(value.c_str()),
                       static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
    }

    HKEY key_ = nullptr;
};

}  // namespace coolcat
