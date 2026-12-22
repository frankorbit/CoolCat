#pragma once
#include "../core/DesktopState.hpp"
#include <windows.h>
#include <cwctype>
namespace coolcat {
struct MeetingMonitor {
    MeetingSignal mic,camera;
    std::optional<std::string> app;
    double next=0;
    bool demo=false;

    // Windows privacy activity timestamps only. No capture device is opened.
    // Some drivers do not publish activity, so retain the tray override.
    static std::wstring activeApp(const std::wstring& capability) {
        const auto path=L"Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\"+capability;
        HKEY root=nullptr;
        if (RegOpenKeyExW(HKEY_CURRENT_USER,path.c_str(),0,KEY_READ|KEY_WOW64_64KEY,&root)!=ERROR_SUCCESS) return {};
        std::wstring result;
        for (DWORD i=0;;i++) {
            wchar_t key[512]{};
            DWORD size=512;
            if (RegEnumKeyExW(root,i,key,&size,nullptr,nullptr,nullptr,nullptr)!=ERROR_SUCCESS) break;
            if (!_wcsicmp(key,L"NonPackaged")) {
                result=activeApp(capability+L"\\NonPackaged");
                if (!result.empty()) break;
                continue;
            }
            ULONGLONG start=0,stop=0;
            DWORD bytes=sizeof(start);
            if (RegGetValueW(root,key,L"LastUsedTimeStart",RRF_RT_REG_QWORD,nullptr,&start,&bytes)!=ERROR_SUCCESS || !start) continue;
            bytes=sizeof(stop);
            if (RegGetValueW(root,key,L"LastUsedTimeStop",RRF_RT_REG_QWORD,nullptr,&stop,&bytes)!=ERROR_SUCCESS || stop) continue;
            std::wstring name(key);
            for (auto& c:name) c=std::towlower(c);
            if (name.find(L"speechruntime")!=name.npos || name.find(L"dictation")!=name.npos) continue;
            result=std::move(name);
            break;
        }
        RegCloseKey(root);
        return result;
    }
    static std::optional<std::string> friendly(const std::wstring& name) {
        static const std::pair<const wchar_t*,const char*> names[]={
            {L"zoom","Zoom"},{L"wemeet","腾讯会议"},{L"teams","Teams"},{L"feishu","飞书"},
            {L"lark","飞书"},{L"dingtalk","钉钉"},{L"slack","Slack"},{L"discord","Discord"},
            {L"wechat","微信"},{L"weixin","微信"},{L"webex","Webex"},{L"chrome","浏览器"},
            {L"msedge","浏览器"},{L"firefox","浏览器"}};
        for (auto& pair:names) if (name.find(pair.first)!=name.npos) return pair.second;
        return {};
    }
    bool poll(double now) {
        if (now<next) return false;
        next=now+1.5;
        auto input=activeApp(L"microphone");
        bool changed=mic.update(!input.empty(),now,2,4);
        if (camera.update(!activeApp(L"webcam").empty(),now,1,3)) changed=true;
        auto previous=app;
        if (!mic.active) app.reset();
        else if (!input.empty()) app=friendly(input);
        return changed || previous!=app;
    }
};
}
